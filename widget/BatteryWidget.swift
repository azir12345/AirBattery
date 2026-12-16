//
//  widget.swift
//  widget
//
//  Created by apple on 2024/2/18.
//

import WidgetKit
import SwiftUI

let fd = FileManager.default
let ud = UserDefaults.standard
let ncFolder = fd.urls(for: .documentDirectory, in: .userDomainMask).first!.appendingPathComponent("NearcastData")

enum WidgetReadingData {
    static func currentDevices() -> [Device] {
        AirBatteryModel.readData() + getFiles(withExtension: "json", in: ncFolder)
            .flatMap { AirBatteryModel.ncGetAll(url: $0, fromWidget: true) }
    }

    static func entry(family: WidgetFamily, deviceName: String = "", selection: WidgetSelection? = nil) -> SimpleEntry {
        let date = Date()
        let mainApp = NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == AppIdentifiers.app }
        let devices = currentDevices()
        let scoped = selection?.project(devices, at: date) ?? devices
        // Device IDs chosen explicitly are never hidden by a display heuristic.
        var data = selection?.group == .selected ? scoped : AirBatteryModel.displayReadings(scoped, at: date)
        var emptyMessage: String?
        if selection != nil, data.isEmpty {
            emptyMessage = selection?.group == .selected && selection?.selectedIDs.isEmpty == true
                ? "Right click to configure".local : "No matching devices".local
        }

        if family == .systemSmall || family == .systemMedium {
            while data.count < 8 {
                // Ring views key by the entire value; placeholders must not all have the same ID.
                data.append(Device(hasBattery: false, deviceID: "@WidgetPlaceholder-\(data.count)",
                                   deviceType: "blank", deviceName: "", batteryLevel: 0,
                                   isCharging: 0, lastUpdate: 0))
            }
        } else if family == .systemLarge {
            data = Array(data.prefix(11))
        }
        return SimpleEntry(date: date, data: data, family: family, mainApp: mainApp,
                           deviceName: deviceName, emptyMessage: emptyMessage)
    }

    static func timeline(_ entry: SimpleEntry) -> Timeline<SimpleEntry> {
        var entries = [entry]
        // At power expiry the same percentage remains visible, with no stale plug/bolt.
        let now = entry.date.timeIntervalSince1970
        // Use quantized seconds and a capped horizon; nearby updates may be coalesced by WidgetKit.
        // The app scheduler independently reloads the extension when data changes.
        let future = Set(entry.data.compactMap { item -> TimeInterval? in
            guard let expiry = item.powerReadingExpiresAt, expiry > now, expiry <= now + 3600 else { return nil }
            return ceil(expiry) + 0.1
        }).sorted()
        if let first = future.first, let last = future.last {
            entries.append(entry.dated(Date(timeIntervalSince1970: first)))
            if last > first {
                entries.append(entry.dated(Date(timeIntervalSince1970: last)))
            }
        }
        return Timeline(entries: entries, policy: .atEnd)
    }
}

@available(macOS 14, *)
struct ViewSizeTimelineProviderNew: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SimpleEntry { .placeholder(family: context.family) }

    func snapshot(for configuration: ConfigurationAppIntent, in context: Context) async -> SimpleEntry {
        WidgetReadingData.entry(family: context.family, deviceName: configuration.deviceName)
    }

    func timeline(for configuration: ConfigurationAppIntent, in context: Context) async -> Timeline<SimpleEntry> {
        WidgetReadingData.timeline(WidgetReadingData.entry(family: context.family, deviceName: configuration.deviceName))
    }
}

@available(macOS 14, *)
struct CustomBatteriesProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> SimpleEntry { .placeholder(family: context.family) }

    func snapshot(for configuration: CustomBatteriesIntent, in context: Context) async -> SimpleEntry {
        if context.isPreview { return .placeholder(family: context.family) }
        return WidgetReadingData.entry(family: context.family, selection: configuration.selection)
    }

    func timeline(for configuration: CustomBatteriesIntent, in context: Context) async -> Timeline<SimpleEntry> {
        WidgetReadingData.timeline(WidgetReadingData.entry(family: context.family, selection: configuration.selection))
    }
}

