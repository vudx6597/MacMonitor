import SwiftUI
import MonitorCore

@MainActor @Observable final class UninstallModel {
    let loads = Latest()
    let inspections = Latest()
    var apps = [InstalledApp]()
    var loading = false
    var query = ""
    var order = 0
    var selection: InstalledApp.ID?
    var leftovers = [Leftover]()
    var chosen = Set<String>()
    var finding = false
    var confirm = false
    var message: (String, [String])?
}

/// Like `mo uninstall`: an app and the data it keeps in ~/Library go to the Trash together.
struct UninstallPane: View {
    @Environment(Monitor.self) private var monitor
    @Bindable var model: UninstallModel

    private var visible: [InstalledApp] {
        let list = model.apps.filter { model.query.isEmpty || $0.name.localizedCaseInsensitiveContains(model.query) || $0.bundleID.localizedCaseInsensitiveContains(model.query) }
        switch model.order {
        case 1: return list.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        case 2: return list.sorted { ($0.lastUsed ?? .distantPast) < ($1.lastUsed ?? .distantPast) }
        default: return list
        }
    }
    private var app: InstalledApp? { model.apps.first { $0.id == model.selection } }
    private var removed: Int64 { (app?.size ?? 0) + model.leftovers.filter { model.chosen.contains($0.id) }.reduce(0) { $0 + $1.size } }

    private let colors = Pane.uninstall.colors

    var body: some View {
        ZStack {
            if let (title, errors) = model.message {
                DoneView(ok: errors.isEmpty, title: title, subtitle: "", errors: errors, colors: colors) { model.message = nil }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else if model.loading && model.apps.isEmpty {
                StageView(symbol: "app.badge", colors: colors, title: L("Đang đọc danh sách ứng dụng…"), spinning: true) {}
                    .transition(.opacity)
            } else {
                grid.transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.35), value: model.message == nil)
        .animation(.smooth(duration: 0.35), value: model.apps.isEmpty)
        .onAppear { if model.apps.isEmpty && !model.loading { Task { await load() } } }
        .onChange(of: model.selection) { Task { await inspect() } }
        .sheet(isPresented: Binding(get: { model.selection != nil && model.message == nil }, set: { if !$0 { model.selection = nil } })) {
            detail
        }
    }

    private var grid: some View {
        VStack(spacing: 0) {
            HeroHeader(symbol: "xmark.bin", colors: colors, value: bytes(model.apps.reduce(0) { $0 + $1.size }),
                       caption: String(format: L("%d ứng dụng · %@"), model.apps.count, bytes(model.apps.reduce(0) { $0 + $1.size }))) {
                Picker("", selection: $model.order) {
                    Text(L("Dung lượng")).tag(0)
                    Text(L("Tên")).tag(1)
                    Text(L("Lâu không dùng")).tag(2)
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField(L("Tìm ứng dụng"), text: $model.query).textFieldStyle(.plain)
                if !model.query.isEmpty {
                    Button { model.query = "" } label: { Image(systemName: "xmark.circle.fill") }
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
                .animation(.snappy, value: model.order)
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
        .onTapGesture { model.selection = a.id }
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
                        if model.finding {
                            HStack { ProgressView().controlSize(.small); Text(L("Đang tìm…")).foregroundStyle(.secondary) }
                        } else if model.leftovers.isEmpty {
                            Text(L("Không có dữ liệu đi kèm trong Thư viện")).foregroundStyle(.secondary)
                        }
                        ForEach(model.leftovers) { l in
                            HStack(spacing: 8) {
                                Toggle("", isOn: $model.chosen.contains(l.id)).labelsHidden().toggleStyle(.checkbox)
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
                    Button(L("Huỷ")) { model.selection = nil }.keyboardShortcut(.cancelAction)
                    Spacer()
                    VStack(alignment: .trailing, spacing: 1) {
                        Text(bytes(removed)).font(.title3.weight(.semibold)).monospacedDigit()
                        Text(L("sẽ được chuyển vào Thùng rác")).font(.caption).foregroundStyle(.secondary)
                    }
                    BigButton(title: L("Gỡ ứng dụng"), colors: colors, symbol: "trash", busy: monitor.cleaning) { model.confirm = true }
                        .disabled(a.apple || model.finding || monitor.cleaning)
                        .help(a.apple ? L("Ứng dụng của macOS không gỡ được") : "")
                }
                .padding(16)
            }
            .frame(width: 600, height: 540)
            .confirmationDialog(String(format: L("Gỡ %@?"), a.name), isPresented: $model.confirm) {
                Button(L("Chuyển vào Thùng rác"), role: .destructive) { remove() }
                Button(L("Huỷ"), role: .cancel) {}
            } message: {
                Text(String(format: L("Ứng dụng và %d mục dữ liệu (%@) sẽ được chuyển vào Thùng rác. Ứng dụng đang mở sẽ được yêu cầu thoát."),
                            model.chosen.count, bytes(removed)))
            }
        }
    }

    private func load() async {
        let id = model.loads.begin()
        model.loading = true
        let apps = await Apps.installed()
        guard model.loads.finish(id) else { return }
        model.apps = apps
        model.loading = false
    }

    private func inspect() async {
        let id = model.inspections.begin()
        model.finding = false
        model.leftovers = []
        model.chosen = []
        guard let a = app else { return }
        model.finding = true
        let found = await Task.detached(priority: .userInitiated) { Apps.leftovers(of: a) }.value
        guard model.inspections.finish(id), model.selection == a.id else { return }
        model.leftovers = found
        model.chosen = Set(found.filter(\.automatic).map(\.id))
        model.finding = false
    }

    private func remove() {
        guard let a = app, !monitor.cleaning, !model.finding else { return }
        let items = model.leftovers.filter { model.chosen.contains($0.id) }
        let size = removed
        monitor.cleaning = true
        Task {
            let errors = await Apps.uninstall(a, leftovers: items)
            monitor.cleaning = false
            model.message = (errors.isEmpty ? String(format: L("Đã gỡ %@ · %@ vào Thùng rác"), a.name, bytes(size))
                                      : String(format: L("Chưa gỡ xong %@"), a.name), errors)
            if errors.isEmpty {
                model.apps.removeAll { $0.id == a.id }
                model.selection = nil
            }
        }
    }
}
