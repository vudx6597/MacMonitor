import SwiftUI
import UniformTypeIdentifiers
import MonitorCore

struct Dashboard: View {
    @Environment(Monitor.self) private var monitor
    @State private var sort = [KeyPathComparator(\Item.cpu, order: .reverse)]
    @State private var query = ""
    @AppStorage("treeView") private var asTree = true
    @State private var request: Request?
    @State private var busy = false

    private var treeMode: Bool { asTree && query.isEmpty }

    private final class TableCache {
        var key: TableKey?
        var rows = [Item]()
        var own = [String: Item]()
    }

    private struct TableKey: Equatable {
        let revision: Int
        let query: String
        let tree: Bool
        let sort: [KeyPathComparator<Item>]
    }

    @State private var cached = TableCache()

    private var visible: [Item] {
        let key = TableKey(revision: monitor.revision, query: query, tree: treeMode, sort: sort)
        if cached.key == key { return cached.rows }
        if cached.key?.revision != key.revision { cached.own = own }
        cached.key = key
        let list = monitor.items.filter {
            query.isEmpty || $0.path.localizedCaseInsensitiveContains(query) || String($0.pid).contains(query)
        }
        // In the tree a parent shows (and sorts by) the sum of its whole group.
        cached.rows = treeMode ? tree(list.map(\.summed).sorted(using: sort)) : list.sorted(using: sort)
        return cached.rows
    }

    /// Own values by id, for tooltips when a row shows group totals.
    private var own: [String: Item] { Dictionary(monitor.items.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }

    private var selected: Item? { monitor.items.first { $0.id == monitor.selection } }

    static let colors = [Color(red: 0.2, green: 0.8, blue: 0.75), Color(red: 0.25, green: 0.45, blue: 1.0)]
    private static let alert = [Color(red: 1.0, green: 0.6, blue: 0.2), Color(red: 1.0, green: 0.3, blue: 0.4)]

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                header
                if !monitor.warnings.isEmpty { strip }
                Divider()
                table
                    .scrollContentBackground(.hidden)
                Divider()
                footer
            }
            // A plain column on the page background (not the system inspector with its own
            // material); it slides in while a process is selected.
            if let i = selected {
                Divider()
                Detail(item: i, history: monitor.history[i.id] ?? [], trusted: monitor.isTrusted(i),
                       act: { request = Request(i, $0) }, toggleTrust: { monitor.toggleTrust(i) },
                       close: { monitor.selection = nil })
                    .disabled(busy)
                    .frame(width: 330)
                    .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(.snappy(duration: 0.28), value: selected == nil)
        .frame(minWidth: 560, minHeight: 420)
        .navigationTitle("BoltScope")
        .navigationSubtitle(subtitle)
        .toolbar { toolbar }
        .searchable(text: $query, placement: .toolbar, prompt: L("Tên, PID hoặc đường dẫn"))
        .onChange(of: query) { monitor.selection = nil }
        .alert(request.map { String(format: L("%@ %@ (PID %d)?"), $0.title, $0.item.name, Int($0.item.pid)) } ?? "",
               isPresented: Binding(get: { request != nil }, set: { if !$0 { request = nil } }),
               presenting: request) { r in
            Button(r.title, role: .destructive) { run(r) }
            Button(L("Huỷ"), role: .cancel) {}
        } message: { r in
            Text(message(r))
        }
    }

    private var header: some View {
        @Bindable var monitor = monitor
        let count = monitor.warnings.count
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(L("Tiến trình")).font(.title2.weight(.semibold))
                HStack(spacing: 6) {
                    Circle().fill(monitor.paused ? Color.orange : .green).frame(width: 6, height: 6)
                    Text(String(format: L("%d tiến trình"), monitor.items.count) + " · "
                         + (monitor.paused ? L("Đã tạm dừng") : L("Cập nhật mỗi 5 giây")))
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
            Label(count == 0 ? L("Mọi thứ ổn") : String(format: L("%d cảnh báo"), count),
                  systemImage: count == 0 ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                .font(.callout.weight(.medium))
                .foregroundStyle(count == 0 ? Color.green : .orange)
                .padding(.horizontal, 10).padding(.vertical, 5)
                .background((count == 0 ? Color.green : .orange).opacity(0.12), in: Capsule())
            Picker(L("Phạm vi"), selection: $monitor.showAll) {
                Text(L("Cảnh báo")).tag(false)
                Text(L("Ngoài Apple")).tag(true)
            }
            .pickerStyle(.segmented).labelsHidden().fixedSize()
        }
        .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 12)
    }