struct ViewSizeTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> SimpleEntry { .placeholder(family: context.family) }

    func getSnapshot(in context: Context, completion: @escaping (SimpleEntry) -> Void) {
        completion(WidgetReadingData.entry(family: context.family))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SimpleEntry>) -> Void) {
        completion(WidgetReadingData.timeline(WidgetReadingData.entry(family: context.family)))
    }
}

struct SimpleEntry: TimelineEntry {
    let date: Date
    let data: [Device]
    let family: WidgetFamily
    let mainApp: Bool
    let deviceName: String
    let emptyMessage: String?

    static func placeholder(family: WidgetFamily) -> Self {
        Self(date: Date(), data: [], family: family, mainApp: true, deviceName: "", emptyMessage: nil)
    }

    func dated(_ date: Date) -> Self {
        Self(date: date, data: data, family: family, mainApp: mainApp,
             deviceName: deviceName, emptyMessage: emptyMessage)
    }
}

func widgetPercentage(_ item: Device, at date: Date) -> String {
    guard item.deviceType != "blank" else { return "" }
    switch WidgetSelection.readingQuality(item, at: date) {
    case .fresh: return "\(item.batteryLevel)%"
    case .stale: return "≈\(item.batteryLevel)%"
    case .unavailable: return "—"
    }
}

func widgetReadingColor(_ item: Device, at date: Date) -> Color {
    let quality = WidgetSelection.readingQuality(item, at: date)
    return Color(getPowerColor(item)).opacity(quality == .fresh ? 1 : (quality == .stale ? 0.45 : 0))
}

func widgetPowerGlyph(_ item: Device, at date: Date) -> String? {
    guard item.deviceType != "blank", item.hasBattery else { return nil }
    return item.powerState(at: date.timeIntervalSince1970).presentationAsset(source: item.batterySource)
}

struct WidgetPowerGlyph: View {
    let item: Device
    let date: Date
    var width: CGFloat? = 10
    var maskWidth: CGFloat? = 12
    var x: CGFloat = 0
    var y: CGFloat = -29.5
    var foreground: Color? = nil

    var body: some View {
        if let glyph = widgetPowerGlyph(item, at: date) {
            Group {
                asset("batt_\(glyph)_mask", width: maskWidth)
                    .blendMode(.destinationOut)
                asset("batt_\(glyph)", width: width)
                    .foregroundColor(foreground ?? (item.batteryLevel == 100 ? .myGreen : .primary))
            }
            .offset(x: x, y: y)
        }
    }

    @ViewBuilder
    private func asset(_ name: String, width: CGFloat?) -> some View {
        if let width {
            Image(name).interpolation(.high).resizable().scaledToFit().frame(width: width)
        } else {
            Image(name)
        }
    }
}

struct batteryWidgetEntryView : View {
    var entry: ViewSizeTimelineProvider.Entry
    
    var body: some View {
        VStack {
            if let message = entry.emptyMessage, entry.mainApp {
                Text(message)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(8)
            } else {
                deviceContent
            }
        }
        .widgetURL(AppIdentifiers.url("reloadwingets"))
    }

    @ViewBuilder
    private var deviceContent: some View {
        switch entry.family {
        case .systemSmall:
            SmallWidgetView(entry: entry)
        case .systemMedium:
            MediumWidgetView(entry: entry)
        case .systemLarge:
            LargeWidgetView(entry: entry)
        default:
            EmptyView()
        }
    }
}

struct LargeWidgetView : View {
    var entry: ViewSizeTimelineProvider.Entry
    let lineWidth = 6.0
    
