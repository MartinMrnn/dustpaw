import SwiftUI

/// The cat, what it has to say, and the state of the Mac at a glance.
struct HeroView: View {
    let height: CGFloat
    @Environment(Model.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var activeState

    var body: some View {
        let mood = model.mood
        HStack(spacing: 12) {
            CatView(act: mood.act, framesPerSecond: mood.act == .asleep ? 10 : activeState == .inactive && !model.isRunning ? 12 : 30)
                .frame(width: height * 1.05, height: height - 8)
                .background(alignment: .bottom) {
                    // Contact shadow: puts the cat on the ground.
                    Ellipse().fill(EllipticalGradient(colors: [Theme.text.opacity(0.2), .clear])).frame(width: height * 0.7, height: height * 0.1).offset(y: height * -0.055)
                        // The three dots and the "!" float.
                        .opacity(mood.act == .busy || mood.act == .failed ? 0 : 1)
                }
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(mood.title)
                    .font(.system(size: height < 155 ? 26 : 32, weight: .semibold)).tracking(-0.6).lineLimit(2).minimumScaleFactor(0.8)
                    .contentTransition(.opacity)
                Text(mood.detail)
                    .font(.system(size: 15)).foregroundStyle(Theme.secondary)
                    .lineLimit(2)
                if model.snapshot != nil, isHome, !model.isPaused {
                    let subjects = Issue.Subject.allCases.filter(isKnown)
                    ViewThatFits(in: .horizontal) {
                        chips(subjects)
                        VStack(alignment: .leading, spacing: 6) { chips(subjects.prefix(2)); chips(subjects.dropFirst(2)) }
                    }
                    .padding(.top, 8)
                }
            }
            // Not the detail: it follows Mole's steps and would blur into the next one.
            .animation(reduceMotion ? nil : .easeOut(duration: 0.2), value: mood.title)
            Spacer(minLength: 0)
            if let snapshot = model.snapshot, isHome {
                ScoreRing(score: snapshot.healthScore, level: snapshot.healthLevel).padding(.trailing, 28)
            }
        }
        .padding(.top, 8)
        .frame(height: height)
        .background(DotGrid())
        .clipped()
    }

    private var isHome: Bool { model.run == nil && model.report == nil }

    private func chips(_ subjects: some RandomAccessCollection<Issue.Subject>) -> some View {
        HStack(spacing: 6) {
            ForEach(Array(subjects), id: \.self) { subject in
                let issue = model.issues.first { $0.subject == subject }
                Chip(text: subject.rawValue, level: issue?.level ?? .good, word: issue?.word ?? "all good")
            }
        }
    }

    private func isKnown(_ subject: Issue.Subject) -> Bool {
        switch subject {
        case .disk: model.snapshot?.disk != nil
        case .battery: model.snapshot?.batteries?.isEmpty == false
        default: true
        }
    }
}

private struct ScoreRing: View {
    let score: Int
    let level: Mood.Level
    var body: some View {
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
        .frame(width: 88, height: 88)
        .help("Health score, worked out by Mole")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mole health score").accessibilityValue("\(score) out of 100")
    }
}
