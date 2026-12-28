import SwiftUI

/// What is behind a widget of the panel. As many lines as there is room for: the panel keeps its size.
struct BarDetails: View {
    let widget: BarWidget, figures: BarFigures, height: Double
    let back: () -> Void

    private static let line = 38.0, top = 28.0
    static func lines(in height: Double) -> Int { max(1, min(5, Int((height - top) / line))) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button(action: back) {
                HStack(spacing: 7) { IconView(.chevronRight).scaleEffect(x: -1).foregroundStyle(Theme.secondary); Text(title).font(Theme.label.weight(.semibold)) }.contentShape(.rect)
            }
            .buttonStyle(.plain).frame(height: 20).padding(.bottom, 8)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private var title: String {
        switch widget {
        case .memory: "Memory by app"
        case .processor: "Processor by app"
        case .storage: "Other disks"
        default: widget.name
        }
    }

    @ViewBuilder private var content: some View {
        let most = Self.lines(in: height)
        switch widget {
        case .memory:
            let apps = figures.apps.prefix(most)
            if apps.isEmpty { loading }
            ForEach(apps, id: \.name) { app in
                BarLine(name: app.name, value: bytes(app.bytes, .memory), share: app.bytes / apps[0].bytes, act: app.running.map { one in ("Quit", { one.terminate() }) }) { AppMark(app: app, size: 26) }
            }
        case .processor:
            let loads = figures.loads.prefix(most)
            if loads.isEmpty { loading }
            ForEach(loads, id: \.app.name) { load in
                BarLine(name: load.app.name, value: "\(Int(load.percent.rounded()))%", share: load.percent / loads[0].percent, act: load.app.running.map { one in ("Quit", { one.terminate() }) }) {
                    if load.app.path == nil, load.app.name == "macOS" { mark(.laptop) } else { AppMark(app: load.app, size: 26) }
                }
            }
        case .storage:
            ForEach(figures.vitals.disks.prefix(most), id: \.path) { DiskLine(disk: $0) }
        case .devices:
            ForEach(figures.vitals.devices.prefix(most), id: \.name) { device in
                BarLine(name: device.name, value: "\(Int(device.percent))%", share: device.percent / 100, color: device.level?.fill ?? Theme.solid) { mark(device.icon) }
            }
        case .battery:
            facts([("Uses right now", figures.watts.map { "\(decimal($0)) W" }), ("Capacity", figures.capacity.map { "\(Int($0))%" }), ("Cycles", figures.cycles.map { "\($0) of 1000" }), ("Temperature", figures.warmth.map(celsius))], most)
        case .network:
            let down = figures.curve.map { $0.down / 1_000_000 }, up = figures.curve.map { $0.up / 1_000_000 }, peak = max(down.max() ?? 0, up.max() ?? 0)
            // The curve goes first when there is little room. Never under 0.1 MB/s: silence must look silent.
            if height > 200, !down.isEmpty {
                Trend(series: [.init(color: Theme.accent, values: down, name: "↓ "), .init(color: Theme.neutral, values: up, name: "↑ ")], ceiling: max(0.1, peak * 1.1), format: perSecond)
                    .frame(height: 92).padding(.trailing, 5).padding(.bottom, 8).accessibilityHidden(true)
            }
            facts([("Received", down.last.map(perSecond)), ("Sent", up.last.map(perSecond))], most)
            if let address = figures.address { Copied(name: "Address", value: address) }
        case .speed, .wipe, .screenOff: EmptyView()
        }
    }
    private var loading: some View { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityLabel("Loading") }

    private func facts(_ rows: [(name: String, value: String?)], _ most: Int) -> some View {
        ForEach(rows.prefix(most), id: \.name) { row in
            BarFact(name: row.name) { Text(row.value ?? "–").monospacedDigit().contentTransition(.opacity) }
        }
    }
}

private func mark(_ icon: Icon) -> some View {
    IconView(icon).foregroundStyle(Theme.secondary).frame(width: 26, height: 26).background(Theme.backdrop, in: .rect(cornerRadius: 7))
}

private struct BarFact<Value: View>: View {
    let name: String
    @ViewBuilder let value: Value
    var body: some View {
        HStack { Text(name).foregroundStyle(Theme.secondary); Spacer(); value }
            .font(Theme.label).frame(height: 32).overlay(alignment: .bottom) { Theme.line.frame(height: 0.5) }
            .accessibilityElement(children: .combine)
    }
}

/// A click copies it, and says so in the same place.
private struct Copied: View {
    let name: String, value: String
    @State private var isCopied = false
    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(value, forType: .string)
            isCopied = true
        } label: {
            BarFact(name: name) { Text(isCopied ? "Copied" : value).monospacedDigit(); IconView(isCopied ? .check : .copySmall).foregroundStyle(Theme.secondary) }.contentShape(.rect)
        }
        .buttonStyle(.plain).help("Copy").animation(.easeOut(duration: 0.15), value: isCopied)
        .task(id: isCopied) { if isCopied, (try? await Task.sleep(for: .seconds(1.5))) != nil { isCopied = false } }
    }
}