    var body: some View {
        if !entry.mainApp{
            Text("AirBattery Plus is not running\nLaunch the app to make the widget work")
                .multilineTextAlignment(.center)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Color.gray)
        } else {
            if entry.data.count == 0 {
                VStack(alignment:.leading) {
                    ForEach(0..<8) { index in
                        VStack{
                            HStack() {
                                Image("blank")
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 22, height: 22, alignment: .center)
                                Text("                       ")
                                    .font(.system(size: 12))
                                    .frame(height: 31, alignment: .center)
                                    .padding(.horizontal, 7)
                                Spacer()
                                Text("     ")
                                    .font(.system(size: 12))
                                Image("blank")
                                    .resizable()
                                    .aspectRatio(contentMode: .fit)
                                    .frame(width: 20, height: 20, alignment: .center)
                            }
                            if index != 7 { Divider() }
                        }
                    }
                }
                .padding(.vertical, 8)
                .padding(.horizontal, 15)
            } else {
                VStack(alignment:.leading) {
                    ForEach(entry.data.indices, id: \.self) { index in
                        if index < 8 {
                            let item = entry.data[index]
                            VStack{
                                HStack() {
                                    deviceIcon(item)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                    //.foregroundColor(.blackWhite)
                                        .frame(width: 22, height: 22, alignment: .center)
                                    Text("\(WidgetSelection.readingQuality(item, at: entry.date) == .stale ? "⚠︎ " : "")\(item.deviceName)")
                                        .font(.system(size: 12))
                                        .lineLimit(1)
                                        .truncationMode(.tail)
                                        .frame(height: 31, alignment: .center)
                                        .padding(.horizontal, 7)
                                    Spacer()
                                    if item.batteryLevel <= 10, WidgetSelection.readingQuality(item, at: entry.date) == .fresh {
                                        Text(widgetPercentage(item, at: entry.date))
                                            .font(.system(size: 12))
                                            .monospacedDigit()
                                            .fixedSize(horizontal: true, vertical: false)
                                            .frame(minWidth: 34, alignment: .trailing)
                                            .foregroundColor(.darkMyRed)
                                    } else {
                                        Text(widgetPercentage(item, at: entry.date))
                                            .font(.system(size: 12))
                                            .monospacedDigit()
                                            .fixedSize(horizontal: true, vertical: false)
                                            .frame(minWidth: 34, alignment: .trailing)
                                    }
                                    
                                    /*Image(getBatteryIcon(item))
                                     .resizable()
                                     .aspectRatio(contentMode: .fit)
                                     .frame(width: 20, height: 20, alignment: .center)
                                     */
                                    BatteryView(item: item, date: entry.date)
                                        .scaleEffect(0.76)
                                }
                                if index != 7 { Divider() }
                            }
                        }
                    }
                    Spacer()
                }
                .offset(y:4)
                .padding(.vertical, 8)
                .padding(.horizontal, 18)
            }
        }
    }
}

struct SmallWidgetView : View {
    var entry: ViewSizeTimelineProvider.Entry
    let lineWidth = 6.0
    
