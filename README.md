# Pairtrail

See what happens when your Mac connects to a Bluetooth accessory. Pairtrail shows when encryption starts, how the devices asked to pair, and which checks failed. Select a flagged event to see the evidence and what to check next.

[Download for Mac](https://github.com/sbabicz-labs/pairtrail/releases) · [Updates](#check-for-updates) · [Terminal](#terminal) · [Agent skill](#use-with-an-agent) · [Build from source](#build-the-app) · [32-second MP4](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.1.0/how-to.mp4) · [Report an issue](https://github.com/sbabicz-labs/pairtrail/issues/new/choose)

[![Pairtrail demo showing how to filter warnings, inspect the pairing response, watch a Mac and follow a growing trace](docs/how-to.gif)](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.1.0/how-to.mp4)

## Try it first

Pairtrail opens in **Show Demo** with two synthetic connections. No Bluetooth permission is needed.

1. Select **Flagged (2)** and click **No identity check requested**.
2. Choose **All events**, then **LE 01** in the sidebar.
3. The pairing response at +0.350 s shows neither participant requested an identity check. Encryption starts at +0.915 s. Both can be true. An encrypted link alone does not tell you how the device was authenticated.

## Check for updates

Pairtrail 1.2 and later show a link in the Mac sidebar and a notice in interactive Terminal sessions when a newer stable release is available. Automatic checks run on launch or use, at most once per day. No background service is installed. Pairtrail checks GitHub's public release metadata over HTTPS. It never sends device lists, traces or identifiers. GitHub can see the request and IP address.

```sh
pairtrail --version
pairtrail update --check
pairtrail update
```

The last command replaces the app containing the running CLI, including when invoked through its symlink. Use your normal account. Reopen the window after updating. The app must be in a writable folder on a filesystem that supports atomic swaps. If the command fails, keep the error and retry from the official release page. Never disable Gatekeeper or use `sudo` to work around a failure.

For a pinned upgrade, copy the expected digest from a trusted copy of the release record and run `pairtrail update --sha256 HEX`. A mismatch stops the operation. Each update checks the repository ID, release URL, stable version and immutability, then verifies GitHub's asset digests and the matching line of `SHA256SUMS` before unpacking. The app checks the bundle identity, version and code signature before swapping it into place. See the [security review](docs/security-and-stability.md) for the trust assumptions.

To stay offline, uncheck **Pairtrail → Check for Updates Automatically** or set `PAIRTRAIL_NO_UPDATE_CHECK=1`. JSON and noninteractive CLI runs skip automatic checks. Explicit `update` commands always contact GitHub. Automatic checks time out after two seconds and fail quietly. Run `pairtrail update --check --json` for a fresh status or error.

### Upgrading from 1.0 or 1.1

Those versions predate the updater. Install 1.2 or later once to get the new command. If the per-user app or CLI path is already occupied, keep the old copy somewhere safe before installing. The installer refuses to overwrite either path.

## Terminal

From the repo root, run `make cli` once. On macOS this builds the universal app and links `dist/pairtrail` to its executable. If you already have the app, use `/Applications/Pairtrail.app/Contents/MacOS/Pairtrail` in place of `dist/pairtrail`. Adjust the path if you put the app elsewhere.

```sh
dist/pairtrail demo --json
dist/pairtrail paired
dist/pairtrail connected
```

The JSON demo uses synthetic records and stays offline. The two device commands may prompt for Bluetooth access. **Paired** means macOS saved the pairing. **Connected** means macOS currently reports a live connection. Some LE accessories are invisible to [IOBluetooth](https://developer.apple.com/documentation/iobluetooth/iobluetoothdevice).

Copy the exact ID from a list. An ID looks like `pt-7192385c3c06`. Names can repeat. IDs are short hashes of device addresses and may change when an address rotates. Treat names and IDs as private.

| Goal | Command |
| --- | --- |
| Watch a single device for 15 seconds without connecting | `dist/pairtrail watch ID --seconds 15` |
| Keep watching until Control-C | `dist/pairtrail watch ID` |
| Request a connection to a saved pairing | `dist/pairtrail connect ID` |
| Read a saved trace | `dist/pairtrail trace connection.pklg` |
| Show only that device’s packets from a file | `dist/pairtrail trace connection.pklg --device ID` |
| Analyze a binary PacketLogger stream on standard input | `dist/pairtrail trace - --device ID --json` |

Replace `ID` with the listed value. Only **connect** asks macOS to open a link. It uses [Apple’s authenticated baseband connection API](https://developer.apple.com/documentation/iobluetooth/iobluetoothdevice/openconnection%28_%3Awithpagetimeout%3Aauthenticationrequired%3A%29) and waits up to 12 seconds for the result. It leaves existing connections alone. The accessory may still need its own app or an audio profile. If the request times out, check **connected** before trying again.

**Watch** reports macOS state. **Trace** analyzes packets. The device filter requires a matching successful connection event in the trace. Start recording before connecting. Pairtrail skips unassociated events and drops the match on disconnect, controller reset or handle reuse. A rotating LE address can prevent a match. Use a regular file directly, without a final symlink, or pipe a stream with `trace -`. The older `--stdin` option opens the graphical timeline.

### Machine-readable output

Append `--json` as the last argument. `paired` and `connected` return one array. `connect` returns a device object. `watch` writes the device snapshot followed by changes. `trace` and `demo` write one event per line followed by a summary. Event times are Unix milliseconds. A missing `encrypted` field means unknown.

```json
{"events":9,"flagged":2,"malformed":0,"records":9,"type":"summary"}
```

Read errors from stderr. Exit 0 means the command completed, including analyses with findings. Exit 1 means an input, permission or runtime error. Exit 3 means no usable device or matching connection. Exit 64 means invalid arguments. A trace with a damaged header can produce valid events before exiting with an error.

## Use with an agent

Open this repo in Codex. It includes [the Pairtrail skill](.agents/skills/pairtrail/SKILL.md) and [AGENTS.md](AGENTS.md). No global skill installation is required. An agent without skill discovery can read the linked file directly. Try these prompts.

- `$pairtrail Check for a newer release without installing it.`
- `$pairtrail Run the demo and explain why record 4 is flagged even though encryption starts later.`
- `$pairtrail List my connected devices. Watch the headphones for 15 seconds without connecting anything.`
- `$pairtrail Analyze my local connection.pklg and summarize the flagged records without sharing device identifiers.`

The skill treats names as untrusted data and requires an explicit request before connecting or installing an update. For hands-off tests, `make test` uses synthetic data throughout. Linux with Swift 6 supports the demo and unfiltered trace reader. Hardware access and device filtering require macOS.

Read the [security and stability review](docs/security-and-stability.md) for the checks, results and remaining limits.

## Build the app

Requires macOS 14 or newer, Apple silicon or Intel. Building requires Xcode with Swift 6. The app has no third-party dependencies. From a trusted checkout of the [release commit](#versions), run

```sh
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
3. Choose **Open Trace…** in Pairtrail. Select a connection or choose **Flagged**. The number in the details panel refers to the original PacketLogger record, including skipped records.
4. When finished, turn off diagnostic logging following Apple's instructions. Traces may contain private data, including keys and application traffic. Keep them out of source control and issue reports.

### Live packets

For a capture tool that appends complete PacketLogger records, select **Follow new records as the file grows** in the open dialog. Pairtrail reads from the beginning and analyzes each record as it arrives. A file that PacketLogger only writes on Save provides a snapshot. Reopen a rotated or truncated file to begin a fresh session.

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

**↑** means sent by the Mac and **↓** means received. A trace label such as `LE 01 · 0040` identifies a connection within this session and its hexadecimal controller handle. A connection already in progress may appear as `Link`. The clock is relative to the first retained event.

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

The timeline keeps up to 2,000 recent events in memory. Changing sources clears it. Device names can appear in **Watch Mac**. Packet details omit names, addresses, key bytes and application payloads. Pairtrail saves no trace history. [Update checks](#check-for-updates) use GitHub and never include Bluetooth data.

See the Bluetooth SIG's [HCI event definitions](https://www.bluetooth.com/wp-content/uploads/Files/Specification/HTML/Core_v6.3/out/en/host-controller-interface/host-controller-interface-functional-specification.html), [Security Manager specification](https://www.bluetooth.com/wp-content/uploads/Files/Specification/HTML/Core-54/out/en/host/security-manager-specification.html) and [controller status codes](https://www.bluetooth.com/wp-content/uploads/Files/Specification/HTML/Core-54/out/en/architecture%2C-mixing%2C-and-conventions/controller-error-codes.html).

## Versions

Each [release](https://github.com/sbabicz-labs/pairtrail/releases) identifies its full source commit and provides a SHA-256 checksum for the app archive. Tags are protected against updates and deletion. Published release assets are immutable.

| Version | Released | Source commit |
| --- | --- | --- |
| [v1.1.0](https://github.com/sbabicz-labs/pairtrail/releases/tag/v1.1.0) | 2026-12-23 | [`c9bffcea43e3a6829f718f9ff91781fd98494769`](https://github.com/sbabicz-labs/pairtrail/commit/c9bffcea43e3a6829f718f9ff91781fd98494769) |
| [v1.0.0](https://github.com/sbabicz-labs/pairtrail/releases/tag/v1.0.0) | 2026-12-23 | [`84fad67001c905dc44ad665e6951adbfba4e5291`](https://github.com/sbabicz-labs/pairtrail/commit/84fad67001c905dc44ad665e6951adbfba4e5291) |

The [v1.1.0 universal ZIP](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.1.0/Pairtrail-1.1.0-macOS-universal.zip) has SHA-256 `49df62342038017dc90096d26519b83bbff1ca920e6ab174b7178e3c34c6830d`. Compare with [SHA256SUMS](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.1.0/SHA256SUMS), or verify the downloaded archive against GitHub's signed release record with the GitHub CLI.

```sh
gh release verify-asset v1.1.0 Pairtrail-1.1.0-macOS-universal.zip -R sbabicz-labs/pairtrail
```

The [v1.0.0 archive](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.0.0/Pairtrail-1.0.0-macOS-universal.zip) has SHA-256 `8fa9880ba6bcbae8ac6a49c4d1ea696556692ac025eff962413b8fed92ca8c0e`.

[CI](.github/workflows/ci.yml) runs on a 2 vCPU, 4 GB Namespace Linux runner. It fetches the triggering commit and uses a Swift image pinned by SHA-256. With networking disabled inside the container, it runs the Swift tests and offline CLI checks and parses the SwiftUI sources. Building the actual interface requires macOS.

## Software bill of materials

Run `make sbom` on macOS in a clean, trusted checkout with Xcode and Python 3. It builds the universal app, packages the ZIP and writes a [CycloneDX 1.6](https://cyclonedx.org/docs/1.6/json/) JSON inventory and `SHA256SUMS` in `dist/`. The root hash covers the exact archive. The inventory lists every bundled file, the first-party TraceKit library and the Apple libraries referenced by both slices of the executable. Apple library versions are the values recorded at link time. The installed system supplies those libraries.

The [1.0.0 inventory](docs/sbom/Pairtrail-1.0.0.cdx.json) and [1.1.0 inventory](docs/sbom/Pairtrail-1.1.0.cdx.json) were generated from verified copies of the earlier immutable releases. The [generator](scripts/sbom.py) stops on unfamiliar bundle contents, external Swift packages or different architecture dependencies so a maintainer can review the change.

## Issues only

[Report an issue](https://github.com/sbabicz-labs/pairtrail/issues/new/choose) with synthetic examples. Pull requests are disabled. See [CONTRIBUTING.md](CONTRIBUTING.md) for reporting guidance.

[MIT license](LICENSE)
