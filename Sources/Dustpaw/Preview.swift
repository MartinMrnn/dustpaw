import Quartz
import QuickLookThumbnailing
import SwiftUI

/// What a file looks like: its first page, a frame of the film. macOS draws it, nothing is kept here.
struct FilePicture: View {
    let url: URL
    @State private var picture: NSImage?
    /// macOS has nothing to show: this is its icon.
    @State private var isPlain = false
    @State private var isHovered = false
    @State private var source = QuickLook.Source()
    @Environment(FilesModel.self) private var files
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private static let room = CGSize(width: 200, height: 132)

    var body: some View {
        let isElsewhere = url.isElsewhere
        ZStack {
            if let picture {
                Button { QuickLook.shared.toggle() } label: { look(picture).overlay(alignment: .bottomTrailing) { if isHovered, !isElsewhere { ExpandHint() } } }
                    .buttonStyle(.plain)
                    .onHover { isHovered = $0 }
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { source.frame = $0 }
                    .disabled(isElsewhere)
                    .help("Preview (Space)")
                    .accessibilityLabel("Preview \(url.lastPathComponent)")
                    .transition(.opacity)
            }
        }
        // Always the same height: from one line to the next, the buttons stay in place.
        .frame(maxWidth: .infinity, minHeight: Self.room.height, maxHeight: Self.room.height)
        .animation(reduceMotion ? nil : .easeOut(duration: 0.16), value: picture == nil)
        .onChange(of: url, initial: true) { source.url = url; source.missing = files.forgetMissing; QuickLook.shared.show(source) }
        .onDisappear { QuickLook.shared.leave(source) }
        .task(id: url) {
            let found = await url.picture(in: Self.room, scale: scale)
            guard !Task.isCancelled else { return }
            (picture, isPlain) = (found ?? NSWorkspace.shared.icon(forFile: url.path), found == nil)
            source.picture = picture
        }
    }

    @ViewBuilder private func look(_ picture: NSImage) -> some View {
        if isPlain {
            Image(nsImage: picture).resizable().frame(width: 96, height: 96)
        } else {
            Image(nsImage: picture).background(.white).clipShape(.rect(cornerRadius: 6))
                .overlay { RoundedRectangle(cornerRadius: 6).strokeBorder(Theme.text.opacity(0.16), lineWidth: 0.5) }
                .shadow(color: Theme.shadow.opacity(0.12), radius: 2, y: 1)
        }
    }
}
struct ExpandHint: View {
    var body: some View { IconView(.expand).frame(width: 24, height: 24).background(Theme.raised.opacity(0.92), in: .rect(cornerRadius: 7)).shadow(color: Theme.shadow.opacity(0.18), radius: 1.5, y: 1).padding(6) }
}

extension URL {
    /// Stayed in iCloud, or in another cloud: looking inside would download it. macOS draws pictures in a process of its own, where `stopDownloads` does nothing.
    var isElsewhere: Bool { var info = stat(); return lstat(path, &info) == 0 && info.st_flags & UInt32(SF_DATALESS) != 0 }

    /// Nil when macOS has nothing to show.
    func picture(in room: CGSize, scale: CGFloat) async -> NSImage? {
        guard !isElsewhere else { return nil }
        let request = QLThumbnailGenerator.Request(fileAt: self, size: room, scale: scale, representationTypes: .thumbnail)
        return await withTaskCancellationHandler { try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage } onCancel: { QLThumbnailGenerator.shared.cancel(request) }
    }
}

/// The big preview, the one the Finder opens with the space bar. It grows out of the small picture.
@MainActor
final class QuickLook: NSObject, @preconcurrency QLPreviewPanelDataSource, @preconcurrency QLPreviewPanelDelegate {
    static let shared = QuickLook()

    /// A small picture on screen.
    final class Source {
        var url: URL?
        var picture: NSImage?
        /// In the window, from its top left corner.
        var frame = CGRect.zero
        /// Called instead when the file is gone.
        var missing: () -> Void = {}
        /// In place of the preview of macOS, that shows Markdown as it is typed.
        var open: (() -> Void)?
    }
    private var source: Source?
    private var file: URL? { source?.url.flatMap { $0.isElsewhere ? nil : $0 } }
    private var isOpen: Bool { QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible }

    /// An open preview follows the chosen line.
    func show(_ new: Source) {
        source = new
        if isOpen { QLPreviewPanel.shared().reloadData() }
    }
    func leave(_ old: Source) {
        // Not at once: the next line may be about to take its place.
        Task { if source === old { source = nil; close() } }
    }
    func close() { if isOpen { QLPreviewPanel.shared().orderOut(nil) } }

    /// False when there is nothing to open: the key is then left alone.
    @discardableResult func toggle() -> Bool {
        if let open = source?.open { open(); return true }
        guard let source, let file, let panel = QLPreviewPanel.shared() else { return false }
        if panel.isVisible { panel.orderOut(nil) }
        else if !file.isThere { source.missing() }
        else {
            panel.delegate = self
            panel.dataSource = self
            panel.makeKeyAndOrderFront(nil)
        }
        return true
    }

    func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int { file == nil ? 0 : 1 }
    func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! { file as NSURL? }

    /// ↑ and ↓ belong to the list underneath.
    func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown, [125, 126].contains(event.keyCode), let window = NSApp.mainWindow else { return false }
        window.sendEvent(event)
        return true
    }

    /// Without a place to grow from, macOS fades it in.
    func previewPanel(_ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: (any QLPreviewItem)!) -> NSRect {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, let source, let window = NSApp.mainWindow, let content = window.contentView else { return .zero }
        return window.convertToScreen(NSRect(x: source.frame.minX, y: content.bounds.height - source.frame.maxY, width: source.frame.width, height: source.frame.height))
    }
    func previewPanel(_ panel: QLPreviewPanel!, transitionImageFor item: (any QLPreviewItem)!, contentRect: UnsafeMutablePointer<NSRect>!) -> Any! { source?.picture }
}
