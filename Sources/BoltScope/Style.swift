import SwiftUI
import MonitorCore

// Shared look of the cleanup tools: gradient orbs, big buttons, round checks.

/// Gradient sphere with a symbol; spins a ring while working, pops in when done.
struct Orb: View {
    let symbol: String, colors: [Color], size: CGFloat
    var spinning = false
    var pop = false
    @State private var angle = 0.0
    @State private var shown = false

    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
                .blur(radius: size * 0.22).opacity(0.45).scaleEffect(1.08)
            Circle().fill(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().fill(RadialGradient(colors: [.white.opacity(0.45), .clear], center: UnitPoint(x: 0.3, y: 0.25),
                                         startRadius: 0, endRadius: size * 0.6))
            Circle().strokeBorder(.white.opacity(0.3), lineWidth: 1)
            if spinning {
                Circle().trim(from: 0, to: 0.28)
                    .stroke(.white.opacity(0.9), style: StrokeStyle(lineWidth: size * 0.035, lineCap: .round))
                    .padding(size * 0.07)
                    .rotationEffect(.degrees(angle))
            }
            Image(systemName: symbol)
                .font(.system(size: size * 0.34, weight: .semibold)).foregroundStyle(.white)
                .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
        }
        .frame(width: size, height: size)
        .scaleEffect(pop && !shown ? 0.6 : 1)
        .opacity(pop && !shown ? 0 : 1)
        .onAppear {
            if pop { withAnimation(.spring(response: 0.45, dampingFraction: 0.6)) { shown = true } }
            // Only while scanning: idle screens stay still and cost nothing.
            if spinning { withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { angle = 360 } }
        }
    }
}

/// Capsule call-to-action with a gradient.
struct BigButton: View {
    let title: String, colors: [Color]
    var symbol: String? = nil
    var busy = false
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if busy { ProgressView().controlSize(.small).tint(.white) }
                else if let symbol { Image(systemName: symbol).font(.system(size: 14, weight: .bold)) }
                Text(title)
            }
        }
        .buttonStyle(GradientButton(colors: colors))
    }
}

/// Glossy gradient capsule: light edge on top, coloured glow, brightens on hover, sinks when
/// pressed, turns grey when disabled.
struct GradientButton: ButtonStyle {
    let colors: [Color]
    var height: CGFloat = 42

    func makeBody(configuration: Configuration) -> some View { Glossy(configuration: configuration, colors: colors, height: height) }

    private struct Glossy: View {
        let configuration: Configuration
        let colors: [Color]
        let height: CGFloat
        @Environment(\.isEnabled) private var enabled
        @State private var hover = false

