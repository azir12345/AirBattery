# Callie 1.6.5 compatibility port on AirBattery Plus Glass

Base: AirBattery Plus a213298, with the existing four-kind opt-in WidgetKit glass changes.
This is a selective source port, not a replacement package or version downgrade.
Reference: [Callie's 1.6.5 changelog](https://github.com/callieskye/Air-Battery/blob/main/CHANGELOG.md)
(reviewed source tree ec0dcf0d59dc911500874f6bfbfe01ede1f2e40d), cross-checked against
[the source-only import](https://github.com/R0cketBean/AirBattery/commit/6e85b7d25fb0ee5cae0bdbcb6b49de763476799e).
No community executables, signing settings, updater configuration or branding are imported.

## Behavior

- Bluetooth HID: read CBPowerSource in addition to the existing log categories.
  Quoted names need not precede PID. Both full and incremental scans share the same
  validation. No guessed 0% on malformed records. A missing address can only be
  resolved from a single exact, currently connected name; an explicit conflicting
  address is not replaced. Snapshot IOBluetooth on the main thread once per batch.
  Keep known connected log records alive by address, not by a racy static name list.
- Generic BLE: finish after the relevant services **and** all reads have completed.
  Stop an app-initiated probe after eight seconds at most. Cache a missing battery
  characteristic only after successful discovery, not a timeout or transient error.
  Respect the refresh interval before retrying; keep macOS-managed and authorized
  iOS connections separate. The existing iOS authorization flow is unchanged.
- iPhone/iPad/Watch: retain the event-driven usbmuxd listener and its independent
  15-second refresh loop. The fallback now drops blank and duplicate IDs, prioritizes
  USB, and uses the same per-device read lock/backoff. A newly seen iPad can start
  its first Pencil read immediately, only when Pencil support is already enabled.
- Headphones: two-byte Apple manufacturer check; valid charge bit, bounded percentages,
  no fabricated missing value. Base names cover localized case and left/right suffixes
  in allow/block lists including Nearcast, not pins. AirPods Max names use the
  over-ear path. **Always show earbuds separately** overrides the merging threshold.
- Apple Silicon: try nested BatteryData cycle keys when flat fields are unavailable.
  Siri Remote identification has an original icon but is experimental; it does not
  add a new pairing mechanism or manufacture a reading.
- Default low-battery alert: optional, off initially; 20% initially (1–99%).
  Checks visible local accessories once per minute, once per discharge, re-armed
  when charging or more than five points above threshold. Any explicit per-device
  rule takes precedence. The row menu can copy the device name or ID, or mute low
  alerts without muting full-charge rules. Nearcast forwarding is not added to the
  new default alert. Existing per-device rules retain the five-minute scheduler.
- Pinned devices can show a template bar instead of a percentage. Uses AppKit on
  macOS 12 and later. The existing mode remains the default. General, Display and
  discovery settings scroll to fit; new UI strings cover zh-Hans, zh-Hant and fr.

## Kept from Plus, not replaced

NSLock-backed device and Bluetooth snapshots, UDID-aware identity and DeviceOrder
(including Mac first), scheduled widget/notification refresh, cooldown handling,
Wi-Fi/USB live attach and Watch timeout, opt-in BLE discovery for iOS, AirPods 4
ANC model mapping, Nearcast hover reset, adaptive pinned icon refresh, IOPowerSources
battery percentages, Bluetooth usage declaration, Nearcast v2, and deployment target.
The Plus app ID, credentials, project signing and Sparkle feed are untouched.
The glass widget sources and build tool are unchanged from the starting Glass work.

## Intentionally not imported

- White-background mode conflicts with the requested four-kind glass treatment.
- System-wide low-power writes via pmset and related authorization workflows are
  outside this source change.
- No replacement of the Plus Settings window/navigation, dropdown materials,
  companion scripts, or minimum macOS 12 support with Callie's macOS 14 UI.
  The row uses a single action menu rather than adding more hover buttons.
- No speculative protocol changes for inaccessible accessories or a claim of
  hardware-specific fixes without real devices.

## Verification and limits

Run bash scripts/ci-checks.sh and swift test. Build Release normally for the public
fallback, or run python3 widget/build-glass.py followed by a derived-data path for
the local-only, unsigned opt-in variant (macOS 27+ private WidgetKit SPI, not suitable
for App Store submission). The latter checks exported and linked symbols. The
ordinary Xcode build does not enable blur.

Builds and fixtures are not a live hardware test. Verify Bluetooth reconnect/sleep,
Pencil/Watch reads, delivery and re-arm of notifications, pinned contrast, translations,
and Settings interaction in an isolated signed install before relying on them. This
source port does not install or launch the resulting app.
