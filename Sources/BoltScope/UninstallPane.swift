import SwiftUI
import MonitorCore

/// Like `mo uninstall`: an app and the data it keeps in ~/Library go to the Trash together.
struct UninstallPane: View {
    @Environment(Monitor.self) private var monitor
    @State private var apps = [InstalledApp]()
    @State private var loading = false
    @State private var query = ""
    @State private var order = 0
    @State private var selection: InstalledApp.ID?
    @State private var leftovers = [Leftover]()
    @State private var chosen = Set<String>()
    @State private var finding = false
    @State private var confirm = false
    @State private var message: (String, [String])?

    private var visible: [InstalledApp] {
        let list = apps.filter { query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.bundleID.localizedCaseInsensitiveContains(query) }
        switch order {
        case 1: return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case 2: return list.sorted { ($0.lastUsed ?? .distantPast) < ($1.lastUsed ?? .distantPast) }
        default: return list
        }
    }
    private var app: InstalledApp? { apps.first { $0.id == selection } }
    private var removed: Int64 { (app?.size ?? 0) + leftovers.filter { chosen.contains($0.id) }.reduce(0) { $0 + $1.size } }

    private let colors = Pane.uninstall.colors

    var body: some View {
        ZStack {
            if let (title, errors) = message {
                DoneView(ok: errors.isEmpty, title: title, subtitle: "", errors: errors, colors: colors) { message = nil }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if loading && apps.isEmpty {
                StageView(symbol: "app.badge", colors: colors, title: L("Đang đọc danh sách ứng dụng…"), spinning: true) {}
                    .transition(.opacity)
            } else {
                grid.transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.35), value: message == nil)
        .animation(.smooth(duration: 0.35), value: apps.isEmpty)
        .task { if apps.isEmpty { await load() } }
        .onChange(of: selection) { Task { await inspect() } }
        .sheet(isPresented: Binding(get: { selection != nil && message == nil }, set: { if !$0 { selection = nil } })) {
            detail
        }
    }

    private var grid: some View {
        VStack(spacing: 0) {
            HeroHeader(symbol: "xmark.bin", colors: colors, value: bytes(apps.reduce(0) { $0 + $1.size }),
                       caption: String(format: L("%d ứng dụng · %@"), apps.count, bytes(apps.reduce(0) { $0 + $1.size }))) {
                Picker("", selection: $order) {
                    Text(L("Dung lượng")).tag(0)
                    Text(L("Tên")).tag(1)
                    Text(L("Lâu không dùng")).tag(2)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("Tìm ứng dụng"), text: $query).textFieldStyle(.plain)
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 9)
            .glassCard(12)
            .padding(.horizontal, 20).padding(.bottom, 12)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                    ForEach(visible) { tile($0) }
                }
                .padding(.horizontal, 20).padding(.bottom, 24)
                .animation(.snappy, value: order)
            }
        }
    }

    private func tile(_ a: InstalledApp) -> some View {
        VStack(spacing: 8) {
            Image(nsImage: Icons.image(for: a.path)).resizable().frame(width: 56, height: 56)
                .shadow(color: .black.opacity(0.12), radius: 4, y: 2)
            Text(a.name).font(.callout.weight(.medium)).lineLimit(1)
            Text(bytes(a.size)).font(.system(.callout, design: .rounded).weight(.semibold)).monospacedDigit()
                .foregroundStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
            Text(a.lastUsed.map { $0.formatted(.relative(presentation: .named)) } ?? L("Chưa rõ lần dùng"))
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
        .card()
        .opacity(a.apple ? 0.5 : 1)
        .onTapGesture { selection = a.id }
        .help(a.apple ? L("Ứng dụng của macOS không gỡ được") : a.path)
    }

    @ViewBuilder private var detail: some View {
        if let a = app {
            VStack(spacing: 0) {
                HStack(spacing: 14) {
                    Image(nsImage: Icons.image(for: a.path)).resizable().frame(width: 64, height: 64)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(a.name).font(.title2.weight(.semibold))
                        Text([a.version.isEmpty ? nil : a.version, a.bundleID].compactMap { $0 }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                        Text(a.path).font(.caption).foregroundStyle(.tertiary).lineLimit(1).truncationMode(.middle)
                    }
                    Spacer()
                    Button { showInFinder(a.path) } label: { Image(systemName: "magnifyingglass") }
                        .buttonStyle(.borderless).help(L("Hiện trong Finder"))
                }
                .padding(18)
                Divider()
                List {
                    Section(L("Ứng dụng")) {
                        HStack {
                            Image(systemName: "app").foregroundStyle(.secondary)
                            Text((a.path as NSString).lastPathComponent)
                            Spacer()
                            Text(bytes(a.size)).monospacedDigit()
                        }
                    }
                    Section {
                        if finding {
                            HStack { ProgressView().controlSize(.small); Text(L("Đang tìm…")).foregroundStyle(.secondary) }
                        } else if leftovers.isEmpty {
                            Text(L("Không có dữ liệu đi kèm trong Thư viện")).foregroundStyle(.secondary)
                        }
                        ForEach(leftovers) { l in
                            HStack(spacing: 8) {
                                Toggle("", isOn: $chosen.contains(l.id)).labelsHidden().toggleStyle(.checkbox)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text((l.path as NSString).lastPathComponent).lineLimit(1)
                                    Text(l.kind).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(bytes(l.size)).monospacedDigit().foregroundStyle(.secondary)
                                Button { showInFinder(l.path) } label: { Image(systemName: "magnifyingglass") }.buttonStyle(.borderless)
                            }
                        }
                    } header: {
                        Text(L("Dữ liệu đi kèm"))
                    }
                }
                .listStyle(.inset)
                Divider()
                HStack(spacing: 14) {
                    Button(L("Huỷ")) { selection = nil }.keyboardShortcut(.cancelAction)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(bytes(removed)).font(.title3.weight(.semibold)).monospacedDigit()
                        Text(L("sẽ được chuyển vào Thùng rác")).font(.caption).foregroundStyle(.secondary)
                    }
                    BigButton(title: L("Gỡ ứng dụng"), colors: colors, symbol: "trash", busy: monitor.cleaning) { confirm = true }
                        .disabled(a.apple || finding || monitor.cleaning)
                        .help(a.apple ? L("Ứng dụng của macOS không gỡ được") : "")
                }
                .padding(16)
            }
            .frame(width: 600, height: 540)
            .confirmationDialog(String(format: L("Gỡ %@?"), a.name), isPresented: $confirm) {
                Button(L("Chuyển vào Thùng rác"), role: .destructive) { remove() }
                Button(L("Huỷ"), role: .cancel) {}
            } message: {
                Text(String(format: L("Ứng dụng và %d mục dữ liệu (%@) sẽ được chuyển vào Thùng rác. Ứng dụng đang mở sẽ được yêu cầu thoát."),
                            chosen.count, bytes(removed)))
            }
        }
    }

    private func load() async {
        loading = true
        apps = await Apps.installed()
        loading = false
    }

    private func inspect() async {
        leftovers = []
        chosen = []
        guard let a = app else { return }
        finding = true
        let found = await Task.detached(priority: .userInitiated) { Apps.leftovers(of: a) }.value
        guard selection == a.id else { return }
        leftovers = found
        chosen = Set(found.filter(\.automatic).map(\.id))
        finding = false
    }

    private func remove() {
        guard let a = app, !monitor.cleaning, !finding else { return }
        let items = leftovers.filter { chosen.contains($0.id) }
        let size = removed
        monitor.cleaning = true
        Task {
            let errors = await Apps.uninstall(a, leftovers: items)
            monitor.cleaning = false
            message = (errors.isEmpty ? String(format: L("Đã gỡ %@ · %@ vào Thùng rác"), a.name, bytes(size))
                                      : String(format: L("Chưa gỡ xong %@"), a.name), errors)
            if errors.isEmpty {
                apps.removeAll { $0.id == a.id }
                selection = nil
            }
        }
    }
}
