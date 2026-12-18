import SwiftUI
import MonitorCore

/// The tools window: RAM, cleanup, projects, uninstall, optimize and disk explorer,
/// like Mole's `clean`, `purge`, `uninstall`, `optimize` and `analyze`.
enum Pane: String, CaseIterable, Identifiable {
    case memory, clean, projects, uninstall, optimize, analyze
    var id: String { rawValue }

    var title: String {
        switch self {
        case .memory: L("Bộ nhớ RAM")
        case .clean: L("Dọn dẹp")
        case .projects: L("Dự án")
        case .uninstall: L("Gỡ ứng dụng")
        case .optimize: L("Tối ưu")
        case .analyze: L("Phân tích ổ đĩa")
        }
    }
    var icon: String {
        switch self {
        case .memory: "memorychip"
        case .clean: "sparkles"
        case .projects: "hammer"
        case .uninstall: "xmark.bin"
        case .optimize: "gauge.with.dots.needle.67percent"
        case .analyze: "chart.pie"
        }
    }
    var tint: Color {
        switch self {
        case .memory: .indigo
        case .clean: .teal
        case .projects: .orange
        case .uninstall: .pink
        case .optimize: .green
        case .analyze: .blue
        }
    }
}

/// The chosen cleanup tool.
struct Toolbox: View {
    @Environment(Monitor.self) private var monitor
    let pane: Pane

    var body: some View {
        switch pane {
        case .memory: MemoryPane()
        case .clean: CleanPane(model: monitor.cleanModel)
        case .projects: ProjectsPane(model: monitor.projectsModel)
        case .uninstall: UninstallPane(model: monitor.uninstallModel)
        case .optimize: OptimizePane(model: monitor.optimizeModel)
        case .analyze: AnalyzePane(model: monitor.analyzeModel)
        }
    }
}

// MARK: Shared pieces

struct Meter: View {
    let title: String, value: Double, text: String, tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).foregroundStyle(.secondary)
                Spacer()
                Text(text).monospacedDigit()
            }
            .font(.caption)
            Fill(value: value, tint: tint).frame(height: 5)
        }
    }
}

/// Thin progress capsule.
struct Fill: View {
    let value: Double, tint: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(tint.gradient).frame(width: max(0, min(1, value)) * g.size.width)
            }
        }
    }
}

/// Rounded coloured square with a symbol, like System Settings.
struct IconTile: View {
    let symbol: String, tint: Color
    var size: CGFloat = 28
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.5, weight: .semibold))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(tint.gradient, in: RoundedRectangle(cornerRadius: size * 0.26, style: .continuous))
    }
}

/// Title row at the top of each pane.
struct PaneHeader<Trailing: View>: View {
    let pane: Pane
    let subtitle: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 14) {
            IconTile(symbol: pane.icon, tint: pane.tint, size: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(pane.title).font(.title2.weight(.semibold))
                Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, 20).padding(.vertical, 14)
    }
}

/// Bottom bar with a summary and the main action.
struct ActionBar<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        HStack(spacing: 12) { content }
            .padding(.horizontal, 20).padding(.vertical, 12)
            .background(.bar)
            .overlay(alignment: .top) { Divider() }
    }
}

/// Green or orange banner after an action.
struct ResultBanner: View {
    let title: String
    var details: [String] = []
    var ok = true
    var close: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(ok ? .green : .orange).font(.title3)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).fontWeight(.semibold)
                if !details.isEmpty {
                    DisclosureGroup(String(format: L("%d mục bị bỏ qua"), details.count)) {
                        Text(details.prefix(40).joined(separator: "\n"))
                            .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.caption)
                }
            }
            Spacer()
            Button { close() } label: { Image(systemName: "xmark") }.buttonStyle(.borderless)
        }
        .padding(12)
        .background((ok ? Color.green : Color.orange).opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 20).padding(.bottom, 8)
    }
}

/// Small capsule label.
struct Badge: View {
    let text: String, tint: Color
    var body: some View {
        Text(text).font(.caption2.weight(.semibold)).foregroundStyle(tint)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(tint.opacity(0.14), in: Capsule())
    }
}

/// Large empty state with one action.
struct StartView: View {
    let pane: Pane, title: String, message: String, action: String
    var run: () -> Void
    var body: some View {
        VStack(spacing: 14) {
            IconTile(symbol: pane.icon, tint: pane.tint, size: 72)
            Text(title).font(.title3.weight(.semibold))
            Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 420)
            Button(action, action: run).glassButton(prominent: true).controlSize(.large)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Grey line with a spinner and what is being scanned.
struct Working: View {
    let text: String
    var cancel: (() -> Void)?
    var body: some View {
        VStack(spacing: 12) {
            ProgressView()
            Text(text).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            if let cancel { Button(L("Huỷ"), action: cancel).buttonStyle(.borderless) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity).padding()
    }
}

func showInFinder(_ path: String) {
    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
}

func openFullDiskAccess() {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
        NSWorkspace.shared.open(url)
    }
}

extension Binding where Value: SetAlgebra {
    func contains(_ value: Value.Element) -> Binding<Bool> {
        Binding<Bool>(
            get: { wrappedValue.contains(value) },
            set: { on in if on { wrappedValue.insert(value) } else { wrappedValue.remove(value) } })
    }
}
