import SwiftUI
import Charts
import MonitorCore

/// Machine-wide CPU, RAM, virtual memory and disk, each with a five-minute trend.
struct SystemBar: View {
    @Environment(Monitor.self) private var monitor

    var body: some View {
        let s = monitor.system ?? SystemSample()
        let h = monitor.systemHistory
        GlassGroup(spacing: 12) {
            HStack(spacing: 12) {
                StatTile(title: "CPU", icon: "cpu",
                         value: s.cpu.map { String(format: "%.0f%%", $0) } ?? "—",
                         detail: String(format: L("%d lõi · toàn máy"), ProcessInfo.processInfo.activeProcessorCount),
                         percent: s.cpu, tint: level(s.cpu ?? 0, 60, 85, .teal),
                         series: h.compactMap(\.cpu), domain: 0...100)
                StatTile(title: "RAM", icon: "memorychip",
                         value: bytes(s.memoryUsed, memory: true),
                         detail: String(format: L("trên %@ · Nén %@"), bytes(s.memoryTotal, memory: true), bytes(s.memoryCompressed, memory: true)),
                         percent: s.memoryPercent, tint: level(s.memoryPercent, 75, 90, .indigo),
                         series: h.map(\.memoryPercent), domain: 0...100)
                StatTile(title: L("Bộ nhớ ảo"), icon: "square.stack.3d.down.right",
                         value: bytes(s.swapUsed, memory: true),
                         detail: s.swapUsed > 0 ? L("Đang dùng đĩa thay RAM") : L("Chưa dùng swap"),
                         percent: s.swapTotal == 0 ? nil : s.swapPercent, tint: level(s.swapPercent, 50, 80, .purple),
                         series: h.map { Double($0.swapUsed) }, domain: nil)
                StatTile(title: L("Ổ đĩa trống"), icon: "internaldrive",
                         value: bytes(s.diskFree),
                         detail: "↓ \(rate(s.diskRead))  ↑ \(rate(s.diskWrite))",
                         percent: nil, tint: level(s.diskPercent, 80, 92, .blue),
                         series: h.map { ($0.diskRead ?? 0) + ($0.diskWrite ?? 0) }, domain: nil)
                Button { monitor.showAll = false } label: {
                    StatTile(title: L("Cảnh báo"), icon: "checkmark.shield",
                             value: "\(monitor.warnings.count)",
                             detail: String(format: L("%d tiến trình"), monitor.items.count),
                             percent: nil, tint: monitor.warnings.isEmpty ? .green : .pink,
                             series: [], domain: nil, glassTint: monitor.warnings.isEmpty ? nil : .pink)
                }
                .buttonStyle(.plain)
                .help(L("Chỉ hiện tiến trình có cảnh báo"))
                .frame(maxWidth: 170)
            }
        }
    }

    private func level(_ value: Double, _ warn: Double, _ high: Double, _ base: Color) -> Color {
        value >= high ? .red : value >= warn ? .orange : base
    }
}

struct StatTile: View {
    let title: String, icon: String, value: String, detail: String
    let percent: Double?
    let tint: Color
    let series: [Double]
    let domain: ClosedRange<Double>?
    var glassTint: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon).foregroundStyle(tint)
                Text(title).foregroundStyle(.secondary)
                Spacer(minLength: 4)
                if let percent {
                    Text(String(format: "%.0f%%", percent)).monospacedDigit().foregroundStyle(tint)
                }
            }
            .font(.caption.weight(.medium))
            Text(value)
                .font(.system(size: 24, weight: .semibold, design: .rounded))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.numericText())
            Sparkline(values: series, tint: tint, domain: domain).frame(height: 22)
            Text(detail).font(.caption2).foregroundStyle(.secondary).lineLimit(1).help(detail)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(20, tint: glassTint)
        .accessibilityElement(children: .combine)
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