    /// Flagged processes as flat chips, most serious first; a click opens the details.
    private var strip: some View {
        let list = monitor.orderedWarnings
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(list.prefix(16)) { i in
                    let on = monitor.selection == i.id
                    Button { monitor.selection = i.id } label: {
                        HStack(spacing: 6) {
                            Image(nsImage: Icons.image(for: i.path)).resizable().frame(width: 16, height: 16)
                            Text(i.name).fontWeight(.medium).lineLimit(1)
                            Text(i.appAlert?.summary ?? i.reasons.first?.text ?? "").foregroundStyle(.secondary).lineLimit(1)
                        }
                        .font(.caption)
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .background(i.severity.tint.opacity(on ? 0.22 : 0.1), in: Capsule())
                        .overlay(Capsule().strokeBorder(i.severity.tint.opacity(on ? 0.6 : 0), lineWidth: 1))
                        .frame(maxWidth: 280)
                    }
                    .buttonStyle(.plain)
                    .help((i.reasons.map(\.text) + (i.appAlert?.processes ?? [])).joined(separator: "\n"))
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 12)
    }

    private var subtitle: String {
        let warnings = monitor.warnings.count
        return warnings == 0 ? L("Không có cảnh báo") : String(format: L("%d cảnh báo"), warnings)
    }

    @ToolbarContentBuilder private var toolbar: some ToolbarContent {
        @Bindable var monitor = monitor
        ToolbarItemGroup(placement: .primaryAction) {
            Button { monitor.paused.toggle() } label: {
                Label(monitor.paused ? L("Tiếp tục") : L("Tạm dừng"), systemImage: monitor.paused ? "play.fill" : "pause.fill")
            }
            .help(monitor.paused ? L("Tiếp tục") : L("Tạm dừng"))
            Button { monitor.refresh() } label: { Label(L("Quét lại"), systemImage: "arrow.clockwise") }
                .keyboardShortcut("r").help(L("Quét lại ngay (⌘R)"))
            Toggle(isOn: $asTree) { Label(L("Dạng cây"), systemImage: "list.bullet.indent") }
                .help(L("Xếp tiến trình con dưới tiến trình cha"))
            Menu {
                Section(L("Ngưỡng cảnh báo")) {
                    Picker(L("CPU tối thiểu"), selection: $monitor.cpuLimit) {
                        ForEach([10, 20, 25, 50, 80, 100], id: \.self) { n in Text("\(n)%").tag(n) }
                    }
                    Picker(L("RAM tối thiểu"), selection: $monitor.ramLimit) {
                        ForEach([100, 200, 300, 500, 1024, 2048], id: \.self) { n in Text(String(n) + " MB").tag(n) }
                    }
                }
                Toggle(L("Cảnh báo theo ứng dụng"), isOn: $monitor.perApp)
                Toggle(L("Thông báo khi có cảnh báo mới"), isOn: $monitor.notify)
                Picker(L("Ngôn ngữ"), selection: $monitor.language) {
                    ForEach(Language.names.indices, id: \.self) { i in Text(Language.names[i]).tag(i) }
                }
                Divider()
                Button(L("Xuất CSV…")) { save(.csv) }.disabled(monitor.items.isEmpty)
                Button(L("Xuất JSON…")) { save(.json) }.disabled(monitor.items.isEmpty)
            } label: {
                Label(L("Tuỳ chọn"), systemImage: "slider.horizontal.3")
            }
            .help(String(format: L("CPU ≥ %d%% hoặc RAM ≥ %d MB"), monitor.cpuLimit, monitor.ramLimit))
        }
    }

