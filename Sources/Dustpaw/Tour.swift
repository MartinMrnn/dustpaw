import Foundation

/// What piles up around a project, in the order it comes. All of it is made up: the tour reads, shows and removes nothing real.
/// Every sentence is a fact, true of every AI tool: never "may". The same example explains each thing: a cookbook, and a cook who helps.
enum TourThing: String, CaseIterable {
    case project, talk, copy, temporary, build

    /// What a removal does to the project, or to its conversation.
    struct Effect: Equatable {
        enum Kind: String, CaseIterable { case stays = "Stays", comesBack = "Comes back", lost = "Lost" }
        let kind: Kind
        /// On the card, then in the words.
        let brief: String, title: String, text: String
    }
    var name: String { switch self { case .project: "shop-app"; case .talk: "Conversation"; case .copy: "Copy of shop-app"; case .temporary: "Temporary folder"; case .build: "Build files" } }
    /// Any one, not the one of the example.
    var short: String { self == .project ? "Project" : self == .copy ? "Copy" : name }
    var line: String { switch self { case .project: "Your project"; case .talk: "You and an AI tool"; case .copy: "Where the AI tool works"; case .temporary: "The drafts of the conversation"; case .build: "Needed to start the shop" } }

    /// Without it: what becomes of the project, and of the conversation.
    var effects: (project: Effect, talk: Effect) {
        let same = "Does not change", asItIs = "Your project stays as it is"
        return switch self {
        case .build: (Effect(kind: .comesBack, brief: "Makes them again", title: "The build files come back", text: "Your tools make them again. Until then, the shop **does not start**."),
                      Effect(kind: .stays, brief: same, title: "The conversation stays", text: "You can **read it** and **go on** with it."))
        case .temporary: (Effect(kind: .stays, brief: same, title: asItIs, text: "The drafts were **never in it**."),
                          Effect(kind: .lost, brief: "Without its drafts", title: "The drafts are lost", text: "**Nothing makes them again.** The conversation stays: you can read it and go on with it."))
        case .copy: (Effect(kind: .stays, brief: same, title: asItIs, text: "The work of the copy is **already in it**. Dustpaw checks that first."),
                     // Claude can open it again without its copy, nothing says it of the others: a new one works with all of them.
                     Effect(kind: .lost, brief: "Lost its place to work", title: "The place to work is gone", text: "The AI tool worked in that folder. You can still **read** the conversation. To ask for more, **start a new one**."))
        case .talk: (Effect(kind: .stays, brief: same, title: asItIs, text: "What the AI tool made for you is **still in it**."),
                     Effect(kind: .lost, brief: "Is lost", title: "What you said is lost", text: "You can **no longer read it**. This is why Dustpaw **never suggests** it."))
        case .project: (Effect(kind: .comesBack, brief: "Can be downloaded again", title: "You can download it again", text: "It is also saved **somewhere else**. When it is not, Dustpaw **never suggests** it."),
                        Effect(kind: .lost, brief: "Its project is gone", title: "The conversation has no project", text: "You can still **read it all**. To ask for more, **download the project** first."))
        }
    }
}

/// To sum up: what can go depends on what is finished. No example: it is also read on its own, long after the tour.
enum TourCase: CaseIterable {
    case feature, project
    /// From what goes first to what goes last.
    static let things: [TourThing] = [.temporary, .copy, .build, .project, .talk]

    var title: String { self == .feature ? "A feature is finished" : "The project is finished" }
    var text: String { self == .feature ? "It is in your project, and you go on with the rest." : "You no longer work on it." }

    /// Without a kind, it is not its time to go. With one, it has the colour of its own step.
    func verdict(_ thing: TourThing) -> (kind: TourThing.Effect.Kind?, title: String, text: String) {
        let kind = TourStep.goes(thing).answer?.kind
        return switch (thing, self) {
        case (.temporary, _): (kind, "Can go", "Its drafts did their job")
        case (.copy, _): (kind, "Can go", "Its work is in your project")
        case (.build, .feature): (nil, "Keep", "Your project needs them to start")
        case (.build, .project): (kind, "Can go", "Your tools make them again")
        case (.project, .feature): (nil, "Keep", "It is your work")
        case (.project, .project): (kind, "Can go", "If it is also saved somewhere else")
        case (.talk, .feature): (nil, "Keep", "So you can read it and go on")
        case (.talk, .project): (kind, "You decide", "Lost once the Trash is emptied")
        }
    }
}

/// One click, one step: what it is about, how it all comes, what changes when each thing goes, then all of it at once.
enum TourStep: Equatable {
    case hello, comes(TourThing), done, goes(TourThing), trash, sum
    /// From what makes itself again to what does not.
    static let all: [TourStep] = [.hello] + TourThing.allCases.map(comes) + [.done] + [.build, .temporary, .copy, .talk, .project].map(goes) + [.trash, .sum]

    /// What is on the map by then. A project that can go is finished: its conversation took place in it, and the copies are long gone.
    static func things(at index: Int) -> [TourThing] {
        all[index] == .goes(.project) ? [.project, .talk, .build] : all.prefix(index + 1).compactMap { if case .comes(let thing) = $0 { thing } else { nil } }
    }
    /// What leaves together: build files are inside the project.
    var leaves: [TourThing] { switch self { case .hello, .comes, .done, .sum: []; case .goes(let thing): thing == .project ? [.project, .build] : [thing]; case .trash: TourThing.allCases } }

