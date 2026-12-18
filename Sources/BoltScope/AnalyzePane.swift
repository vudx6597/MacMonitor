import SwiftUI
import Charts
import MonitorCore

@MainActor @Observable final class AnalyzeModel {
    var path = NSHomeDirectory()
    var nodes = [DiskNode]()
    let cache = PathCache<[DiskNode]>(limit: 64)
    var loading = false
    var cancelled = false
    var work: Task<Void, Never>?
    var trash: DiskNode?
    var error: String?

    func open(_ p: String) {
        work?.cancel()
        work = nil
        cancelled = false
        path = p
        if let hit = cache[p] { nodes = hit; loading = false; return }
        nodes = []
        loading = true
        work = Task { [self] in
            let found = await DiskNode.children(of: p)
            guard !Task.isCancelled else { return }
            cache[p] = found
            nodes = found
            loading = false
            work = nil
        }
    }

    func invalidate(_ paths: Set<String>) {
        for p in paths where p.hasPrefix("/") {
            cache.invalidate(p)
            if path == "/" || p == path || p.hasPrefix(path + "/") || path.hasPrefix(p + "/") {
                work?.cancel()
                work = nil
                loading = false
                nodes = []
            }
        }
    }
}

/// Like `mo analyze`: walk down the folders that take the most space.
struct AnalyzePane: View {
    @Environment(Monitor.self) private var monitor
    @Bindable var model: AnalyzeModel

    private static let colors: [Color] = [.blue, .indigo, .purple, .pink, .orange, .teal, .green, .mint]
    private var total: Int64 { model.nodes.reduce(0) { $0 + $1.size } }
    private var places: [(String, String)] {
        [(L("Thư mục nhà"), NSHomeDirectory()), (L("Ứng dụng"), "/Applications"),
         (L("Thư viện"), NSHomeDirectory() + "/Library"), (L("Toàn ổ đĩa"), "/System/Volumes/Data")]
    }

    private let tints = Pane.analyze.colors

    var body: some View {
        VStack(spacing: 0) {
            HeroHeader(symbol: "chart.pie", colors: tints, value: model.loading && model.nodes.isEmpty ? "…" : bytes(total),
                       caption: model.path.replacingOccurrences(of: NSHomeDirectory(), with: "~")) {
                Menu {
                    ForEach(places, id: \.1) { p in Button(p.0) { model.open(p.1) } }
                    Divider()
                    Button(L("Chọn thư mục…")) { choose() }
                } label: { Label(L("Vị trí"), systemImage: "folder") }
                .fixedSize()
                Button { model.cache[model.path] = nil; model.open(model.path) } label: { Image(systemName: "arrow.clockwise") }
                    .glassButton().help(L("Tính lại"))
            }
            crumbs
            if let error = model.error { ResultBanner(title: error, ok: false) { model.error = nil } }
            if model.loading && model.nodes.isEmpty {
                StageView(symbol: "chart.pie", colors: tints, title: L("Đang tính dung lượng…"),
                          message: model.path.replacingOccurrences(of: NSHomeDirectory(), with: "~"), spinning: true) {
                    Button(L("Huỷ")) { model.work?.cancel(); model.work = nil; model.loading = false; model.cancelled = true }.glassButton().controlSize(.large)
                }
            } else {
                HStack(alignment: .top, spacing: 16) {
                    chart.frame(width: 250).padding(16).glassCard(20)
                    list
                }
                .padding(.horizontal, 20).padding(.bottom, 16)
            }
        }
        .onChange(of: monitor.dashboardVisible, initial: true) { _, visible in
            if visible && !model.cancelled && !model.loading && model.cache[model.path] == nil { model.open(model.path) }
        }
        .confirmationDialog(String(format: L("Chuyển %@ vào Thùng rác?"), model.trash?.name ?? ""), isPresented: Binding(
            get: { model.trash != nil }, set: { if !$0 { model.trash = nil } }), presenting: model.trash) { n in
            Button(L("Chuyển vào Thùng rác"), role: .destructive) { Task { await remove(n) } }
            Button(L("Huỷ"), role: .cancel) {}
        } message: { n in
            Text(n.path + "\n" + bytes(n.size))
        }
    }

