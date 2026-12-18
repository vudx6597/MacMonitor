import AppKit
import MonitorCore

/// `MacMonitor --snapshot [folder]` renders both tabs and every cleanup pane into
/// .build/<tab>-<lang>[-dark].png, then quits. Used to check layout without
/// Screen Recording permission (same approach as TrackFlow's settings check).
/// Only reading panes are opened; nothing is scanned for deletion or removed.
@MainActor enum Snapshot {
    static var requested: Bool { CommandLine.arguments.contains("--snapshot") }
    private static var started = false

    static func run(_ monitor: Monitor) {
        guard !started else { return }
        started = true
        let defaults = UserDefaults.standard
        let saved = defaults.string(forKey: Destination.key)
        Task { @MainActor in
            monitor.showAll = true
            try? await Task.sleep(for: .seconds(12))
            monitor.selection = (monitor.warnings.first ?? monitor.items.first)?.id
            let original = monitor.language
            let quick = CommandLine.arguments.contains("--quick")
            for dark in quick ? [false] : [false, true] {
                NSApp.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
                for lang in Language.codes.indices where quick ? lang == 0 : (!dark || lang == 1) {
                    monitor.language = lang
                    let suffix = Language.codes[lang] + (dark ? "-dark" : "")
                    defaults.set(Destination.monitor, forKey: Destination.key)
                    try? await Task.sleep(for: .seconds(1.5))
                    capture("monitor-" + suffix)
                    for pane in [Pane.memory, .clean, .projects, .uninstall, .optimize, .analyze] {
                        defaults.set(pane.rawValue, forKey: Destination.key)
                        try? await Task.sleep(for: .seconds(pane == .uninstall || pane == .analyze ? 6 : 5))
                        capture(pane.rawValue + "-" + suffix)
                    }
                }
            }
            defaults.set(saved, forKey: Destination.key)
            monitor.language = original
            NSApp.terminate(nil)
        }
    }

    private static func capture(_ name: String) {
        guard let window = NSApp.windows.first(where: { $0.isVisible && $0.identifier?.rawValue.hasPrefix("monitor") == true }),
              let view = window.contentView?.superview,
              let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { print("no window"); return }
        // SwiftUI may not have committed a frame for a pane that changed without animation.
        view.needsLayout = true
        view.layoutSubtreeIfNeeded()
        view.display()
        view.cacheDisplay(in: view.bounds, to: rep)
        let url = URL(fileURLWithPath: CommandLine.arguments.last.flatMap { $0.hasPrefix("/") ? $0 : nil } ?? ".build")
            .appendingPathComponent(name + ".png")
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        print("wrote", url.path)
    }
}
