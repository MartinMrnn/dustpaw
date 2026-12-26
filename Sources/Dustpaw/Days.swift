import Foundation

/// What is still on this Mac, by the day it arrived: years, then months, days, and the same blocks as on the other pages.
enum Days {
    static func words(_ block: Block?) -> BlockWords { block?.isPersonal == true ? FileBlocks.words : DevBlocks.words }

    private static func year(_ date: Date, _ months: [Block], _ calendar: Calendar) -> Block {
        let name = "\(calendar.component(.year, from: date))"
        var block = Block(id: name, name: name, noun: "item", parts: months)
        block.grid = Block.Grid(columns: 4, cells: calendar.monthSymbols.enumerated().map { Block.Grid.Cell(id: "\($0 + 1)", name: $1) })
        return block
    }
    /// Before anything is read: this year up to this month.
    static func coming(now: Date = .now) -> Block {
        let calendar = english(.current)
        return year(now, calendar.monthSymbols.prefix(calendar.component(.month, from: now)).enumerated().map { var month = Block(id: "\($0 + 1)", name: $1, things: []); month.isComing = true; return month }, calendar)
    }
    /// Nothing came before the first Mac, or from the future.
    private static func isReal(_ day: Date, _ now: Date) -> Bool { day > Date(timeIntervalSince1970: 14 * 365.25 * 86400) && day < now + 86400 }
    /// The words are in English, the weeks are the ones of this Mac.
    private static func english(_ own: Calendar) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        (calendar.locale, calendar.timeZone, calendar.firstWeekday) = (Dustpaw.english, own.timeZone, own.firstWeekday)
        return calendar
    }

    private struct Day {
        var files: [FileItem] = [], apps: [AppItem] = [], things: [DevBlocks.Thing] = []
        var bytes: Int { files.reduce(0) { $0 + $1.size } + apps.reduce(0) { $0 + $1.size } + things.reduce(0) { $0 + $1.bytes } }
    }

    /// With the biggest things of each part, by name.
    private static func told(_ parts: [Block], _ day: Day, home: URL, limit: Date) -> [Block] {
        var lines: [String: Block.Line] = [:]
        for file in day.files { lines[file.path] = Block.Line(id: file.path, name: (file.path as NSString).lastPathComponent, place: place(of: file.path, in: home), date: file.added, bytes: file.size, state: file.state(limit)) }
        for app in day.apps { lines[app.path] = Block.Line(id: app.path, name: URL(fileURLWithPath: app.path).deletingPathExtension().lastPathComponent, place: "", date: app.changed, bytes: app.size, state: app.state(limit)) }
        for thing in day.things { lines[thing.id] = Block.Line(id: thing.id, name: thing.name, place: thing.name.hasPrefix(thing.group.name) ? "" : thing.group.name, date: thing.added!, bytes: thing.bytes, state: thing.state) }
        func things(_ block: Block) -> [String] { block.things + block.parts.flatMap(things) }
        return parts.map { part in
            var part = part
            part.lines = Array(things(part).compactMap { lines[$0] }.sorted { ($0.bytes, $1.name) > ($1.bytes, $0.name) }.prefix(12))
            if part.id == FileBlocks.apps { part.line = "\(part.count) added or updated." }
            if part.id == DevBlocks.Family.talks.rawValue { part.line = "\(count(part.count, part.noun))." }
            return part
        }
    }
    /// What came that day, in a sentence: "Mostly 12 apps: Paint, Notes and 10 others."
    private static func story(_ day: Block) -> String {
        guard day.count > 1 else { return "Only “\(day.parts[0].lines[0].name)”." }
        func words(_ part: Block) -> String { part.id == DevBlocks.Family.projects.rawValue ? String(part.line.dropLast()).replacing(", ", with: " and ") : count(part.count, part.id == DevBlocks.Family.languages.rawValue ? "language" : part.noun) }
        let first = day.parts[0]
        func listed(_ names: [String]) -> String { names.formatted(.list(type: .and).locale(Dustpaw.english)) }
        guard first.bytes * 2 > day.bytes else { return listed(day.parts.prefix(3).map(words)) + "." }
        let start = (day.parts.count > 1 ? "Mostly " : "") + words(first)
        // The names of files are long, and say little.
        guard first.id == FileBlocks.apps else { return start + "." }
        let names = first.lines.map(\.name)
        return "\(start): \(listed(first.count > 3 ? names.prefix(2) + ["\(first.count - 2) others"] : names))."
    }

    /// `counted` holds the projects, the conversations and the tools: what is inside counts with them. `isWhole` once everything has been read.
    static func years(_ files: [FileItem], _ apps: [AppItem], _ things: [DevBlocks.Thing], counted: Set<String> = [], isWhole: Bool, home: URL, now: Date = .now, calendar own: Calendar = .current) -> [Block] {
        let calendar = english(own)
        var days: [Date: Day] = [:]
        func add(_ date: Date?, _ change: (inout Day) -> Void) { if let date, isReal(date, now) { change(&days[calendar.startOfDay(for: date), default: Day()]) } }
        var counted = Inside(counted, under: home)
        for file in files where !file.keepsGrowing && !counted.holds(file.path) { add(file.added) { $0.files.append(file) } }
        for app in apps { add(app.changed) { $0.apps.append(app) } }
        for thing in things { add(thing.added) { $0.things.append(thing) } }

        let limit = FileBlocks.limit(now)
        // A Mac set up from another one got most of what it has in one day, and next to nothing before it.
        let sizes = days.mapValues(\.bytes), total = sizes.values.reduce(0, +)
        let setUp = isWhole ? sizes.first { one in one.value * 2 > total && sizes.reduce(0) { $1.key < one.key ? $0 + $1.value : $0 } * 10 < total }?.key : nil

        func block(_ date: Date, _ day: Day) -> Block {
            let parts = (FileBlocks.tree(day.files, apps: day.apps, home: home, now: now).parts + DevBlocks.tree(day.things, .family).parts).sorted { ($0.bytes, $1.name) > ($1.bytes, $0.name) }, number = calendar.component(.day, from: date)
            let name = date == setUp ? "The day this Mac was set up" : "\(calendar.weekdaySymbols[calendar.component(.weekday, from: date) - 1]) \(number)"
            var block = Block(id: "\(number)", name: name, noun: "item", parts: told(parts, day, home: home, limit: limit))
            block.about = story(block)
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
        return Dictionary(grouping: days) { start(.year, $0.key) }.sorted { $0.key < $1.key }.map { date, days in
            let months = Dictionary(grouping: days) { start(.month, $0.key) }.sorted { $0.key < $1.key }
            var block = year(date, months.map { month($0.key, $0.value.sorted { $0.key < $1.key }) }, calendar)
            if let setUp, start(.year, setUp) == date { block.grid!.apart = ["\(calendar.component(.month, from: setUp))": sizes[setUp]!] }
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
