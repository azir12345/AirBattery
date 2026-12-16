//
//  widgetBundle.swift
//  widget
//
//  Created by apple on 2024/2/18.
//

import WidgetKit
import SwiftUI

// Non-public WidgetKit configuration. Only the opt-in local build imports it.
// Standard Xcode and distribution builds keep the original widget background.
#if AIRBATTERY_WIDGET_GLASS
@available(macOS 27, *)
private enum AirBatteryGlass {
    static let supported: Bool = {
        guard let descriptor = NSClassFromString("CHSMutableWidgetDescriptor") as? NSObject.Type,
              WidgetBackgroundStyle.blur.rawValue == 2 else { return false }
        return ["setPreferredBackgroundStyle:", "setTransparent:", "setBackgroundRemovable:",
                "setSupportsVibrantContent:"].allSatisfy {
            descriptor.instancesRespond(to: NSSelectorFromString($0))
        }
    }()
}
#endif

extension View {
    @ViewBuilder
    func widgetBackground(_ backgroundView: some View) -> some View {
        if #available(macOS 14.0, *) {
            containerBackground(for: .widget) {
                #if AIRBATTERY_WIDGET_GLASS
                if #available(macOS 27, *), AirBatteryGlass.supported {
                    Color.clear
                } else {
                    backgroundView
                }
                #else
                backgroundView
                #endif
            }
        } else {
            background(backgroundView)
        }
    }
}

extension WidgetConfiguration {
    func airBatteryGlass() -> some WidgetConfiguration {
        #if AIRBATTERY_WIDGET_GLASS
        if #available(macOS 27, *) {
            let enabled = AirBatteryGlass.supported
            return self.containerBackgroundRemovable(true)
                .isTransparent(enabled)
                .supportsVibrantContent(enabled)
                .preferredBackgroundStyle(enabled ? .blur : .opaque)
        } else {
            return self
        }
        #else
        return self
        #endif
    }

    func disableContentMarginsIfNeeded() -> some WidgetConfiguration {
        if #available(macOS 12.0, *) {
            return self.contentMarginsDisabled()
        } else {
            return self
        }
    }
    
    func supportFamily() -> some WidgetConfiguration {
        if #available(macOS 14, *) {
            return self.supportedFamilies([.systemLarge, .systemMedium])
        } else {
            return self.supportedFamilies([.systemLarge, .systemMedium, .systemSmall])
        }
    }
}

@main
struct widgetBundle: WidgetBundle {
    var body: some Widget {
        widgets()
    }
    
    func widgets() -> some Widget {
        if #available(macOS 14, *) {
            return WidgetBundleBuilder.buildBlock(batteryWidget(), batteryWidget2New(), batteryWidget2(), batteryWidget3(), CustomBatteriesWidget())
        } else {
            return WidgetBundleBuilder.buildBlock(batteryWidget(), batteryWidget2(), batteryWidget3())
        }
    }
}
