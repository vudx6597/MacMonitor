import SwiftUI
import MonitorCore

/// Where the main window is: the process monitor or one of the cleanup tools.
/// Stored as "monitor" or a `Pane` raw value.
enum Destination {
    static let key = "destination"
    static let monitor = "monitor"
}

/// Main window: a sidebar with every destination, live system stats above the content.
/// The sidebar is a plain column (not NavigationSplitView) so tables never slide under it.
struct Root: View {
    @Environment(Monitor.self) private var monitor
    @AppStorage(Destination.key) private var destination = Destination.monitor
    @AppStorage("sidebar") private var showSidebar = true
    @Namespace private var space
    /// Disk tools stay alive once opened, so their scans (and running work) survive switching away.
    /// Memory is live data and reloads each time it is shown.
    @State private var kept = [Pane]()

    var body: some View {
        HStack(spacing: 0) {
            if showSidebar {
                sidebar.transition(.move(edge: .leading).combined(with: .opacity))
                Divider()
            }
            VStack(spacing: 0) {
                SystemBar(open: { go($0.rawValue) })
                    .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 12)
                ZStack {
                    ForEach(kept, id: \.self) { p in
                        let on = destination == p.rawValue
                        Toolbox(pane: p)
                            .opacity(on ? 1 : 0)
                            .allowsHitTesting(on)
                            .accessibilityHidden(!on)
                    }
                    if destination == Pane.memory.rawValue {
                        Toolbox(pane: .memory)
                    } else if Pane(rawValue: destination) == nil {
                        Dashboard()
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
            }
        }
        .frame(minWidth: 980, minHeight: 640)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button { withAnimation(.snappy(duration: 0.3)) { showSidebar.toggle() } } label: {
                    Label(L("Thanh bên"), systemImage: "sidebar.left")
                }
                .keyboardShortcut("s", modifiers: [.command, .control])
                .help(L("Hiện hoặc ẩn thanh bên"))
            }
        }
        .onAppear {
            keep(destination)
            if Snapshot.requested { Snapshot.run(monitor) }
        }
        .onChange(of: destination) { keep(destination) }
    }

    private func keep(_ id: String) {
        if let p = Pane(rawValue: id), p != .memory, !kept.contains(p) { kept.append(p) }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            heading(L("Giám sát"))
            row(Destination.monitor, L("Tiến trình"), "waveform.path.ecg", .teal,
                badge: monitor.warnings.isEmpty ? nil : monitor.warnings.count)
            heading(L("Dọn dẹp")).padding(.top, 12)
            ForEach(Pane.allCases) { p in row(p.rawValue, p.title, p.icon, p.tint) }
            Spacer()
        }
        .padding(.horizontal, 10).padding(.vertical, 12)
        .frame(width: 212)
        .background(.background.secondary.opacity(0.5))
        .disabled(monitor.cleaning)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
            .padding(.horizontal, 8).padding(.bottom, 4)
    }

    private func row(_ id: String, _ title: String, _ icon: String, _ tint: Color, badge: Int? = nil) -> some View {
        let on = destination == id
        return Button { go(id) } label: {
            HStack(spacing: 10) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(on ? .white : tint)
                    .frame(width: 26, height: 26)
                    .background {
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(on ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(tint.opacity(0.13)))
                    }
                Text(title).font(.callout.weight(on ? .semibold : .regular)).lineLimit(1)
                Spacer(minLength: 0)
                if let badge {
                    Text("\(badge)").font(.caption2.weight(.bold)).monospacedDigit()
                        .foregroundStyle(.white).padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Color.pink, in: Capsule())
                        .contentTransition(.numericText())
                }
            }
            .padding(6)
            .background {
                if on {
                    RoundedRectangle(cornerRadius: 10, style: .continuous).fill(.quaternary.opacity(0.8))
                        .matchedGeometryEffect(id: "selection", in: space)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func go(_ id: String) {
        withAnimation(.snappy(duration: 0.3)) { destination = id }
    }
}