    var body: some View {
        if !entry.mainApp {
            Text("AirBattery Plus is not running\nLaunch the app to make\nthe widget work")
                .multilineTextAlignment(.center)
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(Color.gray)
        } else {
            if entry.data.count == 0 {
                VStack(spacing: 17) {
                    HStack(spacing: 17) {
                        ForEach(0..<2) { index in
                            ZStack {
                                Circle()
                                    .trim(from: 0.0, to: 0.78)
                                    .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                                    .frame(width: 58, alignment: .center)
                                    .rotationEffect(Angle(degrees: 129.6))
                                    .opacity(0.15)
                                Text("    ")
                                    .font(.system(size: 11, weight: .medium))
                                    .offset(y: 25)
                            }
                        }
                    }
                    HStack(spacing: 17) {
                        ForEach(0..<2) { index in
                            ZStack {
                                Circle()
                                    .trim(from: 0.0, to: 0.78)
                                    .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                                    .frame(width: 58, alignment: .center)
                                    .rotationEffect(Angle(degrees: 129.6))
                                    .opacity(0.15)
                                Text("    ")
                                    .font(.system(size: 11, weight: .medium))
                                    .offset(y: 25)
                            }
                        }
                    }
                }
            }else{
                VStack(spacing: 17) {
                    HStack(spacing: 17){
                        ForEach(entry.data[0..<2], id: \.self) { item in
                            ZStack{
                                Group {
                                    Group {
                                        Circle()
                                            .trim(from: 0.0, to: 0.78)
                                            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                                            .opacity(0.15)
                                        Circle()
                                            .trim(from: CGFloat(abs((min(Double(item.batteryLevel)/100.0*0.78, 0.78))-0.001)), to: CGFloat(abs((min(Double(item.batteryLevel)/100.0*0.78, 0.78))-0.0005)))
                                            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                                            .foregroundColor(widgetReadingColor(item, at: entry.date))
                                            .shadow(color: .black, radius: lineWidth*0.76, x: 0, y: 0)
                                            .clipShape(
                                                Circle()
                                                    .trim(from: 0.0, to: 0.78)
                                                    .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                                            )
                                            .opacity(item.batteryLevel == 100 ? 0 : 1)
                                        Circle()
                                            .trim(from: 0.0, to: Double(item.batteryLevel)/100.0*0.78)
                                            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                                            .foregroundColor(widgetReadingColor(item, at: entry.date))
                                    }.rotationEffect(Angle(degrees: 129.6))
                                    
                                    deviceIcon(item)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        //.foregroundColor(.blackWhite)
                                        .frame(width: 26, height: 26, alignment: .center)
                                    
                                    WidgetPowerGlyph(item: item, date: entry.date)
                                }.frame(width: 58, height: 58, alignment: .center)
                                Text(widgetPercentage(item, at: entry.date))
                                    .font(.system(size: 11, weight: .medium))
                                    .monospacedDigit()
                                    .offset(x: 1, y: 25)
                            }.compositingGroup()
                        }
                    }
                    
                    HStack(spacing: 17){
                        ForEach(entry.data[2..<4], id: \.self) { item in
                            ZStack{
                                Group {
                                    Group {
                                        Circle()
                                            .trim(from: 0.0, to: 0.78)
                                            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                                            .opacity(0.15)
                                        Circle()
                                            .trim(from: CGFloat(abs((min(Double(item.batteryLevel)/100.0*0.78, 0.78))-0.001)), to: CGFloat(abs((min(Double(item.batteryLevel)/100.0*0.78, 0.78))-0.0005)))
                                            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                                            .foregroundColor(widgetReadingColor(item, at: entry.date))
                                            .shadow(color: .black, radius: lineWidth*0.76, x: 0, y: 0)
                                            .clipShape(
                                                Circle()
                                                    .trim(from: 0.0, to: 0.78)
                                                    .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                                            )
                                            .opacity(item.batteryLevel == 100 ? 0 : 1)
                                        Circle()
                                            .trim(from: 0.0, to: Double(item.batteryLevel)/100.0*0.78)
                                            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                                            .foregroundColor(widgetReadingColor(item, at: entry.date))
                                    }.rotationEffect(Angle(degrees: 129.6))
                                    
                                    deviceIcon(item)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        //.foregroundColor(.blackWhite)
                                        .frame(width: 26, height: 26, alignment: .center)
                                    
                                    WidgetPowerGlyph(item: item, date: entry.date)
                                }.frame(width: 58, height: 58, alignment: .center)
                                Text(widgetPercentage(item, at: entry.date))
                                    .font(.system(size: 11, weight: .medium))
                                    .monospacedDigit()
                                    .offset(x: 1, y: 25)
                            }.compositingGroup()
                        }
                    }
                }
            }
        }
    }
}

struct MediumWidgetView : View {
    var entry: ViewSizeTimelineProvider.Entry
    let lineWidth = 6.0

