import SwiftUI

/// Hairline Icons, https://github.com/Hairline-UI/hairline-icons at 7f5f6df.
///
/// MIT License
///
/// Copyright (c) 2026 Hairline UI
///
/// Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:
///
/// The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.
///
/// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
enum Icon: String, CaseIterable {
    /// Sidebar, 20 pt.
    case gauge, appWindow = "app-window", hardDriveMenu = "hard-drive-menu", clock, copy, brush, brushSolid = "brush-solid", sliders, history, messages, folderGit = "folder-git", terminalMenu = "terminal-menu"
    /// Blocks, 20 pt. Drawn for Dustpaw in the same style, but for the folder.
    case folder, video, document, photo, music, globe, dots, toolbox, plug, person, box, calendar, map, code
    /// Everywhere else, 16 pt.
    case refresh, settings, panelTop = "panel-top", cpu, memoryStick = "memory-stick", hardDrive = "hard-drive", wifi, batteryLow = "battery-low", batteryMedium = "battery-medium", batteryFull = "battery-full", batteryCharging = "battery-charging", activity, search, check, chevronRight = "chevron-right", arrowDown = "arrow-down", arrowUp = "arrow-up", warningSolid = "warning-solid", circleCheckSolid = "circle-check-solid", circleXSolid = "circle-x-solid", circleMinusSolid = "circle-minus-solid", lockSolid = "lock-solid", handSolid = "hand-solid", sparklesSolid = "sparkles-solid", externalLink = "external-link", folderOpen = "folder-open", trash, expand, layoutDashboard = "layout-dashboard", minus, thermometer, circuitBoard = "circuit-board", layers, arrowDownUp = "arrow-down-up", bluetooth, timer, brushCard = "brush-card", pieChart = "pie-chart", package, cake, info, question, terminal, gaugeCard = "gauge-card", database, cable, laptop
    /// Settings, 16 pt. Drawn for Dustpaw too.
    case list, star, eyeOff = "eye-off", phone, call, tv, gamepad, broadcast, cloud, cup
    /// The menu bar, 16 pt. Drawn for Dustpaw too.
    case mouse, keyboard, headphones, copySmall = "copy-small", wipe, moon

    /// Each one is drawn for a single size: shown at another one, it would blur.
    var size: Double { [.gauge, .appWindow, .hardDriveMenu, .clock, .copy, .brush, .brushSolid, .sliders, .history, .messages, .folderGit, .terminalMenu, .folder, .video, .document, .photo, .music, .globe, .dots, .toolbox, .plug, .person, .box, .calendar, .map, .code].contains(self) ? 20 : 16 }

    @MainActor var image: NSImage {
        if let image = Self.images[self] { return image }
        let new = draw()
        Self.images[self] = new
        return new
    }
    /// Only the ones that were shown: the menu bar needs ten of them.
    @MainActor private static var images: [Icon: NSImage] = [:]

