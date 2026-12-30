import SwiftUI

/// The cat, what it has to say, and what to do next on this page: in a row on top, or in the middle when it has the stage.
struct HeroView: View {
    let height: CGFloat
    /// Not enough room for two buttons side by side.
    let isNarrow: Bool
    let stage: Stage?
    @Environment(Model.self) private var model
    @Environment(FilesModel.self) private var files
    @Environment(AIModel.self) private var ai
    @Environment(\.controlActiveState) private var activeState
    @State private var isConfirming = false
    @State private var isConfirmed = false

    var body: some View {
        let mood = model.mood, cat = stage?.catHeight ?? height - 8
        // It looks around while it reads for the first time.
        let act = [.files, .calendar].contains(model.page) && files.scan == nil || model.page == .dev && ai.date == nil ? .hunting : mood.act
        // The same views either way, so the cat's page never loads again.
        (stage == nil ? AnyLayout(HStackLayout(spacing: 14)) : AnyLayout(VStackLayout(spacing: 0))) {
            CatView(act: act, framesPerSecond: model.page.isList || model.tour != nil ? 2 : activeState == .inactive ? 12 : 30)
                .frame(width: cat * 1.1, height: cat)
                .contentShape(.rect).onTapGesture { CatWebView.current?.play("hop") }
                .background(alignment: .bottom) {
                    GroundShadow(cat: cat)
                        // The three dots and the "!" float.
                        .opacity(act == .busy || act == .failed ? 0 : 1)
                }
                .background { DotHalo(scale: cat / 154) }
                .accessibilityHidden(true)
            if let stage, stage.hasSliders { SlidersView(stage: stage).padding(.top, stage.deck.minY - stage.cat.y - cat / 2) }
            if model.page == .files { FilesHead() } else if model.page == .dev { DevHead() } else if model.page == .calendar { CalendarHead() } else { Words(scale: stage?.scale, isNarrow: isNarrow) }
            if stage == nil, !model.page.hasBlocks { Spacer(minLength: 0) }
            (stage == nil && isNarrow && model.page != .overview ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 8))) {
                if stage != nil, model.isRunning, let run = model.current { Clock(run: run, last: run.isPreview ? model.lastTime(run.action) : nil) }
                NextStep(isConfirming: $isConfirming)
            }
            .fixedSize().padding(.top, stage == nil ? 0 : 16)
            if stage != nil, model.current == nil, model.report == nil, let last = model.last { LastRun(report: last).padding(.top, 14) }
            if model.page == .overview, let snapshot = model.snapshot { ScoreRing(score: snapshot.healthScore, level: snapshot.healthLevel, losses: snapshot.losses).padding(.leading, 8) }
        }
        .padding(.leading, stage == nil ? 12 : 24).padding(.trailing, 24).padding(.top, stage.map { $0.cat.y - cat / 2 } ?? 8)
        .frame(maxWidth: .infinity)
        .frame(height: stage?.size.height ?? height, alignment: stage == nil ? .center : .top)
        // The cat has the middle: the corner is free.
        .overlay(alignment: .topLeading) { if stage != nil { BackButton(isNamed: true).padding(.leading, 24).padding(.top, 20) } }
        .background { BackKey() }
        .onChange(of: mood.title) { AccessibilityNotification.Announcement("\(mood.title) \(mood.detail)").post() }
        .confirmationDialog("Apply the improvements?", isPresented: Binding { isConfirming && model.page == .optimize } set: { isConfirming = $0 }) {
            Button("Apply") { isConfirmed = true }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This also refreshes your file previews.") }
        .sheet(isPresented: Binding { isConfirming && model.page == .clean } set: { isConfirming = $0 }) { if let report = model.report { ConfirmView(report: report) { isConfirmed = true } } }
        // The window is gone. `onDismiss` comes as soon as it starts to close.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEndSheetNotification)) { _ in if isConfirmed { isConfirmed = false; model.apply() } }
    }
}

/// Puts the cat on the ground.
struct GroundShadow: View {
    let cat: Double
    @Environment(\.colorScheme) private var look
    var body: some View { Ellipse().fill(EllipticalGradient(colors: [Theme.shadow.opacity(look == .dark ? 0.5 : 0.2), .clear])).frame(width: cat * 0.73, height: cat * 0.105).offset(y: cat * -0.058) }
}

