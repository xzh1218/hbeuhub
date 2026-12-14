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

/// 首屏骨架：网页首帧到达之前盖在 WebView 上，避免一片白。
struct SiteSkeleton: View {
    let site: SiteConfig

    var body: some View {
        VStack(spacing: Layout.gapM) {
            Image(systemName: site.symbol)
                .font(.system(size: 46, weight: .light))
                .foregroundStyle(site.tint.gradient)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.background)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("正在打开\(site.title)")
    }
}

/// 打不开时的界面。用系统的 ContentUnavailableView，跟 iOS 自带 App 的空状态保持一致。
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
