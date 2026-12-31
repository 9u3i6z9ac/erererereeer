import SwiftUI

/// 液态玻璃（Liquid Glass）外观。
///
/// - iOS 26+ 且用 iOS 26 SDK 编译时：真 `glassEffect`。
/// - 低版本系统：`ultraThinMaterial` + 高光渐变描边 + 柔和阴影的仿玻璃。
/// 部署目标是 iOS 17，所以所有真玻璃调用都必须包在 #available 里。
struct GlassCardModifier: ViewModifier {
    var cornerRadius: CGFloat = 20
    var interactive: Bool = false

    @ViewBuilder
    func body(content: Content) -> some View {
        // glassEffect 需要 iOS 26 SDK（Xcode 26 / Swift 6.2+）才编译得过；
        // runner 若只有 Xcode 16，走下面的仿玻璃分支，代码照样能编。
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(
                interactive ? .regular.interactive() : .regular,
                in: RoundedRectangle(cornerRadius: cornerRadius))
        } else {
            content.modifier(MaterialGlassModifier(cornerRadius: cornerRadius))
        }
        #else
        content.modifier(MaterialGlassModifier(cornerRadius: cornerRadius))
        #endif
    }
}

/// 仿液态玻璃：超薄材质 + 高光渐变描边 + 柔和阴影。
struct MaterialGlassModifier: ViewModifier {
    var cornerRadius: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .background(.ultraThinMaterial,
                        in: RoundedRectangle(cornerRadius: cornerRadius))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius)
                    .stroke(
                        LinearGradient(
                            colors: [.white.opacity(0.45),
                                     .white.opacity(0.08),
                                     .white.opacity(0.22)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing),
                        lineWidth: 1))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
    }
}

extension View {
    /// 玻璃卡片外观（卡片、胶囊容器等）。
    func glassCard(cornerRadius: CGFloat = 20, interactive: Bool = false) -> some View {
        modifier(GlassCardModifier(cornerRadius: cornerRadius, interactive: interactive))
    }

    /// 数字变化平滑滚动过渡，克制版：0.35 秒。
    func animatedNumeric(value: Double) -> some View {
        self
            .contentTransition(.numericText())
            .animation(.snappy(duration: 0.35), value: value)
    }
}

/// 玻璃感背景：深色底 + 两团低饱和光晕，让玻璃有东西可折射，
/// 又不抢数字的注意力。
struct GlassBackdrop: View {
    var body: some View {
        ZStack {
            Color.black
            RadialGradient(colors: [Color.blue.opacity(0.28), .clear],
                           center: .topLeading, startRadius: 0, endRadius: 520)
            RadialGradient(colors: [Color.purple.opacity(0.20), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 560)
            RadialGradient(colors: [Color.cyan.opacity(0.12), .clear],
                           center: .center, startRadius: 0, endRadius: 420)
        }
        .ignoresSafeArea()
    }
}
