import SwiftUI

// Liquid Glass on macOS 26, translucent material on macOS 14–15.

extension View {
    @ViewBuilder func glassCard(_ radius: CGFloat = 18, tint: Color? = nil) -> some View {
        if #available(macOS 26, *) {
            self.glassEffect(tint.map { .regular.tint($0.opacity(0.18)) } ?? .regular, in: .rect(cornerRadius: radius))
        } else {
            self.background(.regularMaterial, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).strokeBorder(.white.opacity(0.08)))
        }
    }

    @ViewBuilder func glassButton(prominent: Bool = false) -> some View {
        if #available(macOS 26, *) {
            if prominent { self.buttonStyle(.glassProminent) } else { self.buttonStyle(.glass) }
        } else {
            if prominent { self.buttonStyle(.borderedProminent) } else { self.buttonStyle(.bordered) }
        }
    }
}

/// Lets neighbouring glass shapes blend into each other on macOS 26.
struct GlassGroup<Content: View>: View {
    var spacing: CGFloat = 12
    @ViewBuilder var content: Content

    var body: some View {
        if #available(macOS 26, *) {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

/// Small coloured capsule used for states and tags.
struct Chip: View {
    let text: String
    let symbol: String
    let tint: Color

    var body: some View {
        Label(text, systemImage: symbol)
            .font(.caption.weight(.medium))
            .foregroundStyle(tint)
            .padding(.horizontal, 9).padding(.vertical, 4)
            .background(tint.opacity(0.13), in: Capsule())
    }
}

/// App icons, looked up once per path. Helpers inside an app show the outer app's icon.
@MainActor enum Icons {
    private static let cache = PathCache<NSImage>(limit: 200)

    static func image(for path: String) -> NSImage {
        let owner = path.range(of: ".app/").map { String(path[..<$0.lowerBound]) + ".app" } ?? path
        if let hit = cache[owner] { return hit }
        let image = NSWorkspace.shared.icon(forFile: owner)
        cache[owner] = image
        return image
    }
}

final class PathCache<Value> {
    private let limit: Int
    private var tick = 0
    private var entries = [String: (value: Value, used: Int)]()

    init(limit: Int) { self.limit = limit }

    subscript(path: String) -> Value? {
        get {
            guard let hit = entries[path] else { return nil }
            tick += 1
            entries[path]?.used = tick
            return hit.value
        }
        set {
            tick += 1
            entries[path] = newValue.map { ($0, tick) }
            if entries.count > limit, let oldest = entries.min(by: { $0.value.used < $1.value.used }) {
                entries[oldest.key] = nil
            }
        }
    }

    func invalidate(_ path: String) {
        entries = entries.filter { $0.key != "/" && !path.hasPrefix($0.key + "/") && $0.key != path && !$0.key.hasPrefix(path + "/") }
    }
}
