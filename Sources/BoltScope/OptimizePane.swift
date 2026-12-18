import SwiftUI
import MonitorCore

/// Like `mo optimize`: refresh caches and services.
struct OptimizePane: View {
    @Environment(Monitor.self) private var monitor
    @State private var chosen = Set(Tune.all.filter(\.recommended).map(\.id))
    @State private var outcome = [String: Tune.Outcome]()
    @State private var diskSummary = ""
    @State private var running = Set<String>()
    @State private var done = false

    private let colors = Pane.optimize.colors
    private var busy: Bool { !running.isEmpty }
    private var completed: String {
        String(format: L("%d/%d xong"), outcome.values.filter { $0 == .success }.count, outcome.count)
    }

    var body: some View {
        ZStack {
            if done {
                let errors = Tune.all.compactMap { t in outcome[t.id]?.error.map { t.title + " · " + $0 } }
                let title = errors.isEmpty ? L("Đã tối ưu xong") : String(format: L("%d tác vụ chưa chạy được"), errors.count)
                DoneView(ok: errors.isEmpty, title: outcome.values.allSatisfy { $0 == .cancelled } ? L("Đã huỷ") : title,
                         subtitle: completed + "\n" + diskSummary, errors: errors, colors: colors) { done = false }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            } else {
                grid.transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.35), value: done)
    }

    private var grid: some View {
        VStack(spacing: 0) {
            HeroHeader(symbol: "gauge.with.dots.needle.67percent", colors: colors,
                       value: busy ? L("Đang chạy…") : outcome.isEmpty ? Pane.optimize.title : completed,
                       caption: L("Làm mới bộ nhớ đệm và dịch vụ của macOS")) {
                Button(L("Mặc định")) { chosen = Set(Tune.all.filter(\.recommended).map(\.id)) }
                    .buttonStyle(.borderless).disabled(busy)
            }
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 260), spacing: 12)], spacing: 12) {
                    ForEach(Tune.all) { card($0) }
                }
                .padding(.horizontal, 20).padding(.top, 4).padding(.bottom, 130)
            }
            .overlay(alignment: .bottom) {
                FloatingBar(value: "\(chosen.count)", caption: String(format: L("%d tác vụ đã chọn"), chosen.count),
                            action: L("Chạy"), colors: colors, symbol: "bolt.fill", busy: busy,
                            disabled: chosen.isEmpty || monitor.cleaning) { run() }
            }
        }
    }

    private func card(_ t: Tune) -> some View {
        let on = chosen.contains(t.id)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top) {
                GradientIcon(symbol: t.icon, colors: colors, size: 38)
                Spacer()
                status(t)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(t.title).font(.headline).lineLimit(1)
                    if t.admin { Badge(text: L("Cần mật khẩu"), tint: .secondary) }
                }
                Text(t.detail).font(.caption).foregroundStyle(.secondary).lineLimit(2, reservesSpace: true)
            }
            if let e = outcome[t.id]?.error {
                Text(e).font(.caption).foregroundStyle(.orange).lineLimit(2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(selected: on, tint: colors[0])
        .onTapGesture { if !busy { toggle(t.id) } }
    }

    @ViewBuilder private func status(_ t: Tune) -> some View {
        if running.contains(t.id) {
            ProgressView().controlSize(.small)
        } else if outcome[t.id]?.error != nil {
            Image(systemName: "exclamationmark.circle.fill").font(.title3).foregroundStyle(.orange)
                .transition(.scale.combined(with: .opacity))
        } else if outcome[t.id] == .success {
            Image(systemName: "checkmark.circle.fill").font(.title3).foregroundStyle(.green)
                .transition(.scale.combined(with: .opacity))
        } else {
            Check(on: chosen.contains(t.id), partial: false, tint: colors[0]) { toggle(t.id) }
        }
    }

    private func toggle(_ id: String) {
        guard !busy else { return }
        outcome[id] = nil
        if chosen.contains(id) { chosen.remove(id) } else { chosen.insert(id) }
    }

    private func run() {
        guard !busy, !monitor.cleaning, !chosen.isEmpty else { return }
        let tasks = Tune.all.filter { chosen.contains($0.id) }
        running = Set(tasks.map(\.id))
        monitor.cleaning = true
        outcome = [:]
        Task {
            let report = await Tune.run(tasks)
            withAnimation(.spring(response: 0.4, dampingFraction: 0.7)) {
                outcome = report.results
                diskSummary = report.disk.diskSummary
                running = []
            }
            done = true
            monitor.cleaning = false
            monitor.refreshIfRunning()
        }
    }
}