/// What the cat says. On its own, like the buttons: a new size of the window does not count the ticked files again.
private struct Words: View {
    /// Of the stage, when the cat is on it.
    let scale: Double?
    let isNarrow: Bool
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let mood = model.mood
        if let scale {
            let line = model.headline
            VStack(spacing: 8) {
                Text(line.title).font(.system(size: 42.6 * scale, weight: .semibold)).tracking(-1.3).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    .contentTransition(.numericText())
                    // The figure of a scan rolls all the time: drawn by the graphics processor, with room for its blur, it takes half as much.
                    .padding(24).drawingGroup().padding(-24)
                    .animation(reduceMotion ? nil : .snappy(duration: 0.5), value: line.title)
                // Always there, or the button would jump.
                Text(line.detail.isEmpty ? " " : line.detail).font(.system(size: 15)).foregroundStyle(Theme.secondary).lineLimit(2).multilineTextAlignment(.center)
                    .contentTransition(.opacity).animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: line.detail)
            }
            .padding(.top, 41 * scale)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                BackButton(isNamed: true)
                Text(mood.title)
                    .font(.system(size: isNarrow ? 26 : 30, weight: .semibold)).tracking(-0.6).lineLimit(2).minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
                if !mood.detail.isEmpty { Text(mood.detail).font(.system(size: 14)).foregroundStyle(Theme.secondary).lineLimit(2) }
            }
            // Not the detail: it follows Mole's steps and would blur into the next one.
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: mood.title)
        }
    }
}

/// What to do next on this page.
struct NextStep: View {
    @Binding var isConfirming: Bool
    @Environment(Model.self) private var model

    var body: some View {
        if model.isOld, let place = model.behind(nil) {
            Button("Back to \(place.page.rawValue)") { model.goBack(nil) }.buttonStyle(ActionButtonStyle()).keyboardShortcut(model.hasTop ? nil : .cancelAction)
        } else if let action = model.page.action {
            if model.isRunning, let run = model.current {
                Button(run.isPreview ? "Cancel" : "Stop Mole") { model.cancel() }.buttonStyle(ActionButtonStyle()).keyboardShortcut(model.isCovered ? nil : .cancelAction).disabled(model.isStopping || model.isMoving)
            } else if model.current == nil, let report = model.report, report.id == model.pending(action)?.id {
                Button("Decide later") { model.go(.overview) }.buttonStyle(ActionButtonStyle())
                    // Escape closes the open card first.
                    .keyboardShortcut(model.hasTop ? nil : .cancelAction)
                Button(applyLabel(report)) { isConfirming = true }.buttonStyle(ActionButtonStyle(kind: .primary))
                    .disabled(model.isRunning || isEmpty(report))
            } else if model.current == nil, model.report != nil {
                Button("Done") { model.close() }.buttonStyle(ActionButtonStyle(kind: .primary)).keyboardShortcut(model.hasTop ? nil : .cancelAction)
            } else {
                let isFirst = model.current == nil
                Button(action == .clean ? (isFirst ? "Scan caches" : "Scan again") : (isFirst ? "Check system" : "Check again")) { model.preview(action) }
                    .buttonStyle(ActionButtonStyle(kind: .primary)).disabled(model.isRunning)
            }
        } else if model.isEditing {
            Button("Done") { model.stepBack() }.buttonStyle(ActionButtonStyle(kind: .primary)).keyboardShortcut(.cancelAction)
        } else if model.page == .overview {
            if model.hasFigures {
                Button { model.toggleEditing() } label: { IconView(.layoutDashboard) }.buttonStyle(ActionButtonStyle()).help("Edit widgets (⌘E)").accessibilityLabel("Edit widgets")
            }
            switch model.lead {
            case .progress(let action): Button("See progress") { model.go(action.page) }.buttonStyle(ActionButtonStyle())
            case .report(let action): Button("See the report") { model.go(action.page) }.buttonStyle(ActionButtonStyle(kind: .primary))
            case .restart: Button("Restart monitoring") { model.start() }.buttonStyle(ActionButtonStyle(kind: .primary))
            case .checkup:
                Button("Run a full checkup") { model.checkup() }.buttonStyle(ActionButtonStyle(kind: .primary))
                    .onHover { model.isPointing = $0 }.help("Clean, then Optimize (⌘R)")
            }
        }
    }

    private func applyLabel(_ report: Report) -> String {
        report.action == .clean ? report.call(model.selection) : report.count == 1 ? "Apply…" : "Apply all…"
    }
    private func isEmpty(_ report: Report) -> Bool { report.action == .clean && !report.deletes(model.selection) && report.binned(model.selection).isEmpty }
}

