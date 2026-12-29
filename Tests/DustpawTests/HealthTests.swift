import Foundation
import Testing
@testable import Dustpaw

private func snapshot(_ score: Int, cpu: Double = 4, memory: Double = 50, pressure: String = "normal", disk: Double = 50, more: String = "") throws -> Snapshot {
    try Snapshot.decode(#"{"hardware":{"model":"Mac mini","cpu_model":"Apple M4"},"health_score":\#(score),"cpu":{"usage":\#(cpu),"load1":1.2,"logical_cpu":10},"memory":{"used":1,"total":2,"used_percent":\#(memory),"swap_used":0,"pressure":"\#(pressure)"},"disks":[{"used":1,"total":2,"used_percent":\#(disk),"external":false}]\#(more)}"#)
}

@Test func theLinesAddUpToTheScore() throws {
    // 2.1 points and 1.7: Mole says 96.
    let calm = try snapshot(96, memory: 73.02, disk: 82.23).losses
    #expect(calm.map(\.name) == ["Memory", "Disk"] && calm.map(\.points) == [2, 2])
    #expect(calm[1].value == "82% full" && calm.allSatisfy { $0.level == .warning })
    #expect(try snapshot(100).losses.isEmpty)

    let more = #","batteries":[{"percent":50,"status":"charging","time_left":"","capacity":76,"cycle_count":400,"health":"Good"}],"thermal":{"cpu_temp":75},"disk_io":{"read_rate":60,"write_rate":40},"uptime_seconds":800000,"top_processes":[{"pid":1,"name":"Encoder","cpu":300,"memory_bytes":1}]"#
    // 30 × 40 / 50 + (25 × 25 / 30 + 5) + 20 × 15 / 20 + 7.5 + 5 + 2 + 1
    let busy = try snapshot(19, cpu: 90, memory: 95, pressure: "warn", disk: 95, more: more).losses
    #expect(busy.map(\.name) == ["Memory", "Processor", "Disk", "Temperature", "Disk activity", "Battery", "Uptime"])
    #expect(busy.compactMap(\.points).reduce(0, +) == 81)
    #expect(busy.filter { $0.level == .critical }.map(\.name) == ["Memory", "Processor", "Disk"])
    #expect(busy[1].advice.contains("Encoder") && busy[6].value == "9 days since last restart")
}

@Test func aScoreCountedAnotherWayGivesNoPoints() throws {
    let other = try snapshot(70, disk: 85).losses
    #expect(other.map(\.name) == ["Disk"] && other[0].points == nil)
}

@Test func aFailingDiskComesFirst() throws {
    let line = #"{"hardware":{"model":"Mac mini","cpu_model":"Apple M4"},"health_score":44,"cpu":{"usage":3,"load1":1,"logical_cpu":8},"memory":{"used":1,"total":2,"used_percent":50,"swap_used":0,"pressure":"normal"},"disks":[{"used":1,"total":2,"used_percent":82,"external":false,"smart_status":"Failing"}]}"#
    let losses = try Snapshot.decode(line).losses
    #expect(losses[0].name == "Disk health" && losses.compactMap(\.points).reduce(0, +) == 56)
}
