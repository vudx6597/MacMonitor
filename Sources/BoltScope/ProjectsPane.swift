import SwiftUI
import MonitorCore

@MainActor @Observable final class ProjectsModel {
    var found = [DiskTarget]()
    var chosen = Set<String>()
    let scanID = Latest()
    var work: Task<Void, Never>?
    var progress = ""
    var scanned = false
    var confirm = false
    var result: DiskResult?
    var warning: String?
}

/// Like `mo purge`: dependency and build folders inside the user's project folders.
struct ProjectsPane: View {
    @Environment(Monitor.self) private var monitor
    @AppStorage("projectDirectories") private var saved = ""
    @Bindable var model: ProjectsModel

    private var roots: [String] {
        let extra = saved.split(separator: "\n").map(String.init)
        return Array(NSOrderedSet(array: Disk.defaults + extra)) as? [String] ?? extra
    }
    private var selected: [DiskTarget] { Disk.inProjects(model.found.filter { model.chosen.contains($0.id) }, roots: roots) }
    private var total: Int64 { selected.reduce(0) { $0 + $1.size } }

    private let colors = Pane.projects.colors

    var body: some View {
        ZStack {
            if let r = model.result {
                DoneView(result: r, colors: colors) { model.result = nil }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if model.work != nil {
                StageView(symbol: "magnifyingglass", colors: colors, title: L("Đang quét…"),
                          message: model.progress.replacingOccurrences(of: NSHomeDirectory(), with: "~"), spinning: true) {
                    Button(L("Huỷ")) { model.work?.cancel() }.glassButton().controlSize(.large)
                }
                .transition(.opacity)
            } else if !model.scanned {
                StageView(symbol: "shippingbox", colors: colors, title: L("Dọn thư mục build của dự án"),
                          message: L("Chỉ lấy thư mục nằm cạnh tệp dự án (package.json, Cargo.toml, Package.swift…). Thư mục sửa trong 7 ngày gần đây không được chọn sẵn.")) {
                    VStack(spacing: 16) {
                        folders
                        BigButton(title: L("Quét"), colors: colors, symbol: "magnifyingglass") { scan() }.disabled(roots.isEmpty)
                    }
                }
                .transition(.opacity)
            } else if model.found.isEmpty {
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
        .animation(.smooth(duration: 0.35), value: model.work == nil)
        .animation(.smooth(duration: 0.35), value: model.result == nil)
        .animation(.smooth(duration: 0.35), value: model.scanned)
        .confirmationDialog(String(format: L("Xoá %d thư mục (%@)?"), selected.count, bytes(total)), isPresented: $model.confirm) {
            Button(L("Xoá vĩnh viễn"), role: .destructive) { clean() }
            Button(L("Huỷ"), role: .cancel) {}
        } message: {
            Text(L("Các thư mục này được tạo lại khi bạn cài lại thư viện hoặc build lại dự án."))
        }
    }

    private var results: some View {
        VStack(spacing: 0) {
            HeroHeader(symbol: "shippingbox", colors: colors, value: bytes(model.found.reduce(0) { $0 + $1.size }),
                       caption: String(format: L("%d thư mục · %@"), model.found.count, bytes(model.found.reduce(0) { $0 + $1.size }))) {
                Button(L("Chọn tất cả")) { model.chosen = Set(model.found.map(\.id)) }.buttonStyle(.borderless)
                Button(L("Bỏ chọn")) { model.chosen.removeAll() }.buttonStyle(.borderless).disabled(model.chosen.isEmpty)
                Button { scan() } label: { Label(L("Quét lại"), systemImage: "arrow.clockwise") }.glassButton()
            }
            folders.padding(.bottom, 8)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 250), spacing: 12)], spacing: 12) {
                    ForEach(model.found) { card($0) }
                }
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 130)
            }
            .overlay(alignment: .bottom) {
                FloatingBar(value: bytes(total), caption: String(format: L("%d mục đã chọn"), selected.count),
                            action: L("Xoá"), colors: colors, symbol: "trash", busy: monitor.cleaning, disabled: model.chosen.isEmpty) { model.confirm = true }
            }
        }
    }

    private func card(_ t: DiskTarget) -> some View {
        let on = model.chosen.contains(t.id)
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
        if model.chosen.contains(id) { model.chosen.remove(id) } else { model.chosen.insert(id) }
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
                if let warning = model.warning { Text(warning).font(.caption).foregroundStyle(.orange) }
            }
            .padding(.horizontal, 20)
        }
        .fixedSize(horizontal: false, vertical: true)
        .disabled(model.work != nil || monitor.cleaning)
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
        model.warning = nil
        for url in panel.urls {
            guard Disk.projectRoot(url.path) else { model.warning = L("Thư mục không được phép"); continue }
            if !roots.contains(url.path) { saved += (saved.isEmpty ? "" : "\n") + url.path }
        }
    }

    private func remove(_ r: String) {
        saved = saved.split(separator: "\n").map(String.init).filter { $0 != r }.joined(separator: "\n")
        model.found = Disk.inProjects(model.found, roots: roots)
        model.chosen.formIntersection(model.found.map(\.id))
    }

    private func scan() {
        model.work?.cancel()
        let id = model.scanID.begin()
        model.result = nil
        let list = roots
        model.work = Task {
            do {
                let targets = try await Disk.projects(roots: list) { p in
                    Task { @MainActor in
                        guard model.scanID.current(id), model.work?.isCancelled == false else { return }
                        model.progress = p
                    }
                }
                try Task.checkCancellation()
                guard model.scanID.current(id) else { return }
                model.found = Disk.inProjects(targets, roots: roots)
                model.chosen = Set(model.found.filter { !$0.recent }.map(\.id))
                model.scanned = true
            } catch {}
            if model.scanID.finish(id) { model.work = nil }
        }
    }

    private func clean() {
        let list = selected, current = roots
        guard !monitor.cleaning, !list.isEmpty else { return }
        monitor.cleaning = true
        Task {
            let r = await Disk.clean(list, roots: current)
            model.found = await r.updating(model.found)
            let affected = r.removedIDs.union(r.retryIDs)
            model.chosen.subtract(affected)
            monitor.analyzeModel.invalidate(affected)
            model.result = r
            monitor.cleaning = false
            monitor.refreshIfRunning()
        }
    }
}
