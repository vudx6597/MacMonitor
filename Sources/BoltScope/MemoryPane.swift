import SwiftUI
import MonitorCore

/// Free RAM: drop the file cache, quit apps, stop memory-hungry background processes.
struct MemoryPane: View {
    @Environment(Monitor.self) private var monitor
    @State private var apps = [OpenApp]()
    @State private var processes = [Item]()
    @State private var chosen = Set<Int32>()
    @State private var purge = true
    @State private var quickPurge = QuickPurge.enabled
    @State private var quickError: String?
    @State private var loading = false
    @State private var confirm = false
    @State private var force = false
    @State private var report: MemoryReport?

    private var s: SystemSample { monitor.system ?? SystemSample() }
    private var pickedApps: [OpenApp] { apps.filter { chosen.contains($0.pid) } }
    private var pickedProcesses: [Item] { processes.filter { chosen.contains($0.pid) } }
    private var estimate: UInt64 {
        let mb = pickedApps.reduce(0) { $0 + $1.ram } + pickedProcesses.reduce(0) { $0 + $1.ram }
        return UInt64(mb * 1_048_576) + (purge ? s.memoryCached : 0)
    }

    private let colors = Pane.memory.colors

    var body: some View {
        ZStack {
            if let r = report {
                DoneView(ok: r.status == .success, title: r.title,
                         subtitle: r.details.joined(separator: " · "), errors: r.failures, colors: colors) { report = nil } extra: {
                    if !r.stubborn.isEmpty {
                        HStack {
                            Text(String(format: L("Chưa thoát: %@"), r.stubborn.map(\.name).joined(separator: ", "))).font(.callout)
                            Button(L("Buộc thoát…")) { force = true; confirm = true }.controlSize(.small)
                        }
                    }
                }
                .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                main.transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.35), value: report == nil)
        .task { await reload() }
        .confirmationDialog(force ? L("Buộc thoát? Dữ liệu chưa lưu sẽ mất.")
                            : String(format: L("Thoát %d ứng dụng và dừng %d tiến trình?"), pickedApps.count, pickedProcesses.count),
                            isPresented: $confirm) {
            Button(force ? L("Buộc thoát") : L("Dọn RAM"), role: .destructive) { clean() }
            Button(L("Huỷ"), role: .cancel) {}
        } message: {
            if !force { Text(L("Ứng dụng sẽ được hỏi lưu như khi bấm ⌘Q.")) }
        }
    }

