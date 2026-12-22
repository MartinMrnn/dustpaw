import SwiftUI

struct MetricsView: View {
    @Environment(Model.self) private var model

    var body: some View {
        Group {
            if let s = model.snapshot {
                // Three rows share the height: nothing to scroll, whatever the window's size.
                VStack(spacing: 12) {
                    HStack(spacing: 12) { processor(s.cpu); memory(s.memory) }
                    HStack(spacing: 12) {
                        if let disk = s.disk { DiskCard(disk: disk, reclaimable: model.pending(.clean)?.bytes, issue: issue(.disk)) }
                        network
                    }
                    HStack(spacing: 12) {
                        if let battery = s.batteries?.first { BatteryCard(battery: battery, watts: s.thermal?.batteryPower, issue: issue(.battery)) }
                        ProcessCard(processes: Array((s.topProcesses ?? []).prefix(5)))
                    }
                }
                .padding(16)
            } else if model.streamError != nil {
                Button("Restart monitoring") { model.start() }.buttonStyle(ActionButtonStyle(kind: .primary)).frame(width: 200).padding(40)
            } else {
                ProgressView().controlSize(.small).padding(48).accessibilityLabel("First reading in progress")
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func issue(_ subject: Issue.Subject) -> Issue? { model.issues.first { $0.subject == subject } }

    private func processor(_ cpu: Snapshot.CPU) -> some View {
        Card {
            CardHeader(icon: "cpu", name: "Processor", value: "\(Int(cpu.usage.rounded()))%", detail: "load \(decimal(cpu.load1))", issue: issue(.processor)) {
                CoreBars(cores: cpu.perCore ?? [])
            }
            Trend(series: [.init(color: Theme.accent, values: model.cpu)], ceiling: 100) { "\(Int($0.rounded()))%" }.accessibilityHidden(true)
        }
    }

    private func memory(_ m: Snapshot.Memory) -> some View {
        Card {
            CardHeader(icon: "memorychip", name: "Memory", value: "\(Int(m.usedPercent.rounded()))%",
                       detail: "of \(bytes(m.total, .memory))", issue: issue(.memory)) {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Used \(bytes(m.used, .memory))")
                    Text("Swap \(bytes(m.swapUsed, .memory))")
                }
                .font(.system(size: 11)).foregroundStyle(Theme.secondary).monospacedDigit()
            }
            Trend(series: [.init(color: Theme.accent, values: model.memory)], ceiling: 100) { "\(Int($0.rounded()))%" }.accessibilityHidden(true)
        }
    }

    private var network: some View {
        let peak = max(model.down.max() ?? 0, model.up.max() ?? 0)
        return Card {
            CardHeader(icon: "network", name: "Network", value: nil, detail: nil, issue: nil) {
                HStack(spacing: 14) {
                    rate("arrow.down", Theme.accent, "Download", model.down.last ?? 0)
                    rate("arrow.up", Theme.neutral, "Upload", model.up.last ?? 0)
                }
            }
            Text("Peak \(speed(peak))").font(Theme.axis).foregroundStyle(Theme.secondary).monospacedDigit().padding(.bottom, 2)
            // Never under 0.1 MB/s: a silent network must look silent.
            Trend(series: [.init(color: Theme.accent, values: model.down, name: "↓ "), .init(color: Theme.neutral, values: model.up, name: "↑ ")], ceiling: max(0.1, peak * 1.1), format: speed)
                .accessibilityHidden(true)
        }
    }

    private func rate(_ icon: String, _ color: Color, _ name: String, _ value: Double) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 11, weight: .bold)).foregroundStyle(color)
            Text(speed(value)).font(Theme.title).monospacedDigit().lineLimit(1).minimumScaleFactor(0.75)
        }
        .help(name)
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityValue("\(decimal(value)) megabytes per second")
    }
}

func decimal(_ value: Double, _ digits: Int = 1) -> String {
    value.formatted(.number.precision(.fractionLength(digits)).locale(Locale(identifier: "en_US")))
}
private func speed(_ value: Double) -> String { "\(decimal(value, 2)) MB/s" }

