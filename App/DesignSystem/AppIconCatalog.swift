import AntigravityCore
import AppKit
import SwiftUI

/// 统一解析各宿主与关联应用的真实 macOS 26 App Icon：
/// 优先实时读取本机已安装的 `.app` 图标，未安装时自动回退至打包在 `Assets.xcassets` 的高保真图标。
@MainActor
enum AppIconResolver {
    private static var runtimeCache: [String: NSImage] = [:]

    static func icon(for host: TargetHost) -> NSImage? {
        let raw: NSImage?
        switch host {
        case .app:
            raw = liveAppIcon(candidates: ["/Applications/Antigravity.app"]) ?? NSImage(named: "HostIconApp")
        case .ide:
            raw = liveAppIcon(candidates: ["/Applications/Antigravity IDE.app"]) ?? NSImage(named: "HostIconIDE")
        case .plugin:
            raw = liveAppIcon(candidates: ["/Applications/Cursor.app", "/Applications/Visual Studio Code.app"]) ?? NSImage(named: "HostIconACP")
        case .agy:
            raw = NSImage(named: "HostIconCLI") ?? liveAppIcon(candidates: ["/System/Applications/Utilities/Terminal.app"])
        case .all:
            raw = NSImage(named: "HostIconApp")
        }
        return normalizedIcon(raw)
    }

    private static func normalizedIcon(_ image: NSImage?) -> NSImage? {
        guard let image else { return nil }
        if image.size == NSSize(width: 32, height: 32) {
            return image
        }
        let copy = (image.copy() as? NSImage) ?? image
        copy.size = NSSize(width: 32, height: 32)
        return copy
    }

    private static func liveAppIcon(candidates: [String]) -> NSImage? {
        let fm = FileManager.default
        for path in candidates {
            let resolved = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
            if fm.fileExists(atPath: resolved) {
                if let cached = runtimeCache[resolved] {
                    return cached
                }
                let img = NSWorkspace.shared.icon(forFile: resolved)
                let normalized = normalizedIcon(img) ?? img
                runtimeCache[resolved] = normalized
                return normalized
            }
        }
        return nil
    }
}

struct HostAppIconView: View {
    let host: TargetHost
    var size: CGFloat = 32
    var showShadow: Bool = true

    var body: some View {
        Group {
            if host == .all {
                allHostsMosaic
            } else if let nsImage = AppIconResolver.icon(for: host) {
                Image(nsImage: nsImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .shadow(color: showShadow ? .black.opacity(0.14) : .clear, radius: size * 0.12, y: size * 0.05)
            } else {
                IconSquircleTile(symbol: host.symbolName, tint: .blue, size: size)
            }
        }
    }

    private var allHostsMosaic: some View {
        let cell = size * 0.44
        return VStack(spacing: size * 0.04) {
            HStack(spacing: size * 0.04) {
                miniHost(.app, size: cell)
                miniHost(.ide, size: cell)
            }
            HStack(spacing: size * 0.04) {
                miniHost(.plugin, size: cell)
                miniHost(.agy, size: cell)
            }
        }
        .frame(width: size, height: size)
    }

    @ViewBuilder
    private func miniHost(_ target: TargetHost, size: CGFloat) -> some View {
        if let img = AppIconResolver.icon(for: target) {
            Image(nsImage: img)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
        }
    }
}

struct ModelPoolIconView: View {
    enum Pool {
        case gemini
        case claude
    }

    let pool: Pool
    var size: CGFloat = 22

    var body: some View {
        let assetName = pool == .gemini ? "PoolIconGemini" : "PoolIconClaude"
        if let nsImage = NSImage(named: assetName) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.10), radius: 2, y: 1)
        } else {
            Image(systemName: pool == .gemini ? "sparkles" : "brain.head.profile")
                .font(.system(size: size * 0.6, weight: .semibold))
                .foregroundStyle(pool == .gemini ? AppleTokens.geminiTint : AppleTokens.claudeTint)
        }
    }
}

struct UtilityAppIconView: View {
    enum Kind: String {
        case safari = "AppIconSafari"
        case finder = "AppIconFinder"
    }

    let kind: Kind
    var size: CGFloat = 28

    var body: some View {
        if let nsImage = NSImage(named: kind.rawValue) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.12), radius: 3, y: 1.5)
        } else {
            IconSquircleTile(symbol: kind == .safari ? "safari" : "folder.fill", tint: .blue, size: size)
        }
    }
}