    private var table: some View {
        @Bindable var monitor = monitor
        let visible = visible, own = cached.own, topRAM = monitor.topRAM
        return Table(visible, children: \.children, selection: $monitor.selection, sortOrder: $sort) {
            TableColumn(L("Tiến trình"), value: \.name) { i in
                HStack(spacing: 8) {
                    Circle().fill(i.severity == .normal ? AnyShapeStyle(.quaternary) : AnyShapeStyle(i.severity.tint))
                        .frame(width: 7, height: 7)
                        .help(i.severity.text)
                    Image(nsImage: Icons.image(for: i.path)).resizable().frame(width: 18, height: 18)
                    Text(i.name).fontWeight(i.severity == .normal ? .regular : .medium).lineLimit(1).truncationMode(.middle)
                    if treeMode, let g = i.group {
                        Text("+\(g.count)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                            .padding(.horizontal, 5).padding(.vertical, 1)
                            .background(.quaternary.opacity(0.6), in: Capsule())
                            .help(String(format: L("%d tiến trình con, kể cả tiến trình đang ẩn"), g.count))
                    }
                    if i.trusted { Image(systemName: "checkmark.seal.fill").font(.caption).foregroundStyle(.green).help(L("Đã tin cậy")) }
                    if !i.controllable { Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.tertiary).help(L("Chỉ xem")) }
                }
                .accessibilityElement(children: .combine)
                .accessibilityHint(i.severity.text)
            }.width(min: 200, ideal: 260)
            TableColumn("CPU", value: \.cpu) { i in
                metric(String(format: "%.1f", i.cpu), .cpu, i, share: i.cpu / 100)
                    .help(split(i, own[i.id]) { String(format: "%.1f%%", $0.cpu) })
            }.width(90)
            TableColumn("RAM", value: \.ram) { i in
                metric(String(format: "%.0f MB", i.ram), .ram, i, share: i.ram / topRAM)
                    .help(split(i, own[i.id]) { String(format: "%.0f MB", $0.ram) })
            }.width(110)
            TableColumn(L("Đĩa"), value: \.disk) { i in
                Text(i.disk >= 1024 ? rate(i.disk) : "—").monospacedDigit()
                    .foregroundStyle(i.disk >= 1024 ? .primary : .tertiary)
                    .fontWeight(treeMode && i.group != nil ? .medium : .regular)
                    .help(split(i, own[i.id]) { "↓ \(rate($0.diskRead))  ↑ \(rate($0.diskWrite))" })
            }.width(80)
            TableColumn("PID", value: \.pid) { Text(String($0.pid)).monospacedDigit().foregroundStyle(.secondary) }.width(56)
            TableColumn(L("Cổng"), value: \.portCount) { i in
                Text(i.ports.isEmpty ? "—" : i.ports.joined(separator: ", ")).lineLimit(1)
                    .foregroundStyle(i.ports.isEmpty ? .tertiary : .primary).help(i.ports.joined(separator: "\n"))
            }.width(min: 50, ideal: 70)
            TableColumn(L("Đã chạy"), value: \.start) { Text($0.age).monospacedDigit().foregroundStyle(.secondary) }.width(min: 70, ideal: 96)
            TableColumn(L("Lý do"), value: \.reasonCount) { i in
                Text(i.reasons.isEmpty ? "" : i.reasons.map(\.text).joined(separator: " · "))
                    .foregroundStyle(.secondary).lineLimit(1).help((i.reasons.map(\.text) + (i.appAlert?.processes ?? [])).joined(separator: "\n"))
            }.width(min: 140)
        }
        .tableStyle(.inset)
        .alternatingRowBackgrounds(.disabled)
        .overlay {
            if visible.isEmpty {
                if !monitor.scanned { ProgressView() }
                else if query.isEmpty {
                    ContentUnavailableView(L("Mọi thứ ổn"), systemImage: "checkmark.shield",
                                           description: Text(L("Không có tiến trình nào có dấu hiệu cần kiểm tra.")))
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 8) {
            if treeMode {
                Text(L("Dạng cây: CPU, RAM và đĩa của dòng cha là tổng cả nhóm"))
            }
            if !monitor.portsAvailable {
                Label(L("Không đọc được cổng mạng lần này"), systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            Spacer()
            Text(monitor.status).lineLimit(1).truncationMode(.middle).textSelection(.enabled)
        }
        .font(.caption).foregroundStyle(.secondary)
        .padding(.horizontal, 20).padding(.vertical, 8)
    }

    /// Tooltip text: own value, plus the group total when the row shows one.
    private func split(_ row: Item, _ own: Item?, _ value: (Item) -> String) -> String {
        guard treeMode, row.group != nil, let own, let g = row.group else { return value(row) }
        return String(format: L("Riêng tiến trình: %@ · Cả nhóm (%d tiến trình con): %@"), value(own), g.count, value(row))
    }


    /// Value with a thin bar underneath showing its share.
    private func metric(_ text: String, _ kind: Reason, _ item: Item, share: Double) -> some View {
        let high = item.reasons.contains(kind)
        let tint = item.severity == .both ? Color.red : (kind == .cpu ? Severity.cpu.tint : Severity.ram.tint)
        return VStack(alignment: .leading, spacing: 3) {
            Text(text).monospacedDigit()
                .fontWeight(high ? .semibold : treeMode && item.group != nil ? .medium : .regular)
                .foregroundStyle(high ? tint : .primary)
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary.opacity(0.6))
                    Capsule().fill(high ? tint : Color.secondary.opacity(0.55))
                        .frame(width: max(2, g.size.width * min(1, max(0, share))))
                }
            }
            .frame(height: 3)
        }
    }

    /// Nests each process under its nearest listed ancestor, skipping hidden ones
    /// (e.g. a system shell between an editor and a tool), matching the group totals.
    private func tree(_ list: [Item]) -> [Item] {
        let listed = Set(list.map(\.pid))
        var owner = [Int32: Int32]()
        for i in list {
            owner[i.pid] = (i.ancestors.isEmpty ? [i.parent] : i.ancestors).first { listed.contains($0) && $0 != i.pid }
        }
        var kids = [Int32: [Item]]()
        for i in list { if let o = owner[i.pid] { kids[o, default: []].append(i) } }
        func node(_ i: Item, _ seen: Set<Int32>) -> Item {
            var n = i
            let children = (kids[i.pid] ?? []).filter { !seen.contains($0.pid) }.map { node($0, seen.union([i.pid])) }
            n.children = children.isEmpty ? nil : children
            return n
        }
        return list.filter { owner[$0.pid] == nil }.map { node($0, []) }
    }

    private func message(_ r: Request) -> String {
        if r.escalated {
            return L("Tiến trình chưa thoát sau khi được yêu cầu dừng. Buộc dừng sẽ kết thúc ngay và dữ liệu chưa lưu sẽ mất.")
        }
        let target = r.file.map { L("Chuyển vào Thùng rác sau khi dừng:") + "\n" + $0.path } ?? r.item.path
        let how = r.action == .force ? L("Tiến trình bị kết thúc ngay.") : L("Ứng dụng có giao diện sẽ được yêu cầu thoát như khi bấm ⌘Q.")
        return "\(target)\n\n\(how) \(L("Dữ liệu chưa lưu có thể bị mất."))"
    }

    private func run(_ r: Request) {
        busy = true
        monitor.status = L("Đang xử lý…")
        Task {
            do {
                try await perform(r)
                monitor.status = String(format: r.file == nil ? L("Đã dừng %@") : L("Đã chuyển %@ vào Thùng rác"), r.item.name)
            } catch let e as StillRunning {
                monitor.status = e.localizedDescription
                request = Request(e.request.item, e.request.action, escalated: true)
            } catch {
                monitor.status = error.localizedDescription
            }
            busy = false
            monitor.refreshIfRunning()
        }
    }

    private enum Format { case csv, json }

    private func save(_ format: Format) {
        let panel = NSSavePanel()
        let stamp = Date().formatted(.iso8601.year().month().day().time(includingFractionalSeconds: false)).replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "BoltScope-\(stamp).\(format == .csv ? "csv" : "json")"
        panel.allowedContentTypes = [format == .csv ? .commaSeparatedText : .json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = format == .csv ? Data(exportCSV(monitor.items).utf8) : try exportJSON(monitor.items)
            try data.write(to: url, options: .atomic)
            monitor.status = String(format: L("Đã xuất %d tiến trình vào %@"), monitor.items.count, url.lastPathComponent)
        } catch {
            monitor.status = error.localizedDescription
        }
    }
}

extension Item {
    /// Copy whose CPU, RAM and disk are the group totals (unchanged without descendants).
    var summed: Item {
        guard let g = group else { return self }
        var i = self
        i.cpu = g.cpu; i.ram = g.ram; i.diskRead = g.diskRead; i.diskWrite = g.diskWrite
        return i
    }
    var portCount: Int { ports.count }
    var reasonCount: Int { reasons.count }
}