/// Icon, name and figure on the left; a small graph on the right.
private struct CardHeader<Accessory: View>: View {
    let icon: String
    let name: String
    let value: String?
    let detail: String?
    let issue: Issue?
    @ViewBuilder let accessory: Accessory

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            IconTile(icon: icon, color: issue?.level.fill ?? Theme.secondary)
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    Text(name).font(Theme.label).foregroundStyle(Theme.secondary)
                    if let issue {
                        Label(issue.word, systemImage: issue.level.icon).labelStyle(IssueLabelStyle(level: issue.level))
                    }
                }
                .frame(height: value == nil ? 26 : 16)
                if let value {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(value).font(Theme.headline)
                        Text(detail ?? "").font(Theme.caption).foregroundStyle(Theme.secondary).monospacedDigit()
                    }
                }
            }
            .lineLimit(1).minimumScaleFactor(0.85)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 4)
            accessory
        }
        .padding(.bottom, 8)
    }
}
private struct IssueLabelStyle: LabelStyle {
    let level: Mood.Level
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.font(.system(size: 9)).foregroundStyle(level.fill)
            configuration.title.font(Theme.caption.weight(.medium)).foregroundStyle(level.ink)
        }
    }
}

private struct DiskCard: View {
    let disk: Snapshot.Disk
    let reclaimable: Double?
    let issue: Issue?
    var body: some View {
        let free = disk.total - disk.used
        let gain = min(reclaimable ?? 0, disk.used)
        let used = issue?.level.fill ?? Theme.neutral
        Card {
            CardHeader(icon: "internaldrive", name: "Disk", value: bytes(free), detail: "free of \(bytes(disk.total))", issue: issue) { EmptyView() }
            PartsBar(parts: [(disk.used - gain, used)] + (gain > 0 ? [(gain, Theme.accent)] : []), total: disk.total, height: 24)
                .padding(.top, 4)
                .accessibilityHidden(true)
            Spacer(minLength: 4)
            HStack(alignment: .top, spacing: 18) {
                Legend(color: used, name: "Used", value: bytes(disk.used - gain))
                if gain > 0 { Legend(color: Theme.accent, name: "Can be freed", value: bytes(gain)) }
                Legend(color: Color(hex: 0xCDD4DB), name: "Free", value: bytes(free))
                if gain == 0 {
                    Text("Scan your caches to see what you can free.").font(.system(size: 11)).foregroundStyle(Theme.secondary).lineLimit(2)
                }
            }
        }
    }
}

private struct BatteryCard: View {
    let battery: Snapshot.Battery
    let watts: Double?
    let issue: Issue?

    private var isPlugged: Bool { battery.status != "discharging" }
    private var timeLeft: String {
        let parts = battery.timeLeft.split(separator: ":")
        return !isPlugged && parts.count == 2 ? "\(parts[0])h \(parts[1])m left" : isPlugged ? "plugged in" : "on battery"
    }
    var body: some View {
        Card {
            CardHeader(icon: isPlugged ? "bolt.fill" : "battery.\(battery.percent < 38 ? 25 : battery.percent < 63 ? 50 : battery.percent < 88 ? 75 : 100)percent",
                       name: "Battery", value: "\(Int(battery.percent.rounded()))%", detail: timeLeft, issue: issue) { EmptyView() }
            PartsBar(parts: [(battery.percent, issue?.level.fill ?? Theme.accent)], total: 100, height: 24).padding(.top, 4).accessibilityHidden(true)
            Spacer(minLength: 4)
            HStack(alignment: .top, spacing: 22) {
                if battery.capacity > 0 { fact("Capacity", "\(battery.capacity)%") }
                if let cycles = battery.cycleCount { fact("Cycles", "\(cycles)") }
                if let watts, watts < 0 { fact("Power draw", "\(decimal(-watts)) W") }
            }
        }
    }
    private func fact(_ name: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(name).font(.system(size: 11)).foregroundStyle(Theme.secondary)
            Text(value).font(Theme.caption.weight(.medium)).monospacedDigit()
        }
        .fixedSize()
        .accessibilityElement(children: .combine)
    }
}

private struct ProcessCard: View {
    let processes: [Snapshot.Proc]
    var body: some View {
        // 100% is one full core; the scale only grows past it.
        let scale = max(100, processes.map(\.cpu).max() ?? 0)
        Card {
            Text("Busiest processes").font(Theme.label).foregroundStyle(Theme.secondary).padding(.bottom, 6)
            ForEach(processes) { process in
                HStack(spacing: 10) {
                    Text(process.name).font(Theme.caption).lineLimit(1).truncationMode(.middle).frame(maxWidth: .infinity, alignment: .leading)
                    PartsBar(parts: [(process.cpu, Theme.accent)], total: scale, height: 8).frame(width: 96).accessibilityHidden(true)
                    Text("\(decimal(process.cpu))%").font(Theme.figure).frame(width: 58, alignment: .trailing)
                }
                .frame(height: 21)
                .help("\(process.name), \(bytes(process.memoryBytes, .memory)) of memory")
                .accessibilityElement(children: .combine)
            }
        }
    }
}
