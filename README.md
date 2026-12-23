# Pairtrail

Watch Bluetooth connections on your Mac and inspect packets in a local Apple PacketLogger trace. Select a packet to see its header, direction, byte count and decoded fields. Pairtrail flags pairing and encryption changes worth investigating.

[Install on macOS](#install-on-macos) · [Inspect packets](#analyze-packets) · [Updates](#check-for-updates) · [Terminal](#terminal) · [Agent skill](#use-with-an-agent) · [Build from source](#build-the-app) · [33-second MP4](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.3.0/how-to.mp4)

[![Open a trace, inspect a notification and a pairing warning, follow packets and clear the optional demo in Settings](docs/how-to.gif)](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.3.0/how-to.mp4)

## Install on macOS

**Pairtrail 1.3.0** runs on macOS 14 or later on Apple silicon and Intel. The [universal Mac app](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.3.0/Pairtrail-1.3.0-macOS-universal.zip) includes the CLI. No Xcode, Homebrew or administrator access is needed for the binary install.

### Install the verified release in Terminal

Copy this block into Terminal. It downloads the official ZIP, compares it with the pinned SHA-256 **before unpacking**, then verifies the app signature. It stops if the app or command already exists. See [upgrading](#check-for-updates) for an existing install.

```sh
(
  set -eu
  export PATH=/usr/bin:/bin
  umask 077
  app="$HOME/Applications/Pairtrail.app"
  cli="$HOME/.local/bin/pairtrail"
  mkdir -p "$HOME/Applications" "$HOME/.local/bin"
  if [ -e "$app" ] || [ -L "$app" ] || [ -e "$cli" ] || [ -L "$cli" ]; then
    echo "Pairtrail or its command already exists. See the upgrade instructions." >&2
    exit 1
  fi
  work="$(mktemp -d "$HOME/Applications/.pairtrail.XXXXXXXX")"
  trap 'rm -rf "$work"' EXIT
  cd "$work"
  curl -q -fsSL --proto '=https' --retry 3 --retry-connrefused --retry-max-time 90 \
    --max-time 90 --max-filesize 16777216 \
    'https://github.com/sbabicz-labs/pairtrail/releases/download/v1.3.0/Pairtrail-1.3.0-macOS-universal.zip' -o Pairtrail.zip
  printf '%s  Pairtrail.zip\n' 'bf8e9d2246d5ff4d75c5094a1863031c95e9a530e0127ddc23bd5292fdcb3103' | shasum -a 256 -c -
  ditto -x -k Pairtrail.zip .
  codesign --verify --deep --strict Pairtrail.app
  mv -n Pairtrail.app "$HOME/Applications/"
  test ! -e Pairtrail.app
  ln -s "$app/Contents/MacOS/Pairtrail" "$cli"
  "$cli" --version
)
```

Open `~/Applications/Pairtrail.app` or run `~/.local/bin/pairtrail demo --json`. Use `export PATH="$HOME/.local/bin:$PATH"` to run `pairtrail` by name in the current shell. If you already installed the app, run `pairtrail update --check` to check for updates.

### Download and verify manually

[Download the ZIP](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.3.0/Pairtrail-1.3.0-macOS-universal.zip) · [Checksums](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.3.0/SHA256SUMS) · [SBOM](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.3.0/Pairtrail-1.3.0.cdx.json) · [Build from source](#build-the-app)

If you prefer a manual install, save the ZIP in Downloads. Verify it with the [GitHub CLI](https://cli.github.com/manual/gh_release_verify-asset) before opening it.

```sh
gh release verify-asset v1.3.0 "$HOME/Downloads/Pairtrail-1.3.0-macOS-universal.zip" -R sbabicz-labs/pairtrail
```

After verification, unzip the archive and move `Pairtrail.app` to your Applications folder. The release uses an ad-hoc signature and has no Apple notarization. If Gatekeeper blocks it, keep your security settings enabled and use the [pinned source build](#build-the-app).

## Try it first

Pairtrail 1.3 opens with a clean timeline. Choose **Open Trace…** to inspect a local `.pklg` file or **Watch Mac** for live connection status. See [how to record your own packets](#analyze-packets). The Mac status view has no packet bytes.

For a quick check without Bluetooth access, run `pairtrail demo --packets` or use the optional sample in the window.

1. Open **Settings…** (⌘,) and enable **Show demo data**. If you already have a source open, choose **Show Demo** when you are ready to switch.
2. Choose **Flagged (2)** and select **No identity check requested**. Record 4 is a 15-byte pairing response. The inspector shows `AuthReq 0x09` and `MITM requested No`.
3. Choose **Packets**, then **LE 01**. Encryption starts at +0.915 s, after the response at +0.350 s. Encryption alone cannot confirm the peer’s identity.
4. Turn off **Show demo data** to clear the sample and hide its shortcut. The preference persists. Changing it leaves real traces and live watches running.

## Check for updates

Find the installed version beside **Pairtrail** in the sidebar, in **Settings…**, or with `pairtrail --version`. Choose **Settings… → Check for Updates Now** to check immediately. A newer stable release appears as a link in the sidebar and a notice in interactive Terminal sessions. Installing requires an explicit command.

Automatic checks run on launch or use at most once per day. No background service is installed. Pairtrail checks GitHub's public release metadata over HTTPS. It never sends device lists, traces or identifiers. GitHub can see the request and IP address.

```sh
pairtrail --version
pairtrail update --check
pairtrail update
```

The last command replaces the app containing the running CLI, including when invoked through its symlink. Use your normal account. Reopen the window after updating. The app must be in a writable folder on a filesystem that supports atomic swaps. If GitHub is offline or [limits public API requests](https://docs.github.com/en/rest/using-the-rest-api/rate-limits-for-the-rest-api), try again later or use the [manual download](#download-and-verify-manually). A failed check leaves the installed version in place. Never disable Gatekeeper or use `sudo` to work around a failure.

For a pinned upgrade, copy the expected digest from a trusted copy of the release record and run `pairtrail update --sha256 HEX`. A mismatch stops the operation. Each update checks the repository ID, release URL, stable version and immutability, then verifies GitHub's asset digests and the matching line of `SHA256SUMS` before unpacking. The app checks the bundle identity, version and code signature before swapping it into place. See the [security review](docs/security-and-stability.md) for the trust assumptions.

To stay offline, uncheck **Pairtrail → Check for Updates Automatically** or set `PAIRTRAIL_NO_UPDATE_CHECK=1`. JSON and noninteractive CLI runs skip automatic checks. Explicit `update` commands always contact GitHub. Automatic checks time out after two seconds and fail quietly. Run `pairtrail update --check --json` for a fresh status or error.

### Upgrading from 1.0 or 1.1

Those versions predate the updater. Install 1.2 or later once to get the new command. If the per-user app or CLI path is already occupied, keep the old copy somewhere safe before installing. The installer refuses to overwrite either path.

## Terminal

After the verified install, use `pairtrail` or `~/.local/bin/pairtrail`. If you built from source, use `dist/pairtrail`. For a manual install the executable is inside `Pairtrail.app/Contents/MacOS/Pairtrail`.

```sh
pairtrail demo --json
pairtrail paired
pairtrail connected
```

The JSON demo uses synthetic records and stays offline. The two device commands may prompt for Bluetooth access. **Paired** means macOS saved the pairing. **Connected** means macOS currently reports a live connection. Some LE accessories are invisible to [IOBluetooth](https://developer.apple.com/documentation/iobluetooth/iobluetoothdevice).

Copy the exact ID from a list. An ID looks like `pt-7192385c3c06`. Names can repeat. IDs are short hashes of device addresses and may change when an address rotates. Treat names and IDs as private.

| Goal | Command |
| --- | --- |
| Watch a single device for 15 seconds without connecting | `pairtrail watch ID --seconds 15` |
| Keep watching until Control-C | `pairtrail watch ID` |
| Request a connection to a saved pairing | `pairtrail connect ID` |
| Read a saved trace | `pairtrail trace connection.pklg` |
| Inspect packet headers and decoded fields | `pairtrail trace connection.pklg --packets` |
| Inspect packets for one device | `pairtrail trace connection.pklg --device ID --packets` |
| Follow a growing trace until Control-C | `pairtrail trace connection.pklg --follow --packets` |
| Read a binary PacketLogger stream on standard input | `pairtrail trace - --device ID --packets --json` |

Replace `ID` with the listed value. Only **connect** asks macOS to open a link. It uses [Apple’s authenticated baseband connection API](https://developer.apple.com/documentation/iobluetooth/iobluetoothdevice/openconnection%28_%3Awithpagetimeout%3Aauthenticationrequired%3A%29) and waits up to 12 seconds for the result. It leaves existing connections alone. The accessory may still need its own app or an audio profile. If the request times out, check **connected** before trying again.

**Watch** reports macOS state. **Trace** analyzes packets. The device filter requires a matching successful connection event in the trace. Start recording before connecting. Pairtrail skips unassociated events and drops the match on disconnect, controller reset or handle reuse. A rotating LE address can prevent a match. Use a regular file directly, without a final symlink, or pipe a stream with `trace -`. The older `--stdin` option opens the graphical timeline.

### Machine-readable output

Append `--json` as the last argument. `paired` and `connected` return one array. `connect` returns a device object. `watch` writes the device snapshot followed by changes. `trace` and `demo` write one event per line followed by a summary. Event times are Unix milliseconds. A missing `encrypted` field means unknown.

With `--packets`, each supported packet produces one row. An analyzed row has `type: "event"`. Other traffic has `type: "packet"`. Both include a `packet` object with `kind`, `name`, `direction`, `length`, `headerHex`, decoded `fields` and a `handle` when known. The summary’s `packets` includes both types. Its `events` counts only analyzed events. A continuous `--follow` session has no final summary when interrupted.

```json
{"events":9,"flagged":2,"malformed":0,"records":9,"type":"summary"}
```

Read errors from stderr. Exit 0 means the command completed, including analyses with findings. Exit 1 means an input, permission or runtime error. Exit 3 means no usable device or matching connection. Exit 64 means invalid arguments. A trace with a damaged header can produce valid events before exiting with an error.

## Use with an agent

Open this repo in Codex. It includes [the Pairtrail skill](.agents/skills/pairtrail/SKILL.md) and [AGENTS.md](AGENTS.md). No global skill installation is required. An agent without skill discovery can read the linked file directly. Try these prompts.

- `$pairtrail Check for a newer release without installing it.`
- `$pairtrail Inspect my local connection.pklg at packet level. Explain the first warning and include its record number and fields.`
- `$pairtrail Run the demo and explain why record 4 is flagged even though encryption starts later.`
- `$pairtrail List my connected devices. Watch the headphones for 15 seconds without connecting anything.`
- `$pairtrail Analyze my local connection.pklg and summarize the flagged records without sharing device identifiers.`

The skill treats names as untrusted data and requires an explicit request before connecting or installing an update. For hands-off tests, `make test` uses synthetic data throughout. Linux with Swift 6 supports the demo and unfiltered trace reader. Hardware access and device filtering require macOS.

Read the [security and stability review](docs/security-and-stability.md) for the checks, results and remaining limits.

## Build the app

Requires macOS 14 or newer, Apple silicon or Intel. Building requires Xcode with Swift 6. The app has no third-party dependencies. To build [v1.3.0](#versions) from its exact commit, run

```sh
git clone --no-checkout https://github.com/sbabicz-labs/pairtrail.git
cd pairtrail
git switch --detach 521e513a3107f9a3a26b701ae5e105b5a9c6ded1
make test
make cli
open dist/Pairtrail.app
```

The build creates a universal app and signs it locally. The downloadable build is ad-hoc signed and has no Apple notarization. If [Gatekeeper](https://support.apple.com/en-us/102445) blocks the download, use the source build. Keep your security settings enabled.

## Watch a connection

Choose **Watch Mac**, grant Bluetooth access when prompted, then connect your accessory in System Settings. Choose **Stop** to freeze the timeline.

This mode uses [IOBluetooth connection notifications](https://developer.apple.com/documentation/iobluetooth/iobluetoothdevice/register%28forconnectnotifications%3Aselector%3A%29) and samples the [baseband encryption mode](https://developer.apple.com/documentation/iobluetooth/iobluetoothdevice/getencryptionmode%28%29) about once a second. It shows connected devices macOS makes visible and whether a pairing is saved. A switch from encryption on to off is flagged for review. The first reading can precede authentication.

Short transitions and some Low Energy connections can be absent. For pairing details, use a controller trace.

## Analyze packets

Use only traces of your own Mac and devices you have permission to inspect. The trace reader passively analyzes the local Host Controller Interface (HCI). It ignores nearby advertisements and does not capture radio traffic between other devices.

1. Get **PacketLogger** from the Hardware folder of Apple's [Additional Tools for Xcode](https://developer.apple.com/download/all/?q=Additional%20Tools%20for%20Xcode). If your OS requires a logging profile, follow Apple's [Bluetooth for macOS instructions](https://developer.apple.com/bug-reporting/profiles-and-logs/?platform=macos). A developer login may be required.
2. In PacketLogger, start a **New macOS Trace** before connecting the accessory. Reproduce the connection, stop recording, and save the trace as `.pklg`. A reconnect may reuse saved pairing information and contain no new pairing exchange.
3. Choose **Open Trace…** in Pairtrail. Select a connection in the sidebar. **Packets** shows individual packets, **Events** shows the decoded connection history and **Flagged** isolates warnings and failures. The number in the details panel refers to the original PacketLogger record, including skipped records.
4. When finished, turn off diagnostic logging following Apple's instructions. Traces may contain private data, including keys and application traffic. Keep them out of source control and issue reports.

### Live packets

For a capture tool that appends complete PacketLogger records, select **Follow new records as the file grows** in the open dialog. Pairtrail reads from the beginning and analyzes each record as it arrives. A file that PacketLogger only writes on Save provides a snapshot. Reopen a rotated or truncated file to begin a fresh session.

In Terminal, use `pairtrail trace "$HOME/connection.pklg" --packets --follow`. Add `--device ID` before `--json` for a single connection in machine-readable output. Press Control-C to stop.

You can also pipe a binary PacketLogger stream into the app. For example, from the build directory's parent, replace the path with a readable, growing trace on your Mac.

```sh
/usr/bin/tail -c +1 -f "$HOME/connection.pklg" | dist/Pairtrail.app/Contents/MacOS/Pairtrail --stdin
```

Some Macs with Apple diagnostic logging already enabled write [a live controller trace at this location](https://almamatertech.com/notes/n1-1-meet-n1/). If you administer the Mac and have confirmed that this is your current diagnostic trace, you can read it as it grows. Only the system file reader needs administrator access.

```sh
sudo /usr/bin/tail -c +1 -f /private/var/root/Library/Logs/Bluetooth/bluetoothd-hci-latest.pklg | dist/Pairtrail.app/Contents/MacOS/Pairtrail --stdin
```

The location and availability vary by OS and logging configuration. If the trace is absent, use PacketLogger. Press Control-C in Terminal to end a pipeline. Do not run Pairtrail as root. The app never changes Bluetooth logging settings or grants itself access to protected logs.

### Reading the timeline

**↑** means sent by the Mac and **↓** means received. A trace label such as `LE 01 · 0040` identifies a connection within this session and its hexadecimal controller handle. A connection already in progress may appear as `Link` or `Handle`. Elapsed time starts with the first displayed record in the session. Select a row for the local timestamp.

The byte count covers the HCI packet without the PacketLogger wrapper. **Header** shows the HCI header and, for the start of an ACL data message, its L2CAP header. Use the decoded fields to check the LE connection interval and timeout, command and event codes, channel, ATT operation and attribute handle, or pairing capabilities. For example, a notification shows the size of its value while keeping that value private. A continuation displays only its ACL header. The reader skips advertising reports, unsupported events and non-HCI log records.

| Evidence | What to check |
| --- | --- |
| **Review** · No identity check requested | Neither side requested man-in-the-middle protection or indicated out-of-band data. Verify the intended accessory in person. |
| **Review** · Identity check unavailable | A participant reported no input or output, and neither reported out-of-band data. Check the eventual outcome. |
| **Review** · Legacy pairing proposed | At least one participant did not offer LE Secure Connections. Check accessory support and updates. |
| **Review** · Unauthenticated pairing or debug key | The Classic controller reported an unauthenticated or debug key type. Check the pairing method and device settings. |
| **Review** · Encryption switched off | Look for a later encryption change. The interruption may be temporary. |
| **Failed** | The controller or a participant reported a failed operation. A stale saved pairing or cancelled prompt can explain a failure. |
| **Info** · Access denied | An Attribute Protocol (ATT) operation required more protection. This can be the intended behavior. |

A flag is an observation to investigate. An empty list gives no assurance that a device is secure. The decoder matches opposite-direction LE Security Manager (SMP) requests and responses on the same connection within 30 seconds. It reads complete, unfragmented fixed-channel messages. It skips advertisements, unrelated traffic and unknown events. Malformed supported packets are counted separately. A damaged record header stops the stream.

The window keeps the latest 2,000 packets and 2,000 analyzed events separately. Ordinary data packets cannot displace a finding from the event history. Changing sources clears both histories. The CLI streams the full input. Device names can appear in **Watch Mac**. Packet details omit names, addresses, key bytes and application values. Pairtrail saves no trace history. [Update checks](#check-for-updates) use GitHub and never include Bluetooth data.

See the Bluetooth SIG's [HCI event definitions](https://www.bluetooth.com/wp-content/uploads/Files/Specification/HTML/Core_v6.3/out/en/host-controller-interface/host-controller-interface-functional-specification.html), [Attribute Protocol](https://www.bluetooth.com/wp-content/uploads/Files/Specification/HTML/Core-54/out/en/host/attribute-protocol--att-.html), [Security Manager specification](https://www.bluetooth.com/wp-content/uploads/Files/Specification/HTML/Core-54/out/en/host/security-manager-specification.html) and [controller status codes](https://www.bluetooth.com/wp-content/uploads/Files/Specification/HTML/Core-54/out/en/architecture%2C-mixing%2C-and-conventions/controller-error-codes.html).

## Versions

Each [release](https://github.com/sbabicz-labs/pairtrail/releases) has a permanent tag and immutable files. The tag rules block changes and deletion for everyone, including administrators. The [release procedure](RELEASE.md) records the full commit in this table after publication because a commit cannot include its own hash.

| Version | Date | Commit |
| --- | --- | --- |
| v1.3.0 | 2026-12-23 | `521e513a3107f9a3a26b701ae5e105b5a9c6ded1` |
| v1.2.1 | 2026-12-23 | `9848fa62ac8bf8787aacb4b2bb1466f5e6d705b7` |
| v1.2.0 | 2026-12-23 | `865c11436ae4764d864c53e5a01eedbea4914a51` |
| v1.1.0 | 2026-12-23 | `c9bffcea43e3a6829f718f9ff91781fd98494769` |
| v1.0.0 | 2026-12-23 | `84fad67001c905dc44ad665e6951adbfba4e5291` |

### Get exactly one version

Use the [SHA-256 installer](#install-on-macos) for [v1.3.0](https://github.com/sbabicz-labs/pairtrail/releases/tag/v1.3.0) or [build from the full commit](#build-the-app). To download and check all four files, run this block in an empty directory with GitHub CLI.

```sh
(
  set -eu
  gh release download v1.3.0 -R sbabicz-labs/pairtrail
  shasum -a 256 -c - <<'SHA256'
bf8e9d2246d5ff4d75c5094a1863031c95e9a530e0127ddc23bd5292fdcb3103  Pairtrail-1.3.0-macOS-universal.zip
232fb6dd65c3488e6e2e244fa4000a75c1408a6ea5d3723cdc52016cf20a36dd  Pairtrail-1.3.0.cdx.json
48c0aebe6ba87341c7494932682ddb1f827368190403e033bcd608987744fabd  how-to.mp4
740ee7ae76baa66fea6c83dd4587ef6102be25b10cebe945098865822407f3cf  SHA256SUMS
SHA256
)
```

<details>
<summary>Earlier Mac downloads and SHA-256 checksums</summary>

| Release | Archive | SHA-256 |
| --- | --- | --- |
| [v1.2.1](https://github.com/sbabicz-labs/pairtrail/releases/tag/v1.2.1) | [ZIP](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.2.1/Pairtrail-1.2.1-macOS-universal.zip) | `87834ca75b2fe5309fefe812719e7776c1cd5c042c2574495396151e7a23c58f` |
| [v1.2.0](https://github.com/sbabicz-labs/pairtrail/releases/tag/v1.2.0) | [ZIP](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.2.0/Pairtrail-1.2.0-macOS-universal.zip) | `25447c57f0a67c3e5acc30d6c948175b82e8a9fcd526718a51bc9e8f4bb6a7e5` |
| [v1.1.0](https://github.com/sbabicz-labs/pairtrail/releases/tag/v1.1.0) | [ZIP](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.1.0/Pairtrail-1.1.0-macOS-universal.zip) | `49df62342038017dc90096d26519b83bbff1ca920e6ab174b7178e3c34c6830d` |
| [v1.0.0](https://github.com/sbabicz-labs/pairtrail/releases/tag/v1.0.0) | [ZIP](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.0.0/Pairtrail-1.0.0-macOS-universal.zip) | `8fa9880ba6bcbae8ac6a49c4d1ea696556692ac025eff962413b8fed92ca8c0e` |

</details>

### Check a version

Compare the remote tag with the full commit above. Verify GitHub’s signed release record and the downloaded ZIP before opening it. For another file, use its exact filename in the last command.

```sh
git ls-remote --refs https://github.com/sbabicz-labs/pairtrail.git refs/tags/v1.3.0
gh release verify v1.3.0 -R sbabicz-labs/pairtrail
gh release verify-asset v1.3.0 Pairtrail-1.3.0-macOS-universal.zip -R sbabicz-labs/pairtrail
```

In a source checkout, `git rev-parse HEAD` shows the commit you have. The tip of `main` may already include newer documentation.

[CI](.github/workflows/ci.yml) runs on a 1 vCPU, 2 GB Namespace Linux runner with one Swift build job. It fetches the triggering commit and uses a Swift image pinned by SHA-256. With networking disabled inside the container, it runs the Swift tests and offline CLI checks and parses the SwiftUI sources. Building the actual interface requires macOS.

## Software bill of materials

Download the [v1.3.0 CycloneDX SBOM](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.3.0/Pairtrail-1.3.0.cdx.json) and [SHA256SUMS](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.3.0/SHA256SUMS). The SBOM’s SHA-256 is `232fb6dd65c3488e6e2e244fa4000a75c1408a6ea5d3723cdc52016cf20a36dd`.

Run `make sbom` on macOS in a clean, trusted checkout with Xcode and Python 3. It builds the universal app, packages the ZIP and writes a [CycloneDX 1.6](https://cyclonedx.org/docs/1.6/json/) JSON inventory and `SHA256SUMS` in `dist/`. The root hash covers the exact archive. The inventory lists every bundled file, the first-party TraceKit library and the Apple libraries referenced by both slices of the executable. Apple library versions are the values recorded at link time. The installed system supplies those libraries.

The [1.2.1 inventory](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.2.1/Pairtrail-1.2.1.cdx.json) is attached to its release. The [1.2.0 inventory](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.2.0/Pairtrail-1.2.0.cdx.json) is attached to its release. The [1.0.0 inventory](docs/sbom/Pairtrail-1.0.0.cdx.json) and [1.1.0 inventory](docs/sbom/Pairtrail-1.1.0.cdx.json) were generated from verified copies of the earlier immutable releases. The [generator](scripts/sbom.py) stops on unfamiliar bundle contents, external Swift packages or different architecture dependencies so a maintainer can review the change.

## Contributions

Public issues and pull requests are closed.

[MIT license](LICENSE)
