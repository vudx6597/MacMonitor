import SwiftUI
import MonitorCore

@main struct MacMonitorApp: App {
    @State private var monitor = Monitor()

    var body: some Scene {
        Window("MacMonitor", id: "monitor") {
            Dashboard()
                .environment(monitor)
                .id(monitor.language) // rebuild every label when the language changes
                .onAppear { if Snapshot.requested { Snapshot.run(monitor) } }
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

/// Compact glass panel shown from the menu bar.
struct MenuPanel: View {
    @Environment(Monitor.self) private var monitor
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let s = monitor.system ?? SystemSample()
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("MacMonitor").font(.headline)
                Spacer()
                Button { monitor.paused.toggle() } label: {
                    Image(systemName: monitor.paused ? "play.fill" : "pause.fill")
                }
                .glassButton().controlSize(.small)
                .help(monitor.paused ? L("Tiếp tục") : L("Tạm dừng"))
            }
            GlassGroup(spacing: 8) {
                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
                    GridRow {
                        mini("CPU", s.cpu.map { String(format: "%.0f%%", $0) } ?? "—", "cpu", .teal)
                        mini("RAM", String(format: "%.0f%%", s.memoryPercent), "memorychip", .indigo)
                    }
                    GridRow {
                        mini(L("Bộ nhớ ảo"), bytes(s.swapUsed, memory: true), "square.stack.3d.down.right", .purple)
                        mini(L("Ổ đĩa trống"), bytes(s.diskFree), "internaldrive", .blue)
                    }
                }
            }
            Divider()
            let list = Array(monitor.warnings.sorted { $0.severity == .review && $1.severity != .review }.prefix(6))
            if list.isEmpty {
                Label(L("Không có cảnh báo"), systemImage: "checkmark.shield").foregroundStyle(.secondary).font(.callout)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(list) { i in
                        Button {
                            monitor.selection = i.id
                            open()
                        } label: {
                            HStack(spacing: 8) {
                                Circle().fill(i.severity.tint).frame(width: 7, height: 7)
                                Image(nsImage: Icons.image(for: i.path)).resizable().frame(width: 16, height: 16)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(i.name).lineLimit(1)
                                    Text(i.reasons.map(\.text).joined(separator: " · ")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                            .padding(.vertical, 4).padding(.horizontal, 6)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            HStack {
                Button(L("Mở MacMonitor")) { open() }.glassButton(prominent: true)
                Spacer()
                Button(L("Thoát")) { NSApp.terminate(nil) }.glassButton().keyboardShortcut("q")
            }
        }
        .padding(16)
        .frame(width: 330)
    }

    private func mini(_ title: String, _ value: String, _ icon: String, _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Label(title, systemImage: icon).font(.caption2.weight(.medium)).foregroundStyle(.secondary)
            Text(value).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(14)
    }

    private func open() {
        openWindow(id: "monitor")
        NSApp.activate()
    }
}
