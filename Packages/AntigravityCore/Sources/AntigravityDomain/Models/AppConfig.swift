import Foundation

public enum SwitchStrategy: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case maxQuota = "max-quota"
    case expiringSoon = "expiring-soon"
    case tierFirst = "tier-first"
    case leastUsed = "least-used"
    case priority = "priority"
    case random = "random"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .maxQuota: return "剩余配额最高"
        case .expiringSoon: return "临近重置优先"
        case .tierFirst: return "订阅等级优先"
        case .leastUsed: return "均衡轮换 (LRU)"
        case .priority: return "自定义优先级"
        case .random: return "随机均衡"
        }
    }

    public var shortName: String {
        switch self {
        case .maxQuota: return "Max Quota"
        case .expiringSoon: return "Expiring Soon"
        case .tierFirst: return "Tier First"
        case .leastUsed: return "Balanced LRU"
        case .priority: return "Priority"
        case .random: return "Random"
        }
    }
}

public enum ModelPoolPreference: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case balanced = "balanced"
    case claude = "claude"
    case gemini = "gemini"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .balanced: return "综合均衡"
        case .claude: return "Claude 优先"
        case .gemini: return "Gemini 优先"
        }
    }
}

public enum AccountSortOrder: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case quotaDesc = "quota-desc"
    case quotaAsc = "quota-asc"
    case priorityDesc = "priority-desc"
    case lastUsedAsc = "last-used-asc"
    case lastUsedDesc = "last-used-desc"
    case createdAtDesc = "created-desc"
    case emailAsc = "email-asc"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .quotaDesc: return "配额从高到低"
        case .quotaAsc: return "配额从低到高"
        case .priorityDesc: return "优先级优先"
        case .lastUsedAsc: return "最久未使用"
        case .lastUsedDesc: return "最近使用"
        case .createdAtDesc: return "最新添加"
        case .emailAsc: return "邮箱 A–Z"
        }
    }
}

public enum AppThemeMode: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }
}

public enum QuotaDisplayWindow: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case fiveHour = "5h"
    case weekly = "7d"
    case bottleneck = "bottleneck"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .fiveHour: return "5h 窗口"
        case .weekly: return "7d 窗口"
        case .bottleneck: return "最低值"
        }
    }

    public var shortTag: String {
        switch self {
        case .fiveHour: return "5h"
        case .weekly: return "7d"
        case .bottleneck: return "最低"
        }
    }

    public var subtitle: String {
        switch self {
        case .fiveHour: return "优先展示 5 小时周期余量（无数据时回退 7d）"
        case .weekly: return "优先展示 7 天周期余量（无数据时回退 5h）"
        case .bottleneck: return "取 5h 与 7d 中较低值作为瓶颈余量"
        }
    }
}

public enum MenuBarIconStyle: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case dualBars = "dual-bars"
    case colorSpectrum = "color-spectrum"
    case colorPills = "color-pills"
    case dualWindowMatrix = "dual-window-matrix"
    case multiAccountStrip = "multi-account-strip"
    case fleetOverview = "fleet-overview"
    case dualPercent = "dual-percent"
    case dualRings = "dual-rings"
    case batteryCapsule = "battery-capsule"
    case verticalColumns = "vertical-columns"
    case segmentedBlocks = "segmented-blocks"
    case ringOnly = "ring-only"
    case minimalIcon = "minimal-icon"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .dualBars: return "双行进度"
        case .colorSpectrum: return "彩色双行"
        case .colorPills: return "彩色胶囊"
        case .dualWindowMatrix: return "四格全览"
        case .multiAccountStrip: return "多账号对比"
        case .fleetOverview: return "账号池总览"
        case .dualPercent: return "单行双池"
        case .dualRings: return "双环数字"
        case .batteryCapsule: return "双槽电量"
        case .verticalColumns: return "双柱电平"
        case .segmentedBlocks: return "分段格栅"
        case .ringOnly: return "紧凑双轨"
        case .minimalIcon: return "纯图标"
        }
    }

    public var subtitle: String {
        switch self {
        case .dualBars: return "上下双行 G / C 进度条 + 精确百分比"
        case .colorSpectrum: return "蓝/橙语义配色双行进度，低额自动警示"
        case .colorPills: return "双色柔和胶囊徽章，一眼分辨 G / C 余量"
        case .dualWindowMatrix: return "同时展示 G / C 的 5h 与 7d 全部四项额度"
        case .multiAccountStrip: return "横向并排展示最多 3 个账号的 G / C 余量"
        case .fleetOverview: return "活跃账号余量 + 健康账号池均额与数量"
        case .dualPercent: return "单行横向 G / C 百分比 + 底部微轨"
        case .dualRings: return "G / C 独立圆环 + 各自剩余百分比"
        case .batteryCapsule: return "G / C 双槽电量胶囊 + 精确百分比"
        case .verticalColumns: return "竖向双柱电平表 + 精确百分比"
        case .segmentedBlocks: return "5 格分段方块仪表（每格 20%）+ 百分比"
        case .ringOnly: return "仅显示带 G / C 标识的紧凑双轨，无数字"
        case .minimalIcon: return "仅显示极简品牌模板图标"
        }
    }
}

