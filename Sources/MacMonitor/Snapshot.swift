import AppKit
import MonitorCore

/// `MacMonitor --snapshot` renders the main window in every language and appearance
/// into .build/shot-<lang>[-dark].png, then quits. Used to check layout without
/// Screen Recording permission (same approach as TrackFlow's settings check).
@MainActor enum Snapshot {
    static var requested: Bool { CommandLine.arguments.contains("--snapshot") }

    static func run(_ monitor: Monitor) {
        Task { @MainActor in
            monitor.showAll = true
            try? await Task.sleep(for: .seconds(12))
            monitor.selection = (monitor.warnings.first ?? monitor.items.first)?.id
            let original = monitor.language
            for dark in [false, true] {
                NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                for lang in Language.codes.indices {
                    monitor.language = lang
                    try? await Task.sleep(for: .seconds(1.5))
                    capture("shot-" + Language.codes[lang] + (dark ? "-dark" : ""))
                }
            }
            monitor.language = original
            NSApp.terminate(nil)
        }
    }

    private static func capture(_ name: String) {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.title == "MacMonitor" }),
              let view = window.contentView?.superview,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { print("no window"); return }
        view.cacheDisplay(in: view.bounds, to: rep)
        let url = URL(fileURLWithPath: CommandLine.arguments.last.flatMap { $0.hasPrefix("/") ? $0 : nil } ?? ".build")
            .appendingPathComponent(name + ".png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("wrote", url.path)
    }
}
