# Android battery (KDE Connect protocol 8)

On the Mac, AirBattery Plus itself discovers phones, pairs, and receives battery data. No KDE Connect for macOS, D-Bus, Qt, extra daemon, or cloud service is required. On Android, run the stock KDE Connect app.

In Plus, open Settings → Android and enable Android battery. Allow local network access if macOS asks. Select the phone and verify the same pairing code on both devices. The connection is restricted to a private, directly attached IPv4 network. If Bonjour discovery is unavailable, enter the phone's local IPv4 address; this fallback uses KDE Connect's default TCP port 1716.

Only pairing and battery data are handled; battery data is not forwarded over NearCast. The Android plugin's `isCharging` bit represents external power, including a full battery still attached to power. Plus uses a bolt for that binary stock-client signal as a temporary display convention. It does not claim to know whether current is entering the battery. To expose all three states, extend the Android app to send an optional power state derived from EXTRA_PLUGGED and EXTRA_STATUS, and send updates when either changes. Keep the current flag for older clients. Disconnects remove live readings rather than leaving a stale power icon. Android devices are excluded from the global default low-battery alert; explicitly configured per-device alerts remain local.

Protocol references: KDE Android LanLinkProvider.kt, MdnsDiscovery.kt, PairingHandler.kt and BatteryPlugin.kt. TLS uses the system SecureTransport TLS 1.2 API to upgrade the connected plaintext TCP stream in the reverse TLS role required by this protocol. The implementation uses locally generated signing material, stores the identity and peer pins under the app's own Application Support directory with owner-only permissions, and relies on verification codes for initial trust.

Loopback regression:
`python3 Tests/KDEWireFixture/run-fixture.py AirBattery/ViewModel/KDEBatteryTransport.swift`

The loopback regression verifies both pairing directions, independently calculated pairing codes, explicit local confirmation, and battery updates including 100% with external power. Real Android pairing on the user's LAN still needs manual confirmation on both devices.
