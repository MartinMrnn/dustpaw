import Foundation
import Testing
@testable import Dustpaw

@Test func aPictureIsMadeOnlyWhenThereIsSomethingToShow() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "preview-\(UUID())")
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: folder) }
    let text = folder.appending(path: "notes.txt"), model = folder.appending(path: "model.gguf"), room = CGSize(width: 200, height: 132)
    try "Hello".write(to: text, atomically: true, encoding: .utf8)
    try Data(count: 2_000_000).write(to: model)

    let picture = try #require(await text.picture(in: room, scale: 2))
    #expect(picture.size.width <= room.width && picture.size.height <= room.height)
    for nothing in [model, folder, folder.appending(path: "gone.png")] { #expect(await nothing.picture(in: room, scale: 2) == nil) }
    #expect(!text.isElsewhere)
}

@MainActor @Test func spaceIsLeftAloneWhenNoPictureIsShown() { #expect(!QuickLook.shared.toggle()) }