    /// macOS draws SVG masks at 1x. So: the masked shape, minus what its mask hides, then the rest on top.
    private func draw() -> NSImage {
        let art = Self.art[self]!
        let image: NSImage
        if let mask = art.firstMatch(of: /<mask[^>]*><rect[^>]*\/>(.*?)<\/mask><g mask="[^"]*">(.*?)<\/g>/) {
            let shape = layer(mask.2), holes = layer("<g stroke=\"none\">\(mask.1)</g>"), rest = layer(art.replacing(mask.0, with: ""))
            image = NSImage(size: shape.size, flipped: false) {
                shape.draw(in: $0)
                holes.draw(in: $0, from: .zero, operation: .destinationOut, fraction: 1)
                rest.draw(in: $0)
                return true
            }
        } else {
            image = layer(art)
        }
        // Takes the colour of the text around it.
        image.isTemplate = true
        return image
    }
    private func layer(_ content: some StringProtocol) -> NSImage {
        let n = Int(size)
        return NSImage(data: Data("<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 \(n) \(n)\" width=\"\(n)\" height=\"\(n)\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"\(n == 20 ? 1.75 : 1.5)\" stroke-linecap=\"round\" stroke-linejoin=\"round\">\(content)</svg>".utf8))!
    }

    private static let art: [Icon: String] = [
        .folder: ##"<path d="M2 11.10 L2 6.75 C2 4.40 2.37 4 4.66 4 L6.01 4 C7.14 4 7.46 4.14 8.26 5 L8.26 5 C9.06 5.85 9.38 6 10.51 6 L13.6 6 C17.37 6 18 6.58 18 10.12 L18 11.10 C18 15.30 17.29 16 13.04 16 L6.96 16 C2.70 16 2 15.30 2 11.10 Z"/>"##,
        .video: ##"<rect x="2.5" y="4" width="15" height="12" rx="3"/><path d="M8.4 7.6v4.8l4-2.4z"/>"##,
        .document: ##"<path d="M6 2.5 H11.5 L16 7 V15 A2.5 2.5 0 0 1 13.5 17.5 H6.5 A2.5 2.5 0 0 1 4 15 V4.5 A2 2 0 0 1 6 2.5 Z"/><path d="M7.5 10.5 H12.5"/><path d="M7.5 13.5 H10.5"/>"##,
        .photo: ##"<rect x="2.5" y="4" width="15" height="12" rx="3"/><circle cx="7" cy="8.2" r="1.3"/><path d="M3.5 14.2l4-3.6 3 2.6 2.6-2.2 3.6 3"/>"##,
        .music: ##"<circle cx="6" cy="14.5" r="2.3"/><circle cx="14.2" cy="12.7" r="2.3"/><path d="M8.3 14.5V5.2l8.2-1.8v9.3"/>"##,
        .globe: ##"<circle cx="10" cy="10" r="7.5"/><path d="M2.5 10 H17.5 M10 2.5 C5.8 6.6 5.8 13.4 10 17.5 C14.2 13.4 14.2 6.6 10 2.5"/>"##,
        .dots: ##"<g fill="currentColor" stroke="none"><circle cx="4.5" cy="10" r="1.6"/><circle cx="10" cy="10" r="1.6"/><circle cx="15.5" cy="10" r="1.6"/></g>"##,
        .toolbox: ##"<path d="M4.5 6 H15.5 A2.5 2.5 0 0 1 18 8.5 V14 A2.5 2.5 0 0 1 15.5 16.5 H4.5 A2.5 2.5 0 0 1 2 14 V8.5 A2.5 2.5 0 0 1 4.5 6 Z"/><path d="M7 6 V5 A1.5 1.5 0 0 1 8.5 3.5 H11.5 A1.5 1.5 0 0 1 13 5 V6"/><path d="M2 10.5 H18"/><path d="M7 9 V12"/><path d="M13 9 V12"/>"##,
        .plug: ##"<path d="M7 2.5 V6.5"/><path d="M13 2.5 V6.5"/><path d="M4.5 6.5 H15.5 V9.5 A5.5 5.5 0 0 1 4.5 9.5 Z"/><path d="M10 15 V17.5"/>"##,
        .calendar: ##"<rect x="3" y="4" width="14" height="13" rx="3"/><path d="M3 8.2h14M7 2.5v3M13 2.5v3"/>"##,
        .map: ##"<path d="M3 5.2l4.7-1.9 4.6 1.9L17 3.3v11.5l-4.7 1.9-4.6-1.9L3 16.7zM7.7 3.3v11.5M12.3 5.2v11.5"/>"##,
        .code: ##"<path d="M6.4 5.6L2 10l4.4 4.4M13.6 5.6L18 10l-4.4 4.4M11.6 3.6L8.4 16.4"/>"##,
        .box: ##"<path d="M10 2.4l6.6 3.7v7.8L10 17.6l-6.6-3.7V6.1z"/><path d="M3.6 6.2L10 9.8l6.4-3.6M10 9.8v7.6"/>"##,
        .person: ##"<circle cx="10" cy="7" r="3.2"/><path d="M4 16.5c.8-3 3-4.4 6-4.4s5.2 1.4 6 4.4"/>"##,
        .refresh: ##"<path d="M13.4 7.6 A5.4 5.4 0 1 1 11.7 4.1 L13.3 5.6"/><path d="M13.5 2.6 V5.7 H10.4"/>"##,
        .messages: ##"<mask id="m0" maskUnits="userSpaceOnUse" x="0" y="0" width="20" height="20" stroke="none"><rect width="20" height="20" fill="#fff"/><path d="M10.8 7 L13.04 7 C17.29 7 18 7.79 18 12.15 L18 15.84 A1.03 1.03 0 0 1 16.26 16.6 L14.99 15.42 A1.6 1.6 0 0 0 13.90 15 L10.66 15 C7.34 15 6.8 14.48 6.8 11.37 L6.8 11.25 C6.8 7.64 7.36 7 10.8 7 Z" fill="#000" stroke="#000" stroke-width="4.75" stroke-linejoin="round"/></mask><g mask="url(#m0)"><path d="M6.96 2 L9.2 2 C12.63 2 13.2 2.53 13.2 5.75 L13.2 5.87 C13.2 9.38 12.65 10 9.33 10 L6.09 10 A1.6 1.6 0 0 0 5.00 10.39 L3.73 11.5 A1.03 1.03 0 0 1 2 10.78 L2 6.65 C2 2.66 2.70 2 6.96 2 Z"/></g><path d="M10.8 7 L13.04 7 C17.29 7 18 7.79 18 12.15 L18 15.84 A1.03 1.03 0 0 1 16.26 16.6 L14.99 15.42 A1.6 1.6 0 0 0 13.90 15 L10.66 15 C7.34 15 6.8 14.48 6.8 11.37 L6.8 11.25 C6.8 7.64 7.36 7 10.8 7 Z"/>"##,
        .folderGit: ##"<path d="M2 11.10 L2 6.75 C2 4.40 2.37 4 4.66 4 L6.01 4 C7.14 4 7.46 4.14 8.26 5 L8.26 5 C9.06 5.85 9.38 6 10.51 6 L13.6 6 C17.37 6 18 6.58 18 10.12 L18 11.10 C18 15.30 17.29 16 13.04 16 L6.96 16 C2.70 16 2 15.30 2 11.10 Z"/><path d="M5.73 11 L8.13 11 M11.86 11 L14.26 11"/><circle cx="10" cy="11" r="1.86"/>"##,
        .terminalMenu: ##"<path d="M7.78 3 L12.21 3 C17.17 3 18 3.81 18 8.74 L18 11.02 C18 16.14 17.17 17 12.21 17 L7.78 17 C2.82 17 2 16.14 2 11.02 L2 8.74 C2 3.81 2.82 3 7.78 3 Z"/><path d="M6 7.76 L7.32 8.92 C7.89 9.43 7.89 10.32 7.32 10.83 L6 12"/><path d="M10.53 12 L13.73 12"/>"##,
        .gauge: ##"<path d="M2.93 15.79 A8.00 8.00 0 1 1 17.06 15.79"/><path d="M10 11.93 L13.31 8.62"/>"##,
        .brush: ##"<path d="M8.42 11.31 C6.31 10.78 4.57 12 4.05 14.05 C3.73 15.36 3 16.52 2.10 17.21 C4.84 17.79 7.78 16.94 9.31 15.36 C10.47 14.21 10.63 12.47 9.73 11.57 Z"/><path d="M8.42 11.31 L15.52 3.15 A1.52 1.52 0 0 1 17.68 5.31 L9.73 11.57"/>"##,
        .brushSolid: ##"<path d="M8.42 11.31 C6.31 10.78 4.57 12 4.05 14.05 C3.73 15.36 3 16.52 2.10 17.21 C4.84 17.79 7.78 16.94 9.31 15.36 C10.47 14.21 10.63 12.47 9.73 11.57 Z" fill="currentColor"/><path d="M8.42 11.31 L15.52 3.15 A1.52 1.52 0 0 1 17.68 5.31 L9.73 11.57 Z" fill="currentColor"/>"##,
        .sliders: ##"<mask id="m0" maskUnits="userSpaceOnUse" x="0" y="0" width="20" height="20" stroke="none"><rect width="20" height="20" fill="#fff"/><circle cx="13" cy="4" r="3.25" fill="#000"/><circle cx="7" cy="10" r="3.25" fill="#000"/><circle cx="12" cy="16" r="3.25" fill="#000"/></mask><g mask="url(#m0)"><path d="M3 4 L17 4 M3 10 L17 10 M3 16 L17 16"/></g><circle cx="13" cy="4" r="2" fill="currentColor" stroke="none"/><circle cx="7" cy="10" r="2" fill="currentColor" stroke="none"/><circle cx="12" cy="16" r="2" fill="currentColor" stroke="none"/>"##,
        .history: ##"<path d="M2 10.42 A7.98 7.98 0 1 0 10 2.44 A8.66 8.66 0 0 0 4 5.00 L2.60 6.39 M2 2.44 L2 4.94 C2 6.08 2.92 7 4.05 7 L6.57 7"/><path d="M10 6.71 L10 9.1 C10 9.91 10.44 10.66 11.15 11.06 L12.56 11.84"/>"##,
        .settings: ##"<path d="M6.58 2.55 L6.65 1.97 A0.79 0.79 0 0 1 7.40 1.25 L8.59 1.25 A0.79 0.79 0 0 1 9.34 1.97 L9.41 2.55 A0.79 0.79 0 0 0 9.79 3.16 L10.95 3.90 A0.79 0.79 0 0 0 11.63 3.94 L12.13 3.71 A0.79 0.79 0 0 1 13.10 4.06 L13.72 5.18 A0.79 0.79 0 0 1 13.51 6.25 L13.06 6.60 A0.79 0.79 0 0 0 12.75 7.26 L12.75 8.73 A0.79 0.79 0 0 0 13.06 9.39 L13.51 9.74 A0.79 0.79 0 0 1 13.72 10.81 L13.10 11.93 A0.79 0.79 0 0 1 12.13 12.28 L11.63 12.05 A0.79 0.79 0 0 0 10.95 12.09 L9.79 12.83 A0.79 0.79 0 0 0 9.41 13.44 L9.34 14.02 A0.79 0.79 0 0 1 8.59 14.75 L7.40 14.75 A0.79 0.79 0 0 1 6.65 14.02 L6.58 13.44 A0.79 0.79 0 0 0 6.21 12.83 L5.04 12.09 A0.79 0.79 0 0 0 4.36 12.05 L3.86 12.28 A0.79 0.79 0 0 1 2.89 11.93 L2.27 10.81 A0.79 0.79 0 0 1 2.48 9.74 L2.93 9.39 A0.79 0.79 0 0 0 3.25 8.73 L3.25 7.26 A0.79 0.79 0 0 0 2.93 6.60 L2.48 6.25 A0.79 0.79 0 0 1 2.27 5.18 L2.89 4.06 A0.79 0.79 0 0 1 3.86 3.71 L4.36 3.94 A0.79 0.79 0 0 0 5.04 3.90 L6.21 3.16 A0.79 0.79 0 0 0 6.58 2.55 Z"/><circle cx="8" cy="8" r="2.21"/>"##,
        .panelTop: ##"<path d="M4.25 2.75 L11.75 2.75 A2.50 2.50 0 0 1 14.25 5.15 L14.25 10.81 A2.50 2.50 0 0 1 11.75 13.25 L4.25 13.25 A2.50 2.50 0 0 1 1.75 10.81 L1.75 5.15 A2.50 2.50 0 0 1 4.25 2.75 Z"/><path d="M5.08 5.75 L10.91 5.75"/>"##,
        .cpu: ##"<path d="M6.91 3.75 L9.08 3.75 C11.81 3.75 12.25 4.18 12.25 6.91 L12.25 9.08 C12.25 11.81 11.81 12.25 9.08 12.25 L6.91 12.25 C4.18 12.25 3.75 11.81 3.75 9.08 L3.75 6.91 C3.75 4.18 4.18 3.75 6.91 3.75 Z"/><path d="M6.25 1.75 L6.25 3.75 M9.75 1.75 L9.75 3.75 M6.25 12.25 L6.25 14.25 M9.75 12.25 L9.75 14.25 M1.75 6.25 L3.75 6.25 M1.75 9.75 L3.75 9.75 M12.25 6.25 L14.25 6.25 M12.25 9.75 L14.25 9.75"/><path d="M8 6.07 L8 6.07 C9.69 6.07 9.92 6.31 9.92 8 L9.92 8 C9.92 9.69 9.69 9.92 8 9.92 L8 9.92 C6.31 9.92 6.07 9.69 6.07 8 L6.07 8 C6.07 6.31 6.31 6.07 8 6.07 Z"/>"##,
        .memoryStick: ##"<path d="M3.41 4.25 L12.91 4.25 A1.6 1.6 0 0 1 14.25 5.85 L14.25 9.15 A1.6 1.6 0 0 1 12.91 10.75 L3.41 10.75 A1.6 1.6 0 0 1 1.75 9.15 L1.75 5.85 A1.6 1.6 0 0 1 3.41 4.25 Z"/><path d="M4.91 6.25 L6.41 6.25 A0.6 0.6 0 0 1 7.25 6.82 L7.25 8.17 A0.6 0.6 0 0 1 6.41 8.75 L4.91 8.75 A0.6 0.6 0 0 1 4.25 8.17 L4.25 6.82 A0.6 0.6 0 0 1 4.91 6.25 Z" fill="currentColor" stroke="none"/><path d="M10.08 6.25 L11.58 6.25 A0.6 0.6 0 0 1 12.25 6.82 L12.25 8.17 A0.6 0.6 0 0 1 11.58 8.75 L10.08 8.75 A0.6 0.6 0 0 1 9.25 8.17 L9.25 6.82 A0.6 0.6 0 0 1 10.08 6.25 Z" fill="currentColor" stroke="none"/><path d="M4.75 10.75 L4.75 12.95 M6.75 10.75 L6.75 12.95 M9.75 10.75 L9.75 12.95 M11.75 10.75 L11.75 12.95"/>"##,
        .hardDrive: ##"<path d="M5.54 2.75 L10.45 2.75 C11.46 2.75 11.70 2.90 12.14 3.82 L14.13 7.99 A1.23 1.23 0 0 1 14.25 8.51 L14.25 10.5 C14.25 12.43 13.92 12.75 11.93 12.75 L4.06 12.75 C2.07 12.75 1.75 12.43 1.75 10.5 L1.75 8.51 A1.23 1.23 0 0 1 1.86 7.99 L3.86 3.82 C4.29 2.90 4.53 2.75 5.54 2.75 Z"/><path d="M1.75 8.25 L14.25 8.25"/><circle cx="4.57" cy="10.59" r="1" fill="currentColor" stroke="none"/>"##,
        .phone: ##"<rect x="4.25" y="1.75" width="7.5" height="12.5" rx="1.75"/><path d="M7.25 12.25 H8.75"/>"##,
        .wifi: ##"<path d="M1.6 6.43 A9.95 9.95 0 0 1 14.4 6.43 M3.68 8.91 A6.71 6.71 0 0 1 12.31 8.91 M5.77 11.41 A3.46 3.46 0 0 1 10.22 11.41"/><circle cx="8" cy="14.06" r="1.08" fill="currentColor" stroke="none"/>"##,
        .batteryLow: ##"<path d="M5.61 4.25 L8.76 4.25 C11.75 4.25 12.25 4.69 12.25 7.69 L12.25 8.30 C12.25 11.31 11.75 11.75 8.76 11.75 L5.61 11.75 C2.31 11.75 1.75 11.31 1.75 8.30 L1.75 7.69 C1.75 4.69 2.31 4.25 5.61 4.25 Z"/><path d="M12.25 6.25 L12.97 6.25 A1.34 1.34 0 0 1 14.25 7.78 L14.25 8.21 A1.34 1.34 0 0 1 12.97 9.75 L12.25 9.75"/><path d="M4.75 7.01 L4.75 8.98"/>"##,
        .batteryMedium: ##"<path d="M5.63 4.25 L8.80 4.25 C11.76 4.25 12.25 4.69 12.25 7.69 L12.25 8.30 C12.25 11.31 11.76 11.75 8.80 11.75 L5.63 11.75 C2.31 11.75 1.75 11.31 1.75 8.30 L1.75 7.69 C1.75 4.69 2.31 4.25 5.63 4.25 Z"/><path d="M12.25 6.25 L12.97 6.25 A1.34 1.34 0 0 1 14.25 7.78 L14.25 8.21 A1.34 1.34 0 0 1 12.97 9.75 L12.25 9.75"/><path d="M4.75 7.01 L4.75 8.98 M7.25 7.01 L7.25 8.98"/>"##,
        .batteryFull: ##"<path d="M5.63 4.25 L8.86 4.25 C11.77 4.25 12.25 4.69 12.25 7.69 L12.25 8.30 C12.25 11.31 11.77 11.75 8.86 11.75 L5.63 11.75 C2.31 11.75 1.75 11.31 1.75 8.30 L1.75 7.69 C1.75 4.69 2.31 4.25 5.63 4.25 Z"/><path d="M12.25 6.25 L12.97 6.25 A1.34 1.34 0 0 1 14.25 7.78 L14.25 8.21 A1.34 1.34 0 0 1 12.97 9.75 L12.25 9.75"/><path d="M4.75 7.01 L4.75 8.98 M7.25 7.01 L7.25 8.98 M9.75 7.01 L9.75 8.98"/>"##,
        .batteryCharging: ##"<path d="M5.03 3.75 L8.46 3.75 C11.71 3.75 12.25 4.3 12.25 7.72 L12.25 8.26 C12.25 11.2 11.71 11.75 8.46 11.75 L5.03 11.75 C1.78 11.75 1.25 11.2 1.25 8.26 L1.25 7.72 C1.25 4.3 1.78 3.75 5.03 3.75 Z"/><path d="M12.25 6.25 L12.97 6.25 A1.4 1.4 0 0 1 14.25 7.80 L14.25 8.19 A1.4 1.4 0 0 1 12.97 9.25 L12.25 9.25"/><path d="M6.72 6.49 L5.64 7.71 A0.32 0.32 0 0 0 5.88 8.25 L6.52 8.25 A0.16 0.16 0 0 1 6.67 8.40 L6.42 8.92 A0.21 0.21 0 0 0 6.77 9.08 L7.85 8.27 A0.32 0.32 0 0 0 7.61 7.75 L6.98 7.75 A0.16 0.16 0 0 1 6.82 7.51 L7.07 6.73 A0.21 0.21 0 0 0 6.72 6.49 Z" fill="currentColor" stroke="none"/>"##,
        .activity: ##"<path d="M1.76 8.25 L4.25 8.25 L6.12 3.67 L9.87 12.82 L11.74 8.25 L14.24 8.25"/>"##,
        .search: ##"<circle cx="6.87" cy="6.87" r="5.61"/><path d="M11.14 11.14 L14.06 14.06"/>"##,
        .call: ##"<rect x="1.75" y="4.25" width="8.5" height="7.5" rx="1.75"/><path d="M10.25 7.25 L14.25 5 L14.25 11 L10.25 8.75"/>"##,
        .tv: ##"<rect x="1.75" y="2.75" width="12.5" height="8.5" rx="1.75"/><path d="M5.75 14 H10.25"/>"##,
        .gamepad: ##"<path d="M5 4.25 L11 4.25 A3.25 3.25 0 0 1 14.25 7.5 L14.25 10.1 A1.65 1.65 0 0 1 11.45 11.25 L10.25 10.25 L5.75 10.25 L4.55 11.25 A1.65 1.65 0 0 1 1.75 10.1 L1.75 7.5 A3.25 3.25 0 0 1 5 4.25 Z"/><path d="M4.5 7.25 H6.5 M5.5 6.25 V8.25 M10.5 7.25 H10.51"/>"##,
        .broadcast: ##"<path d="M8 8 H8.01 M5.5 10.5 A3.54 3.54 0 0 1 5.5 5.5 M10.5 5.5 A3.54 3.54 0 0 1 10.5 10.5 M3.4 12.6 A6.5 6.5 0 0 1 3.4 3.4 M12.6 3.4 A6.5 6.5 0 0 1 12.6 12.6"/>"##,
        .cloud: ##"<path d="M4.75 12.25 A3 3 0 0 1 4.6 6.26 A3.75 3.75 0 0 1 11.7 6.9 A2.7 2.7 0 0 1 11.5 12.25 Z"/>"##,
        .cup: ##"<path d="M2.75 6.25 H11.25 V9.75 A3.5 3.5 0 0 1 7.75 13.25 H6.25 A3.5 3.5 0 0 1 2.75 9.75 Z"/><path d="M11.25 7.25 H12 A1.9 1.9 0 0 1 12 11.05 H11.05"/><path d="M5.5 2 V3.75 M8.5 2 V3.75"/>"##,
        .mouse: ##"<rect x="4.25" y="1.75" width="7.5" height="12.5" rx="3.75"/><path d="M8 4.5 V6.25"/>"##,
        .keyboard: ##"<rect x="1.25" y="3.75" width="13.5" height="8.5" rx="2"/><path d="M4 6.5 H4.01 M6.7 6.5 H6.71 M9.3 6.5 H9.31 M12 6.5 H12.01 M5 9.5 H11"/>"##,
        .headphones: ##"<path d="M2.5 10.5 V8 A5.5 5.5 0 0 1 13.5 8 V10.5"/><rect x="1.75" y="9" width="3" height="4.5" rx="1.25"/><rect x="11.25" y="9" width="3" height="4.5" rx="1.25"/>"##,
        .copySmall: ##"<rect x="5.75" y="5.75" width="8" height="8" rx="2"/><path d="M10.25 3.35 A1.6 1.6 0 0 0 8.65 2.25 H4.25 A2 2 0 0 0 2.25 4.25 V8.65 A1.6 1.6 0 0 0 3.35 10.25"/>"##,
        .wipe: ##"<path d="M5.6 13.75 H4.6 A1.85 1.85 0 0 1 2.75 11.9 V4.1 A1.85 1.85 0 0 1 4.6 2.25 H11.4 A1.85 1.85 0 0 1 13.25 4.1 V5.5"/><path d="M8.2 13.75 L13.6 8.35 M11.4 13.75 L13.6 11.55 M6.2 10.6 L10.4 6.4"/>"##,
        .moon: ##"<path d="M13.25 9.6 A5.75 5.75 0 1 1 6.4 2.75 A4.6 4.6 0 0 0 13.25 9.6 Z"/>"##,
        .check: ##"<path d="M2.8 8.41 L4.95 10.56 C5.60 11.21 6.65 11.21 7.30 10.56 L13.2 4.67"/>"##,
        .chevronRight: ##"<path d="M6.12 4.25 L8.69 6.82 C9.34 7.47 9.34 8.52 8.69 9.17 L6.12 11.74"/>"##,
        .arrowDown: ##"<path d="M8.25 3.10 L8.25 12.21 M3.76 8.40 L7.09 11.73 C7.73 12.37 8.76 12.37 9.40 11.73 L12.73 8.40"/>"##,
        .arrowUp: ##"<path d="M8.25 12.89 L8.25 3.78 M3.76 7.59 L7.09 4.26 C7.73 3.62 8.76 3.62 9.40 4.26 L12.73 7.59"/>"##,
        .warningSolid: ##"<mask id="m0" maskUnits="userSpaceOnUse" x="0" y="0" width="16" height="16" stroke="none"><rect width="16" height="16" fill="#fff"/><path d="M8.25 6.22 L8.25 9.10" stroke="#000" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" fill="none"/><circle cx="8.25" cy="11.31" r="1" fill="#000"/></mask><g mask="url(#m0)"><path d="M10.92 6.46 L11.86 8.09 C14.65 12.94 14.18 13.75 8.59 13.75 L7.90 13.75 C2.31 13.75 1.85 12.94 4.63 8.09 L5.57 6.46 C7.87 2.46 8.63 2.46 10.92 6.46 Z" fill="currentColor"/></g>"##,
        .circleCheckSolid: ##"<mask id="m0" maskUnits="userSpaceOnUse" x="0" y="0" width="16" height="16" stroke="none"><rect width="16" height="16" fill="#fff"/><path d="M5.35 8.22 L6.32 9.19 C6.76 9.63 7.47 9.63 7.91 9.19 L10.64 6.45" stroke="#000" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" fill="none"/></mask><g mask="url(#m0)"><path d="M1.6 8 A6.4 6.4 0 1 0 14.4 8 A6.4 6.4 0 1 0 1.6 8 Z" fill="currentColor"/></g>"##,
        .circleXSolid: ##"<mask id="m0" maskUnits="userSpaceOnUse" x="0" y="0" width="16" height="16" stroke="none"><rect width="16" height="16" fill="#fff"/><path d="M5.79 5.79 L10.20 10.20 M10.20 5.79 L5.79 10.20" stroke="#000" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" fill="none"/></mask><g mask="url(#m0)"><path d="M1.6 8 A6.4 6.4 0 1 0 14.4 8 A6.4 6.4 0 1 0 1.6 8 Z" fill="currentColor"/></g>"##,
        .circleMinusSolid: ##"<mask id="m0" maskUnits="userSpaceOnUse" x="0" y="0" width="16" height="16" stroke="none"><rect width="16" height="16" fill="#fff"/><path d="M5.13 8.25 L10.86 8.25" stroke="#000" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" fill="none"/></mask><g mask="url(#m0)"><path d="M1.6 8.25 A6.4 6.4 0 1 0 14.4 8.25 A6.4 6.4 0 1 0 1.6 8.25 Z" fill="currentColor"/></g>"##,
        .lockSolid: ##"<path d="M4.75 7.25 L4.75 5.42 A3.19 3.19 0 0 1 11.25 5.42 L11.25 7.25"/><mask id="m0" maskUnits="userSpaceOnUse" x="0" y="0" width="16" height="16" stroke="none"><rect width="16" height="16" fill="#fff"/><path d="M8.25 9.87 L8.25 11.62" stroke="#000" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round" fill="none"/></mask><g mask="url(#m0)"><path d="M5.25 7.25 L10.82 7.25 C13.92 7.25 14.44 7.74 14.44 10.75 L14.44 10.75 C14.44 13.75 13.92 14.25 10.82 14.25 L5.25 14.25 C2.07 14.25 1.55 13.75 1.55 10.75 L1.55 10.75 C1.55 7.74 2.07 7.25 5.25 7.25 Z" fill="currentColor"/></g>"##,
        .handSolid: ##"<path d="M4.25 9.35 L4.25 4.95 A1.25 1.25 0 0 1 6.75 4.95 L6.75 7.04 M6.75 6.62 L6.75 3.06 A1.25 1.25 0 0 1 9.25 3.06 L9.25 6.62 M9.25 6.41 L9.25 3.69 A1.25 1.25 0 0 1 11.75 3.69 L11.75 7.04 M11.75 5.57 A1.25 1.25 0 0 1 14.25 5.57 L14.25 8.72 A5.02 5.02 0 0 1 9.25 13.75 L8.20 13.75 C6.54 13.75 4.94 13.59 3.94 12.59 L1.84 10.49 A1.25 1.25 0 0 1 3.62 8.72 L4.87 9.97"/>"##,
        .sparklesSolid: ##"<path d="M6.78 3.93 Q7.57 8.42 12.06 9.21 Q7.57 10.01 6.78 14.50 Q5.98 10.01 1.49 9.21 Q5.98 8.42 6.78 3.93 Z" fill="currentColor"/><path d="M12.06 1.70 Q12.39 3.60 14.29 3.93 Q12.39 4.27 12.06 6.17 Q11.72 4.27 9.82 3.93 Q11.72 3.60 12.06 1.70 Z" fill="currentColor"/>"##,
        .appWindow: ##"<path d="M6.65 3 L13.35 3 C17.34 3 18 3.66 18 7.65 L18 12.35 C18 16.34 17.34 17 13.35 17 L6.65 17 C2.66 17 2 16.34 2 12.35 L2 7.65 C2 3.66 2.66 3 6.65 3 Z"/><path d="M2 8 L18 8"/><circle cx="5.25" cy="5.5" r="0.85" fill="currentColor" stroke="none"/><circle cx="7.75" cy="5.5" r="0.85" fill="currentColor" stroke="none"/>"##,
        .hardDriveMenu: ##"<path d="M6.86 3 L13.13 3 C14.43 3 14.73 3.19 15.3 4.36 L17.84 9.68 A1.54 1.54 0 0 1 18 10.35 L18 13 C18 15.57 17.57 16 15.03 16 L4.96 16 C2.42 16 2 15.57 2 13 L2 10.35 A1.54 1.54 0 0 1 2.15 9.68 L4.7 4.36 C5.26 3.19 5.56 3 6.86 3 Z"/><path d="M2 10 L18 10"/><circle cx="5.61" cy="13.13" r="1.08" fill="currentColor" stroke="none"/>"##,
        .clock: ##"<path d="M2 10 A8 8 0 1 0 18 10 A8 8 0 1 0 2 10 Z"/><path d="M10 6.13 L10 8.75 C10 9.52 10.40 10.24 11.07 10.64 L12.75 11.65"/>"##,
        .copy: ##"<mask id="m0" maskUnits="userSpaceOnUse" x="0" y="0" width="20" height="20" stroke="none"><rect width="20" height="20" fill="#fff"/><path d="M11.65 7 L12.35 7 C17.17 7 18 7.66 18 11.65 L18 12.35 C18 17.17 17.17 18 12.35 18 L11.65 18 C7.66 18 7 17.17 7 12.35 L7 11.65 C7 7.66 7.66 7 11.65 7 Z" fill="#000" stroke="#000" stroke-width="4.75" stroke-linejoin="round"/></mask><g mask="url(#m0)"><path d="M7.65 2 L8.35 2 C12.34 2 13 2.82 13 7.65 L13 8.35 C13 12.34 12.34 13 8.35 13 L7.65 13 C2.82 13 2 12.34 2 8.35 L2 7.65 C2 2.82 2.82 2 7.65 2 Z"/></g><path d="M11.65 7 L12.35 7 C17.17 7 18 7.66 18 11.65 L18 12.35 C18 17.17 17.17 18 12.35 18 L11.65 18 C7.66 18 7 17.17 7 12.35 L7 11.65 C7 7.66 7.66 7 11.65 7 Z"/>"##,
        .externalLink: ##"<path d="M7.11 2.25 L4.68 2.25 C2.59 2.25 2.25 2.59 2.25 4.68 L2.25 9.63 C2.25 13.16 2.83 13.75 6.36 13.75 L11.31 13.75 C13.40 13.75 13.75 13.40 13.75 11.31 L13.75 8.88"/><path d="M9.76 2.25 L11.98 2.25 C12.95 2.25 13.75 3.04 13.75 4.01 L13.75 6.23 M13.23 2.76 L8 8"/>"##,
        .folderOpen: ##"<mask id="m0" maskUnits="userSpaceOnUse" x="0" y="0" width="16" height="16" stroke="none"><rect width="16" height="16" fill="#fff"/><path d="M1.91 11.71 L3.26 7.96 A1.07 1.07 0 0 1 4.25 7.25 L13.43 7.25 A1.07 1.07 0 0 1 14.43 8.70 L12.97 12.75 A1.49 1.49 0 0 1 11.58 13.75 L3.31 13.75 A1.49 1.49 0 0 1 1.91 11.71 Z" fill="#000" stroke="#000" stroke-width="4" stroke-linejoin="round"/></mask><g mask="url(#m0)"><path d="M2.25 12.01 L2.25 4.25 A1.92 1.92 0 0 1 4.15 2.25 L5.76 2.25 A1.71 1.71 0 0 1 6.94 2.78 L8.3 4.25 L11.34 4.25 A1.92 1.92 0 0 1 13.25 6.32 L13.25 7.25"/></g><path d="M1.91 11.71 L3.26 7.96 A1.07 1.07 0 0 1 4.25 7.25 L13.43 7.25 A1.07 1.07 0 0 1 14.43 8.70 L12.97 12.75 A1.49 1.49 0 0 1 11.58 13.75 L3.31 13.75 A1.49 1.49 0 0 1 1.91 11.71 Z"/>"##,
        .expand: ##"<path d="M2.75 5.65 L2.75 3.78 C2.75 2.93 3.40 2.25 4.21 2.25 L6.00 2.25 M2.95 2.46 L6.41 6.08 M10.49 2.25 L12.28 2.25 C13.09 2.25 13.75 2.93 13.75 3.78 L13.75 5.65 M13.54 2.46 L10.08 6.08 M2.75 10.34 L2.75 12.21 C2.75 13.06 3.40 13.75 4.21 13.75 L6.00 13.75 M2.95 13.53 L6.41 9.91 M13.75 10.34 L13.75 12.21 C13.75 13.06 13.09 13.75 12.28 13.75 L10.49 13.75 M13.54 13.53 L10.08 9.91"/>"##,
        .trash: ##"<path d="M1.69 3.75 L14.81 3.75 M6.25 3.75 L6.25 3.25 A1.36 1.36 0 0 1 7.75 1.75 L8.75 1.75 A1.36 1.36 0 0 1 10.25 3.25 L10.25 3.75"/><path d="M3.28 3.75 L4.06 11.24 C4.37 14.25 4.92 14.75 8.09 14.75 L8.40 14.75 C11.57 14.75 12.12 14.25 12.43 11.24 L13.21 3.75"/><path d="M6.5 6.95 L6.75 11.54 M10 6.95 L9.75 11.54"/>"##,
        .layoutDashboard: ##"<path d="M4 1.75 L4 1.75 C5.93 1.75 6.25 2.09 6.25 4.15 L6.25 5.88 C6.25 7.88 5.93 8.21 4 8.21 L4 8.21 C2.07 8.21 1.75 7.88 1.75 5.88 L1.75 4.15 C1.75 2.09 2.07 1.75 4 1.75 Z"/><path d="M3.38 10.75 L4.61 10.75 C6.01 10.75 6.25 10.99 6.25 12.5 L6.25 12.5 C6.25 14.00 6.01 14.25 4.61 14.25 L3.38 14.25 C1.98 14.25 1.75 14.00 1.75 12.5 L1.75 12.5 C1.75 10.99 1.98 10.75 3.38 10.75 Z"/><path d="M11.38 1.75 L12.61 1.75 C14.01 1.75 14.25 1.99 14.25 3.5 L14.25 3.5 C14.25 5.00 14.01 5.25 12.61 5.25 L11.38 5.25 C9.98 5.25 9.75 5.00 9.75 3.5 L9.75 3.5 C9.75 1.99 9.98 1.75 11.38 1.75 Z"/><path d="M12 7.78 L12 7.78 C13.93 7.78 14.25 8.11 14.25 10.11 L14.25 11.84 C14.25 13.90 13.93 14.25 12 14.25 L12 14.25 C10.07 14.25 9.75 13.90 9.75 11.84 L9.75 10.11 C9.75 8.11 10.07 7.78 12 7.78 Z"/>"##,
        .minus: ##"<path d="M3.00 8.25 L12.99 8.25"/>"##,
        .list: ##"<path d="M2.75 4.25 H13.25"/><path d="M2.75 8 H13.25"/><path d="M2.75 11.75 H8.75"/>"##,
        .star: ##"<path d="M8.00 2.15 L9.70 6.10 L13.99 6.50 L10.76 9.35 L11.70 13.55 L8.00 11.35 L4.30 13.55 L5.24 9.35 L2.01 6.50 L6.30 6.10 Z"/>"##,
        .eyeOff: ##"<path d="M1.5 8 C3 5.1 5.3 3.6 8 3.6 C10.7 3.6 13 5.1 14.5 8 C13 10.9 10.7 12.4 8 12.4 C5.3 12.4 3 10.9 1.5 8 Z"/><circle cx="8" cy="8" r="1.9"/><path d="M2.75 13.25 L13.25 2.75"/>"##,
        .thermometer: ##"<path d="M6.25 8.90 L6.25 3.59 A1.67 1.67 0 0 1 9.75 3.59 L9.75 8.90 A3.14 3.14 0 1 1 6.25 8.90 Z"/><circle cx="8" cy="11.56" r="1.25" fill="currentColor" stroke="none"/>"##,
        .circuitBoard: ##"<path d="M6.52 1.75 L9.47 1.75 C13.60 1.75 14.25 2.39 14.25 6.42 L14.25 9.57 C14.25 13.60 13.60 14.25 9.47 14.25 L6.52 14.25 C2.39 14.25 1.75 13.60 1.75 9.57 L1.75 6.42 C1.75 2.39 2.39 1.75 6.52 1.75 Z"/><path d="M11.75 1.75 L11.75 4.06 A1.82 1.82 0 0 1 9.87 5.75 L7.43 5.75 M4.25 14.25 L4.25 11.93 A1.82 1.82 0 0 1 6.12 10.25 L8.56 10.25"/><circle cx="5.89" cy="5.75" r="1.50"/><circle cx="10.10" cy="10.25" r="1.50"/>"##,
        .layers: ##"<path d="M9.54 1.74 L11.32 2.72 C14.17 4.30 14.17 4.82 11.32 6.39 L9.54 7.37 C8.21 8.10 7.78 8.10 6.45 7.37 L4.67 6.39 C1.82 4.82 1.82 4.30 4.67 2.72 L6.45 1.74 C7.78 1.01 8.21 1.01 9.54 1.74 Z"/><path d="M1.35 8.68 L7.33 11.98 C7.74 12.21 8.25 12.21 8.66 11.98 L14.64 8.68"/>"##,
        .arrowDownUp: ##"<path d="M4.75 2.69 L4.75 12.65 M2.30 10.85 L3.64 12.20 C4.25 12.81 5.24 12.81 5.84 12.20 L7.18 10.85 M11.25 13.30 L11.25 3.34 M8.81 5.14 L10.15 3.79 C10.75 3.18 11.74 3.18 12.35 3.79 L13.69 5.14"/>"##,
        .bluetooth: ##"<path d="M4.92 4.88 L11.37 11.12 L8.25 14.24 L8.25 1.76 L11.37 4.88 L4.92 11.12"/>"##,
        .timer: ##"<path d="M2.70 9.00 A5.54 5.54 0 1 0 13.79 9.00 A5.54 5.54 0 1 0 2.70 9.00 Z"/><path d="M8.25 3.45 L8.25 1.75 M6.75 1.75 L9.74 1.75"/><path d="M8.25 9.00 L10.38 6.87"/>"##,
        .brushCard: ##"<path d="M6.73 9.05 C5.05 8.63 3.66 9.6 3.24 11.24 C2.98 12.29 2.4 13.22 1.68 13.76 C3.87 14.23 6.23 13.55 7.45 12.29 C8.37 11.36 8.50 9.97 7.78 9.26 Z"/><path d="M6.73 9.05 L12.42 2.52 A1.22 1.22 0 0 1 14.14 4.25 L7.78 9.26"/>"##,
        .pieChart: ##"<path d="M1.85 8.25 A6.4 6.4 0 1 0 14.65 8.25 A6.4 6.4 0 1 0 1.85 8.25 Z"/><path d="M8.25 1.85 L8.25 6.48 C8.25 7.46 9.04 8.25 10.01 8.25 L14.65 8.25"/>"##,
        .package: ##"<path d="M9.93 2.46 L11.96 3.66 C13.49 4.57 13.75 5.03 13.75 6.91 L13.75 9.08 C13.75 10.96 13.49 11.42 11.96 12.33 L9.93 13.53 C8.49 14.4 7.98 14.4 6.41 13.53 L4.19 12.33 C2.52 11.42 2.25 10.96 2.25 9.08 L2.25 6.91 C2.25 5.03 2.52 4.57 4.19 3.66 L6.41 2.46 C7.98 1.6 8.49 1.6 9.93 2.46 Z"/><path d="M2.69 4.94 L7.38 7.52 C7.92 7.81 8.55 7.81 9.04 7.52 L13.34 4.94 M8.25 7.74 L8.25 14.10"/>"##,
        .cake: ##"<path d="M2.75 13.75 L2.75 9.29 A1.65 1.65 0 0 1 4.51 7.75 L11.65 7.75 A1.65 1.65 0 0 1 13.25 9.29 L13.25 13.75"/><path d="M1.51 13.75 L14.48 13.75"/><path d="M2.75 10.84 C3.85 11.81 4.95 11.81 6.05 10.84 C7.15 9.87 8.25 9.87 9.25 10.84 C10.25 11.81 11.25 11.81 12.25 10.84 L13.25 10.65"/><path d="M8.25 7.75 L8.25 6.09"/><path d="M8.25 1.55 C9.13 2.46 9.45 3.12 9.45 3.70 A1.23 1.23 0 0 1 6.93 3.70 C6.93 3.12 7.28 2.46 8.25 1.55 Z" fill="currentColor" stroke="none"/>"##,
        .question: ##"<path d="M1.85 8 A6.4 6.4 0 1 0 14.65 8 A6.4 6.4 0 1 0 1.85 8 Z"/><path d="M6.45 6.35 A1.85 1.85 0 1 1 9.05 8.02 C8.5 8.3 8.25 8.6 8.25 9.15"/><circle cx="8.25" cy="11.35" r="0.9" fill="currentColor" stroke="none"/>"##,
        .info: ##"<path d="M1.85 8 A6.4 6.4 0 1 0 14.65 8 A6.4 6.4 0 1 0 1.85 8 Z"/><path d="M8.25 7.33 L8.25 11.31"/><circle cx="8.25" cy="4.91" r="1" fill="currentColor" stroke="none"/>"##,
        .terminal: ##"<path d="M6.27 2.75 L9.72 2.75 C13.60 2.75 14.25 3.38 14.25 7.21 L14.25 8.98 C14.25 13.06 13.60 13.75 9.72 13.75 L6.27 13.75 C2.39 13.75 1.75 13.06 1.75 8.98 L1.75 7.21 C1.75 3.38 2.39 2.75 6.27 2.75 Z"/><path d="M4.87 6.45 L5.90 7.36 C6.35 7.75 6.35 8.45 5.90 8.84 L4.87 9.75"/><path d="M8.41 9.75 L10.91 9.75"/>"##,
        .gaugeCard: ##"<path d="M2.34 12.63 A6.40 6.40 0 1 1 13.65 12.63"/><path d="M8 9.54 L10.64 6.89"/>"##,
        .database: ##"<path d="M2.25 4.02 C2.25 2.70 4.81 1.6 8 1.6 C11.18 1.6 13.75 2.70 13.75 4.02 C13.75 5.35 11.18 6.45 8 6.45 C4.81 6.45 2.25 5.35 2.25 4.02 Z"/><path d="M2.25 4.02 L2.25 11.97 C2.25 13.29 4.81 14.4 8 14.4 C11.18 14.4 13.75 13.29 13.75 11.97 L13.75 4.02"/><path d="M2.25 8 C2.25 9.32 4.81 10.42 8 10.42 C11.18 10.42 13.75 9.32 13.75 8"/>"##,
        .cable: ##"<path d="M2.5 3.75 L4.58 3.75 A1.03 1.03 0 0 1 5.75 4.84 L5.75 6.15 A1.03 1.03 0 0 1 4.58 7.25 L2.5 7.25 A1.03 1.03 0 0 1 1.75 6.15 L1.75 4.84 A1.03 1.03 0 0 1 2.5 3.75 Z"/><path d="M11.41 8.75 L13.5 8.75 A1.03 1.03 0 0 1 14.25 9.84 L14.25 11.15 A1.03 1.03 0 0 1 13.5 12.25 L11.41 12.25 A1.03 1.03 0 0 1 10.25 11.15 L10.25 9.84 A1.03 1.03 0 0 1 11.41 8.75 Z"/><path d="M2.25 1.68 L2.25 3.75 M4.75 1.68 L4.75 3.75 M11.25 12.25 L11.25 14.31 M13.75 12.25 L13.75 14.31"/><path d="M3.75 7.25 L3.75 12.14 A2.16 2.16 0 0 0 8.25 12.14 L8.25 3.85 A2.16 2.16 0 0 1 12.25 3.85 L12.25 8.75"/>"##,
        .laptop: ##"<path d="M6.19 2.75 L9.80 2.75 C12.76 2.75 13.25 3.22 13.25 6.11 L13.25 6.88 C13.25 9.77 12.76 10.25 9.80 10.25 L6.19 10.25 C3.23 10.25 2.75 9.77 2.75 6.88 L2.75 6.11 C2.75 3.22 3.23 2.75 6.19 2.75 Z"/><path d="M1.35 13.25 L14.65 13.25"/>"##,
    ]
}

/// Decorative: the words next to it say the same.
struct IconView: View {
    let icon: Icon
    /// Only for the large ones on stage: see `Icon.size`.
    var size: Double?
    init(_ icon: Icon, size: Double? = nil) { self.icon = icon; self.size = size }
    var body: some View {
        if let size { Image(nsImage: icon.image).resizable().renderingMode(.template).interpolation(.high).frame(width: size, height: size).accessibilityHidden(true) } else { Image(nsImage: icon.image).renderingMode(.template).accessibilityHidden(true) }
    }
}
