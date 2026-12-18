import SwiftUI
import Charts
import MonitorCore

/// Machine-wide CPU, RAM, virtual memory and disk, shared by both tabs.
/// Each pill shows a five-minute trend; RAM and disk open the matching cleanup pane.
struct SystemBar: View {
    @Environment(Monitor.self) private var monitor
    var open: (Pane) -> Void = { _ in }

    var body: some View {
        let s = monitor.system ?? SystemSample()
        let h = monitor.systemHistory
        GlassGroup(spacing: 10) {
            HStack(spacing: 10) {
                StatPill(title: "CPU", icon: "cpu",
                         value: s.cpu.map { String(format: "%.0f%%", $0) } ?? "—",
                         detail: String(format: L("%d lõi"), ProcessInfo.processInfo.activeProcessorCount),
                         tint: level(s.cpu ?? 0, 60, 85, .teal), series: h.compactMap(\.cpu), domain: 0...100)
                StatPill(title: "RAM", icon: "memorychip",
                         value: String(format: "%.0f%%", s.memoryPercent),
                         detail: bytes(s.memoryUsed, memory: true) + " · " + s.pressure.text,
                         tint: s.pressure == .critical ? .red : s.pressure == .warning ? .orange : level(s.memoryPercent, 80, 92, .indigo),
                         series: h.map(\.memoryPercent), domain: 0...100, action: { open(.memory) })
                StatPill(title: L("Swap"), icon: "square.stack.3d.down.right",
                         value: bytes(s.swapUsed, memory: true),
                         detail: s.swapUsed > 0 ? L("Đang dùng đĩa thay RAM") : L("Chưa dùng swap"),
                         tint: level(s.swapPercent, 50, 80, .purple), series: h.map { Double($0.swapUsed) }, domain: nil)
                StatPill(title: L("Ổ đĩa"), icon: "internaldrive",
                         value: bytes(s.diskFree),
                         detail: L("trống") + " · ↓ " + rate(s.diskRead),
                         tint: level(s.diskPercent, 85, 95, .blue),
                         series: h.map { ($0.diskRead ?? 0) + ($0.diskWrite ?? 0) }, domain: nil, action: { open(.clean) })
            }
        }
    }

    private func level(_ value: Double, _ warn: Double, _ high: Double, _ base: Color) -> Color {
        value >= high ? .red : value >= warn ? .orange : base
    }
}

/// Compact stat: icon, animated value, detail and a sparkline. Clickable when it has an action.
struct StatPill: View {
    let title: String, icon: String, value: String, detail: String
    let tint: Color
    let series: [Double]
    let domain: ClosedRange<Double>?
    var action: (() -> Void)? = nil
    @State private var hover = false

    var body: some View {
        let content = HStack(spacing: 10) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold)).foregroundStyle(tint)
                .frame(width: 28, height: 28)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 4) {
                    Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                    if action != nil {
                        Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold))
                            .foregroundStyle(.tertiary).opacity(hover ? 1 : 0)
                    }
                }
                Text(value)
                    .font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.7)
                Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            Sparkline(values: series, tint: tint, domain: domain).frame(width: 64, height: 26)
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(16)
        .scaleEffect(hover && action != nil ? 1.015 : 1)
        .animation(.snappy(duration: 0.2), value: hover)
        .onHover { hover = $0 }
        .help(detail)
        .accessibilityElement(children: .combine)

        if let action {
            Button(action: action) { content }.buttonStyle(.plain)
        } else {
            content
        }
    }
}

struct Sparkline: View {
    let values: [Double]
    let tint: Color
    var domain: ClosedRange<Double>? = nil

    var body: some View {
        if values.count > 1 {
            let top = domain?.upperBound ?? max(values.max() ?? 1, 1)
            // Newest sample on the right edge, like Activity Monitor.
            let shift = max(Sampler.keep - values.count, 0)
            Chart(Array(values.enumerated()), id: \.offset) { p in
                AreaMark(x: .value("t", p.offset + shift), y: .value("v", p.element))
                    .foregroundStyle(LinearGradient(colors: [tint.opacity(0.28), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("t", p.offset + shift), y: .value("v", p.element))
                    .foregroundStyle(tint)
                    .lineStyle(StrokeStyle(lineWidth: 1.4, lineCap: .round))
                    .interpolationMethod(.monotone)
            }
            .chartXAxis(.hidden).chartYAxis(.hidden).chartLegend(.hidden)
            .chartXScale(domain: 0...max(Sampler.keep - 1, values.count - 1))
            .chartYScale(domain: (domain?.lowerBound ?? 0)...top)
            .accessibilityHidden(true)
        } else {
            Capsule().fill(.quaternary).frame(height: 1).frame(maxHeight: .infinity, alignment: .bottom)
        }
    }
}
