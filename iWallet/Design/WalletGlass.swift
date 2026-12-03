import SwiftUI

struct WalletGlassSurface<S: Shape>: ViewModifier {
    var shape: S
    var interactive = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            if interactive {
                content.glassEffect(.regular.interactive(), in: shape)
            } else {
                content.glassEffect(.regular, in: shape)
            }
        } else {
            content
                .background(.regularMaterial, in: shape)
                .overlay {
                    shape.stroke(.primary.opacity(0.10), lineWidth: 1)
                        .allowsHitTesting(false)
                }
        }
    }
}

struct WalletGlassButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Capsule())
            .modifier(WalletGlassSurface(shape: Capsule(), interactive: true))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

struct WalletBackdrop: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let isDark = colorScheme == .dark
        ZStack {
            isDark ? Color(red: 0.061, green: 0.074, blue: 0.105) : Color(red: 0.949, green: 0.960, blue: 0.957)
            if !reduceTransparency {
                RadialGradient(
                    colors: [
                        Color(red: 0.24, green: 0.72, blue: 0.64).opacity(isDark ? 0.18 : 0.11),
                        .clear
                    ],
                    center: .topTrailing,
                    startRadius: 0,
                    endRadius: 410
                )
                RadialGradient(
                    colors: [
                        Color(red: 0.42, green: 0.49, blue: 0.78).opacity(isDark ? 0.16 : 0.09),
                        .clear
                    ],
                    center: .bottomLeading,
                    startRadius: 0,
                    endRadius: 500
                )
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }
}
