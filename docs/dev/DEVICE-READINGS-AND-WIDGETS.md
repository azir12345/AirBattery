# Battery readings, device identity and widget configuration

## Sources and freshness

A battery percentage has its own observation time, source and optional power
observation. The device's More menu shows the source, last actual percentage
reading and, where applicable, the power state and its separate observation time.
Connecting a HID device can keep a previously observed row visible, but does not
refresh its battery reading.

A lockdown reading over USB/Wi-Fi can explicitly report charging, a connected
power supply, or battery power. A percent-only reading is unknown, not
unplugged. Generic BLE 0x2A19 has no cable/charging status; an unchanged 80% is
not evidence that a cable is absent. An explicit charge flag can remove a stale
lightning mark without turning it into an unplugged indication. A percentage-only
update for the same proven device retains any still-valid observed power state
without renewing its clock. Old, future-dated or absent power observations do
not get a power badge. Nearcast retains the sender's observation timestamps;
receiving a packet does not renew them.

The new metadata is optional for older widget exports and Nearcast peers.
Old integer status 5 unambiguously meant external power and may show a plug
briefly while its timestamp is fresh. Old ambiguous 0/1 values are not used as
power evidence for an external device.

## Identity

Normalized exact MAC addresses, CoreBluetooth UUIDs, and lockdown UDIDs are
transport IDs; USB and Wi-Fi share the same canonical UDID. Different IDs
are not combined merely because two display names match. In particular there
is no trustworthy app-visible CoreBluetooth UUID-to-lockdown UDID mapping for
general devices, so those records may remain separate until one goes offline.
Nearcast scopes devices to their sender. Widget selection uses an opaque
stable key, not a raw hardware or peer identifier. Explicit parent links for
Watch, Pencil and earbud components use identity; old name-only links are
grouped only if the parent is unambiguous. Legacy name-based user preferences
(such as block lists, pins or existing alert rules) keep their established
behavior. AppleScript's name-only queries return -1 if more than one device
matches instead of choosing arbitrarily.

HID log rows without a physical address and AirPods reports missing a component
are not filled from a possibly unrelated name match. The last known reading
retains its own timestamp and ages normally. Other available acquisition paths
can still report these devices.

## Per-widget configuration

The original four widget kinds remain, so existing pins do not need to be
replaced. The additional **Custom Batteries** widget (macOS 14 or later) supports
small, medium and large layouts. Configure its group (all, Apple mobile,
accessories, or selected devices), ordering, and whether to hide the local Mac.
Different instances have independent settings. Lowest-first sorts fresh readings
before stale/unavailable entries. It does not write app-wide settings or make
new device connections. Glass appearance remains opt-in at build time.

## Validation

- `swift test` exercises parsing, power-state expiry, identity normalization,
  scoped keys, distinct same-name devices and backward-compatible decoding.
- `python3 -B widget/test-widget-selection.py` exercises the production
  widget selection and glyph functions with synthetic fixtures.
- `bash scripts/ci-checks.sh` checks repository metadata, fixture parsing and
  localization syntax.
- Build standard and Glass Release targets on a Mac. Hardware source changes
  and editing individual placements still need live sign-off for a new build.