    var chapter: String { switch self { case .hello: "A short tour"; case .comes, .done: "Where it all comes from"; case .goes, .trash: "What if it goes?"; case .sum: "To sum up" } }
    var opening: String {
        switch self {
        case .hello: "Understanding AI and dev"
        case .comes(.project): "First, there is your project."
        case .comes(.talk): "Then, you ask an AI tool for help."
        case .comes(.copy): "The AI tool works in a copy of your project."
        case .comes(.temporary): "The AI tool keeps drafts in a temporary folder."
        case .comes(.build): "Your tools make the build files."
        case .done: "The work is done. The rest is still there."
        case .goes(let thing): "If the \(thing.short.lowercased()) \(thing == .build ? "go" : "goes"), "
        case .trash: "And you can change your mind."
        case .sum: "What can go, and when"
        }
    }
    /// The end of the title when something goes, in the colour of what it means.
    var answer: (words: String, kind: TourThing.Effect.Kind)? {
        switch self {
        case .goes(.build): ("they come back.", .comesBack)
        case .goes(.temporary): ("your work stays.", .stays)
        case .goes(.copy): ("your project stays.", .stays)
        case .goes(.talk): ("it is lost.", .lost)
        case .goes(.project): ("you download it again.", .comesBack)
        case .hello, .comes, .done, .trash, .sum: nil
        }
    }
    var title: String { opening + (answer?.words ?? "") }

    /// One of the three things to read, always in the same order. The words between ** are the ones to see first.
    struct Note: Equatable {
        enum Look: Equatable { case what(Icon), why, life, effect(TourThing.Effect.Kind) }
        let look: Look, label: String, title: String, text: String
    }
    var notes: [Note] {
        func explain(_ icon: Icon, _ what: (String, String), why: (String, String), life: (String, String)) -> [Note] {
            [Note(look: .what(icon), label: "What it is", title: what.0, text: what.1), Note(look: .why, label: "Why it is there", title: why.0, text: why.1), real(life)]
        }
        func real(_ life: (String, String)) -> Note { Note(look: .life, label: "In real life", title: life.0, text: life.1) }
        switch self {
        case .hello: return [Note(look: .what(.map), label: "First", title: "Where it all comes from", text: "**Five things** pile up around a project made with an AI tool. You see each one arrive, and why."),
            Note(look: .what(.trash), label: "Then", title: "What if it goes?", text: "Each one goes to the Trash. You see what **stays**, what **comes back** and what is **lost**."),
            real(("A cookbook and a cook", "The same example explains each thing. **Nothing of yours** is read or removed."))]
        case .comes(.project): return explain(.folder, ("A folder on your Mac", "It holds **all the files** of what you make. Here, a small online shop."),
            why: ("It is your work", "It is **the original**. All the rest on this map only helps to make it."),
            life: ("Your cookbook", "It holds **your own recipes**, and you keep it."))
        case .comes(.talk): return explain(.messages, ("All you say to each other", "You ask: “Add a search to the shop.” It answers, and **does the work**."),
            why: ("To pick up where you left off", "It is kept **on your Mac**. You can read it again, and go on."),
            life: ("Messages with a cook", "“Can you add **a dessert** to my book?” And you talk about it."))
        case .comes(.copy): return explain(.copy, ("A second shop-app", "The **same files**, in another folder. The AI tool makes it for itself."),
            why: ("To keep your project safe", "The AI tool tries things, and some go wrong. Then **only the copy** is broken."),
            life: ("A photocopy", "The cook writes on the photocopy, **not in your book**."))
        case .comes(.temporary): return explain(.document, ("A folder for drafts", "Small tests, notes, pictures of the screen. **Each conversation** has its own."),
            why: ("To try before it answers", "Its tries help it find what works. They are **not part of your shop**, so it keeps them apart."),
            life: ("Scratch paper", "The cook works out the amounts on it. **Only the result** goes in the recipe."))
        case .comes(.build): return explain(.box, ("The shop, ready to start", "And all the **parts** it needs, that your tools download."),
            why: ("Your files are not enough", "They only say **how** to make the shop. To start it, your tools have to make it."),
            life: ("The shopping and the cooking", "Nobody eats a recipe. You have to **buy and cook** first."))
        case .done: return [Note(look: .effect(.stays), label: "In your project", title: "The new search is there", text: "All the work is now in shop-app. **This is what you keep.**"),
            Note(look: .what(.box), label: "Around it", title: "The rest is no longer used", text: "But **nobody tidies up**. A few weeks later, there are **dozens**."),
            real(("A messy table", "The dessert is in your book. The photocopy, the scratch paper and the shopping are **still on the table**."))]
        case .goes(let thing):
            let life = switch thing {
            case .build: ("You throw away the shopping", "You still have the recipe. You **shop and cook again**.")
            case .temporary: ("You throw away the drafts", "**The result** is already in your book. The scratch paper has done its job.")
            case .copy: ("You throw away the photocopy", "The dessert is already in your book. For the next one, the cook makes **a new photocopy**.")
            case .talk: ("You erase the messages", "The dessert is still in your book, but **not how you got there**.")
            case .project: ("You throw away the cookbook", "A friend has **the same one**, so you can have it back.")
            }
            return [thing.effects.project, thing.effects.talk].map { Note(look: .effect($0.kind), label: $0.kind.rawValue, title: $0.title, text: $0.text) } + [real(life)]
        case .trash: return [Note(look: .effect(.comesBack), label: "Before you empty the Trash", title: "You can put it all back", text: "What you remove **waits in the Trash** of your Mac. Nothing is erased yet."),
            Note(look: .effect(.lost), label: "After you empty it", title: "It is erased for good", text: "The drafts and the conversation are **lost**. The rest can be made or downloaded again."),
            real(("The kitchen bin", "You can take things back out, **until the truck comes**."))]
        // A table, in place of the map and the notes.
        case .sum: return []
        }
    }
}
