# Security and stability review

## Pairtrail 1.3.0 · 2026-12-23

**Medium · A truncated Reset command could leave a stale device filter.** A synthetic connection followed by an HCI Reset with an inconsistent parameter length and an ordinary notification reproduced the issue. The command was rejected before the decoder discarded the connection. [Analyzer.swift](../Sources/TraceKit/Analyzer.swift) now invalidates the mapping before validating Reset parameters. It also drops mappings when the command is too short to identify. The [regression](../Tests/TraceKitTests/TraceTests.swift) failed before the fix and passed afterward.

**Packet privacy.** The [inspector](../Sources/TraceKit/PacketDetail.swift) retains short HCI and L2CAP headers and explicitly decoded fields. It omits addresses, keys and application values. Tests used synthetic keys, notifications, reads, writes, continuations and address markers. A device filter requires a confirmed connection, including for ordinary ACL data. The reader skips broadcast traffic and advertising reports. Output can still reveal timing, packet sizes, connection handles and device behavior. Treat it as private.

**Settings and updates.** A fresh workspace contains no demo data. Turning off the demo clears its rows, counts, selection and shortcut. The preference persisted without disrupting an open trace. The manual update check uses the same validated GitHub metadata as the CLI. Tests covered newer, equal, older, invalid and unavailable responses. The check never installs software.

