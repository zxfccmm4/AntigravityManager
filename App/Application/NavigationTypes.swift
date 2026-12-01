import SwiftUI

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

    var shortcutKey: KeyEquivalent {
        switch self {
        case .dashboard: return "1"
        case .accounts: return "2"
        case .telemetry: return "3"
        case .settings: return "4"
        }
    }
}

struct ToastMessage: Identifiable, Equatable {
    enum Tone: Equatable {
        case info
        case success
        case warning
        case error

        var color: Color {
            switch self {
            case .info: return .blue
            case .success: return .green
            case .warning: return .orange
            case .error: return .red
            }
        }
    }

    let id = UUID()
    let message: String
    let symbol: String
    let tone: Tone
}
