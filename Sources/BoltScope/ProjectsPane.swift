import SwiftUI
import MonitorCore

/// Like `mo purge`: dependency and build folders inside the user's project folders.
struct ProjectsPane: View {
    @Environment(Monitor.self) private var monitor
    @AppStorage("projectDirectories") private var saved = ""
    @State private var found = [DiskTarget]()
    @State private var chosen = Set<String>()
    @State private var work: Task<Void, Never>?
    @State private var progress = ""
    @State private var scanned = false
    @State private var confirm = false
    @State private var result: DiskResult?
    @State private var warning: String?

    private var roots: [String] {
        let extra = saved.split(separator: "\n").map(String.init)
        return Array(NSOrderedSet(array: Disk.defaults + extra)) as? [String] ?? extra
    }
    private var selected: [DiskTarget] { Disk.inProjects(found.filter { chosen.contains($0.id) }, roots: roots) }
    private var total: Int64 { selected.reduce(0) { $0 + $1.size } }

    private let colors = Pane.projects.colors

    var body: some View {
        ZStack {
            if let r = result {
                DoneView(result: r, colors: colors) { result = nil }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if work != nil {
                StageView(symbol: "magnifyingglass", colors: colors, title: L("Đang quét…"),
                          message: progress.replacingOccurrences(of: NSHomeDirectory(), with: "~"), spinning: true) {
                    Button(L("Huỷ")) { work?.cancel() }.glassButton().controlSize(.large)
                }
                .transition(.opacity)
            } else if !scanned {
                StageView(symbol: "shippingbox", colors: colors, title: L("Dọn thư mục build của dự án"),
                          message: L("Chỉ lấy thư mục nằm cạnh tệp dự án (package.json, Cargo.toml, Package.swift…). Thư mục sửa trong 7 ngày gần đây không được chọn sẵn.")) {
                    VStack(spacing: 16) {
                        folders
                        BigButton(title: L("Quét"), colors: colors, symbol: "magnifyingglass") { scan() }.disabled(roots.isEmpty)
                    }
                }
                .transition(.opacity)
            } else if found.isEmpty {
                StageView(symbol: "checkmark", colors: [.green, .mint], title: L("Không tìm thấy gì"),
                          message: L("Thêm thư mục khác chứa dự án của bạn.")) {
                    VStack(spacing: 16) {
                        folders
                        BigButton(title: L("Quét lại"), colors: colors, symbol: "arrow.clockwise") { scan() }
                    }
                }
                .transition(.opacity)
            } else {
                results.transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.35), value: work == nil)
        .animation(.smooth(duration: 0.35), value: result == nil)
        .animation(.smooth(duration: 0.35), value: scanned)
        .onDisappear { work?.cancel() }
        .confirmationDialog(String(format: L("Xoá %d thư mục (%@)?"), selected.count, bytes(total)), isPresented: $confirm) {
            Button(L("Xoá vĩnh viễn"), role: .destructive) { clean() }
            Button(L("Huỷ"), role: .cancel) {}
        } message: {
            Text(L("Các thư mục này được tạo lại khi bạn cài lại thư viện hoặc build lại dự án."))
        }
    }

    private var results: some View {
        VStack(spacing: 0) {
            HeroHeader(symbol: "shippingbox", colors: colors, value: bytes(found.reduce(0) { $0 + $1.size }),
                       caption: String(format: L("%d thư mục · %@"), found.count, bytes(found.reduce(0) { $0 + $1.size }))) {
                Button(L("Chọn tất cả")) { chosen = Set(found.map(\.id)) }.buttonStyle(.borderless)
                Button(L("Bỏ chọn")) { chosen.removeAll() }.buttonStyle(.borderless).disabled(chosen.isEmpty)
                Button { scan() } label: { Label(L("Quét lại"), systemImage: "arrow.clockwise") }.glassButton()
            }
            folders.padding(.bottom, 8)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12)], spacing: 12) {
                    ForEach(found) { card($0) }
                }
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 130)
            }
            .overlay(alignment: .bottom) {
                FloatingBar(value: bytes(total), caption: String(format: L("%d mục đã chọn"), selected.count),
                            action: L("Xoá"), colors: colors, symbol: "trash", busy: monitor.cleaning, disabled: chosen.isEmpty) { confirm = true }
            }
        }
    }

    private func card(_ t: DiskTarget) -> some View {
        let on = chosen.contains(t.id)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                GradientIcon(symbol: icon(t.id), colors: colors, size: 38)
                Spacer()
                Check(on: on, partial: false, tint: colors[0]) { toggle(t.id) }
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(t.label).font(.headline).lineLimit(1).truncationMode(.middle)
                    if t.recent { Badge(text: L("Gần đây"), tint: .orange) }
                }
                Text(t.id.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                    .font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.head)
            }
            Text(bytes(t.size)).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(selected: on, tint: colors[0])
        .onTapGesture { toggle(t.id) }
        .contextMenu { Button(L("Hiện trong Finder")) { showInFinder(t.id) } }
    }

    private func toggle(_ id: String) {
        if chosen.contains(id) { chosen.remove(id) } else { chosen.insert(id) }
    }

    /// Chips for the folders that are searched, with add and remove.
    private var folders: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(roots, id: \.self) { r in
                    HStack(spacing: 4) {
                        Image(systemName: "folder").foregroundStyle(.orange)
                        Text(r.replacingOccurrences(of: NSHomeDirectory(), with: "~"))
                        if !Disk.defaults.contains(r) {
                            Button { remove(r) } label: { Image(systemName: "xmark.circle.fill") }
                                .buttonStyle(.borderless).foregroundStyle(.secondary)
                        }
                    }
                    .font(.caption)
                    .padding(.horizontal, 8).padding(.vertical, 4)
                    .background(.quaternary.opacity(0.5), in: Capsule())
                }
                Button { add() } label: { Label(L("Thêm thư mục…"), systemImage: "plus") }
                    .buttonStyle(.borderless).font(.caption)
                if let warning { Text(warning).font(.caption).foregroundStyle(.orange) }
            }
            .padding(.horizontal, 20)
        }
        .fixedSize(horizontal: false, vertical: true)
        .disabled(work != nil || monitor.cleaning)
    }

    private func icon(_ path: String) -> String {
        switch (path as NSString).lastPathComponent {
        case "node_modules": "shippingbox"
        case ".venv", "venv", "__pycache__", ".pytest_cache", ".mypy_cache", ".ruff_cache", ".tox": "chevron.left.forwardslash.chevron.right"
        case "Pods": "cube"
        default: "hammer"
        }
    }

    private func add() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = true
        guard panel.runModal() == .OK else { return }
        warning = nil
        for url in panel.urls {
            guard Disk.projectRoot(url.path) else { warning = L("Thư mục không được phép"); continue }
            if !roots.contains(url.path) { saved += (saved.isEmpty ? "" : "\n") + url.path }
        }
    }

    private func remove(_ r: String) {
        saved = saved.split(separator: "\n").map(String.init).filter { $0 != r }.joined(separator: "\n")
        found = Disk.inProjects(found, roots: roots)
        chosen.formIntersection(found.map(\.id))
    }

    private func scan(keepResult: Bool = false) {
        work?.cancel()
        if !keepResult { result = nil }
        let list = roots
        work = Task {
            do {
                let targets = try await Disk.projects(roots: list) { p in Task { @MainActor in progress = p } }
                found = Disk.inProjects(targets, roots: roots)
                chosen = Set(found.filter { !$0.recent }.map(\.id))
                scanned = true
            } catch {}
            work = nil
        }
    }

    private func clean() {
        let list = selected, current = roots
        guard !monitor.cleaning, !list.isEmpty else { return }
        monitor.cleaning = true
        Task {
            result = await Disk.clean(list, roots: current)
            monitor.cleaning = false
            monitor.refreshIfRunning()
            scan(keepResult: true)
        }
    }
}
