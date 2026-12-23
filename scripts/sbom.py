"""Inventory a trusted Pairtrail release ZIP from its clean source checkout on macOS."""
import datetime
import hashlib
import json
import plistlib
import re
import stat
import subprocess
import sys
import tempfile
import uuid
import zipfile
from pathlib import Path

REPO = "https://github.com/sbabicz-labs/pairtrail"
PREFIX = "Pairtrail.app/Contents/"
BINARY = "MacOS/Pairtrail"
ICON = "Resources/Pairtrail.icns"
FILES = [BINARY, "Info.plist", ICON, "_CodeSignature/CodeResources"]


def output(*args):
    return subprocess.check_output(args, text=True).strip()


def hashes(data):
    return [{"alg": "SHA-256", "content": hashlib.sha256(data).hexdigest()}]


def inventory(archive):
    with zipfile.ZipFile(archive) as bundle:
        members = [entry for entry in bundle.infolist() if not entry.is_dir()]
        if (sorted(entry.filename for entry in members) != sorted(PREFIX + name for name in FILES)
                or any(stat.S_ISLNK(entry.external_attr >> 16) or entry.file_size > 32 * 1024**2 for entry in members)):
            sys.exit("Unexpected app contents. Review the inventory before publishing.")
        return {name: bundle.read(PREFIX + name) for name in FILES}


def libraries(binary, arch):
    result = []
    for line in output("/usr/bin/otool", "-arch", arch, "-L", binary).splitlines()[1:]:
        item = re.fullmatch(r"\s+(\S+) \(compatibility version [\d.]+, current version ([\d.]+)(, weak)?\)", line)
        if not item or not item[1].startswith(("/usr/lib/", "/System/Library/")):
            sys.exit("Unexpected library reference. Review the inventory before publishing.")
        path, version, weak = item.groups()
        result.append({
            "type": "framework" if ".framework/" in path else "library",
            "bom-ref": path, "group": "Apple macOS", "name": Path(path).name,
            "version": version, "scope": "optional" if weak else "required",
            "supplier": {"name": "Apple"},
        })
    return result


def build(archive):
    if output("git", "status", "--porcelain"):
        sys.exit("Create the release SBOM from a clean checkout.")
    commit = output("git", "rev-parse", "HEAD")
    package = json.loads(output("swift", "package", "dump-package"))
    production = {target["name"] for target in package["targets"] if target["type"] != "test"}
    if package["dependencies"] or production != {"Pairtrail", "TraceKit"}:
        sys.exit("New package or target. Extend the SBOM before releasing.")
    files = inventory(archive)
    if files["Info.plist"] != Path("Resources/Info.plist").read_bytes() or files[ICON] != Path(ICON).read_bytes():
        sys.exit("The release resources differ from the checkout.")
    version = plistlib.loads(files["Info.plist"])["CFBundleShortVersionString"]
    if archive.name != f"Pairtrail-{version}-macOS-universal.zip":
        sys.exit("The archive name and bundle version disagree.")
    with tempfile.TemporaryDirectory() as directory:
        binary = Path(directory) / "Pairtrail"
        binary.write_bytes(files[BINARY])
        if sorted(output("/usr/bin/lipo", "-archs", binary).split()) != ["arm64", "x86_64"]:
            sys.exit("Expected a universal macOS binary.")
        linked = libraries(binary, "arm64")
        if not linked or linked != libraries(binary, "x86_64"):
            sys.exit("Missing or different libraries across architectures. Review the SBOM.")
    publisher = {"supplier": {"name": "sbabicz-labs"}, "licenses": [{"license": {"id": "MIT"}}]}
    app = {
        **publisher, "type": "application", "bom-ref": "app", "name": "Pairtrail", "version": version,
        "hashes": hashes(archive.read_bytes()),
        "externalReferences": [{"type": "vcs", "url": f"{REPO}/commit/{commit}"}],
        "properties": [{"name": "pairtrail:archive", "value": archive.name},
                       {"name": "pairtrail:architectures", "value": "arm64,x86_64"}],
        "description": "The application hash covers the ZIP. Apple components are direct system imports. "
                       "Their versions come from Mach-O load commands. Weak imports are optional.",
    }
    decoder = {**publisher, "type": "library", "bom-ref": "TraceKit", "name": "TraceKit", "version": version,
               "externalReferences": [{"type": "vcs", "url": f"{REPO}/tree/{commit}/Sources/TraceKit"}]}
    contents = [{"type": "file", "bom-ref": name, "name": PREFIX + name, "hashes": hashes(data)}
                for name, data in files.items()]
    return {
        "$schema": "http://cyclonedx.org/schema/bom-1.6.schema.json", "bomFormat": "CycloneDX",
        "specVersion": "1.6", "serialNumber": f"urn:uuid:{uuid.uuid4()}", "version": 1,
        "metadata": {
            "timestamp": datetime.datetime.now(datetime.timezone.utc).isoformat(timespec="seconds"),
            "authors": [{"name": "sbabicz-labs"}], "component": app,
            "tools": {"components": [{"type": "application", "name": "Pairtrail scripts/sbom.py",
                                      "hashes": hashes(Path(__file__).read_bytes())}]},
        },
        "components": contents + [decoder] + linked,
        "dependencies": [{"ref": "app", "dependsOn": FILES},
                         {"ref": BINARY, "dependsOn": ["TraceKit"] + [lib["bom-ref"] for lib in linked]},
                         {"ref": "TraceKit", "dependsOn": []}],
    }


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: python3 scripts/sbom.py Pairtrail-VERSION-macOS-universal.zip")
    print(json.dumps(build(Path(sys.argv[1])), indent=2))
