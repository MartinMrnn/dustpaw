import Testing
@testable import Dustpaw

@Test func theTourTellsWhatEachThingIsThenWhatItChanges() {
    let steps = TourStep.all
    #expect(steps.count == TourThing.allCases.count * 2 + 4 && steps.first == .hello && steps.last == .sum)
    for thing in TourThing.allCases {
        let comes = steps.firstIndex(of: .comes(thing)), goes = steps.firstIndex(of: .goes(thing)), done = steps.firstIndex(of: .done)
        #expect(comes != nil && goes != nil && done != nil && comes! < done! && done! < goes!, "\(thing) is explained before it goes")
    }
}

@Test func theMapFillsUpInOrder() {
    #expect(TourStep.things(at: 0).isEmpty && TourStep.things(at: 1) == [.project] && TourStep.things(at: 3) == [.project, .talk, .copy])
    #expect(TourStep.things(at: TourStep.all.count - 1) == TourThing.allCases && TourStep.sum.leaves.isEmpty && TourStep.trash.leaves == TourThing.allCases)
    for (index, step) in TourStep.all.enumerated() { #expect(Set(step.leaves).isSubset(of: TourStep.things(at: index)), "only what is on the map can go: \(step)") }
    #expect(TourStep.goes(.project).leaves.contains(.build), "build files are inside the project")
}

@Test func theTourSpeaksToEverybody() {
    let effects = TourThing.allCases.flatMap { [$0.effects.project, $0.effects.talk] }, notes = TourStep.all.flatMap(\.notes)
    var all = TourThing.allCases.flatMap { [$0.name, $0.line] }
    all += effects.map(\.brief)
    all += TourStep.all.map(\.title)
    for note in notes { all += [note.label, note.title, note.text] }
    for one in TourCase.allCases {
        all += [one.title, one.text]
        for thing in TourThing.allCases { all += [one.verdict(thing).title, one.verdict(thing).text] }
    }
    #expect(all.allSatisfy { !$0.isEmpty })
    for word in ["node_modules", "worktree", "branch", "cache", "repo", "commit", "compile"] { #expect(!all.contains { $0.localizedCaseInsensitiveContains(word) }, "\(word)") }
    // Facts only: nothing that leaves a doubt.
    for word in ["may", "might", "maybe", "could", "should", "probably", "perhaps", "sometimes", "often", "usually"] {
        #expect(!all.contains { $0.lowercased().split { !$0.isLetter }.contains(Substring(word)) }, "\(word)")
    }
    // What stays, what comes back and what is lost: all three are told.
    #expect(Set(effects.map(\.kind)).count == 3)
}

@Test func everyStepHasThreeNotesAndEndsInRealLife() {
    for step in TourStep.all where step != .sum {
        #expect(step.notes.count == 3 && step.notes.last?.look == .life && step.notes.dropLast().allSatisfy { $0.look != .life }, "\(step)")
        for note in step.notes { #expect(note.text.components(separatedBy: "**").count % 2 == 1 && note.text.contains("**"), "something stands out in: \(note.text)") }
    }
}

@Test func theSummarySaysWhatCanGoInEachCase() {
    #expect(Set(TourCase.things) == Set(TourThing.allCases), "each thing has its column")
    func going(_ one: TourCase) -> [TourThing] { TourCase.things.filter { one.verdict($0).kind != nil } }
    #expect(going(.feature) == [.temporary, .copy], "the project goes on: it keeps what it needs")
    #expect(going(.project) == TourCase.things)
    // Never suggested, so never "can go".
    #expect(TourCase.project.verdict(.talk).title == "You decide" && TourCase.project.verdict(.talk).kind == .lost)
}