    var body: some View {
        if !entry.mainApp{
            Text("AirBattery Plus is not running\nLaunch the app to make the widget work")
                .multilineTextAlignment(.center)
                .font(.system(size: 13, weight: .medium))
                .foregroundColor(Color.gray)
        } else {
            if entry.data.count == 0 {
                HStack(spacing: 23) {
                    ForEach(0..<4) { index in
                        VStack(spacing: 17){
                            Circle()
                                .stroke(lineWidth: lineWidth)
                                .frame(width: 58, alignment: .center)
                                .opacity(0.15)
                            Text("     ")
                                .font(.system(size: 18))
                                .frame(width: 58, alignment: .center)
                        }
                    }
                }
            } else {
                HStack(spacing: 23) {
                    ForEach(entry.data[0..<4], id: \.self) { item in
                        VStack(spacing: 17){
                            ZStack{
                                Group {
                                    Group {
                                        Circle()
                                            .stroke(lineWidth: lineWidth)
                                            .opacity(0.15)
                                        Circle()
                                            .trim(from: 0.0, to: CGFloat(min(Double(item.batteryLevel)/100.0, 0.5)))
                                            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                                            .foregroundColor(widgetReadingColor(item, at: entry.date))
                                        Circle()
                                            .trim(from: CGFloat(abs((min(Double(item.batteryLevel)/100.0, 1.0))-0.001)), to: CGFloat(abs((min(Double(item.batteryLevel)/100.0, 1.0))-0.0005)))
                                            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                                            .foregroundColor(widgetReadingColor(item, at: entry.date))
                                            .shadow(color: .black, radius: lineWidth*0.76, x: 0, y: 0)
                                            .clipShape( Circle().stroke(lineWidth: lineWidth) )
                                        Circle()
                                            .trim(from: item.batteryLevel > 50 ? 0.25 : 0, to: CGFloat(min(Double(item.batteryLevel)/100.0, 1.0)))
                                            .stroke(style: StrokeStyle(lineWidth: lineWidth, lineCap: .round, lineJoin: .round))
                                            .foregroundColor(widgetReadingColor(item, at: entry.date))
                                    }.rotationEffect(Angle(degrees: 270.0))
                                    
                                    deviceIcon(item)
                                        .resizable()
                                        .aspectRatio(contentMode: .fit)
                                        //.foregroundColor(.blackWhite)
                                        .frame(width: 26, height: 26, alignment: .center)
                                    
                                    WidgetPowerGlyph(item: item, date: entry.date)
                                }
                                .frame(width: 58, height: 58, alignment: .center)
                            }.compositingGroup()
                            
                            Text(widgetPercentage(item, at: entry.date))
                                .font(.system(size: 18))
                                .monospacedDigit()
                                .frame(width: 58, alignment: .center)
                        }
                    }
                }
                .offset(y:3)
            }
        }
    }
}

struct BatteryView: View {
    var item: Device
    var date: Date
    var body: some View {
        let width = round(max(1, min(19, Double(item.batteryLevel)/100*19)))
        ZStack{
            ZStack(alignment: .leading) {
                Image("batt_outline_bold")
                Group{
                    Rectangle()
                        .fill(widgetReadingColor(item, at: date))
                        .frame(width: width, height: 8, alignment: .leading)
                        .clipShape(RoundedRectangle(cornerRadius: 1.5, style: .continuous))
                }.offset(x:2)
            }
            //.frame(width: 25.5, height: 12, alignment: .leading)
            WidgetPowerGlyph(item: item, date: date, width: nil, maskWidth: nil,
                             x: -1.5, y: 0, foreground: .blackWhite)
        }.compositingGroup()
    }
}

struct batteryWidget: Widget {
    let kind: String = "widget.battery"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: ViewSizeTimelineProvider()) { entry in
            batteryWidgetEntryView(entry: entry)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .widgetBackground(Color("WidgetBackground"))
        }
        .configurationDisplayName("Batteries")
        .description("Displays battery usage for your devices from AirBattery Plus")
        .disableContentMarginsIfNeeded()
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .airBatteryGlass()
    }
}


/// A separate kind keeps existing placements and the original single-device configuration.
@available(macOS 14, *)
struct CustomBatteriesWidget: Widget {
    let kind = "widget.battery.custom"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: CustomBatteriesIntent.self,
                               provider: CustomBatteriesProvider()) { entry in
            batteryWidgetEntryView(entry: entry)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .widgetBackground(Color("WidgetBackground"))
        }
        .configurationDisplayName("Custom Batteries")
        .description("Choose devices and sort order for this widget.")
        .disableContentMarginsIfNeeded()
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
        .airBatteryGlass()
    }
}
