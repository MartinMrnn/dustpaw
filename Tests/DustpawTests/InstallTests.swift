import Foundation
import Testing
@testable import Dustpaw

/// Runs the real install.sh in a home of its own, on a Mac without Homebrew, with a `curl` that hands over local files.
@Test func installsWithoutHomebrew() async throws {
    let home = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString), tools = home.appending(path: "tools")
    defer { try? FileManager.default.removeItem(at: home) }
    let app = home.appending(path: "Applications/Dustpaw.app"), mole = home.appending(path: "mole.txt"), zip = home.appending(path: "served.zip")
    func write(_ name: String, _ text: String) throws {
        try "#!/bin/bash\n\(text)\n".write(to: tools.appending(path: name), atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: tools.appending(path: name).path)
    }
    func install() async throws {
        let script = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appending(path: "../../install.sh").standardized.path
        let hidden = #"(version 1)(allow default)(deny file-read* (subpath "/opt/homebrew") (subpath "/usr/local"))"#
        for try await _ in Mole.lines(["-p", hidden, "/bin/bash", script], executable: "/usr/bin/sandbox-exec", adding: ["HOME": home.path, "PATH": "\(tools.path):/usr/bin:/bin:/usr/sbin:/sbin"]) {}
    }
    func serve(_ version: String) async throws {
        let made = home.appending(path: "made/Dustpaw.app"), contents = made.appending(path: "Contents")
        try? FileManager.default.removeItem(at: made)
        try FileManager.default.createDirectory(at: contents.appending(path: "MacOS"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: "/usr/bin/true", toPath: contents.appending(path: "MacOS/Dustpaw").path)
        let info = ["CFBundleExecutable": "Dustpaw", "CFBundleIdentifier": "test.dustpaw", "CFBundlePackageType": "APPL", "CFBundleShortVersionString": version]
        try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: contents.appending(path: "Info.plist"))
        _ = try await Mole.output(["--force", "--sign", "-", made.path], executable: "/usr/bin/codesign")
        _ = try await Mole.output(["-c", "-k", "--keepParent", made.path, zip.path], executable: "/usr/bin/ditto")
    }
    func version() -> String? { NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))?["CFBundleShortVersionString"] as? String }

    try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
    // The checks of GitHub run on an Intel machine.
    try write("sysctl", "echo 1")
    try write("curl", """
    while [ $# -gt 0 ]; do case "$1" in -o) out=$2; shift;; http*) url=$1;; esac; shift; done
    case "$url" in
      */MartinMrnn/dustpaw/releases/latest/download/Dustpaw.zip) cp "$HOME/served.zip" "$out" 2>/dev/null || exit 22;;
      */tw93/mole/*/install.sh) echo 'echo "$@" >> "$HOME/mole.txt"; [ -d "$2" ]' > "$out";;
      *) exit 6;;
    esac
    """)

    // A release without its file: nothing is put anywhere.
    await #expect(throws: Mole.Failure.self) { try await install() }
    #expect(version() == nil && !mole.isThere)

    try await serve("1.0")
    try await install()
    #expect(version() == "1.0")
    #expect(try String(contentsOf: mole, encoding: .utf8) == "--prefix \(home.path)/.local/bin\n")

    // The same line updates both.
    try await serve("2.0")
    try await install()
    #expect(version() == "2.0")
    #expect(try String(contentsOf: mole, encoding: .utf8).split(separator: "\n").count == 2)

    // A damaged download leaves the one that works.
    try Data("not a zip".utf8).write(to: zip)
    await #expect(throws: Mole.Failure.self) { try await install() }
    #expect(version() == "2.0")

    // The new one cannot take its place: the old one is put back.
    try await serve("3.0")
    try write("mv", #"case "$1" in */Dustpaw.app) [ "$1" = "$HOME/Applications/Dustpaw.app" ] || exit 1;; esac; exec /bin/mv "$@""#)
    await #expect(throws: Mole.Failure.self) { try await install() }
    #expect(version() == "2.0")
}
