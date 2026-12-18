import SwiftUI
import MonitorCore

@main struct BoltScopeApp: App {
    @State private var monitor = Monitor()

    var body: some Scene {
        Window("BoltScope", id: "monitor") {
            Root()
                .environment(monitor)
                .id(monitor.language) // rebuild every label when the language changes
                .background(DashboardWindow(monitor: monitor))
        }
        .defaultSize(width: 1240, height: 820)
        .windowToolbarStyle(.unified)

        MenuBarExtra {
            MenuPanel().environment(monitor).id(monitor.language)
        } label: {
            MenuLabel(monitor: monitor)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Observe only the window hosting Root. The menu bar panel can also become key.
private struct DashboardWindow: NSViewRepresentable {
    let monitor: Monitor

    func makeNSView(context: Context) -> Observer {
        let view = Observer()
        view.monitor = monitor
        return view
    }

    func updateNSView(_ view: Observer, context: Context) {}

    final class Observer: NSView {
        weak var monitor: Monitor?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            let center = NotificationCenter.default
            center.removeObserver(self)
            guard let window else {
                monitor?.dashboardVisible = false
                return
            }
            for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMiniaturizeNotification,
                         NSWindow.didDeminiaturizeNotification, NSWindow.willCloseNotification] {
                center.addObserver(self, selector: #selector(changed), name: name, object: window)
            }
            for name in [NSApplication.didHideNotification, NSApplication.didUnhideNotification] {
                center.addObserver(self, selector: #selector(changed), name: name, object: NSApp)
            }
            updateVisibility()
        }

        @objc private func changed(_ note: Notification) {
            // willClose arrives before isVisible flips.
            if note.name == NSWindow.willCloseNotification { monitor?.dashboardVisible = false }
            else { updateVisibility() }
        }

        private func updateVisibility() {
            guard let window else { return }
            monitor?.dashboardVisible = window.isVisible && !window.isMiniaturized
                && !NSApp.isHidden && window.occlusionState.contains(.visible)
        }
    }
}

struct MenuLabel: View {
    let monitor: Monitor
    var body: some View {
        let count = monitor.warnings.count
        if count > 0 {
            Label("\(count)", systemImage: "exclamationmark.shield.fill").labelStyle(.titleAndIcon)
        } else {
            Image(systemName: "waveform.path.ecg")
        }
    }
}

/// Glass panel from the menu bar: gauges, quick actions and warnings.
struct MenuPanel: View {
    @Environment(Monitor.self) private var monitor
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let s = monitor.system ?? SystemSample()
        VStack(alignment: .leading, spacing: 12) {
            header
            HStack(spacing: 8) {
                stat("CPU", s.cpu ?? 0, s.cpu.map { String(format: "%.0f%%", $0) } ?? "—",
                     [Color(red: 0.2, green: 0.8, blue: 0.75), Color(red: 0.2, green: 0.55, blue: 1.0)])
                stat("RAM", s.memoryPercent, String(format: "%.0f%%", s.memoryPercent),
                     s.pressure == .normal ? Pane.memory.colors : s.pressure == .warning ? [.orange, .yellow] : [.red, .orange])
                stat(L("Ổ đĩa"), s.diskPercent, bytes(s.diskFree), Pane.analyze.colors)
            }
            HStack(spacing: 6) {
                Chip(text: L("Áp lực") + " " + s.pressure.text.lowercased(), symbol: "gauge.with.needle",
                     tint: s.pressure == .normal ? .green : s.pressure == .warning ? .orange : .red)
                if s.swapUsed > 0 { Chip(text: "Swap " + bytes(s.swapUsed, memory: true), symbol: "arrow.left.arrow.right", tint: .purple) }
                Spacer()
            }
            Button { Task { _ = await monitor.cleanMemory(purge: true) } } label: {
                HStack(spacing: 8) {
                    if monitor.cleaning { ProgressView().controlSize(.small).tint(.white) }
                    else { Image(systemName: "wind").font(.system(size: 14, weight: .bold)) }
                    Text(monitor.cleaning ? L("Đang dọn RAM…") : L("Dọn RAM"))
                    Spacer()
                    Text("≈ " + bytes(s.memoryCached, memory: true)).font(.callout.weight(.medium)).opacity(0.85).monospacedDigit()
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(GradientButton(colors: Pane.memory.colors, height: 44))
            .disabled(monitor.cleaning)
            if let result = monitor.lastClean, !monitor.cleaning {
                let (icon, tint): (String, Color) = switch result.status {
                case .success: ("checkmark.circle.fill", .green)
                case .partial: ("exclamationmark.triangle.fill", .orange)
                case .cancelled: ("minus.circle", .secondary)
                case .failed: ("xmark.circle.fill", .red)
                }
                Label(([result.summary] + result.failures).joined(separator: "\n"), systemImage: icon)
                    .font(.caption).foregroundStyle(tint).lineLimit(2)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
            HStack(spacing: 8) {
                QuickAction(title: L("Dọn dẹp"), icon: "sparkles", colors: Pane.clean.colors) { open(Pane.clean.rawValue) }
                QuickAction(title: L("Gỡ app"), icon: "xmark.bin", colors: Pane.uninstall.colors) { open(Pane.uninstall.rawValue) }
                QuickAction(title: L("Tối ưu"), icon: "bolt.fill", colors: Pane.optimize.colors) { open(Pane.optimize.rawValue) }
                QuickAction(title: L("Phân tích"), icon: "chart.pie", colors: Pane.analyze.colors) { open(Pane.analyze.rawValue) }
            }
            .disabled(monitor.cleaning)
            warnings
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .glassCard(14)
            HStack {
                Button { open(Destination.monitor) } label: { Label(L("Mở BoltScope"), systemImage: "macwindow") }
                    .buttonStyle(.borderless).keyboardShortcut("o")
                Spacer()
                Button { NSApp.terminate(nil) } label: { Label(L("Thoát"), systemImage: "power") }
                    .buttonStyle(.borderless).foregroundStyle(.secondary).keyboardShortcut("q")
            }
            .font(.callout)
            .padding(.horizontal, 4)
        }
        .padding(14)
        .frame(width: 340)
        .animation(.smooth, value: monitor.lastClean)
        .animation(.smooth, value: monitor.cleaning)
    }

    private var header: some View {
        HStack(spacing: 10) {
            Orb(symbol: "waveform.path.ecg", colors: [Color(red: 0.2, green: 0.8, blue: 0.75), Color(red: 0.25, green: 0.45, blue: 1.0)], size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("BoltScope").font(.headline)
                HStack(spacing: 4) {
                    Circle().fill(monitor.paused ? Color.orange : .green).frame(width: 6, height: 6)
                    Text(monitor.paused ? L("Đã tạm dừng") : L("Đang theo dõi")).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Button { monitor.paused.toggle() } label: {
                Image(systemName: monitor.paused ? "play.fill" : "pause.fill")
                    .font(.system(size: 11, weight: .bold))
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 28, height: 28)
                    .background(.quaternary.opacity(0.7), in: Circle())
            }
            .buttonStyle(.plain)
            .help(monitor.paused ? L("Tiếp tục") : L("Tạm dừng"))
        }
    }

    /// Glass card with a gradient ring and the value inside.
    private func stat(_ title: String, _ percent: Double, _ value: String, _ colors: [Color]) -> some View {
        VStack(spacing: 6) {
            ZStack {
                Circle().stroke(colors[0].opacity(0.14), lineWidth: 6)
                Circle().trim(from: 0, to: max(0.001, min(1, percent / 100)))
                    .stroke(AngularGradient(colors: colors + [colors[0]], center: .center),
                            style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: colors[0].opacity(0.4), radius: 3)
                    .animation(.smooth(duration: 0.6), value: percent)
                Text(value).font(.system(size: 13, weight: .bold, design: .rounded)).monospacedDigit()
                    .minimumScaleFactor(0.55).lineLimit(1).padding(9)
            }
            .frame(width: 64, height: 64)
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .glassCard(16)
    }

    @ViewBuilder private var warnings: some View {
        let list = Array(monitor.warnings.sorted { $0.severity == .review && $1.severity != .review }.prefix(5))
        if list.isEmpty {
            Label(L("Không có cảnh báo"), systemImage: "checkmark.shield").foregroundStyle(.secondary).font(.callout)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(String(format: L("%d cảnh báo"), monitor.warnings.count)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                ForEach(list) { i in
                    Button {
                        monitor.selection = i.id
                        open(Destination.monitor)
                    } label: {
                        HStack(spacing: 8) {
                            Image(nsImage: Icons.image(for: i.path)).resizable().frame(width: 18, height: 18)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(i.name).lineLimit(1)
                                Text(i.reasons.map(\.text).joined(separator: " · ")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            Circle().fill(i.severity.tint).frame(width: 7, height: 7)
                        }
                        .contentShape(Rectangle())
                        .padding(.vertical, 4).padding(.horizontal, 6)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func open(_ destination: String) {
        UserDefaults.standard.set(destination, forKey: Destination.key)
        openWindow(id: "monitor")
        NSApp.activate()
    }
}

/// Glass tile with a gradient icon and a short title; lifts slightly on hover.
struct QuickAction: View {
    let title: String, icon: String, colors: [Color]
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                GradientIcon(symbol: icon, colors: colors, size: 32)
                Text(title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .glassCard(14)
            .scaleEffect(hover ? 1.05 : 1)
            .animation(.snappy(duration: 0.18), value: hover)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}