/// A name and its share. Under the pointer, what can be done takes the place of the figure.
private struct BarLine<Mark: View>: View {
    let name: String, value: String, share: Double
    var color = Theme.solid
    var act: (name: String, run: () -> Bool)?
    @ViewBuilder let mark: Mark
    @State private var isHovered = false
    /// It can take a moment, or ask to save first.
    @State private var isAsked = false

    var body: some View {
        HStack(spacing: 9) {
            mark
            VStack(alignment: .leading, spacing: 4) {
                Text(name).font(Theme.label).lineLimit(1).truncationMode(.middle)
                PartsBar(parts: [(share, color)], total: 1, height: 5)
            }
            ZStack(alignment: .trailing) {
                let canAct = isHovered && act != nil
                Text(value).font(Theme.caption).foregroundStyle(Theme.secondary).monospacedDigit().opacity(canAct ? 0 : 1)
                if let act { Button(act.name) { isAsked = act.run() }.buttonStyle(PillStyle()).disabled(isAsked).opacity(canAct ? 1 : 0).accessibilityHidden(true) }
            }
            .frame(width: 62, alignment: .trailing)
        }
        .frame(height: 38).contentShape(.rect).onHover { isHovered = $0 }
        .accessibilityElement(children: .combine)
        .accessibilityActions { if let act { Button("\(act.name) \(name)") { isAsked = act.run() } } }
    }
}

private struct DiskLine: View {
    let disk: Vitals.Disk
    @State private var note: String?
    @State private var isLeaving = false
    var body: some View {
        HStack(spacing: 9) {
            mark(.hardDrive)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(disk.name).font(Theme.label).truncationMode(.middle)
                    Spacer(minLength: 0)
                    Text(note ?? "\(bytes(disk.free)) free").font(Theme.caption).foregroundStyle(note == nil ? Theme.secondary : Mood.Level.warning.ink).monospacedDigit().layoutPriority(1)
                }
                .lineLimit(1)
                PartsBar(parts: [(max(0, disk.size - disk.free), Theme.neutral)], total: max(1, disk.size), height: 5)
            }
            Button("Eject", action: eject).buttonStyle(PillStyle()).disabled(isLeaving).frame(width: 62, alignment: .trailing).accessibilityLabel("Eject \(disk.name)")
        }
        .frame(height: 38)
    }
    /// macOS writes what is left first, and refuses when a file is open.
    private func eject() {
        (isLeaving, note) = (true, nil)
        let url = URL(fileURLWithPath: disk.path)
        Task {
            let isGone = await Task.detached { (try? NSWorkspace.shared.unmountAndEjectDevice(at: url)) != nil }.value
            // Once gone, its line goes with the next reading.
            if !isGone { (isLeaving, note) = (false, "Still in use") }
        }
    }
}

struct PillStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(Theme.caption.weight(.medium)).lineLimit(1).fixedSize().padding(.horizontal, 9).frame(height: 24)
            .background(isHovered ? Theme.hover : Theme.raised, in: .rect(cornerRadius: 7)).overlay { RoundedRectangle(cornerRadius: 7).strokeBorder(Theme.edge) }
            .opacity(isEnabled ? 1 : 0.5).contentShape(.rect).onHover { isHovered = $0 }
    }
}

extension Sensors.App {
    /// Only an app with windows, that its own menu could quit. It can still ask to save. Never the Finder, nor Dustpaw.
    @MainActor var running: NSRunningApplication? {
        guard let path else { return nil }
        return NSWorkspace.shared.runningApplications.first { $0.bundleURL?.path == path && Self.canQuit($0.bundleIdentifier, $0.activationPolicy) }
    }
    static func canQuit(_ id: String?, _ policy: NSApplication.ActivationPolicy) -> Bool { policy == .regular && id != "com.apple.finder" && id?.hasPrefix("local.dustpaw") != true }
}
