import SwiftUI
import MonitorCore

/// Inspector for the selected process. Flat: plain sections, hairlines, no glass.
struct Detail: View {
    let item: Item
    let history: [Point]
    let trusted: Bool
    let act: (Action) -> Void
    let toggleTrust: () -> Void
    var close: () -> Void = {}

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    if !item.reasons.isEmpty { reasons }
                    section(L("Hoạt động")) {
                        metric("CPU", String(format: "%.1f%%", item.cpu), history.map(\.cpu), .teal)
                        Divider()
                        metric("RAM", String(format: "%.0f MB", item.ram), history.map(\.ram), .indigo)
                        Divider()
                        metric(L("Đĩa"), "↓ \(rate(item.diskRead))  ↑ \(rate(item.diskWrite))", history.map(\.disk), .blue)
                    }
                    if let g = item.group {
                        section(String(format: L("Cả nhóm · %d tiến trình con"), g.count)) {
                            HStack(spacing: 0) {
                                total("CPU", String(format: "%.1f%%", g.cpu))
                                total("RAM", String(format: "%.0f MB", g.ram))
                                total(L("Đĩa"), rate(g.disk))
                            }
                        }
                    }
                    section(L("Thông tin")) {
                        field(L("Chữ ký"), item.signer?.summary ?? L("Không đọc được chữ ký"), detail: item.signer?.identifier)
                        if !item.ports.isEmpty {
                            Divider()
                            field(L("Cổng mạng"), item.ports.joined(separator: ", "))
                        }
                        if let plist = item.autostart {
                            Divider()
                            field(L("Tự khởi động"), (plist as NSString).lastPathComponent, detail: plist) { reveal(plist) }
                        }
                        Divider()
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
        HStack(alignment: .top, spacing: 12) {
            Image(nsImage: Icons.image(for: item.path))
                .resizable().interpolation(.high).frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name).font(.title3.weight(.semibold)).lineLimit(2)
                Text("PID \(String(item.pid)) · \(L("cha")) \(String(item.parent)) · \(item.age)")
                    .font(.caption).monospacedDigit().foregroundStyle(.secondary)
                HStack(spacing: 5) {
                    tag(item.severity.text, item.severity == .normal ? .secondary : item.severity.tint)
                    if trusted { tag(L("Đã tin cậy"), .green) }
                    if !item.controllable { tag(L("Chỉ xem"), .secondary) }
                }
                .padding(.top, 2)
            }
            Spacer(minLength: 0)
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                    .frame(width: 22, height: 22).contentShape(Rectangle())
            }
            .buttonStyle(.plain).keyboardShortcut(.cancelAction).help(L("Đóng"))
        }
    }

    private func tag(_ text: String, _ tint: Color) -> some View {
        Text(text).font(.caption2.weight(.medium)).foregroundStyle(tint)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 4, style: .continuous))
    }

    private var reasons: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let alert = item.appAlert {
                Text(alert.summary).fontWeight(.medium)
                Text(alert.processes.joined(separator: "\n")).font(.caption)
            }
            ForEach(Array(item.reasons.enumerated()), id: \.offset) { _, r in
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Circle().fill(item.severity.tint).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[.bottom] + 1 }
                    Text(r.text).font(.callout).fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(item.severity.tint.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    /// Small caption and a flat block with hairlines between rows.
    private func section<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.caption.weight(.medium)).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 10) { content() }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(L("Tin cậy ứng dụng này"), isOn: Binding(get: { trusted }, set: { _ in toggleTrust() }))
                .toggleStyle(.switch).controlSize(.small)
                .help(L("Bỏ qua cảnh báo về nguồn gốc, mạng và tự khởi động. Vẫn cảnh báo CPU/RAM. Hết hiệu lực nếu tệp đổi nhà phát triển hoặc nội dung (khi chưa ký)."))
            if item.controllable && item.trashURL == nil {
                Text(L("Không cho xoá tệp này để bảo vệ hệ thống và công cụ dùng chung."))
                    .font(.caption2).foregroundStyle(.secondary)
            }
            HStack(spacing: 8) {
                Button { act(.stop) } label: { Text(L("Dừng")).frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).tint(.orange)
                Button { act(.force) } label: { Text(L("Buộc dừng")).frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                Button(role: .destructive) { act(.trash) } label: { Image(systemName: "trash") }
                    .buttonStyle(.bordered)
                    .disabled(item.trashURL == nil)
                    .help(L("Dừng và xoá…"))
            }
            .controlSize(.large)
            .disabled(!item.controllable)
        }
        .padding(16)
        .overlay(alignment: .top) { Divider() }
    }

    private func total(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.caption2).foregroundStyle(.secondary)
            Text(value).font(.callout.weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func metric(_ title: String, _ value: String, _ values: [Double], _ tint: Color) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                Text(value).font(.callout.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(width: 112, alignment: .leading)
            Sparkline(values: values, tint: tint).frame(height: 26)
        }
    }

    private func field(_ title: String, _ value: String, detail: String? = nil, reveal: (() -> Void)? = nil) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(title).font(.caption).foregroundStyle(.secondary)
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
