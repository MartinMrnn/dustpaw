import SwiftUI

/// The Overview until Mole's first answer: then the board takes over.
struct MetricsView: View {
    @Environment(Model.self) private var model

    var body: some View {
        Group {
            // Without an answer, the way back is next to the cat.
            if model.hasFigures || model.streamError != nil {
                Color.clear
            } else {
                ProgressView().controlSize(.small).padding(48).accessibilityLabel("Loading")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// One widget, small or medium.
struct WidgetCard: View {
    let widget: WidgetKind
    let isWide: Bool
    @Environment(Model.self) private var model
    @Environment(FilesModel.self) private var files
    @Environment(SpeedTest.self) private var speedTest
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pointedApp: String?

    var body: some View {
        Card {
            // On top of each other while one size fades into the other.
            ZStack(alignment: .topLeading) {
                VStack(alignment: .leading, spacing: 0) { if let s = model.snapshot { content(s) } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                    .id(isWide).transition(.opacity)
            }
        }
    }

    @ViewBuilder private func content(_ s: Snapshot) -> some View {
        switch widget {
        case .processor:
            header(.cpu, "\(Int(s.cpu.usage.rounded()))%", isWide ? "load \(decimal(s.cpu.load1))" : nil, alert(.processor)) { CoreBars(cores: s.cpu.perCore ?? []) }
            percentTrend(model.cpu, issue(.processor)?.level)
        case .memory:
            header(.memoryStick, "\(Int(s.memory.usedPercent.rounded()))%", "of \(bytes(s.memory.total, .memory))", alert(.memory)) {
                figures("Used \(bytes(s.memory.used, .memory))", "Swap \(bytes(s.memory.swapUsed, .memory))")
            }
            percentTrend(model.memory, issue(.memory)?.level)
        case .disk:
            if let disk = s.disk { self.disk(disk) }
        case .network:
            rates(.wifi, ("Download", model.down), ("Upload", model.up))
        case .speed:
            speedCard
        case .battery:
            if let battery = s.batteries?.first { self.battery(battery, watts: s.thermal?.batteryPower) } else { header(.batteryFull) }
        case .processes:
            // 100% is one full core; the scale only grows past it.
            let processes = (s.topProcesses ?? []).prefix(5), scale = max(100, processes.map(\.cpu).max() ?? 0)
            header(.activity)
            rows(processes.map { .init(name: $0.name, value: "\(decimal($0.cpu))%", share: $0.cpu / scale, help: "\($0.name), \(bytes($0.memoryBytes, .memory)) of memory") })
        case .temperature:
            let now = model.heat.last, level = now.flatMap { Mark.heat($0.chip) }
            header(.thermometer, now.map { celsius($0.chip) }, isWide ? "chip" : nil, level.map { ($0, $0 == .critical ? "too hot" : "hot") }) {
                figures(now?.storage.map { "Storage \(celsius($0))" }, now?.battery.map { "Battery \(celsius($0))" })
            }
            Trend(series: [.init(color: level?.fill ?? Theme.accent, values: model.heat.map(\.chip))], ceiling: 110, isWide: isWide, format: celsius).accessibilityHidden(true)
        case .graphics:
            header(.circuitBoard, model.graphics.last.map { "\(Int($0.rounded()))%" })
            percentTrend(model.graphics)
        case .appMemory:
            appMemory(s.memory)
        case .diskActivity:
            rates(.arrowDownUp, ("Read", model.read), ("Write", model.write))
        case .category:
            if let disk = s.disk {
                let free = disk.total - disk.used
                // Too thin to say it itself.
                header(.pieChart) { figures(free / disk.total < 0.15 ? "\(bytes(free)) free of \(bytes(disk.total))" : "\(bytes(disk.total)) in all") }
                DiskTiles(parts: files.storage?.categories(used: Int(disk.used), scan: files.scan, home: files.home), used: disk.used, free: free, isWide: isWide,
                          unread: !files.isAllowed ? "not read yet" : files.scan == nil ? "being read" : "blocked by macOS", read: files.isAllowed ? nil : { files.read() })
            }
        case .sources:
            sources
        case .age:
            let battery = s.batteries?.first, years = battery?.humanYears
            header(.cake, years.map { "\($0)" }, years == 1 ? "human year" : "human years").frame(maxWidth: .infinity, alignment: .leading).overlay(alignment: .topTrailing) {
                InfoButton(label: "How the age is calculated", text: "Counts your battery’s wear, not the year of your Mac. Apple considers a battery used up after 1000 charge cycles: here, that is 80 human years.").offset(x: 4, y: -3)
            }
            if let cycles = battery?.cycleCount {
                PartsBar(parts: [(Double(min(cycles, 1000)), Theme.solid)], total: 1000, height: 24).padding(.top, 4).accessibilityHidden(true)
                Spacer(minLength: 4)
                fact("Cycles", "\(cycles) of 1000")
            }
        case .bluetooth:
            let devices = (s.bluetooth ?? []).compactMap { device in device.level.map { (device, $0) } }.prefix(5)
            header(.bluetooth)
            rows(devices.map { .init(name: $0.name, value: "\(Int($1))%", share: $1 / 100, help: "\($0.name), \($0.battery ?? "")") })
            if devices.isEmpty, model.isComplete { nothing("No battery level") }
        case .uptime:
            // Under the figure: next to it, a small card cuts them both.
            VStack(alignment: .leading, spacing: -6) {
                header(.timer, s.uptime)
                Text("since last restart").font(Theme.caption).foregroundStyle(Theme.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine).help(Snapshot.uptimeNote)
            Spacer(minLength: 4)
            if let count = s.procs { fact("Processes", "\(count)") }
        case .cleanup:
            cleanup
        }
    }

    // MARK: the ones with a shape of their own

    @ViewBuilder private func disk(_ disk: Snapshot.Disk) -> some View {
        let free = disk.total - disk.used, gain = min(model.pending(.clean)?.bytes ?? 0, disk.used)
        let used = issue(.disk)?.level.fill ?? Theme.neutral
        header(.hardDrive, bytes(free), isWide ? "free of \(bytes(disk.total))" : "free", alert(.disk))
        PartsBar(parts: [(disk.used - gain, used)] + (gain > 0 ? [(gain, Theme.solid)] : []), total: disk.total, height: 24).padding(.top, 4).accessibilityHidden(true)
        Spacer(minLength: 4)
        HStack(alignment: .top, spacing: 18) {
            if isWide || gain == 0 { Legend(color: used, name: "Used", value: bytes(disk.used - gain)) }
            if gain > 0 { Legend(color: Theme.solid, name: "Can be freed", value: bytes(gain)) }
            if isWide { Legend(color: Theme.edge, name: "Free", value: bytes(free)) }
        }
    }

    private func appMemory(_ memory: Snapshot.Memory) -> some View {
        let apps = Array(model.apps.prefix(5)), first = apps.first, used = "\(bytes(memory.used, .memory)) of \(bytes(memory.total, .memory))"
        return VStack(alignment: .leading, spacing: 0) {
            if isWide {
                HStack(spacing: 4) {
                    VStack(alignment: .leading, spacing: 0) {
                        header(.layers, first.map { bytes($0.bytes, .memory) })
                        Text(first?.name ?? "").font(Theme.caption).foregroundStyle(Theme.secondary).lineLimit(2).padding(.top, -6)
                        Spacer(minLength: 4)
                        fact("Used in all", used)
                    }
                    .frame(width: 134, alignment: .topLeading).frame(maxHeight: .infinity, alignment: .top)
                    AppColumns(apps: apps, total: memory.total, isWide: true, pointed: $pointedApp)
                }
            } else {
                header(.layers, first.map { bytes($0.bytes, .memory) }, first?.name)
                AppColumns(apps: apps, total: memory.total, isWide: false, pointed: $pointedApp)
                Text("\(used) used").font(.system(size: 11)).foregroundStyle(Theme.secondary).monospacedDigit().lineLimit(1).padding(.top, 4)
            }
        }
        // Over the figure of the first app, never over a column.
        .overlay(alignment: .topLeading) {
            if let app = apps.first(where: { $0.name == pointedApp }) {
                AppDetail(app: app, total: memory.total).transition(.opacity).offset(x: -4, y: isWide ? 20 : 14).allowsHitTesting(false).accessibilityHidden(true)
            }
        }
        // It fades in and out, but from one app to the next only the words change.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: pointedApp == nil)
    }

    @ViewBuilder private func battery(_ battery: Snapshot.Battery, watts: Double?) -> some View {
        let isPlugged = battery.status != "discharging", parts = battery.timeLeft.split(separator: ":")
        header(isPlugged ? .batteryCharging : battery.percent < 38 ? .batteryLow : battery.percent < 63 ? .batteryMedium : .batteryFull, "\(Int(battery.percent.rounded()))%",
               !isPlugged && parts.count == 2 ? "\(parts[0])h \(parts[1])m left" : isPlugged ? "plugged in" : "on battery", alert(.battery))
        PartsBar(parts: [(battery.percent, issue(.battery)?.level.fill ?? Theme.solid)], total: 100, height: 24).padding(.top, 4).accessibilityHidden(true)
        Spacer(minLength: 4)
        HStack(alignment: .top, spacing: 22) {
            if battery.capacity > 0 { fact("Capacity", "\(battery.capacity)%") }
            if let cycles = battery.cycleCount { fact("Cycles", "\(cycles)") }
            if isWide, let watts, watts < 0 { fact("Power draw", "\(decimal(-watts)) W") }
        }
    }

    @ViewBuilder private func rates(_ icon: Icon, _ first: (name: String, values: [Double]), _ second: (name: String, values: [Double])) -> some View {
        let peak = max(first.values.max() ?? 0, second.values.max() ?? 0)
        let both = Group {
            rate(.arrowDown, Theme.accent, first.name, first.values.last ?? 0)
            rate(.arrowUp, Theme.neutral, second.name, second.values.last ?? 0)
        }
        header(icon) { HStack(spacing: 14) { both } }
        if isWide { Text("Peak \(perSecond(peak))").font(Theme.axis).foregroundStyle(Theme.secondary).monospacedDigit().padding(.bottom, 2) }
        else { VStack(alignment: .leading, spacing: 2) { both }.padding(.bottom, 6) }
        // Never under 0.1 MB/s: silence must look silent.
        Trend(series: [.init(color: Theme.accent, values: first.values, name: "↓ "), .init(color: Theme.neutral, values: second.values, name: "↑ ")], ceiling: max(0.1, peak * 1.1), isWide: isWide, format: perSecond)
            .accessibilityHidden(true)
    }

    private func rate(_ icon: Icon, _ color: Color, _ name: String, _ value: Double) -> some View {
        HStack(spacing: 5) {
            IconView(icon).foregroundStyle(color)
            Text(perSecond(value)).font(Theme.title).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        }
        .help(name)
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue("\(decimal(value)) megabytes per second")
    }

    private var speedCard: some View {
        let test = speedTest, way = test.phase ?? .download, shown = test.shown, found = test.isRunning ? nil : shown
        let dial = Dial(speed: shown?.value(way) ?? 0, way: way, isFlat: !isWide)
        let button = Button(test.isRunning ? "Stop" : "Test") { test.isRunning ? test.stop() : test.start() }.buttonStyle(ActionButtonStyle()).disabled(test.connection == .none)
            .help("macOS measures the speed with Apple’s servers: download for 8 seconds, then upload. \(test.connection == .phone ? "On a phone, 100 MB at most." : "It uses data.")")
        func figure(_ value: Double?, _ icon: Icon?) -> some View {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                if let icon { IconView(icon).foregroundStyle(Theme.secondary).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 } }
                Text(value.map(megabits) ?? "–").font(Theme.headline).foregroundStyle(value == nil ? Theme.edge : Theme.text)
                Text("Mbps").font(Theme.caption).foregroundStyle(Theme.secondary)
            }
            .accessibilityElement(children: .combine)
        }
        func line(_ text: String) -> some View { Text(text).font(Theme.caption).foregroundStyle(Theme.secondary).monospacedDigit().lineLimit(1).minimumScaleFactor(0.85) }
        let latency = found?.latency.map { "\(Int($0.rounded())) ms" }, note = test.note.prefix(1).uppercased() + test.note.dropFirst()
        return VStack(alignment: .leading, spacing: 0) {
            header(.gaugeCard) { HStack(spacing: 6) { IconView(test.connection.icon); Text(test.connection.rawValue).font(Theme.label) }.foregroundStyle(Theme.secondary).frame(height: 18) }
            if isWide {
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 1) {
                        figure(shown?.value(way), test.isRunning || found != nil ? way.icon : nil)
                        if let found {
                            figure(found.up, .arrowUp)
                            line(test.hasFailed ? "It did not work" : [latency, found.place].compactMap { $0 }.joined(separator: " · ")).help(found.server ?? "")
                        } else {
                            line(test.phase.map { "\($0.rawValue), \(test.note)" } ?? note)
                        }
                        Spacer(minLength: 4)
                        HStack(spacing: 8) { button.frame(width: 84); if let found { TimelineView(.everyMinute) { _ in line(briefAgo(found.date)) } } }
                    }
                    .frame(width: 148, alignment: .leading)
                    ZStack {
                        if let found { VStack(spacing: 0) { ForEach(Tier.allCases, id: \.self) { TierRow(tier: $0, speed: found) } }.transition(.opacity) } else { dial.transition(.opacity) }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).animation(reduceMotion ? nil : .easeOut(duration: 0.3), value: found == nil)
                }
            } else {
                figure(shown?.value(way), nil)
                line(found.map { "\(megabits($0.up)) up" + (latency.map { ", \($0)" } ?? "") } ?? test.phase?.rawValue ?? note).help(found?.place ?? "")
                Spacer(minLength: 4)
                if let found {
                    HStack(spacing: 0) { ForEach(Tier.allCases, id: \.self) { tier in
                        let isThere = tier.missing(found) == nil
                        IconView(tier.icon).foregroundStyle(isThere ? Mood.Level.good.fill : Theme.edge).help("\(tier.rawValue): \(isThere ? "yes" : "no"). \(tier.why)")
                            .accessibilityLabel(tier.rawValue).accessibilityValue(isThere ? "Yes" : "No")
                        if tier != Tier.allCases.last { Spacer(minLength: 0) }
                    } }
                    .frame(height: 16)
                } else { dial.frame(height: 16) }
                Spacer(minLength: 4)
                button
            }
        }
        .overlay(alignment: .topTrailing) { if !isWide { IconView(test.connection.icon).foregroundStyle(Theme.secondary).frame(height: 18).help(test.connection.rawValue).accessibilityLabel(test.connection.rawValue) } }
    }

    @ViewBuilder private var sources: some View {
        let colors: [Storage.Source: Color] = [.downloaded: Theme.solid, .store: Color(hex: 0x80B6F2), .apple: Theme.neutral]
        let parts = Storage.Source.allCases.compactMap { source in files.storage?.sources[source].map { (name: source.rawValue, bytes: Double($0), color: colors[source]!) } }
        let total = parts.reduce(0) { $0 + $1.bytes }
        header(.package, files.storage.map { _ in bytes(total) })
        if files.storage == nil { waiting } else {
            PartsBar(parts: parts.map { ($0.bytes, $0.color) }, total: total, height: isWide ? 24 : 12).padding(.top, isWide ? 4 : 0).accessibilityHidden(true)
            Spacer(minLength: 4)
            if isWide {
                HStack(alignment: .top, spacing: 18) { ForEach(parts, id: \.name) { Legend(color: $0.color, name: $0.name, value: bytes($0.bytes)) } }
            } else {
                ForEach(parts, id: \.name) { part in
                    HStack(spacing: 5) {
                        RoundedRectangle(cornerRadius: 2).fill(part.color).frame(width: 8, height: 8)
                        Text(part.name).font(.system(size: 11)).foregroundStyle(Theme.secondary)
                        Spacer(minLength: 0)
                        Text(bytes(part.bytes)).font(.system(size: 11, weight: .medium)).monospacedDigit().fixedSize()
                    }
                    .lineLimit(1).minimumScaleFactor(0.85).frame(height: 17).accessibilityElement(children: .combine)
                }
            }
        }
    }

    @ViewBuilder private var cleanup: some View {
        let past = model.history.filter { $0.action == .clean && !$0.isPreview }.compactMap { session in
            session.ended.flatMap { date in session.size.map { (date: date, size: $0) } }
        }.filter { Run.bytes(in: $0.size) > 0 }
        let day = { (date: Date) in date.formatted(.dateTime.month(.abbreviated).day().locale(Locale(identifier: "en_US"))) }
        header(.brushCard, past.first.flatMap { Run.size(in: $0.size) }, isWide ? past.first.map { "freed on \(day($0.date))" } : nil)
        if let last = past.first {
            if !isWide {
                Spacer(minLength: 4)
                fact("Freed on", day(last.date))
            } else if past.count > 1 {
                Bars(bars: past.prefix(6).reversed().map { (day($0.date), Run.bytes(in: $0.size)) }).padding(.top, 4).accessibilityHidden(true)
            }
        } else {
            nothing("No cleanup yet")
        }
    }

    // MARK: pieces

    private typealias Alert = (level: Mood.Level, word: String)
    private func issue(_ subject: Issue.Subject) -> Issue? { model.issues.first { $0.subject == subject } }
    private func alert(_ subject: Issue.Subject) -> Alert? { issue(subject).map { ($0.level, $0.word) } }

    /// Icon, name and figure on the left. A medium card has room for something small on the right.
    private func header(_ icon: Icon, _ value: String? = nil, _ detail: String? = nil, _ alert: Alert? = nil, @ViewBuilder accessory: () -> some View = { EmptyView() }) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    IconView(icon).foregroundStyle(alert?.level.fill ?? Theme.secondary)
                    Text(widget.name).font(Theme.label).foregroundStyle(Theme.secondary)
                    if let alert {
                        HStack(spacing: 3) {
                            IconView(.warningSolid).foregroundStyle(alert.level.fill)
                            // No room for it in a small card: the cat says it anyway.
                            if isWide { Text(alert.word).font(Theme.caption.weight(.medium)).foregroundStyle(alert.level.ink) }
                        }
                        .help(alert.word).accessibilityElement(children: .ignore).accessibilityLabel(alert.word)
                    }
                }
                .frame(height: 18)
                if let value {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(value).font(Theme.headline)
                        Text(detail ?? "").font(Theme.caption).foregroundStyle(Theme.secondary).monospacedDigit()
                    }
                }
            }
            .lineLimit(1).minimumScaleFactor(0.85)
            .accessibilityElement(children: .combine)
            if isWide { Spacer(minLength: 4); accessory() }
        }
        .padding(.bottom, value == nil ? 6 : 8)
    }

    private func percentTrend(_ values: [Double], _ level: Mood.Level? = nil) -> some View {
        Trend(series: [.init(color: level?.fill ?? Theme.accent, values: values)], ceiling: 100, isWide: isWide) { "\(Int($0.rounded()))%" }.accessibilityHidden(true)
    }

    private func figures(_ lines: String?...) -> some View {
        VStack(alignment: .trailing, spacing: 2) { ForEach(lines.compactMap { $0 }, id: \.self) { Text($0) } }
            .font(.system(size: 11)).foregroundStyle(Theme.secondary).monospacedDigit()
    }

    private func fact(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.system(size: 11)).foregroundStyle(Theme.secondary)
            Text(value).font(Theme.caption.weight(.medium)).monospacedDigit()
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }

    private var waiting: some View { ProgressView().controlSize(.small).frame(maxWidth: .infinity, maxHeight: .infinity).accessibilityLabel("Loading") }
    private func nothing(_ text: String) -> some View { Text(text).font(Theme.caption).foregroundStyle(Theme.secondary) }

    private struct Row { let name: String; let value: String; let share: Double; let help: String }
    private func rows(_ rows: [Row]) -> some View {
        ForEach(rows.indices, id: \.self) { i in
            HStack(spacing: isWide ? 10 : 6) {
                Text(rows[i].name).font(Theme.caption).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                if isWide { PartsBar(parts: [(rows[i].share, Theme.solid)], total: 1, height: 8).frame(width: 96).accessibilityHidden(true) }
                Text(rows[i].value).font(Theme.figure).fixedSize().frame(width: isWide ? 58 : nil, alignment: .trailing)
            }
            .frame(height: 21)
            .help(rows[i].help)
            .accessibilityElement(children: .combine)
        }
    }
}