/// How far Mole is, and for how long.
private struct Clock: View {
    let run: Run
    let last: Double?
    var body: some View {
        HStack(spacing: 0) {
            Text(run.started, style: .timer).accessibilityLabel("Elapsed time")
            if let last { Text(verbatim: " · last time \(Int(last) / 60):\(String(format: "%02d", Int(last) % 60))") } else if run.isPreview, run.action == .clean { Text(verbatim: " · takes 1 to 4 minutes") }
        }
        .font(Theme.figure).foregroundStyle(Theme.secondary).padding(.trailing, 6)
        .background {
            // The ring says it to the eye.
            Color.clear.accessibilityElement().accessibilityLabel("Progress").accessibilityValue("Step \(run.sections.count) of \(max(run.expectedSections, run.sections.count))")
        }
    }
}

/// "Last cleanup: 9.06 GB, today". A click opens its report.
private struct LastRun: View {
    let report: Report
    @Environment(Model.self) private var model
    @State private var isHovered = false
    var body: some View {
        Button { model.open(report) } label: {
            HStack(spacing: 5) {
                Text("Last \(report.action == .clean ? "cleanup" : "tune-up"): \([report.gain, dayName(report.date)].compactMap { $0 }.joined(separator: ", "))")
                IconView(.chevronRight)
            }
            .font(Theme.caption).foregroundStyle(isHovered ? Theme.accent : Theme.secondary).contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { isHovered = $0 }.help("See the report")
    }
}

/// The score. Point at it to see what takes points away.
private struct ScoreRing: View {
    let score: Int
    let level: Mood.Level
    let losses: [Loss]
    @State private var isOpen = false
    @State private var wait: Task<Void, Never>?
    var body: some View {
        Button { wait?.cancel(); isOpen.toggle() } label: { ring }.buttonStyle(.plain)
            .onHover { isInside in
                wait?.cancel()
                guard isInside else { isOpen = false; return }
                // Not when the pointer only goes by.
                wait = Task { try? await Task.sleep(for: .seconds(0.3)); if !Task.isCancelled { isOpen = true } }
            }
            .popover(isPresented: $isOpen, arrowEdge: .bottom) { LossesView(score: score, level: level, losses: losses) }
            .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
            .accessibilityLabel("Mole health score").accessibilityValue((["\(score) out of 100."] + losses.map { "\($0.name), \($0.value). \($0.advice)" }).joined(separator: " "))
    }
    private var ring: some View {
        ZStack {
            Circle().stroke(Theme.track, lineWidth: 9)
            Circle().trim(from: 0, to: Double(min(100, max(0, score))) / 100)
                .stroke(level.fill, style: StrokeStyle(lineWidth: 9, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: -1) {
                Text("\(score)").font(.system(size: 26, weight: .semibold)).monospacedDigit().contentTransition(.numericText(value: Double(score)))
                Text("out of 100").font(Theme.axis).foregroundStyle(Theme.secondary)
            }
        }
        .frame(width: 88, height: 88).contentShape(.circle)
    }
}

/// Each reason, what it costs, and what to do about it.
struct LossesView: View {
    let score: Int
    let level: Mood.Level
    let losses: [Loss]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack { Text("Health score"); Spacer(); Text("\(score) out of 100").foregroundStyle(level.ink).monospacedDigit() }.font(.system(size: 13, weight: .semibold))
            ForEach(losses, id: \.name) { loss in
                line(loss.level) {
                    VStack(alignment: .leading, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 6) {
                            Text(loss.name).font(Theme.label)
                            Text(loss.value).font(Theme.caption).foregroundStyle(loss.level.ink).monospacedDigit()
                        }
                        Text(loss.advice).font(Theme.caption).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    if let points = loss.points {
                        Text("−\(points)").font(Theme.label).foregroundStyle(loss.level.ink).monospacedDigit()
                            .padding(.horizontal, 7).padding(.vertical, 2).background(loss.level.fill.opacity(0.16), in: .capsule)
                    }
                }
            }
            if losses.isEmpty { line(score < 100 ? .asleep : .good) { Text(score < 100 ? "Mole doesn’t say what takes points away." : "Nothing takes points away.").font(Theme.caption).foregroundStyle(Theme.secondary) } }
        }
        .foregroundStyle(Theme.text).padding(16).frame(width: 300)
    }
    private func line(_ level: Mood.Level, @ViewBuilder _ content: () -> some View) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) { Circle().fill(level.fill).frame(width: 8, height: 8).alignmentGuide(.firstTextBaseline) { $0.height + 0.5 }; content() }
    }
}
