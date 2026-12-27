import SwiftUI

extension Color {
    /// iOS blue, lifted in dark mode so it stays legible on glass.
    #if os(macOS)
    static let fly = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            ? NSColor(srgbRed: 0.30, green: 0.66, blue: 1, alpha: 1)
            : NSColor(srgbRed: 0, green: 0.48, blue: 1, alpha: 1)
    })
    #else
    static let fly = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.30, green: 0.66, blue: 1, alpha: 1)
            : UIColor(red: 0, green: 0.48, blue: 1, alpha: 1)
    })
    #endif
}

/// Liquid Glass look built from materials, so it also works on macOS 14 and 15.
struct Glass<S: InsettableShape>: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    let shape: S

    func body(content: Content) -> some View {
        let dark = scheme == .dark
        content
            .background {
                shape.fill(dark ? .thinMaterial : .ultraThinMaterial)
                shape.fill(LinearGradient(
                    colors: [.white.opacity(dark ? 0.10 : 0.45), .white.opacity(dark ? 0.02 : 0.15)],
                    startPoint: .top, endPoint: .bottom))
            }
            .overlay {
                shape.strokeBorder(LinearGradient(
                    colors: [.white.opacity(dark ? 0.45 : 0.95), .white.opacity(dark ? 0.06 : 0.25),
                             .white.opacity(dark ? 0.22 : 0.65)],
                    startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1)
                .allowsHitTesting(false)
            }
            .clipShape(shape)
            .contentShape(shape)
            .shadow(color: .black.opacity(dark ? 0.35 : 0.14), radius: 18, y: 8)
    }
}

extension View {
    func glass<S: InsettableShape>(_ shape: S) -> some View { modifier(Glass(shape: shape)) }
}

struct PrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var tint: Color = Color(red: 0.04, green: 0.50, blue: 1)

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 14, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 42)
            .foregroundStyle(enabled ? .white : .secondary)
            .background(enabled ? AnyShapeStyle(tint.gradient) : AnyShapeStyle(.primary.opacity(0.08)), in: Capsule())
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
            .contentShape(Capsule())
    }
}

struct RoundButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    var active = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .medium))
            .frame(width: 42, height: 42)
            .foregroundStyle(active ? Color.fly : .primary)
            .background(.primary.opacity(configuration.isPressed ? 0.14 : 0.06), in: Circle())
            .opacity(enabled ? 1 : 0.35)
            .contentShape(Circle())
    }
}
