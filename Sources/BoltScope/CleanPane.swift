import SwiftUI
import MonitorCore

@MainActor @Observable final class CleanModel {
    var categories = [CleanCategory]()
    var chosen = Set<String>()
    let scanID = Latest()
    var work: Task<Void, Never>?
    var progress = ""
    var scanned = false
    var confirm = false
    var result: DiskResult?
    var detail: String?
}

/// Like `mo clean`: caches, logs, browsers, developer tools, leftovers of removed apps,
/// large items and the Trash, all selectable. One big scan, cards per category, one big button.
struct CleanPane: View {
    @Environment(Monitor.self) private var monitor
    @Bindable var model: CleanModel

    private var targets: [DiskTarget] { model.categories.flatMap(\.targets) }
    private var selected: [DiskTarget] { targets.filter { model.chosen.contains($0.id) } }
    private var total: Int64 { selected.reduce(0) { $0 + $1.size } }
    private var found: Int64 { model.categories.reduce(0) { $0 + $1.size } }
    private var visible: [CleanCategory] {
        model.categories.filter { !$0.targets.isEmpty || $0.needsAccess || !$0.errors.isEmpty }
    }

    var body: some View {
        ZStack {
            if let r = model.result {
                DoneView(result: r, colors: Self.hero) { model.result = nil }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if model.work != nil {
                scanning.transition(.opacity)
            } else if !model.scanned {
                start.transition(.opacity)
            } else {
                results.transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.35), value: model.work == nil)
        .animation(.smooth(duration: 0.35), value: model.result == nil)
        .animation(.smooth(duration: 0.35), value: model.scanned)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .confirmationDialog(String(format: L("Dọn %@?"), bytes(total)), isPresented: $model.confirm) {
            Button(L("Dọn dẹp"), role: .destructive) { clean() }
            Button(L("Huỷ"), role: .cancel) {}
        } message: {
            Text(confirmation)
        }
        .sheet(isPresented: Binding(get: { model.detail != nil }, set: { if !$0 { model.detail = nil } })) {
            if let c = model.categories.first(where: { $0.id == model.detail }) { details(c) }
        }
    }

    // MARK: States

    private var start: some View {
        VStack(spacing: 22) {
            Orb(symbol: "sparkles", colors: Self.hero, size: 170)
            VStack(spacing: 8) {
                Text(L("Tìm thứ có thể dọn")).font(.title.weight(.semibold))
                Text(L("Cache, nhật ký, trình duyệt, công cụ lập trình, file sót của ứng dụng đã gỡ và Thùng rác. Chưa xoá gì cho đến khi bạn xác nhận."))
                    .foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 440)
            }
            BigButton(title: L("Quét"), colors: Self.hero, symbol: "magnifyingglass") { scan() }
        }
        .padding(30)
    }