public struct CustomHostPaths: Codable, Equatable, Hashable, Sendable {
    public var appStorageDir: String?
    public var ideStorageDir: String?
    public var acpDir: String?
    public var agyCliPath: String?

    enum CodingKeys: String, CodingKey {
        case appStorageDir = "app_storage_dir"
        case ideStorageDir = "ide_storage_dir"
        case acpDir = "acp_dir"
        case agyCliPath = "agy_cli_path"
    }

    public init(
        appStorageDir: String? = nil,
        ideStorageDir: String? = nil,
        acpDir: String? = nil,
        agyCliPath: String? = nil
    ) {
        self.appStorageDir = appStorageDir
        self.ideStorageDir = ideStorageDir
        self.acpDir = acpDir
        self.agyCliPath = agyCliPath
    }
}

public struct AppConfig: Codable, Equatable, Hashable, Sendable {
    public var theme: AppThemeMode
    public var quotaPollingEnabled: Bool
    public var quotaPollingIntervalMinutes: Int
    public var startupRefresh: Bool
    public var refreshConcurrency: Int
    public var defaultStrategy: SwitchStrategy
    public var defaultPoolPreference: ModelPoolPreference
    public var lowQuotaAlertEnabled: Bool
    public var notchAlertEnabled: Bool
    public var autoSwitchOnDepleted: Bool
    public var autoSwitchThresholdPercent: Int
    public var lowQuotaAutoSwitchDelaySeconds: Int
    public var menuBarEnabled: Bool
    public var menuBarIconStyle: MenuBarIconStyle
    public var quotaDisplayWindow: QuotaDisplayWindow
    public var forceRestartOnSwitch: Bool
    public var maskAccountInfo: Bool
    public var customPaths: CustomHostPaths

    enum CodingKeys: String, CodingKey {
        case theme
        case quotaPollingEnabled = "quota_polling_enabled"
        case quotaPollingIntervalMinutes = "quota_polling_interval_minutes"
        case startupRefresh = "startup_refresh"
        case refreshConcurrency = "refresh_concurrency"
        case defaultStrategy = "default_strategy"
        case defaultPoolPreference = "default_pool_preference"
        case lowQuotaAlertEnabled = "low_quota_alert_enabled"
        case notchAlertEnabled = "notch_alert_enabled"
        case autoSwitchOnDepleted = "auto_switch_on_depleted"
        case autoSwitchThresholdPercent = "auto_switch_threshold_percent"
        case lowQuotaAutoSwitchDelaySeconds = "low_quota_auto_switch_delay_seconds"
        case menuBarEnabled = "menu_bar_enabled"
        case menuBarIconStyle = "menu_bar_icon_style"
        case quotaDisplayWindow = "quota_display_window"
        case forceRestartOnSwitch = "force_restart_on_switch"
        case maskAccountInfo = "mask_account_info"
        case customPaths = "custom_paths"
    }