    private var main: some View {
        VStack(spacing: 0) {
            HeroHeader(symbol: "memorychip", colors: colors, value: bytes(s.memoryUsed, memory: true),
                       caption: String(format: L("%@ trên %@ · Áp lực %@"), bytes(s.memoryUsed, memory: true),
                                       bytes(s.memoryTotal, memory: true), s.pressure.text.lowercased())) {
                Button { Task { await reload() } } label: { Image(systemName: "arrow.clockwise") }
                    .glassButton().disabled(loading || monitor.cleaning).help(L("Làm mới"))
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    overview
                    purgeCard
                    HStack {
                        Text(L("Ứng dụng đang mở")).font(.headline)
                        Spacer()
                        Pill(title: L("Chạy nền"), symbol: "moon") { pick(apps.filter(\.background)) }
                        Pill(title: L("≥ 1 GB"), symbol: "scalemass") { pick(apps.filter { $0.ram >= 1024 }) }
                        Pill(title: L("Bỏ chọn")) { pick([]) }
                    }
                    .padding(.horizontal, 4)
                    if loading && apps.isEmpty {
                        ProgressView().frame(maxWidth: .infinity).padding(30)
                    }
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 12)], spacing: 12) {
                        ForEach(apps) { a in
                            tile(a.pid, a.name, a.bundle, a.ram, String(format: L("%d tiến trình"), a.processes),
                                 a.background ? L("Chạy nền") : nil)
                        }
                    }
                    if !processes.isEmpty {
                        Text(L("Tiến trình nền ngốn RAM")).font(.headline).padding(.horizontal, 4).padding(.top, 4)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 210), spacing: 12)], spacing: 12) {
                            ForEach(processes) { p in tile(p.pid, p.name, p.path, p.ram, "PID \(p.pid)", nil) }
                        }
                    }
                }
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 130)
            }
            .overlay(alignment: .bottom) {
                FloatingBar(value: "≈ " + bytes(estimate, memory: true), caption: L("có thể giải phóng"),
                            action: L("Dọn RAM"), colors: colors, symbol: "wind", busy: monitor.cleaning,
                            disabled: loading || (!purge && chosen.isEmpty)) {
                    force = false
                    if chosen.isEmpty { clean() } else { confirm = true }
                }
            }
        }
    }

    /// Dropping the file cache: the main action when nothing else is picked.
    private var purgeCard: some View {
        HStack(spacing: 14) {
            GradientIcon(symbol: "wind", colors: colors, size: 42)
            VStack(alignment: .leading, spacing: 3) {
                Text(L("Xoá bộ nhớ đệm ổ đĩa")).font(.headline)
                Text(quickPurge ? L("Không mất dữ liệu. Máy có thể hơi chậm lúc đầu.")
                     : L("Cần mật khẩu quản trị. Không mất dữ liệu. Máy có thể hơi chậm lúc đầu."))
                    .font(.caption).foregroundStyle(.secondary)
                Toggle(L("Không hỏi mật khẩu cho lệnh này"), isOn: Binding(
                    get: { quickPurge }, set: { setQuickPurge($0) }))
                    .toggleStyle(.switch).controlSize(.mini).font(.caption)
                    .help(L("Cho phép riêng lệnh purge chạy không cần mật khẩu. Chỉ hỏi mật khẩu một lần khi bật hoặc tắt."))
                if let quickError { Text(quickError).font(.caption).foregroundStyle(.orange).lineLimit(2) }
            }
            Spacer()
            Text(bytes(s.memoryCached, memory: true)).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
            Check(on: purge, partial: false, tint: colors[0]) { purge.toggle() }
        }
        .card(selected: purge, tint: colors[0])
    }

    private func tile(_ pid: Int32, _ name: String, _ path: String, _ mb: Double, _ detail: String, _ tag: String?) -> some View {
        let on = chosen.contains(pid)
        let top = max(1, max(apps.first?.ram ?? 1, processes.first?.ram ?? 1))
        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top) {
                Image(nsImage: Icons.image(for: path)).resizable().frame(width: 34, height: 34)
                Spacer()
                Check(on: on, partial: false, tint: colors[0]) { toggle(pid) }
            }
            HStack(spacing: 6) {
                Text(name).font(.callout.weight(.medium)).lineLimit(1)
                if let tag { Badge(text: tag, tint: .secondary) }
            }
            HStack(alignment: .lastTextBaseline) {
                Text(bytes(Int64(mb * 1_048_576), memory: true))
                    .font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
                Spacer()
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Fill(value: mb / top, tint: colors[0]).frame(height: 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(selected: on, tint: colors[0])
        .onTapGesture { toggle(pid) }
    }

    private func toggle(_ pid: Int32) {
        if chosen.contains(pid) { chosen.remove(pid) } else { chosen.insert(pid) }
    }

    /// Ring plus a stacked bar of where the memory goes.
    private var overview: some View {
        let parts: [(String, UInt64, Color)] = [
            (L("Ứng dụng"), s.memoryApp, .indigo), (L("Bộ nhớ cố định"), s.memoryWired, .blue),
            (L("Nén"), s.memoryCompressed, .purple), (L("Bộ nhớ đệm"), s.memoryCached, .teal),
            (L("Trống"), s.memoryFree, .gray.opacity(0.4)),
        ]
        return HStack(spacing: 20) {
            Ring(value: s.memoryPercent / 100, tint: s.pressure == .normal ? .indigo : s.pressure == .warning ? .orange : .red,
                 label: String(format: "%.0f%%", s.memoryPercent), caption: "RAM")
                .frame(width: 92, height: 92)
            VStack(alignment: .leading, spacing: 10) {
                GeometryReader { g in
                    HStack(spacing: 2) {
                        ForEach(parts.indices, id: \.self) { i in
                            RoundedRectangle(cornerRadius: 3).fill(parts[i].2)
                                .frame(width: max(0, g.size.width * Double(parts[i].1) / Double(max(1, s.memoryTotal)) - 2))
                        }
                    }
                    .animation(.smooth, value: s.memoryUsed)
                }
                .frame(height: 12)
                HStack(spacing: 14) {
                    ForEach(parts.indices, id: \.self) { i in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Circle().fill(parts[i].2).frame(width: 7, height: 7)
                                Text(parts[i].0).foregroundStyle(.secondary)
                            }
                            Text(bytes(parts[i].1, memory: true)).fontWeight(.medium).monospacedDigit()
                        }
                    }
                }
                .font(.caption)
                if s.swapUsed > 0 {
                    Text(String(format: L("Swap %@ · máy đang dùng ổ đĩa thay RAM"), bytes(s.swapUsed, memory: true)))
                        .font(.caption).foregroundStyle(.purple)
                }
            }
        }
        .padding(16)
        .glassCard(18)
    }

    private func pick(_ list: [OpenApp]) {
        chosen.subtract(apps.map(\.pid))
        chosen.formUnion(list.map(\.pid))
    }

    private func setQuickPurge(_ on: Bool) {
        quickError = nil
        Task {
            do { if on { try await QuickPurge.enable() } else { try await QuickPurge.disable() } }
            catch is Cancelled {}
            catch { quickError = error.localizedDescription }
            quickPurge = QuickPurge.enabled
        }
    }

    @MainActor private func reload() async {
        loading = true
        defer { loading = false }
        let open = runningApps()
        (apps, processes) = await Task.detached(priority: .userInitiated) {
            let rows = (try? ProcessSamples.shared.rows()) ?? []
            // AppKit can already know about a PID reused since the last sample.
            let appPIDs = Set(open.map(\.pid))
            return (measure(open, rows), looseProcesses(rows).filter { !appPIDs.contains($0.pid) })
        }.value
        chosen.removeAll()
    }

    private func clean() {
        let list = force ? report?.stubborn ?? [] : pickedApps
        let items = force ? [] : pickedProcesses
        let forced = force, drop = purge && !force
        Task {
            report = await monitor.cleanMemory(apps: list, processes: items, purge: drop, force: forced)
            quickPurge = QuickPurge.enabled
            await reload()
        }
    }
}

/// Circular gauge whose arc animates to its value.
struct Ring: View {
    let value: Double, tint: Color
    var label: String = "", caption: String = ""
    var width: CGFloat = 9

    var body: some View {
        ZStack {
            Circle().stroke(tint.opacity(0.15), lineWidth: width)
            Circle().trim(from: 0, to: max(0.001, min(1, value)))
                .stroke(AngularGradient(colors: [tint.opacity(0.6), tint], center: .center),
                        style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(.smooth(duration: 0.6), value: value)
            VStack(spacing: 0) {
                Text(label).font(.system(.title3, design: .rounded).weight(.semibold)).monospacedDigit()
                    .contentTransition(.numericText()).animation(.smooth, value: label)
                if !caption.isEmpty { Text(caption).font(.caption2).foregroundStyle(.secondary) }
            }
        }
    }
}
