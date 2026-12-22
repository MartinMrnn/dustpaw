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
    case gauge, appWindow = "app-window", hardDriveMenu = "hard-drive-menu", clock, copy, brush, brushSolid = "brush-solid", sliders, history, messages, messagesSolid = "messages-solid", folderGit = "folder-git", folderGitSolid = "folder-git-solid"
    /// Everywhere else, 16 pt.
    case pause, play, cpu, memoryStick = "memory-stick", hardDrive = "hard-drive", wifi, batteryLow = "battery-low", batteryMedium = "battery-medium", batteryFull = "battery-full", batteryCharging = "battery-charging", activity, search, check, chevronRight = "chevron-right", arrowDown = "arrow-down", arrowUp = "arrow-up", warningSolid = "warning-solid", circleCheckSolid = "circle-check-solid", circleXSolid = "circle-x-solid", circleMinusSolid = "circle-minus-solid", lockSolid = "lock-solid", handSolid = "hand-solid", sparklesSolid = "sparkles-solid", externalLink = "external-link", folderOpen = "folder-open"

    /// Each one is drawn for a single size: shown at another one, it would blur.
    var size: Double { [.gauge, .appWindow, .hardDriveMenu, .clock, .copy, .brush, .brushSolid, .sliders, .history, .messages, .messagesSolid, .folderGit, .folderGitSolid].contains(self) ? 20 : 16 }

    @MainActor var image: NSImage { Self.images[self]! }
    @MainActor private static let images = Dictionary(uniqueKeysWithValues: allCases.map { ($0, $0.draw()) })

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
        .messages: ##"<mask id="m0" maskUnits="userSpaceOnUse" x="0" y="0" width="20" height="20" stroke="none"><rect width="20" height="20" fill="#fff"/><path d="M10.8 7 L13.04 7 C17.29 7 18 7.79 18 12.15 L18 15.84 A1.03 1.03 0 0 1 16.26 16.6 L14.99 15.42 A1.6 1.6 0 0 0 13.90 15 L10.66 15 C7.34 15 6.8 14.48 6.8 11.37 L6.8 11.25 C6.8 7.64 7.36 7 10.8 7 Z" fill="#000" stroke="#000" stroke-width="4.75" stroke-linejoin="round"/></mask><g mask="url(#m0)"><path d="M6.96 2 L9.2 2 C12.63 2 13.2 2.53 13.2 5.75 L13.2 5.87 C13.2 9.38 12.65 10 9.33 10 L6.09 10 A1.6 1.6 0 0 0 5.00 10.39 L3.73 11.5 A1.03 1.03 0 0 1 2 10.78 L2 6.65 C2 2.66 2.70 2 6.96 2 Z"/></g><path d="M10.8 7 L13.04 7 C17.29 7 18 7.79 18 12.15 L18 15.84 A1.03 1.03 0 0 1 16.26 16.6 L14.99 15.42 A1.6 1.6 0 0 0 13.90 15 L10.66 15 C7.34 15 6.8 14.48 6.8 11.37 L6.8 11.25 C6.8 7.64 7.36 7 10.8 7 Z"/>"##,
        .messagesSolid: ##"<mask id="m0" maskUnits="userSpaceOnUse" x="0" y="0" width="20" height="20" stroke="none"><rect width="20" height="20" fill="#fff"/><path d="M10.8 7 L13.04 7 C17.29 7 18 7.79 18 12.15 L18 15.84 A1.03 1.03 0 0 1 16.26 16.6 L14.99 15.42 A1.6 1.6 0 0 0 13.90 15 L10.66 15 C7.34 15 6.8 14.48 6.8 11.37 L6.8 11.25 C6.8 7.64 7.36 7 10.8 7 Z" fill="#000" stroke="#000" stroke-width="4.75" stroke-linejoin="round"/></mask><g mask="url(#m0)"><path d="M6.96 2 L9.2 2 C12.63 2 13.2 2.53 13.2 5.75 L13.2 5.87 C13.2 9.38 12.65 10 9.33 10 L6.09 10 A1.6 1.6 0 0 0 5.00 10.39 L3.73 11.5 A1.03 1.03 0 0 1 2 10.78 L2 6.65 C2 2.66 2.70 2 6.96 2 Z"/></g><path d="M10.8 7 L13.04 7 C17.29 7 18 7.79 18 12.15 L18 15.84 A1.03 1.03 0 0 1 16.26 16.6 L14.99 15.42 A1.6 1.6 0 0 0 13.90 15 L10.66 15 C7.34 15 6.8 14.48 6.8 11.37 L6.8 11.25 C6.8 7.64 7.36 7 10.8 7 Z" fill="currentColor"/>"##,
        .folderGit: ##"<path d="M2 11.10 L2 6.75 C2 4.40 2.37 4 4.66 4 L6.01 4 C7.14 4 7.46 4.14 8.26 5 L8.26 5 C9.06 5.85 9.38 6 10.51 6 L13.6 6 C17.37 6 18 6.58 18 10.12 L18 11.10 C18 15.30 17.29 16 13.04 16 L6.96 16 C2.70 16 2 15.30 2 11.10 Z"/><path d="M5.73 11 L8.13 11 M11.86 11 L14.26 11"/><circle cx="10" cy="11" r="1.86"/>"##,
        .folderGitSolid: ##"<mask id="m0" maskUnits="userSpaceOnUse" x="0" y="0" width="20" height="20" stroke="none"><rect width="20" height="20" fill="#fff"/><path d="M5.73 11 L8.13 11 M11.86 11 L14.26 11" stroke="#000" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" fill="none"/><path d="M8.13 11 A1.86 1.86 0 1 0 11.86 11 A1.86 1.86 0 1 0 8.13 11 Z" stroke="#000" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" fill="none"/></mask><g mask="url(#m0)"><path d="M2 11.10 L2 6.75 C2 4.40 2.37 4 4.66 4 L6.01 4 C7.14 4 7.46 4.14 8.26 5 L8.26 5 C9.06 5.85 9.38 6 10.51 6 L13.6 6 C17.37 6 18 6.58 18 10.12 L18 11.10 C18 15.30 17.29 16 13.04 16 L6.96 16 C2.70 16 2 15.30 2 11.10 Z" fill="currentColor"/></g>"##,
        .gauge: ##"<path d="M2.93 15.79 A8.00 8.00 0 1 1 17.06 15.79"/><path d="M10 11.93 L13.31 8.62"/>"##,
        .brush: ##"<path d="M8.42 11.31 C6.31 10.78 4.57 12 4.05 14.05 C3.73 15.36 3 16.52 2.10 17.21 C4.84 17.79 7.78 16.94 9.31 15.36 C10.47 14.21 10.63 12.47 9.73 11.57 Z"/><path d="M8.42 11.31 L15.52 3.15 A1.52 1.52 0 0 1 17.68 5.31 L9.73 11.57"/>"##,
        .brushSolid: ##"<path d="M8.42 11.31 C6.31 10.78 4.57 12 4.05 14.05 C3.73 15.36 3 16.52 2.10 17.21 C4.84 17.79 7.78 16.94 9.31 15.36 C10.47 14.21 10.63 12.47 9.73 11.57 Z" fill="currentColor"/><path d="M8.42 11.31 L15.52 3.15 A1.52 1.52 0 0 1 17.68 5.31 L9.73 11.57 Z" fill="currentColor"/>"##,
        .sliders: ##"<mask id="m0" maskUnits="userSpaceOnUse" x="0" y="0" width="20" height="20" stroke="none"><rect width="20" height="20" fill="#fff"/><circle cx="13" cy="4" r="3.25" fill="#000"/><circle cx="7" cy="10" r="3.25" fill="#000"/><circle cx="12" cy="16" r="3.25" fill="#000"/></mask><g mask="url(#m0)"><path d="M3 4 L17 4 M3 10 L17 10 M3 16 L17 16"/></g><circle cx="13" cy="4" r="2" fill="currentColor" stroke="none"/><circle cx="7" cy="10" r="2" fill="currentColor" stroke="none"/><circle cx="12" cy="16" r="2" fill="currentColor" stroke="none"/>"##,
        .history: ##"<path d="M2 10.42 A7.98 7.98 0 1 0 10 2.44 A8.66 8.66 0 0 0 4 5.00 L2.60 6.39 M2 2.44 L2 4.94 C2 6.08 2.92 7 4.05 7 L6.57 7"/><path d="M10 6.71 L10 9.1 C10 9.91 10.44 10.66 11.15 11.06 L12.56 11.84"/>"##,
        .pause: ##"<path d="M4.5 2.52 L4.5 2.52 A1.82 1.82 0 0 1 6.25 4.35 L6.25 11.64 A1.82 1.82 0 0 1 4.5 13.47 L4.5 13.47 A1.82 1.82 0 0 1 2.75 11.64 L2.75 4.35 A1.82 1.82 0 0 1 4.5 2.52 Z"/><path d="M11.5 2.52 L11.5 2.52 A1.82 1.82 0 0 1 13.25 4.35 L13.25 11.64 A1.82 1.82 0 0 1 11.5 13.47 L11.5 13.47 A1.82 1.82 0 0 1 9.75 11.64 L9.75 4.35 A1.82 1.82 0 0 1 11.5 2.52 Z"/>"##,
        .play: ##"<path d="M7.81 4.00 L11.38 6.27 A2.32 2.32 0 0 1 11.38 10.18 L7.81 12.45 A2.32 2.32 0 0 1 4.25 10.50 L4.25 5.96 A2.32 2.32 0 0 1 7.81 4.00 Z"/>"##,
        .cpu: ##"<path d="M6.91 3.75 L9.08 3.75 C11.81 3.75 12.25 4.18 12.25 6.91 L12.25 9.08 C12.25 11.81 11.81 12.25 9.08 12.25 L6.91 12.25 C4.18 12.25 3.75 11.81 3.75 9.08 L3.75 6.91 C3.75 4.18 4.18 3.75 6.91 3.75 Z"/><path d="M6.25 1.75 L6.25 3.75 M9.75 1.75 L9.75 3.75 M6.25 12.25 L6.25 14.25 M9.75 12.25 L9.75 14.25 M1.75 6.25 L3.75 6.25 M1.75 9.75 L3.75 9.75 M12.25 6.25 L14.25 6.25 M12.25 9.75 L14.25 9.75"/><path d="M8 6.07 L8 6.07 C9.69 6.07 9.92 6.31 9.92 8 L9.92 8 C9.92 9.69 9.69 9.92 8 9.92 L8 9.92 C6.31 9.92 6.07 9.69 6.07 8 L6.07 8 C6.07 6.31 6.31 6.07 8 6.07 Z"/>"##,
        .memoryStick: ##"<path d="M3.41 4.25 L12.91 4.25 A1.6 1.6 0 0 1 14.25 5.85 L14.25 9.15 A1.6 1.6 0 0 1 12.91 10.75 L3.41 10.75 A1.6 1.6 0 0 1 1.75 9.15 L1.75 5.85 A1.6 1.6 0 0 1 3.41 4.25 Z"/><path d="M4.91 6.25 L6.41 6.25 A0.6 0.6 0 0 1 7.25 6.82 L7.25 8.17 A0.6 0.6 0 0 1 6.41 8.75 L4.91 8.75 A0.6 0.6 0 0 1 4.25 8.17 L4.25 6.82 A0.6 0.6 0 0 1 4.91 6.25 Z" fill="currentColor" stroke="none"/><path d="M10.08 6.25 L11.58 6.25 A0.6 0.6 0 0 1 12.25 6.82 L12.25 8.17 A0.6 0.6 0 0 1 11.58 8.75 L10.08 8.75 A0.6 0.6 0 0 1 9.25 8.17 L9.25 6.82 A0.6 0.6 0 0 1 10.08 6.25 Z" fill="currentColor" stroke="none"/><path d="M4.75 10.75 L4.75 12.95 M6.75 10.75 L6.75 12.95 M9.75 10.75 L9.75 12.95 M11.75 10.75 L11.75 12.95"/>"##,
        .hardDrive: ##"<path d="M5.54 2.75 L10.45 2.75 C11.46 2.75 11.70 2.90 12.14 3.82 L14.13 7.99 A1.23 1.23 0 0 1 14.25 8.51 L14.25 10.5 C14.25 12.43 13.92 12.75 11.93 12.75 L4.06 12.75 C2.07 12.75 1.75 12.43 1.75 10.5 L1.75 8.51 A1.23 1.23 0 0 1 1.86 7.99 L3.86 3.82 C4.29 2.90 4.53 2.75 5.54 2.75 Z"/><path d="M1.75 8.25 L14.25 8.25"/><circle cx="4.57" cy="10.59" r="1" fill="currentColor" stroke="none"/>"##,
        .wifi: ##"<path d="M1.6 6.43 A9.95 9.95 0 0 1 14.4 6.43 M3.68 8.91 A6.71 6.71 0 0 1 12.31 8.91 M5.77 11.41 A3.46 3.46 0 0 1 10.22 11.41"/><circle cx="8" cy="14.06" r="1.08" fill="currentColor" stroke="none"/>"##,
        .batteryLow: ##"<path d="M5.61 4.25 L8.76 4.25 C11.75 4.25 12.25 4.69 12.25 7.69 L12.25 8.30 C12.25 11.31 11.75 11.75 8.76 11.75 L5.61 11.75 C2.31 11.75 1.75 11.31 1.75 8.30 L1.75 7.69 C1.75 4.69 2.31 4.25 5.61 4.25 Z"/><path d="M12.25 6.25 L12.97 6.25 A1.34 1.34 0 0 1 14.25 7.78 L14.25 8.21 A1.34 1.34 0 0 1 12.97 9.75 L12.25 9.75"/><path d="M4.75 7.01 L4.75 8.98"/>"##,
        .batteryMedium: ##"<path d="M5.63 4.25 L8.80 4.25 C11.76 4.25 12.25 4.69 12.25 7.69 L12.25 8.30 C12.25 11.31 11.76 11.75 8.80 11.75 L5.63 11.75 C2.31 11.75 1.75 11.31 1.75 8.30 L1.75 7.69 C1.75 4.69 2.31 4.25 5.63 4.25 Z"/><path d="M12.25 6.25 L12.97 6.25 A1.34 1.34 0 0 1 14.25 7.78 L14.25 8.21 A1.34 1.34 0 0 1 12.97 9.75 L12.25 9.75"/><path d="M4.75 7.01 L4.75 8.98 M7.25 7.01 L7.25 8.98"/>"##,
        .batteryFull: ##"<path d="M5.63 4.25 L8.86 4.25 C11.77 4.25 12.25 4.69 12.25 7.69 L12.25 8.30 C12.25 11.31 11.77 11.75 8.86 11.75 L5.63 11.75 C2.31 11.75 1.75 11.31 1.75 8.30 L1.75 7.69 C1.75 4.69 2.31 4.25 5.63 4.25 Z"/><path d="M12.25 6.25 L12.97 6.25 A1.34 1.34 0 0 1 14.25 7.78 L14.25 8.21 A1.34 1.34 0 0 1 12.97 9.75 L12.25 9.75"/><path d="M4.75 7.01 L4.75 8.98 M7.25 7.01 L7.25 8.98 M9.75 7.01 L9.75 8.98"/>"##,
        .batteryCharging: ##"<path d="M5.03 3.75 L8.46 3.75 C11.71 3.75 12.25 4.3 12.25 7.72 L12.25 8.26 C12.25 11.2 11.71 11.75 8.46 11.75 L5.03 11.75 C1.78 11.75 1.25 11.2 1.25 8.26 L1.25 7.72 C1.25 4.3 1.78 3.75 5.03 3.75 Z"/><path d="M12.25 6.25 L12.97 6.25 A1.4 1.4 0 0 1 14.25 7.80 L14.25 8.19 A1.4 1.4 0 0 1 12.97 9.25 L12.25 9.25"/><path d="M6.72 6.49 L5.64 7.71 A0.32 0.32 0 0 0 5.88 8.25 L6.52 8.25 A0.16 0.16 0 0 1 6.67 8.40 L6.42 8.92 A0.21 0.21 0 0 0 6.77 9.08 L7.85 8.27 A0.32 0.32 0 0 0 7.61 7.75 L6.98 7.75 A0.16 0.16 0 0 1 6.82 7.51 L7.07 6.73 A0.21 0.21 0 0 0 6.72 6.49 Z" fill="currentColor" stroke="none"/>"##,
        .activity: ##"<path d="M1.76 8.25 L4.25 8.25 L6.12 3.67 L9.87 12.82 L11.74 8.25 L14.24 8.25"/>"##,
        .search: ##"<circle cx="6.87" cy="6.87" r="5.61"/><path d="M11.14 11.14 L14.06 14.06"/>"##,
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
    ]
}

/// Decorative: the words next to it say the same.
struct IconView: View {
    let icon: Icon
    init(_ icon: Icon) { self.icon = icon }
    var body: some View { Image(nsImage: icon.image).renderingMode(.template).accessibilityHidden(true) }
}
