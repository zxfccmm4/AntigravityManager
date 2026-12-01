import AntigravityCore
import AppKit
import SwiftUI

/// 统一解析并内存缓存各宿主与关联应用的真实 macOS 26 App Icon。
/// 所有 `FileManager` 检测与 `NSImage` 尺寸规范化仅执行一次，渲染期 O(1) 零分配命中。
@MainActor
enum AppIconResolver {
    private static var hostCache: [TargetHost: NSImage] = [:]
    private static var assetCache: [String: NSImage] = [:]

    static func icon(for host: TargetHost) -> NSImage? {
        if let cached = hostCache[host] {
            return cached
        }
        let resolved: NSImage?
        switch host {
        case .app:
            resolved = liveAppIcon(candidates: ["/Applications/Antigravity.app"]) ?? namedNormalized("HostIconApp")
        case .ide:
            resolved = liveAppIcon(candidates: ["/Applications/Antigravity IDE.app"]) ?? namedNormalized("HostIconIDE")
        case .plugin:
            resolved = liveAppIcon(candidates: ["/Applications/Cursor.app", "/Applications/Visual Studio Code.app"]) ?? namedNormalized("HostIconACP")
        case .agy:
            resolved = namedNormalized("HostIconCLI") ?? liveAppIcon(candidates: ["/System/Applications/Utilities/Terminal.app"])
        case .all:
            resolved = namedNormalized("HostIconApp")
        }
        if let resolved {
            hostCache[host] = resolved
        }
        return resolved
    }

    static func namedNormalized(_ name: String) -> NSImage? {
        if let cached = assetCache[name] {
            return cached
        }
        guard let img = NSImage(named: name) else { return nil }
        let normalized = normalize(img)
        assetCache[name] = normalized
        return normalized
    }

    private static func normalize(_ image: NSImage) -> NSImage {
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
                return normalize(NSWorkspace.shared.icon(forFile: resolved))
            }
        }
        return nil
    }
}

struct HostAppIconView: View {
    let host: TargetHost
    var size: CGFloat = 32
    var showShadow: Bool = false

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
                    .shadow(color: showShadow ? .black.opacity(0.12) : .clear, radius: showShadow ? 3 : 0, y: showShadow ? 1.5 : 0)
            } else {
                Image(systemName: host.symbolName)
                    .font(.system(size: size * 0.56, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: size, height: size)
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
    var size: CGFloat = 20

    var body: some View {
        let assetName = pool == .gemini ? "PoolIconGemini" : "PoolIconClaude"
        if let nsImage = AppIconResolver.namedNormalized(assetName) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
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
        if let nsImage = AppIconResolver.namedNormalized(kind.rawValue) {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: size, height: size)
        } else {
            Image(systemName: kind == .safari ? "safari" : "folder")
                .font(.system(size: size * 0.58, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: size, height: size)
        }
    }
}
