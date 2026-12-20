#!/usr/bin/env python3
"""Build an unsigned, local-only AirBattery Release with macOS 27 WidgetKit blur.
Usage: python3 widget/build-glass.py <derived-data-dir> [extra xcodebuild options]
A normal Xcode build uses public APIs only. Do not submit this variant to the App Store.
"""

import subprocess
import sys
import tempfile
from pathlib import Path

# These functions are exported on macOS 27 but omitted from the public Swift
# interface. Extend a temporary copy only, never Xcode or its SDK.
DECLARATIONS = """
@available(macOS 27, *)
public enum WidgetBackgroundStyle : Swift::Int {
  case opaque
  case transparent
  case blur
  public init?(rawValue: Swift::Int)
  public var rawValue: Swift::Int { get }
  public typealias RawValue = Swift::Int
}
@available(macOS 27, *)
extension SwiftUI::WidgetConfiguration {
  @_Concurrency::MainActor @preconcurrency public func preferredBackgroundStyle(_ style: WidgetKit::WidgetBackgroundStyle) -> some SwiftUI::WidgetConfiguration
  @_Concurrency::MainActor @preconcurrency public func isTransparent(_ value: Swift::Bool) -> some SwiftUI::WidgetConfiguration
  @_Concurrency::MainActor @preconcurrency public func supportsVibrantContent(_ value: Swift::Bool) -> some SwiftUI::WidgetConfiguration
}
"""

if len(sys.argv) < 2:
    sys.exit(__doc__)
root = Path(__file__).resolve().parents[1]
derived = Path(sys.argv[1]).resolve()
sdk = Path(subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-path"], text=True).strip())
kit = sdk / "System/Library/Frameworks/WidgetKit.framework"
symbols = ("preferredBackgroundStyle", "isTransparent", "supportsVibrantContent", "BackgroundStyleO4blur")
exports = (kit / "WidgetKit.tbd").read_text()
if not all(symbol in exports for symbol in symbols):
    sys.exit("Selected macOS SDK does not export the required WidgetKit background styles.")

with tempfile.TemporaryDirectory(prefix="airbattery-glass-") as tmp:
    module = Path(tmp) / "WidgetKit.swiftmodule"
    module.mkdir()
    for arch in ("arm64e", "x86_64"):
        source = kit / "Modules/WidgetKit.swiftmodule" / (arch + "-apple-macos.swiftinterface")
        if source.exists():
            name = source.name.replace("arm64e-", "arm64-")
            (module / name).write_text(source.read_text() + DECLARATIONS)
    subprocess.run([
        "xcodebuild", "-project", "AirBattery.xcodeproj", "-scheme", "AirBattery",
        "-configuration", "Release", "-destination", "platform=macOS",
        "-derivedDataPath", str(derived), *sys.argv[2:],
        "CODE_SIGNING_ALLOWED=NO", "ONLY_ACTIVE_ARCH=YES",
        'SWIFT_INCLUDE_PATHS=$(inherited) "' + tmp + '"',
        "OTHER_SWIFT_FLAGS=$(inherited) -DAIRBATTERY_WIDGET_GLASS", "build"
    ], cwd=root, check=True)

app = derived / "Build/Products/Release/AirBattery Glass.app"
binary = app / "Contents/PlugIns/AirBatteryWidgetExtension.appex/Contents/MacOS/AirBatteryWidgetExtension"
imports = subprocess.check_output(["xcrun", "nm", "-u", str(binary)], text=True)
if not all(symbol in imports for symbol in symbols):
    sys.exit("The built widget does not link the expected glass configuration. Do not use it.")
print("Verified WidgetKit blur linkage (unsigned):", app)