/// Says where a figure comes from.
private struct InfoButton: View {
    let label: String
    let text: String
    @State private var isOpen = false
    var body: some View {
        Button { isOpen.toggle() } label: { IconView(.info).foregroundStyle(Theme.secondary).frame(width: 24, height: 24).contentShape(.rect) }
            .buttonStyle(.plain).help(text).accessibilityLabel(label)
            .popover(isPresented: $isOpen, arrowEdge: .bottom) {
                Text(text).font(Theme.caption).foregroundStyle(Theme.text).lineSpacing(2).frame(width: 236, alignment: .leading).fixedSize(horizontal: false, vertical: true).padding(14)
            }
    }
}

func decimal(_ value: Double, _ digits: Int = 1) -> String {
    value.formatted(.number.precision(.fractionLength(digits)).locale(Locale(identifier: "en_US")))
}
/// In MB/s.
func perSecond(_ value: Double) -> String { "\(decimal(value, value < 10 ? 2 : value < 100 ? 1 : 0)) MB/s" }
/// Without a decimal once it no longer matters.
func megabits(_ value: Double) -> String { value > 0 && value < 9.95 ? decimal(value) : "\(Int(value.rounded()))" }
func celsius(_ value: Double) -> String { "\(Int(value.rounded())) °C" }
