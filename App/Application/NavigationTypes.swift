import AppKit
import Foundation

enum NavigationSection: String, CaseIterable, Identifiable, Hashable, Sendable {
    case dashboard
    case accounts
    case telemetry
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: return "概览"
        case .accounts: return "账号"
        case .telemetry: return "遥测"
        case .settings: return "设置与诊断"
        }
    }

    var symbolName: String {
        switch self {
        case .dashboard: return "gauge.with.dots.needle.67percent"
        case .accounts: return "person.2"
        case .telemetry: return "chart.bar.xaxis"
        case .settings: return "gear"
        }
    }

    var shortcutKey: String {
        switch self {
        case .dashboard: return "1"
        case .accounts: return "2"
        case .telemetry: return "3"
        case .settings: return "4"
        }
    }
}

enum SettingsTab: String, CaseIterable, Identifiable, Hashable, Sendable {
    case general = "通用"
    case diagnostics = "系统诊断"
    case about = "关于"

    var id: String { rawValue }

    var symbolName: String {
        switch self {
        case .general: return "slider.horizontal.3"
        case .diagnostics: return "stethoscope"
        case .about: return "info.circle"
        }
    }
}

struct ToastMessage: Identifiable, Equatable {
    enum Tone: Equatable {
        case info
        case success
        case warning
        case error

        var nsColor: NSColor {
            switch self {
            case .info: return .systemBlue
            case .success: return .systemGreen
            case .warning: return .systemOrange
            case .error: return .systemRed
            }
        }
    }

    let id = UUID()
    let message: String
    let symbol: String
    let tone: Tone
}
