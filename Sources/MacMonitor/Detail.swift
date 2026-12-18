import SwiftUI
import MonitorCore

/// Inspector for the selected process.
struct Detail: View {
    let item: Item
    let history: [Point]
    let trusted: Bool
    let act: (Action) -> Void
    let toggleTrust: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if !item.reasons.isEmpty { reasons }
                    VStack(spacing: 12) {
                        metric("CPU", String(format: "%.1f%%", item.cpu), history.map(\.cpu), .teal)
                        metric("RAM", String(format: "%.0f MB", item.ram), history.map(\.ram), .indigo)
                        metric(L("Đĩa"), "↓ \(rate(item.diskRead))  ↑ \(rate(item.diskWrite))", history.map(\.disk), .blue)
                    }
                    .padding(14).glassCard(16)
                    if let g = item.group {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(L("Cả nhóm")).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                                Spacer()
                                Text(String(format: L("%d tiến trình con"), g.count)).font(.caption).foregroundStyle(.secondary)
                            }
                            HStack(spacing: 0) {
                                total("CPU", String(format: "%.1f%%", g.cpu))
                                total("RAM", String(format: "%.0f MB", g.ram))
                                total(L("Đĩa"), rate(g.disk))
                            }
                        }
                        .padding(14).glassCard(16)
                    }
                    VStack(alignment: .leading, spacing: 14) {
                        field(L("Chữ ký"), item.signer?.summary ?? L("Không đọc được chữ ký"), detail: item.signer?.identifier)
                        if !item.ports.isEmpty { field(L("Cổng mạng"), item.ports.joined(separator: ", ")) }
                        if let plist = item.autostart {
                            field(L("Tự khởi động"), (plist as NSString).lastPathComponent, detail: plist) {
                                reveal(plist)
                            }
                        }
                        field(L("Đường dẫn"), item.path) { reveal(item.path) }
                    }
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            actions
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                Image(nsImage: Icons.image(for: item.path))
                    .resizable().interpolation(.high).frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.title3.weight(.semibold)).lineLimit(2)
                    Text("PID \(String(item.pid)) · \(L("cha")) \(String(item.parent)) · \(item.age)")
                        .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 6) {
                Chip(text: item.severity.text, symbol: item.severity.symbol, tint: item.severity.tint)
                if trusted { Chip(text: L("Đã tin cậy"), symbol: "checkmark.seal.fill", tint: .green) }
                if !item.controllable { Chip(text: L("Chỉ xem"), symbol: "lock.fill", tint: .secondary) }
            }
        }
    }

    private var reasons: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(item.reasons.enumerated()), id: \.offset) { _, r in
                Label {
                    Text(r.text).fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: r.isResource ? "gauge.with.dots.needle.67percent" : "exclamationmark.triangle")
                        .foregroundStyle(item.severity.tint)
                }
                .font(.callout)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassCard(16, tint: item.severity.tint)
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 12) {
            Toggle(L("Tin cậy ứng dụng này"), isOn: Binding(get: { trusted }, set: { _ in toggleTrust() }))
                .toggleStyle(.switch).controlSize(.small)
                .help(L("Bỏ qua cảnh báo về nguồn gốc, mạng và tự khởi động. Vẫn cảnh báo CPU/RAM. Hết hiệu lực nếu tệp đổi nhà phát triển hoặc nội dung (khi chưa ký)."))
            if item.controllable && item.trashURL == nil {
                Text(L("Không cho xoá tệp này để bảo vệ hệ thống và công cụ dùng chung."))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button(L("Dừng")) { act(.stop) }.glassButton(prominent: true)
                Button(L("Buộc dừng")) { act(.force) }.glassButton()
                Spacer()
                Button(role: .destructive) { act(.trash) } label: { Image(systemName: "trash") }
                    .glassButton()
                    .disabled(item.trashURL == nil)
                    .help(L("Dừng và xoá…"))
            }
            .disabled(!item.controllable)
            .controlSize(.large)
        }
        .padding(18)
        .overlay(alignment: .top) { Divider() }
    }

    private func total(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.tertiary)
            Text(value).font(.system(.callout, design: .rounded).weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func metric(_ title: String, _ value: String, _ values: [Double], _ tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
                Spacer()
                Text(value).font(.caption).monospacedDigit()
            }
            Sparkline(values: values, tint: tint).frame(height: 28)
        }
    }

    private func field(_ title: String, _ value: String, detail: String? = nil, reveal: (() -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(title.uppercased()).font(.caption2.weight(.semibold)).foregroundStyle(.tertiary).kerning(0.6)
                Spacer()
                if let reveal {
                    Button(action: reveal) { Image(systemName: "arrow.up.forward.square") }
                        .buttonStyle(.borderless).help(L("Hiện trong Finder"))
                }
            }
            Text(value).font(.callout).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            if let detail, detail != value {
                Text(detail).font(.caption).foregroundStyle(.secondary).textSelection(.enabled).lineLimit(3)
            }
        }
    }

    private func reveal(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}

struct EmptyDetail: View {
    var body: some View {
        ContentUnavailableView(L("Chọn tiến trình"), systemImage: "cursorarrow.click.2",
                               description: Text(L("Kiểm tra lý do trước khi dừng. Cảnh báo chưa đủ để kết luận có mã độc.")))
    }
}