    private var scanning: some View {
        VStack(spacing: 22) {
            Orb(symbol: "magnifyingglass", colors: Self.hero, size: 170, spinning: true)
            VStack(spacing: 6) {
                Text(L("Đang quét…")).font(.title2.weight(.semibold))
                Text(model.progress).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle).frame(maxWidth: 420)
                    .contentTransition(.opacity).animation(.default, value: model.progress)
            }
            Button(L("Huỷ")) { model.work?.cancel() }.glassButton().controlSize(.large)
        }
        .padding(30)
    }

    private var results: some View {
        VStack(spacing: 0) {
            header
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ForEach(CleanSection.allCases, id: \.self) { section in
                        let items = visible.filter { $0.section == section }
                        if !items.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                HStack {
                                    Text(section.title).font(.headline)
                                    Spacer()
                                    Text(bytes(items.reduce(0) { $0 + $1.size })).monospacedDigit().foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 4)
                                LazyVGrid(columns: [GridItem(.adaptive(minimum: 230), spacing: 12)], spacing: 12) {
                                    ForEach(items) { card($0) }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 130)
            }
            .overlay(alignment: .bottom) { cleanBar }
        }
    }

    private var header: some View {
        HStack(spacing: 18) {
            Orb(symbol: "sparkles", colors: Self.hero, size: 64)
            VStack(alignment: .leading, spacing: 2) {
                Text(bytes(found))
                    .font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(LinearGradient(colors: Self.hero, startPoint: .leading, endPoint: .trailing))
                Text(String(format: L("Tìm thấy %@ có thể dọn"), bytes(found))).foregroundStyle(.secondary)
            }
            Spacer()
            Button(L("Bỏ chọn")) { model.chosen.removeAll() }.buttonStyle(.borderless).disabled(model.chosen.isEmpty)
            Button { scan() } label: { Label(L("Quét lại"), systemImage: "arrow.clockwise") }.glassButton()
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
    }

    private var cleanBar: some View {
        FloatingBar(value: bytes(total), caption: String(format: L("%d mục đã chọn"), selected.count),
                    action: L("Dọn dẹp"), colors: Self.hero, symbol: "sparkles", busy: monitor.cleaning,
                    disabled: model.chosen.isEmpty) { model.confirm = true }
    }

    // MARK: Cards

    private func card(_ c: CleanCategory) -> some View {
        let ids = c.targets.filter { !$0.recent }.map(\.id)
        let picked = c.targets.filter { model.chosen.contains($0.id) }.count
        let on = !ids.isEmpty && picked >= ids.count
        let colors = Self.colors(c.section)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                Image(systemName: c.icon)
                    .font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 42, height: 42)
                    .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .shadow(color: colors[0].opacity(0.3), radius: 6, y: 3)
                Spacer()
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(c.title).font(.headline).lineLimit(1)
                    if c.warning != nil { Badge(text: L("Cân nhắc"), tint: .orange) }
                }
                Text(c.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
            }
            HStack(alignment: .lastTextBaseline) {
                if c.needsAccess {
                    Button(L("Cấp quyền…")) { openFullDiskAccess() }.controlSize(.small)
                        .help(L("Cần quyền truy cập toàn bộ ổ đĩa"))
                } else if c.targets.isEmpty, let e = c.errors.first {
                    Text(e).font(.caption).foregroundStyle(.orange).lineLimit(1)
                } else {
                    Text(c.targets.allSatisfy { $0.kind == .snapshot } ? String(format: L("%d snapshot"), c.targets.count) : bytes(c.size))
                        .font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
                }
                Spacer()
                if !c.targets.isEmpty {
                    Text(picked > 0 && !on ? "\(picked)/\(c.targets.count)" : "\(c.targets.count)")
                        .font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.tertiary)
                }
            }
        }
        .padding(14)
        .glassCard(18, tint: on ? colors[0] : nil)
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
            .strokeBorder(on ? colors[0].opacity(0.55) : .clear, lineWidth: 1.5))
        .contentShape(RoundedRectangle(cornerRadius: 18))
        .onTapGesture { if !c.targets.isEmpty { model.detail = c.id } }
        // Above the card, so a click on the check only selects; anywhere else opens the list.
        .overlay(alignment: .topTrailing) {
            if !c.targets.isEmpty {
                Check(on: on, partial: picked > 0 && !on, tint: colors[0], inset: 10) {
                    if on || picked > 0 { model.chosen.subtract(c.targets.map(\.id)) } else { model.chosen.formUnion(ids) }
                }
                .padding(4)
                .help(on ? L("Bỏ chọn") : L("Chọn tất cả"))
            }
        }
        .hoverLift()
        .animation(.snappy(duration: 0.2), value: on)
    }

    private func details(_ c: CleanCategory) -> some View {
        let colors = Self.colors(c.section)
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                IconTile(symbol: c.icon, tint: colors[0], size: 36)
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.title).font(.headline)
                    Text(c.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                Text(bytes(c.targets.filter { model.chosen.contains($0.id) }.reduce(0) { $0 + $1.size }))
                    .font(.title3.weight(.semibold)).monospacedDigit()
            }
            .padding(16)
            if let w = c.warning {
                Label(w, systemImage: "exclamationmark.triangle.fill").font(.caption).foregroundStyle(.orange)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 16).padding(.bottom, 8)
            }
            Divider()
            List {
                ForEach(c.targets.sorted { $0.size > $1.size }) { t in
                    HStack(spacing: 8) {
                        Toggle("", isOn: $model.chosen.contains(t.id)).labelsHidden().toggleStyle(.checkbox)
                        Text(t.label).lineLimit(1).truncationMode(.middle).help(t.id)
                        if t.recent { Badge(text: L("Gần đây"), tint: .orange) }
                        Spacer()
                        Text(t.kind == .snapshot ? "—" : bytes(t.size)).monospacedDigit().foregroundStyle(.secondary)
                        if t.kind != .snapshot {
                            Button { showInFinder(t.id) } label: { Image(systemName: "magnifyingglass") }
                                .buttonStyle(.borderless).help(L("Hiện trong Finder"))
                        }
                    }
                }
                ForEach(c.errors.prefix(5), id: \.self) { Text($0).font(.caption).foregroundStyle(.orange).lineLimit(2) }
            }
            .listStyle(.inset)
            Divider()
            HStack {
                Button(L("Chọn tất cả")) { model.chosen.formUnion(c.targets.filter { !$0.recent }.map(\.id)) }
                Button(L("Bỏ chọn")) { model.chosen.subtract(c.targets.map(\.id)) }
                Spacer()
                Button(L("Xong")) { model.detail = nil }.keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .frame(width: 560, height: 500)
    }

    // MARK: Logic

    /// Cache deletion is permanent; warnings of selected large categories are repeated here.
    private var confirmation: String {
        var lines = [L("Cache và các mục đã chọn bị xoá hẳn, không vào Thùng rác. File sót của ứng dụng đã gỡ được chuyển vào Thùng rác.")]
        for c in model.categories where c.warning != nil && c.targets.contains(where: { model.chosen.contains($0.id) }) {
            lines.append("• " + c.title + ": " + (c.warning ?? ""))
        }
        if selected.contains(where: { $0.kind == .admin || $0.kind == .snapshot }) { lines.append(L("macOS sẽ hỏi mật khẩu quản trị.")) }
        return lines.joined(separator: "\n")
    }

    static let hero: [Color] = [Color(red: 0.36, green: 0.42, blue: 1.0), Color(red: 0.78, green: 0.35, blue: 0.95)]

    static func colors(_ s: CleanSection) -> [Color] {
        switch s {
        case .system: [Color(red: 0.35, green: 0.55, blue: 1.0), Color(red: 0.2, green: 0.8, blue: 0.95)]
        case .browsers: [Color(red: 0.2, green: 0.5, blue: 1.0), Color(red: 0.45, green: 0.35, blue: 1.0)]
        case .apps: [Color(red: 0.6, green: 0.35, blue: 1.0), Color(red: 0.95, green: 0.4, blue: 0.8)]
        case .developer: [Color(red: 1.0, green: 0.55, blue: 0.2), Color(red: 1.0, green: 0.35, blue: 0.4)]
        case .leftovers: [Color(red: 1.0, green: 0.35, blue: 0.6), Color(red: 0.85, green: 0.3, blue: 1.0)]
        case .large: [Color(red: 1.0, green: 0.3, blue: 0.35), Color(red: 1.0, green: 0.55, blue: 0.3)]
        case .trash: [Color(red: 0.45, green: 0.5, blue: 0.6), Color(red: 0.65, green: 0.7, blue: 0.8)]
        }
    }

    private func scan() {
        model.work?.cancel()
        let id = model.scanID.begin()
        model.result = nil
        model.progress = L("Đang quét…")
        model.work = Task {
            do {
                let found = try await Disk.scan { title in
                    Task { @MainActor in
                        guard model.scanID.current(id), model.work?.isCancelled == false else { return }
                        model.progress = title
                    }
                }
                try Task.checkCancellation()
                guard model.scanID.current(id) else { return }
                model.categories = found
                model.chosen = Set(found.flatMap(\.automaticIDs))
                model.scanned = true
            } catch {}
            if model.scanID.finish(id) { model.work = nil }
        }
    }

    private func clean() {
        let list = selected
        guard !monitor.cleaning, !list.isEmpty else { return }
        monitor.cleaning = true
        Task {
            let r = await Disk.clean(list)
            var categories = model.categories
            let affected = r.removedIDs.union(r.retryIDs)
            for i in categories.indices where categories[i].targets.contains(where: { affected.contains($0.id) }) {
                categories[i].targets = await r.updating(categories[i].targets)
            }
            model.categories = categories
            model.chosen.subtract(affected)
            monitor.analyzeModel.invalidate(affected)
            model.result = r
            monitor.cleaning = false
            monitor.refreshIfRunning()
        }
    }
}
