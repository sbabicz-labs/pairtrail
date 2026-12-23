# Security and stability review

Reviewed on 2026-12-23 for Pairtrail 1.1.0. The review covered the Mac window, command line, trace decoder, file and stream handling, agent instructions, CI and release settings. It did not assess accessory firmware or the Bluetooth stack itself.

## Findings and changes

| Area | Finding | Change in this release |
| --- | --- | --- |
| File handling | A check of the path before opening it could become stale. A special file could leave the reader waiting. | Open nonblocking, reject a final symlink, and check the opened descriptor for a regular file. Use standard input for pipes. |
| Following a trace | The reader checked file replacement only after reaching the end. | Compare the file identity and length with the current read offset before each follow read. Stop on detected rotation or truncation. |
| Partial results | A corrupt header could discard valid events earlier in the same read. | Deliver each complete event before processing the next header. Preserve earlier results, stop and report the record number. |
| Device attribution | A controller can reuse a handle. A device filter could accidentally include another connection if based on the handle alone. | Require a matching successful connection event. Drop mappings at disconnect, replacement, controller reset or a malformed connection boundary. Skip events lacking a known match. |
| Device selection | Names may repeat, contain control characters or resemble commands. | Use an exact, unique ID for selection. Bound and clean display names. The skill treats names as data and asks which ID to use in ambiguous cases. |
| Connection changes | An observation must never cause a connection attempt. | Only `connect` requests an authenticated baseband link. It requires a saved pairing, skips an existing link, makes one attempt and waits up to 12 seconds for completion. |
| Long-running commands | A live watch or closed consumer can strand a calling agent. | Support a bounded watch, time out waiting for Bluetooth access, and handle a reader closing the output pipe. |

## Verification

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

## Trust boundaries and remaining limits

- A Bluetooth address is converted into a stable 12-digit hexadecimal label with a `pt-` prefix. This is a truncated SHA-256 digest of the six address bytes in HCI order. The label identifies a selection. It can be guessed and supplies no proof of identity. Private addresses can rotate. A recorded address can be stale. Names and labels in terminal or agent history can identify a user’s equipment.
- Device access depends on macOS Bluetooth permission and the connections [IOBluetooth exposes](https://developer.apple.com/documentation/iobluetooth/iobluetoothdevice). A successful [baseband connection](https://developer.apple.com/documentation/iobluetooth/iobluetoothdevice/openconnection%28_%3Awithpagetimeout%3Aauthenticationrequired%3A%29) does not confirm a specific audio profile or pairing method. Check the device state after timeouts. End-to-end active connection behavior with real hardware remains unverified.
- Traffic stays local to the reader. The app contains no network upload client or persistent trace store. Raw traces can include secrets, even though Pairtrail omits payloads, keys and addresses from packet output. Never attach them to public issues. Treat trace files as untrusted input. They cannot establish the sender’s identity.
- The decoder covers selected HCI events, commands and complete fixed-channel messages. Missing or fragmented packets, fast transitions and a file truncated and regrown between polls can leave gaps. A clean summary cannot certify a device’s security.
- The workflow fetches the exact commit, uses a digest-pinned Swift container with networking disabled for the tests, and requests no token permissions. Public issues cannot trigger it. Repository settings restrict actions, require SHA pinning and protect release tags. See [GitHub’s secure use reference](https://docs.github.com/en/actions/reference/security/secure-use).
- The app is ad-hoc signed and has no Developer ID notarization. Verify downloaded assets and use the source build if Gatekeeper blocks the archive. GitHub release verification and Apple notarization are separate checks.