    public init(
        theme: AppThemeMode = .system,
        quotaPollingEnabled: Bool = true,
        quotaPollingIntervalMinutes: Int = 10,
        startupRefresh: Bool = true,
        refreshConcurrency: Int = 12,
        defaultStrategy: SwitchStrategy = .maxQuota,
        defaultPoolPreference: ModelPoolPreference = .balanced,
        lowQuotaAlertEnabled: Bool = true,
        notchAlertEnabled: Bool = true,
        autoSwitchOnDepleted: Bool = false,
        autoSwitchThresholdPercent: Int = 2,
        lowQuotaAutoSwitchDelaySeconds: Int = 8,
        menuBarEnabled: Bool = true,
        menuBarIconStyle: MenuBarIconStyle = .dualBars,
        quotaDisplayWindow: QuotaDisplayWindow = .fiveHour,
        forceRestartOnSwitch: Bool = false,
        maskAccountInfo: Bool = false,
        customPaths: CustomHostPaths = CustomHostPaths()
    ) {
        self.theme = theme
        self.quotaPollingEnabled = quotaPollingEnabled
        self.quotaPollingIntervalMinutes = max(1, min(quotaPollingIntervalMinutes, 120))
        self.startupRefresh = startupRefresh
        self.refreshConcurrency = max(1, min(refreshConcurrency, 20))
        self.defaultStrategy = defaultStrategy
        self.defaultPoolPreference = defaultPoolPreference
        self.lowQuotaAlertEnabled = lowQuotaAlertEnabled
        self.notchAlertEnabled = notchAlertEnabled
        self.autoSwitchOnDepleted = autoSwitchOnDepleted
        self.autoSwitchThresholdPercent = max(1, min(autoSwitchThresholdPercent, 50))
        self.lowQuotaAutoSwitchDelaySeconds = max(3, min(lowQuotaAutoSwitchDelaySeconds, 60))
        self.menuBarEnabled = menuBarEnabled
        self.menuBarIconStyle = menuBarIconStyle
        self.quotaDisplayWindow = quotaDisplayWindow
        self.forceRestartOnSwitch = forceRestartOnSwitch
        self.maskAccountInfo = maskAccountInfo
        self.customPaths = customPaths
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let theme = try c.decodeIfPresent(AppThemeMode.self, forKey: .theme) ?? .system
        let quotaPollingEnabled = try c.decodeIfPresent(Bool.self, forKey: .quotaPollingEnabled) ?? true
        let quotaPollingIntervalMinutes = try c.decodeIfPresent(Int.self, forKey: .quotaPollingIntervalMinutes) ?? 10
        let startupRefresh = try c.decodeIfPresent(Bool.self, forKey: .startupRefresh) ?? true
        let refreshConcurrency = try c.decodeIfPresent(Int.self, forKey: .refreshConcurrency) ?? 12
        let defaultStrategy = try c.decodeIfPresent(SwitchStrategy.self, forKey: .defaultStrategy) ?? .maxQuota
        let defaultPoolPreference = try c.decodeIfPresent(ModelPoolPreference.self, forKey: .defaultPoolPreference) ?? .balanced
        let lowQuotaAlertEnabled = try c.decodeIfPresent(Bool.self, forKey: .lowQuotaAlertEnabled) ?? true
        let notchAlertEnabled = try c.decodeIfPresent(Bool.self, forKey: .notchAlertEnabled) ?? true
        let autoSwitchOnDepleted = try c.decodeIfPresent(Bool.self, forKey: .autoSwitchOnDepleted) ?? false
        let autoSwitchThresholdPercent = try c.decodeIfPresent(Int.self, forKey: .autoSwitchThresholdPercent) ?? 2
        let lowQuotaAutoSwitchDelaySeconds = try c.decodeIfPresent(Int.self, forKey: .lowQuotaAutoSwitchDelaySeconds) ?? 8
        let menuBarEnabled = try c.decodeIfPresent(Bool.self, forKey: .menuBarEnabled) ?? true
        let menuBarIconStyle = try c.decodeIfPresent(MenuBarIconStyle.self, forKey: .menuBarIconStyle) ?? .dualBars
        let quotaDisplayWindow = try c.decodeIfPresent(QuotaDisplayWindow.self, forKey: .quotaDisplayWindow) ?? .fiveHour
        let forceRestartOnSwitch = try c.decodeIfPresent(Bool.self, forKey: .forceRestartOnSwitch) ?? false
        let maskAccountInfo = try c.decodeIfPresent(Bool.self, forKey: .maskAccountInfo) ?? false
        let customPaths = try c.decodeIfPresent(CustomHostPaths.self, forKey: .customPaths) ?? CustomHostPaths()

        self.init(
            theme: theme,
            quotaPollingEnabled: quotaPollingEnabled,
            quotaPollingIntervalMinutes: quotaPollingIntervalMinutes,
            startupRefresh: startupRefresh,
            refreshConcurrency: refreshConcurrency,
            defaultStrategy: defaultStrategy,
            defaultPoolPreference: defaultPoolPreference,
            lowQuotaAlertEnabled: lowQuotaAlertEnabled,
            notchAlertEnabled: notchAlertEnabled,
            autoSwitchOnDepleted: autoSwitchOnDepleted,
            autoSwitchThresholdPercent: autoSwitchThresholdPercent,
            lowQuotaAutoSwitchDelaySeconds: lowQuotaAutoSwitchDelaySeconds,
            menuBarEnabled: menuBarEnabled,
            menuBarIconStyle: menuBarIconStyle,
            quotaDisplayWindow: quotaDisplayWindow,
            forceRestartOnSwitch: forceRestartOnSwitch,
            maskAccountInfo: maskAccountInfo,
            customPaths: customPaths
        )
    }
}