    /// Clickable path from the top of the chosen place.
    private var crumbs: some View {
        let parts = model.path.split(separator: "/").map(String.init)
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 2) {
                Button { up() } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.borderless).disabled(model.path == "/").padding(.trailing, 6)
                ForEach(parts.indices, id: \.self) { i in
                    let p = "/" + parts[...i].joined(separator: "/")
                    Button(parts[i]) { model.open(p) }.buttonStyle(.borderless)
                        .foregroundStyle(i == parts.count - 1 ? .primary : .secondary)
                    if i < parts.count - 1 { Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary) }
                }
            }
            .font(.callout)
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 10)
    }

    private var slices: [(String, Int64, Color)] {
        let top = model.nodes.prefix(7).enumerated().map { ($0.element.name, $0.element.size, Self.colors[$0.offset]) }
        let rest = model.nodes.dropFirst(7).reduce(0) { $0 + $1.size }
        return top + (rest > 0 ? [(L("Khác"), rest, Color.gray)] : [])
    }

    private var chart: some View {
        VStack(spacing: 14) {
            ZStack {
                Chart(slices, id: \.0) { s in
                    SectorMark(angle: .value("size", s.1), innerRadius: .ratio(0.62), angularInset: 1.5)
                        .foregroundStyle(s.2).cornerRadius(4)
                }
                .chartLegend(.hidden)
                VStack(spacing: 2) {
                    Text(bytes(total)).font(.title3.weight(.semibold)).monospacedDigit()
                    Text(String(format: L("%d mục"), model.nodes.count)).font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(height: 200)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(slices, id: \.0) { s in
                    HStack(spacing: 6) {
                        Circle().fill(s.2).frame(width: 8, height: 8)
                        Text(s.0).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Text(bytes(s.1)).monospacedDigit().foregroundStyle(.secondary)
                    }
                    .font(.caption)
                }
            }
            Spacer()
        }
    }

    private func color(_ i: Int) -> Color { i < 7 ? Self.colors[i] : .gray }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                ForEach(Array(model.nodes.enumerated()), id: \.element.id) { i, n in
                    let opens = n.folder && !n.name.hasSuffix(".app")
                    HStack(spacing: 12) {
                        Image(nsImage: NSWorkspace.shared.icon(forFile: n.path)).resizable().frame(width: 30, height: 30)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Text(n.name).font(.callout.weight(.medium)).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(bytes(n.size)).font(.system(.callout, design: .rounded).weight(.semibold)).monospacedDigit()
                            }
                            Fill(value: total == 0 ? 0 : Double(n.size) / Double(total), tint: color(i)).frame(height: 5)
                        }
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                            .opacity(opens ? 1 : 0)
                    }
                    .padding(.horizontal, 12).padding(.vertical, 10)
                    .glassCard(14)
                    .contentShape(RoundedRectangle(cornerRadius: 14))
                    .hoverLift()
                    .onTapGesture { if opens { model.open(n.path) } }
                    .contextMenu {
                        Button(L("Hiện trong Finder")) { showInFinder(n.path) }
                        if n.removable { Button(L("Chuyển vào Thùng rác…"), role: .destructive) { model.trash = n } }
                    }
                }
            }
            .padding(.vertical, 2)
        }
        .overlay(alignment: .top) { if model.loading { ProgressView().controlSize(.small).padding(6) } }
    }

    private func up() { model.open((model.path as NSString).deletingLastPathComponent) }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        if panel.runModal() == .OK, let url = panel.url { model.open(url.path) }
    }

    private func remove(_ n: DiskNode) async {
        guard !monitor.cleaning else { return }
        monitor.cleaning = true
        defer { monitor.cleaning = false }
        do {
            try await n.moveToTrash()
            // Parents now show a stale size; drop them so they are measured again.
            model.cache.invalidate(n.path)
            if model.path == (n.path as NSString).deletingLastPathComponent {
                model.nodes.removeAll { $0.id == n.id }
                model.cache[model.path] = model.nodes
            }
            monitor.refreshIfRunning()
        } catch {
            model.error = error.localizedDescription
        }
    }
}
