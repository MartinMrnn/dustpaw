import Foundation

/// What is still on this Mac, by the day it arrived: years, then months, days, and the same blocks as on the other pages.
enum Days {
    static func words(_ block: Block?) -> BlockWords { block?.isPersonal == true ? FileBlocks.Lens.year.words : DevBlocks.words }

    private struct Day {
        var files: [FileItem] = [], apps: [AppItem] = [], things: [DevBlocks.Thing] = []
        var bytes: Int { files.reduce(0) { $0 + $1.size } + apps.reduce(0) { $0 + $1.size } + things.reduce(0) { $0 + $1.bytes } }
    }

    /// `counted` holds the projects, the conversations and the tools: what is inside counts with them. `isWhole` once everything has been read.
    static func years(_ files: [FileItem], _ apps: [AppItem], _ things: [DevBlocks.Thing], counted: Set<String> = [], isWhole: Bool, home: URL, now: Date = .now, calendar own: Calendar = .current) -> [Block] {
        // The words are in English, the weeks are the ones of this Mac.
        var calendar = Calendar(identifier: .gregorian)
        (calendar.locale, calendar.timeZone) = (english, own.timeZone)
        calendar.firstWeekday = own.firstWeekday

        var days: [Date: Day] = [:]
        let first = calendar.date(from: DateComponents(year: 1984))!, last = now + 86400
        /// Nothing came before the first Mac, or from the future.
        func add(_ date: Date?, _ change: (inout Day) -> Void) { if let date, date > first, date < last { change(&days[calendar.startOfDay(for: date), default: Day()]) } }
        var known: [Substring: Bool] = [:]
        func isCounted(_ path: Substring) -> Bool {
            guard path.count > home.path.count, let slash = path.lastIndex(of: "/") else { return false }
            if let answer = known[path] { return answer }
            let answer = counted.contains(String(path)) || isCounted(path[..<slash])
            known[path] = answer
            return answer
        }
        for file in files where !file.keepsGrowing && !counted.contains(file.path) && !isCounted(file.path[..<(file.path.lastIndex(of: "/") ?? file.path.endIndex)]) { add(file.added) { $0.files.append(file) } }
        for app in apps { add(app.changed) { $0.apps.append(app) } }
        for thing in things { add(thing.added) { $0.things.append(thing) } }

        // A Mac set up from another one got most of what it has in one day, and next to nothing before it.
        let sizes = days.mapValues(\.bytes), total = sizes.values.reduce(0, +)
        let setUp = isWhole ? sizes.first { one in one.value * 2 > total && sizes.reduce(0) { $1.key < one.key ? $0 + $1.value : $0 } * 10 < total }?.key : nil

        func block(_ date: Date, _ day: Day) -> Block {
            let parts = FileBlocks.tree(day.files, apps: day.apps, home: home, now: now).parts + DevBlocks.tree(day.things, .family).parts, number = calendar.component(.day, from: date)
            let name = date == setUp ? "The day this Mac was set up" : "\(calendar.weekdaySymbols[calendar.component(.weekday, from: date) - 1]) \(number)"
            var block = Block(id: "\(number)", name: name, noun: "item", parts: parts.sorted { ($0.bytes, $1.name) > ($1.bytes, $0.name) })
            // Whose day it was: at least half of what came.
            var tools: [Owner: Int] = [:]
            for thing in day.things { if case .tool = thing.owner { tools[thing.owner, default: 0] += thing.bytes } }
            block.owner = tools.first { $0.value * 2 > day.bytes }?.key
            return date == setUp ? block.veiled() : block
        }
        func month(_ date: Date, _ days: [(key: Date, value: Day)]) -> Block {
            let number = calendar.component(.month, from: date), week = calendar.shortWeekdaySymbols, start = calendar.firstWeekday - 1
            let empty = (calendar.component(.weekday, from: date) - calendar.firstWeekday + 7) % 7, length = calendar.range(of: .day, in: .month, for: date)!.count
            var block = Block(id: "\(number)", name: calendar.monthSymbols[number - 1], noun: "item", parts: days.map { block($0.key, $0.value) })
            block.grid = Block.Grid(columns: 7, heads: Array(week[start...] + week[..<start]), cells: Array(repeating: nil, count: empty) + (1...length).map { Block.Grid.Cell(id: "\($0)", name: "\($0)") })
            if let setUp, days.contains(where: { $0.key == setUp }) { block.grid!.apart = ["\(calendar.component(.day, from: setUp))": sizes[setUp]!] }
            return block
        }
        func start(_ unit: Calendar.Component, _ date: Date) -> Date { calendar.dateInterval(of: unit, for: date)!.start }
        return Dictionary(grouping: days) { start(.year, $0.key) }.sorted { $0.key < $1.key }.map { year, days in
            let name = "\(calendar.component(.year, from: year))", months = Dictionary(grouping: days) { start(.month, $0.key) }.sorted { $0.key < $1.key }
            var block = Block(id: name, name: name, noun: "item", parts: months.map { month($0.key, $0.value.sorted { $0.key < $1.key }) })
            block.grid = Block.Grid(columns: 4, cells: calendar.monthSymbols.enumerated().map { Block.Grid.Cell(id: "\($0 + 1)", name: $1) })
            if let setUp, start(.year, setUp) == year { block.grid!.apart = ["\(calendar.component(.month, from: setUp))": sizes[setUp]!] }
            return block
        }
    }

    /// The year, the month or the day before or after, among the ones with something.
    static func step(_ by: Int, from trail: [String], year: String, in years: [Block]) -> (year: String, trail: [String])? {
        let all: [[String]] = switch trail.count {
        case 0: years.map { [$0.id] }
        case 1: years.flatMap { year in year.parts.map { [year.id, $0.id] } }
        case 2: years.flatMap { year in year.parts.flatMap { month in month.parts.map { [year.id, month.id, $0.id] } } }
        default: []
        }
        guard let place = all.firstIndex(of: [year] + trail), all.indices.contains(place + by) else { return nil }
        return (all[place + by][0], Array(all[place + by].dropFirst()))
    }
}

extension FileItem {
    /// An app writes in it all the time, as in a database or a virtual disk: the day it arrived says nothing.
    var keepsGrowing: Bool { (isHidden || isPackage) && changed > added + 86400 }
}