| Check | Result on Apple silicon |
| --- | --- |
| Compiler and sanitizers | All 30 Swift tests passed in debug, release, Address Sanitizer and Thread Sanitizer runs with compiler warnings treated as errors. Offline CLI checks passed. |
| Coverage | TraceKit covered 632 of 664 executable lines (95.2%). The packet inspector covered 161 of 170 (94.7%). |
| Streaming | A 200,000-packet run emitted every record in order with 50,000 expected flags and no malformed records. Peak resident memory stayed below 10 MiB in this CLI run. |
| Live input | Partial writes, matching device selection, file rotation, truncation and Control-C were checked against a growing local file. No complete packet appeared before its final byte. |
| Window | Separate 2,000-row histories retained events and packets. A stream of ordinary notifications left earlier warnings visible. The session handled 50 rapid source changes, an incomplete tail, stdin and stop. The window and Settings were rendered with synthetic input. |
| Installation | All four assets matched the clean build and passed GitHub release attestation verification. The pinned command installed under a temporary home with spaces in its path. A wrong hash stopped extraction and an occupied destination stopped a second install. |
| Immutable releases | Verified GitHub’s signed records for all five [versions](../README.md#versions) through 1.3.0. Each commit matched the remote tag. All 18 downloads matched their signed SHA-256 values and published sizes. All five checksum manifests passed. The active rules covered all tags with no bypass actors. See the [release procedure](../RELEASE.md). |
| Upgrades | The released CLI upgraded 1.2.0 to 1.2.1 and then to 1.3.0 via its symlink. Each upgraded bundle matched the corresponding fresh install byte for byte. Connection refusals, rate limits and a pin mismatch left the installed app intact. Transient GitHub errors required retries. |
| Repository | At the 1.3.0 recheck, GitHub secret scanning, push protection, dependency alerts and security updates were enabled. The alert lists had no open entries. The default branch rejected deletion and non-fast-forward pushes. GitHub reported no code-scanning analysis. Issues, pull requests and discussions were closed. These settings can change independently of the code. |

Repeat the core checks with `make test`, `swift test -c release --enable-code-coverage`, `swift test --sanitize address`, `swift test --sanitize thread`, `make cli` and `bash Tests/cli.sh dist/pairtrail`. Use `dist/pairtrail demo --packets --json` to inspect a known trace. These tests do not establish the security of a real accessory. Live status uses macOS APIs. Packet inspection requires an authorized PacketLogger source. The signing and update trust limits below still apply.

## Pairtrail 1.2.1 · 2026-12-23

**Low · Update preference handling.** Running the 1.2.0 executable directly produced a macOS preferences diagnostic on standard error because it opened its own bundle identifier as a separate defaults suite. The CLI symlink could have a different main bundle. The [fix](../Sources/Pairtrail/Updates.swift#L21) uses standard preferences in the app and the app's named domain through the symlink. Both paths respected the enabled and disabled setting in an isolated domain test. The [online smoke test](../Tests/update-check.sh) failed on 1.2.0 and passed on 1.2.1. Run it explicitly with `bash Tests/update-check.sh` after `make cli`. It only reads public release status.

The 22 local Swift tests also passed on this patch under both sanitizers. The [1.2.0 SBOM](https://github.com/sbabicz-labs/pairtrail/releases/download/v1.2.0/Pairtrail-1.2.0.cdx.json) describes the earlier build. Each patch release has its own archive, SBOM and checksums.

## Pairtrail 1.2.0 · 2026-12-23

The review found two device attribution problems in 1.1.0. Both were reproduced with synthetic data, fixed and covered by regression tests. No critical or high severity issue was confirmed in the reviewed paths. This is a source and build review by the developer, with no claim of independent certification. It covers the app, CLI, updater, agent instructions, build inputs, release archive and GitHub controls. It excludes accessory firmware and the macOS Bluetooth stack.

### Medium · A damaged connection boundary could leave a stale device match

**Confirmed.** A selected trace with a missing HCI event code, truncated Reset completion or a controller handle reused for a synchronous link could label a later encryption event as belonging to the old device. Someone supplying a trace, or an incomplete capture, could mislead a report about that device. The input must be opened or piped into Pairtrail.

[PacketLogger.swift](../Sources/TraceKit/PacketLogger.swift#L65) now drops uncertain mappings. [Analyzer.swift](../Sources/TraceKit/Analyzer.swift#L47) invalidates them on a Reset command as well as its completion, validates the Reset status field and expires a reused non-ACL handle. The [regression test](../Tests/TraceKitTests/TraceTests.swift#L61) verifies that no following event is attributed until a fresh matching connection appears. This deliberately favors missing an uncertain event over identifying the wrong device. See [CWE-20](https://cwe.mitre.org/data/definitions/20.html), [OWASP A10](https://owasp.org/Top10/2025/A10_2025-Mishandling_of_Exceptional_Conditions/) and the [Bluetooth HCI specification](https://www.bluetooth.com/wp-content/uploads/Files/Specification/HTML/Core_v6.3/out/en/host-controller-interface/host-controller-interface-functional-specification.html).

### Low · The window could silently broaden a selection

**Confirmed.** After 2,000 other events displaced the selected connection from the history, the window cleared the filter. Other device names and statuses could then appear while a user was presenting one connection. The user already had access to those devices. The impact was unintended on-screen disclosure and possible misinterpretation.

[Session.swift](../Sources/Pairtrail/Session.swift#L27) retains the selected label and [the window](../Sources/Pairtrail/Dashboard.swift) shows an empty filtered state. The [regression test](../Tests/PairtrailTests/SessionTests.swift) checks that the device stays selected and its next event is visible. See [OWASP A06](https://owasp.org/Top10/2025/A06_2025-Insecure_Design/).

### Release and update trust

- The first-install command includes a literal ZIP SHA-256. Read it from a trusted copy of the project. Download over HTTPS, check the hash before extraction and verify the app signature before installation. A mismatched hash or occupied destination stops the install.
- [Release.swift](../Sources/Pairtrail/Release.swift) limits metadata to the official [GitHub release API](https://docs.github.com/en/rest/releases/releases#get-the-latest-release), numeric repository ID `1509119283`, canonical repository and asset URLs, immutable stable tags and unique, size-limited assets. [Updates.swift](../Sources/Pairtrail/Updates.swift) uses ephemeral HTTPS requests, no stored credentials and a restricted asset redirect. It checks the two asset sizes and SHA-256 digests plus the exact archive entry in `SHA256SUMS`. An explicit `--sha256` pin must also match.
- [Installer.swift](../Sources/Pairtrail/Installer.swift) resolves the running executable through macOS, including CLI symlinks. It stages the verified ZIP privately on the same volume, checks the old and new bundle identifiers, executable names, versions and code signatures, then performs one atomic directory swap. A forced exit before the swap can leave a private `.pairtrail-…` folder. There is no silent fallback to an in-place overwrite. Keep the previous release available if a manual rollback is needed.
- **Trust limit.** GitHub hosts the release metadata, checksums and ZIP. Hashes from the same service cannot establish independence from a compromised publisher. Independently retain the expected hash or use [GitHub release attestation verification](https://docs.github.com/en/code-security/how-tos/secure-your-supply-chain/secure-your-dependencies/verify-release-integrity). The updater does not verify the GitHub attestation itself. Builds enable [Apple’s Hardened Runtime](https://developer.apple.com/documentation/security/hardened-runtime) and use an ad-hoc signature. They have no Developer ID or Apple notarization.
- **Privacy.** The window and interactive terminal check for updates at most once a day. The only automatic request is for public release metadata. GitHub sees a network request and IP address. The app caches the check time, latest version and preference. It never includes trace data, device names, addresses or identifiers in these requests. Use the app menu or `PAIRTRAIL_NO_UPDATE_CHECK=1` to disable automatic checks. Explicit updates still use the network. Treat terminal history and raw traces as private.
- The CLI requires an exact unique device ID. Only `connect` requests a link. The agent skill separates inspection, connection and installation. It treats device names as data. The app exposes no server, embedded model or general-purpose command runner. The updater invokes fixed system utilities with argument arrays.

### Verification performed

| Area | Evidence |
| --- | --- |
| Swift and CLI | 22 tests passed on Apple silicon in debug, release, Address Sanitizer and Thread Sanitizer runs. Compiler warnings were treated as errors in the checked builds. The offline CLI suite also passed. |
| Coverage | The release coverage report recorded 445 of 467 executable lines in TraceKit (95.3%). This is decoder and input code only. The UI, CLI subprocess and radio exercises are separate checks. |
| Data handling | The CLI emitted 200,000 synthetic events with 50,000 expected flags, no malformed records and less than 10 MiB peak resident memory in the local run. A second input skipped 1,048,576 unrelated records and emitted exactly four events. The window retained 2,000 events and survived 50 rapid source switches. |
| Device access | Read-only device lists matched macOS System Information. A bounded watch emitted only the selected state. No accessory was connected at the time. Fifteen simulated device paths exercised success, timeout, refusal, duplicate names and unavailable Bluetooth. No connection request was sent to real hardware. |
| Updates | Tested a temporary lower-version build against an actual immutable release. Direct and symlink upgrades produced the official bundle byte for byte. Checked mismatched pins, invalid archives, bad digests, invalid metadata, redirects, duplicate entries, interrupted staging, notices in the UI and terminal, opt-out and clean JSON. |
| Static checks | Gitleaks scanned the Git history with redaction. SwiftLint found no errors after fixes. The selected safety rules passed strictly. Default style and complexity warnings remain. |
| Supply chain | SwiftPM declares no external packages. The [SBOM generator](../scripts/sbom.py) inventories every bundle file and the direct Apple system imports in both Mach-O slices. Validate CycloneDX reports against [the 1.6 schema](https://github.com/CycloneDX/specification/blob/55343ba19dee1785acf1ce9191540d5fd7b590db/schema/bom-1.6.schema.json). OS libraries change with macOS and require separate vendor updates. The app SBOM excludes CI and operating system internals. |
| Repository | The original 1.2.0 check found Issues enabled and pull requests disabled. Check [the contribution policy](../CONTRIBUTING.md) for the current settings. The repository uses protected version tags, immutable releases, SHA pinning and a read-only default workflow token. The [job](../.github/workflows/ci.yml) requests no token permissions and disables test networking. GitHub Dependabot alerts and secret scanning were disabled, no code-scanning analysis was available and no branch rules applied to main at review time. These are gaps in continuous coverage. Local checks do not enable those services. |

Repeat the core checks with `make test`, `swift test -c release --enable-code-coverage`, `swift test --sanitize address`, `swift test --sanitize thread`, `make sbom` and `bash Tests/cli.sh dist/pairtrail`. The earlier section below records the original 1.1.0 scope and limits.

## Pairtrail 1.1.0 · original review

Reviewed on 2026-12-23 for Pairtrail 1.1.0. The review covered the Mac window, command line, trace decoder, file and stream handling, agent instructions, CI and release settings. It did not assess accessory firmware or the Bluetooth stack itself.

### Findings and changes

| Area | Finding | Change in this release |
| --- | --- | --- |
| File handling | A check of the path before opening it could become stale. A special file could leave the reader waiting. | Open nonblocking, reject a final symlink, and check the opened descriptor for a regular file. Use standard input for pipes. |
| Following a trace | The reader checked file replacement only after reaching the end. | Compare the file identity and length with the current read offset before each follow read. Stop on detected rotation or truncation. |
| Partial results | A corrupt header could discard valid events earlier in the same read. | Deliver each complete event before processing the next header. Preserve earlier results, stop and report the record number. |
| Device attribution | A controller can reuse a handle. A device filter could accidentally include another connection if based on the handle alone. | Require a matching successful connection event. Drop mappings at disconnect, replacement, controller reset or a malformed connection boundary. Skip events lacking a known match. |
| Device selection | Names may repeat, contain control characters or resemble commands. | Use an exact, unique ID for selection. Bound and clean display names. The skill treats names as data and asks which ID to use in ambiguous cases. |
| Connection changes | An observation must never cause a connection attempt. | Only `connect` requests an authenticated baseband link. It requires a saved pairing, skips an existing link, makes one attempt and waits up to 12 seconds for completion. |
| Long-running commands | A live watch or closed consumer can strand a calling agent. | Support a bounded watch, time out waiting for Bluetooth access, and handle a reader closing the output pipe. |

### Verification

The local build used Swift 6.4 on Apple silicon. These checks used synthetic input except for the read-only inventory and watch.

- All 14 Swift tests passed normally, under Address Sanitizer and under Thread Sanitizer. The [CLI smoke test](../Tests/cli.sh) covers help, demo, streaming, invalid commands and error codes. On macOS it also checks targeted packet input.
- Compared the two device lists with macOS System Information. All available IDs matched. A two-second watch on a saved accessory returned only the selected state. No device was connected at the time. No physical connection request was made.
- Used a temporary test harness with simulated Bluetooth APIs to exercise 15 command paths, including duplicate names, an unpaired connected device, an existing connection, a denied request, failure and timeout. Verified that a new request required authentication and was issued only once.
- Read 200,000 synthetic events through the release CLI. It reported 50,000 expected flags with no malformed records. Peak resident memory was under 13 MiB in these runs. A separate stream of 1,048,576 unrelated records followed by four events returned exactly those four. Results will vary by hardware and trace content.
- Exercised the app session with 200,000 events and confirmed it retained the final 2,000. Repeated 50 rapid source switches and verified that stale reads did not replace the demo. Checked stop, a damaged tail and a partial record spanning writes.
- Verified the universal app contains both architectures and passes local code-signature validation. The release procedure additionally checks each published asset against GitHub’s signed release record.

To repeat the automated checks from a trusted checkout on macOS, run

```sh
make test
swift test --sanitize address
swift test --sanitize thread
make cli
bash Tests/cli.sh dist/pairtrail
```

[Apple’s sanitizer guidance](https://developer.apple.com/documentation/xcode/diagnosing-memory-thread-and-crash-issues-early) explains the coverage of the runtime checks. They exercise only paths taken by the tests.

### Trust boundaries and remaining limits

- A Bluetooth address is converted into a stable 12-digit hexadecimal label with a `pt-` prefix. This is a truncated SHA-256 digest of the six address bytes in HCI order. The label identifies a selection. It can be guessed and supplies no proof of identity. Private addresses can rotate. A recorded address can be stale. Names and labels in terminal or agent history can identify a user’s equipment.
- Device access depends on macOS Bluetooth permission and the connections [IOBluetooth exposes](https://developer.apple.com/documentation/iobluetooth/iobluetoothdevice). A successful [baseband connection](https://developer.apple.com/documentation/iobluetooth/iobluetoothdevice/openconnection%28_%3Awithpagetimeout%3Aauthenticationrequired%3A%29) does not confirm a specific audio profile or pairing method. Check the device state after timeouts. End-to-end active connection behavior with real hardware remains unverified.
- Traffic stays local to the reader. The app contains no network upload client or persistent trace store. Raw traces can include secrets, even though Pairtrail omits payloads, keys and addresses from packet output. Never attach them to public issues. Treat trace files as untrusted input. They cannot establish the sender’s identity.
- The decoder covers selected HCI events, commands and complete fixed-channel messages. Missing or fragmented packets, fast transitions and a file truncated and regrown between polls can leave gaps. A clean summary cannot certify a device’s security.
- The workflow fetches the exact commit, uses a digest-pinned Swift container with networking disabled for the tests, and requests no token permissions. Public issues cannot trigger it. Repository settings restrict actions, require SHA pinning and protect release tags. See [GitHub’s secure use reference](https://docs.github.com/en/actions/reference/security/secure-use).
- The app is ad-hoc signed and has no Developer ID notarization. Verify downloaded assets and use the source build if Gatekeeper blocks the archive. GitHub release verification and Apple notarization are separate checks.