        var body: some View {
            configuration.label
                .font(.system(size: height * 0.36, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .padding(.horizontal, height * 0.62)
                .frame(height: height)
                .background {
                    ZStack {
                        Capsule().fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        Capsule().fill(LinearGradient(colors: [.white.opacity(0.32), .white.opacity(0)],
                                                      startPoint: .top, endPoint: .center))
                            .padding(1.5)
                        Capsule().strokeBorder(LinearGradient(colors: [.white.opacity(0.55), .white.opacity(0.08)],
                                                              startPoint: .top, endPoint: .bottom), lineWidth: 1)
                    }
                }
                .saturation(enabled ? 1 : 0)
                .opacity(enabled ? 1 : 0.45)
                .brightness(hover && enabled ? 0.05 : 0)
                .shadow(color: colors[0].opacity(enabled ? (hover ? 0.5 : 0.32) : 0), radius: hover ? 14 : 9, y: hover ? 6 : 4)
                .scaleEffect(configuration.isPressed ? 0.97 : 1)
                .animation(.snappy(duration: 0.18), value: configuration.isPressed)
                .animation(.snappy(duration: 0.2), value: hover)
                .onHover { hover = $0 }
                .contentShape(Capsule())
        }
    }
}

/// Round check mark used on cards.
struct Check: View {
    let on: Bool, partial: Bool, tint: Color
    /// Extra clickable margin around the circle.
    var inset: CGFloat = 0
    var toggle: () -> Void
    var body: some View {
        Button(action: toggle) {
            ZStack {
                Circle().strokeBorder(on || partial ? .clear : Color.secondary.opacity(0.5), lineWidth: 1.5)
                    .background(Circle().fill(on || partial ? tint : .clear))
                Image(systemName: partial ? "minus" : "checkmark")
                    .font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                    .opacity(on || partial ? 1 : 0)
            }
            .frame(width: 22, height: 22)
            .padding(inset)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Shrinks a little while pressed.
struct Press: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.94 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}

struct HoverLift: ViewModifier {
    @State private var hover = false
    func body(content: Content) -> some View {
        content
            .scaleEffect(hover ? 1.015 : 1)
            .shadow(color: .black.opacity(hover ? 0.12 : 0), radius: 10, y: 4)
            .animation(.snappy(duration: 0.2), value: hover)
            .onHover { hover = $0 }
    }
}

extension View {
    func hoverLift() -> some View { modifier(HoverLift()) }
}

// MARK: Pane layout

extension Pane {
    /// Two-stop gradient of each tool.
    var colors: [Color] {
        switch self {
        case .memory: [Color(red: 0.33, green: 0.4, blue: 1.0), Color(red: 0.2, green: 0.75, blue: 0.95)]
        case .clean: CleanPane.hero
        case .projects: [Color(red: 1.0, green: 0.6, blue: 0.2), Color(red: 1.0, green: 0.33, blue: 0.45)]
        case .uninstall: [Color(red: 1.0, green: 0.35, blue: 0.55), Color(red: 0.7, green: 0.35, blue: 1.0)]
        case .optimize: [Color(red: 0.2, green: 0.8, blue: 0.5), Color(red: 0.15, green: 0.7, blue: 0.85)]
        case .analyze: [Color(red: 0.25, green: 0.55, blue: 1.0), Color(red: 0.55, green: 0.4, blue: 1.0)]
        }
    }
}

extension Array where Element == Color {
    var diagonal: LinearGradient { LinearGradient(colors: self, startPoint: .topLeading, endPoint: .bottomTrailing) }
}

/// Top of a tool: small orb, one big number, a caption, actions on the right.
struct HeroHeader<Trailing: View>: View {
    let symbol: String, colors: [Color], value: String, caption: String
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 18) {
            Orb(symbol: symbol, colors: colors, size: 60)
            VStack(alignment: .leading, spacing: 2) {
                Text(value)
                    .font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1)
                    .foregroundStyle(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                Text(caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
            }
            Spacer(minLength: 12)
            trailing
        }
        .padding(.horizontal, 24).padding(.vertical, 16)
    }
}

/// Centered orb, title, message and controls: start, working and empty states.
struct StageView<Actions: View>: View {
    let symbol: String, colors: [Color], title: String
    var message: String = ""
    var spinning = false
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 22) {
            Orb(symbol: symbol, colors: colors, size: 160, spinning: spinning)
            VStack(spacing: 8) {
                Text(title).font(.title.weight(.semibold)).multilineTextAlignment(.center)
                if !message.isEmpty {
                    Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .lineLimit(3).truncationMode(.middle).frame(maxWidth: 460)
                }
            }
            actions
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Floating glass bar at the bottom of a tool: what is selected on the left, the main
/// action on the right.
struct FloatingBar: View {
    let value: String, caption: String, action: String, colors: [Color]
    var symbol = "sparkles"
    var busy = false
    var disabled = false
    var run: () -> Void

    var body: some View {
        HStack(spacing: 14) {
            GradientIcon(symbol: symbol, colors: colors, size: 40)
            VStack(alignment: .leading, spacing: 1) {
                Text(value).font(.system(.title3, design: .rounded).weight(.bold)).monospacedDigit()
                    .contentTransition(.numericText()).animation(.snappy, value: value)
                Text(caption).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 20)
            Button(action: run) {
                HStack(spacing: 8) {
                    if busy { ProgressView().controlSize(.small).tint(.white) }
                    else { Image(systemName: symbol).font(.system(size: 14, weight: .bold)) }
                    Text(action)
                }
            }
            .buttonStyle(GradientButton(colors: colors, height: 44))
            .disabled(disabled || busy)
        }
        .padding(.leading, 12).padding(.trailing, 10).padding(.vertical, 10)
        .frame(maxWidth: 560)
        .glassCard(32)
        .shadow(color: .black.opacity(0.12), radius: 18, y: 8)
        .padding(.horizontal, 20).padding(.bottom, 18)
    }
}

/// Shown after an action: a popping check (or warning), the outcome, what failed.
struct DoneView<Extra: View>: View {
    let ok: Bool, title: String, subtitle: String
    var errors: [String] = []
    var colors: [Color]
    var close: () -> Void
    @ViewBuilder var extra: Extra

    var body: some View {
        VStack(spacing: 20) {
            Orb(symbol: ok ? "checkmark" : "exclamationmark", colors: ok ? [.green, .mint] : [.orange, .yellow],
                size: 140, pop: true)
            VStack(spacing: 6) {
                Text(title).font(.system(size: 28, weight: .bold, design: .rounded)).multilineTextAlignment(.center)
                if !subtitle.isEmpty { Text(subtitle).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            }
            if !errors.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text(String(format: L("%d mục không dọn được"), errors.count)).font(.callout.weight(.semibold))
                    ScrollView {
                        Text(errors.prefix(60).joined(separator: "\n"))
                            .font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 120)
                }
                .padding(14).frame(maxWidth: 520).glassCard(14)
            }
            extra
            BigButton(title: L("Xong"), colors: colors, action: close)
        }
        .padding(30)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension DiskResult {
    var diskSummary: String {
        let files = String(format: L("Đã xoá %@ · Đã chuyển %@ vào Thùng rác"), bytes(removedBytes), bytes(trashBytes))
        let delta = freeSpaceChange.map { ($0 > 0 ? "+" : "") + bytes($0) } ?? "—"
        return files + "\n" + String(format: L("Thay đổi dung lượng trống: %@"), delta)
    }
}

extension DoneView where Extra == EmptyView {
    init(result: DiskResult, colors: [Color], close: @escaping () -> Void) {
        // Trash bytes are not freed yet, so the headline counts only what was deleted.
        self.init(ok: result.errors.isEmpty,
                  title: result.removedBytes > 0 ? String(format: L("Đã giải phóng %@"), bytes(result.removedBytes))
                      : String(format: L("%d mục đã dọn"), result.removed),
                  subtitle: String(format: L("%d mục đã dọn"), result.removed) + "\n" + result.diskSummary,
                  errors: result.errors, colors: colors, close: close)
    }

    init(ok: Bool, title: String, subtitle: String, errors: [String] = [], colors: [Color], close: @escaping () -> Void) {
        self.init(ok: ok, title: title, subtitle: subtitle, errors: errors, colors: colors, close: close) { EmptyView() }
    }
}

/// Square icon on a gradient, for cards.
struct GradientIcon: View {
    let symbol: String, colors: [Color]
    var size: CGFloat = 42
    var body: some View {
        Image(systemName: symbol)
            .font(.system(size: size * 0.43, weight: .semibold)).foregroundStyle(.white)
            .frame(width: size, height: size)
            .background(colors.diagonal, in: RoundedRectangle(cornerRadius: size * 0.29, style: .continuous))
            .shadow(color: colors[0].opacity(0.3), radius: 6, y: 3)
    }
}

extension View {
    /// Glass card that lights up in `tint` when selected and lifts on hover.
    func card(selected: Bool = false, tint: Color = .accentColor, radius: CGFloat = 18) -> some View {
        self
            .padding(14)
            .glassCard(radius, tint: selected ? tint : nil)
            .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous)
                .strokeBorder(selected ? tint.opacity(0.55) : .clear, lineWidth: 1.5))
            .contentShape(RoundedRectangle(cornerRadius: radius))
            .hoverLift()
            .animation(.snappy(duration: 0.2), value: selected)
    }
}

/// Small capsule filter button.
struct Pill: View {
    let title: String
    var symbol: String? = nil
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let symbol { Image(systemName: symbol) }
                Text(title)
            }
            .font(.caption.weight(.medium))
            .padding(.horizontal, 10).padding(.vertical, 5)
            .background(.quaternary.opacity(0.6), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
