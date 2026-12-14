import SwiftUI

/// 全局视觉令牌。改这里就能整体调视觉，不要在视图里散落魔法数字。
enum Layout {
    /// 8pt 网格。
    static let gapXS: CGFloat = 4
    static let gapS: CGFloat = 8
    static let gapM: CGFloat = 16
    static let gapL: CGFloat = 24
    static let gapXL: CGFloat = 40

    static let cornerS: CGFloat = 10
    static let cornerM: CGFloat = 16
    static let cornerL: CGFloat = 22

    /// 导航栏下的加载条高度。2pt 是 iOS 里进度指示的常见厚度。
    static let progressBarHeight: CGFloat = 2

    /// 网页内容底部让出的高度，避免 H5 自己的底栏贴在浮动 Tab bar 上。
    /// iOS 26 的 Tab bar 是浮动的，自带视觉边距，这里补一段让层次分开。
    static let tabBarReserve: CGFloat = 14
}

enum Motion {
    /// 状态切换（骨架 → 内容、错误 → 重试）。
    static let state = Animation.smooth(duration: 0.32)
    /// 进度条推进，要跟手。
    static let progress = Animation.easeOut(duration: 0.18)
    /// Tab 切换、封面淡出。
    static let page = Animation.spring(response: 0.38, dampingFraction: 0.86)
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet(charactersIn: "# ")).uppercased()
        var value: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&value)
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }
}

extension SiteConfig {
    var tint: Color { Color(hex: accentHex) }
}

extension View {
    /// 玻璃表面。iOS 26 起用真 Liquid Glass，更低的系统退到 regularMaterial。
    /// 用 `@ViewBuilder` 而不是条件返回 AnyView，避免类型擦除带来的渲染开销。
    @ViewBuilder
    func glassSurface(cornerRadius: CGFloat, tint: Color? = nil) -> some View {
        if #available(iOS 26.0, *) {
            let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            if let tint {
                self.glassEffect(.regular.tint(tint.opacity(0.22)), in: shape)
            } else {
                self.glassEffect(.regular, in: shape)
            }
        } else {
            self.background(
                .regularMaterial,
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
        }
    }
}

/// 首屏骨架：网页首帧到达之前盖在 WebView 上，避免一片白。
/// 底色是站点主色的淡渐变，中间一块玻璃卡片浮在上面——iOS 26 上就是真正的 Liquid Glass。
struct SiteSkeleton: View {
    let site: SiteConfig

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [site.tint.opacity(0.18), site.tint.opacity(0.03)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(spacing: Layout.gapM) {
                Image(systemName: site.symbol)
                    .font(.system(size: 44, weight: .light))
                    .foregroundStyle(site.tint)
                    .symbolEffect(.pulse.byLayer, options: .repeating)
                    .accessibilityHidden(true)

                VStack(spacing: Layout.gapXS) {
                    Text(site.title)
                        .font(.headline)
                        .foregroundStyle(.primary)
                    Text(site.blurb)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                ProgressView()
                    .controlSize(.regular)
                    .padding(.top, Layout.gapS)
            }
            .padding(.vertical, Layout.gapXL)
            .padding(.horizontal, 44)
            .glassSurface(cornerRadius: Layout.cornerL, tint: site.tint)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("正在打开\(site.title)")
    }
}

/// 打不开时的界面。用系统的 ContentUnavailableView，外面套一层玻璃板，
/// 这样它浮在 WebView 上不会和页面内容糊在一起。
struct SiteUnavailableView: View {
    let site: SiteConfig
    let message: String
    let retry: () -> Void

    var body: some View {
        ContentUnavailableView {
            Label("打不开 \(site.title)", systemImage: "wifi.exclamationmark")
                .symbolRenderingMode(.hierarchical)
        } description: {
            Text(message)
        } actions: {
            Button("重试", action: retry)
                .buttonStyle(.borderedProminent)
                .tint(site.tint)
                .controlSize(.large)
        }
        .padding(.horizontal, Layout.gapM)
        .padding(.vertical, Layout.gapS)
        .glassSurface(cornerRadius: Layout.cornerL)
        .padding(Layout.gapL)
    }
}

/// 导航栏下方那条细化进度条。
struct SiteProgressBar: View {
    let progress: Double
    let tint: Color

    var body: some View {
        GeometryReader { geo in
            let fraction = max(0.02, min(progress, 1))
            Capsule(style: .continuous)
                .fill(tint)
                .frame(width: geo.size.width * fraction, height: Layout.progressBarHeight)
                .animation(Motion.progress, value: progress)
        }
        .frame(height: Layout.progressBarHeight)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
