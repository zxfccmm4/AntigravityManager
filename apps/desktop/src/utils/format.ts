import type {
  Account,
  AccountSortOrder,
  IndividualHost,
  ModelPoolPreference,
  QuotaBucket,
  QuotaDisplayWindow,
  QuotaSummary,
  SubscriptionTier,
  TargetHost,
} from "../types";

export const INDIVIDUAL_HOSTS: IndividualHost[] = ["app", "ide", "plugin", "agy"];

export const HOST_LABELS: Record<TargetHost, { short: string; full: string }> = {
  app: { short: "App", full: "Antigravity App" },
  ide: { short: "IDE", full: "Antigravity IDE" },
  plugin: { short: "ACP", full: "VS Code / Cursor ACP" },
  agy: { short: "CLI", full: "Antigravity CLI (agy)" },
  all: { short: "全部", full: "全部 4 宿主" },
};

export const STRATEGY_LABELS = {
  "max-quota": "剩余配额最高",
  "expiring-soon": "临近重置优先",
  "tier-first": "订阅等级优先",
  "least-used": "均衡轮换 (LRU)",
  priority: "自定义优先级",
  random: "随机均衡",
} as const;

export const POOL_LABELS: Record<ModelPoolPreference, string> = {
  balanced: "综合均衡",
  claude: "Claude 优先",
  gemini: "Gemini 优先",
};

export const WINDOW_LABELS: Record<QuotaDisplayWindow, { name: string; tag: string }> = {
  "5h": { name: "5h 窗口", tag: "5h" },
  "7d": { name: "7d 窗口", tag: "7d" },
  bottleneck: { name: "最低值", tag: "最低" },
};

// MARK: - Privacy Masking (1:1 parity with Rust AccountPrivacyMask)

function maskLocalSegment(local: string): string {
  const chars = Array.from(local);
  if (chars.length === 0) return "•••";
  if (chars.length === 1) return "•";
  if (chars.length === 2) return `${chars[0]}••`;
  if (chars.length <= 4) return `${chars[0]}•••${chars[chars.length - 1]}`;
  return `${chars[0]}${chars[1]}•••${chars[chars.length - 1]}`;
}

function maskDomainSegment(domain: string): string {
  const segments = domain.split(".").filter(Boolean);
  if (segments.length < 2) return "•••";
  const first = Array.from(segments[0]);
  const tld = segments[segments.length - 1];
  const host = first.length <= 1 ? "•" : `${first[0]}•••`;
  return `${host}.${tld}`;
}

export function maskEmail(email: string, masked: boolean): string {
  if (!masked) return email;
  const trimmed = email.trim();
  if (!trimmed) return "";
  const at = trimmed.indexOf("@");
  if (at === -1) return maskLocalSegment(trimmed);
  return `${maskLocalSegment(trimmed.slice(0, at))}@${maskDomainSegment(trimmed.slice(at + 1))}`;
}

export function compactMenuBarEmail(email: string, masked: boolean): string {
  const trimmed = email.trim();
  if (!trimmed) return "";
  const lower = trimmed.toLowerCase();
  const compact = lower.endsWith("@gmail.com")
    ? trimmed.slice(0, -"@gmail.com".length) || trimmed
    : trimmed;
  return maskEmail(compact, masked);
}

export function maskDisplayTitle(account: Account, masked: boolean): string {
  const rawTitle = account.name?.trim() || account.email.split("@")[0] || account.email;
  if (!masked) return rawTitle;
  const chars = Array.from(rawTitle.trim());
  if (chars.length === 0) return "";
  if (chars.length === 1) return "•";
  if (chars.length === 2) return `${chars[0]}•`;
  return `${chars[0]}•••`;
}

export function maskIdentifier(id: string, masked: boolean): string {
  if (!masked) return id;
  const chars = Array.from(id.trim());
  if (chars.length <= 8) return "••••••••";
  return `${chars.slice(0, 4).join("")}••••${chars.slice(-4).join("")}`;
}

// MARK: - Quota Helpers

function isFiveHourBucket(b: QuotaBucket): boolean {
  const w = b.window.toLowerCase();
  const id = b.bucket_id.toLowerCase();
  const d = (b.display_name ?? "").toLowerCase();
  return (
    w === "5h" ||
    w === "five_hour" ||
    w === "5_hour" ||
    w.includes("5h") ||
    id.endsWith("-5h") ||
    id.includes("five_hour") ||
    d.includes("five hour") ||
    d.includes("5-hour")
  );
}

function isWeeklyBucket(b: QuotaBucket): boolean {
  const w = b.window.toLowerCase();
  const id = b.bucket_id.toLowerCase();
  const d = (b.display_name ?? "").toLowerCase();
  return (
    w === "weekly" ||
    w === "7d" ||
    w === "seven_day" ||
    w.includes("week") ||
    id.endsWith("-weekly") ||
    id.endsWith("-7d") ||
    d.includes("weekly")
  );
}

export interface DualWindowReading {
  fiveHour?: number;
  fiveHourReset?: string;
  weekly?: number;
  weeklyReset?: string;
}

export function getPoolReading(
  quota: QuotaSummary | null | undefined,
  pool: "gemini" | "claude",
): DualWindowReading {
  if (!quota) return {};
  if (quota.quota_groups) {
    for (const g of quota.quota_groups) {
      const name = g.display_name.toLowerCase();
      const desc = (g.description ?? "").toLowerCase();
      const ids = g.buckets.map((b) => b.bucket_id.toLowerCase());
      const isClaude =
        name.includes("claude") ||
        desc.includes("claude") ||
        name.includes("3p") ||
        desc.includes("3p") ||
        ids.some((i) => i.includes("claude") || i.includes("3p"));
      const isGemini =
        (name.includes("gemini") ||
          desc.includes("gemini") ||
          ids.some((i) => i.includes("gemini"))) &&
        !name.includes("argon");

      if ((pool === "claude" && isClaude) || (pool === "gemini" && isGemini)) {
        const b5 = g.buckets.find(isFiveHourBucket);
        const bw = g.buckets.find(isWeeklyBucket);
        if (b5 || bw) {
          return {
            fiveHour: b5 ? Math.min(Math.max(b5.remaining_fraction * 100, 0), 100) : undefined,
            fiveHourReset: b5?.reset_time || undefined,
            weekly: bw ? Math.min(Math.max(bw.remaining_fraction * 100, 0), 100) : undefined,
            weeklyReset: bw?.reset_time || undefined,
          };
        }
      }
    }
  }
  const fallback = pool === "claude" ? quota.claude_percentage : quota.gemini_percentage;
  return { fiveHour: fallback ?? undefined };
}

export function getPoolPercent(
  quota: QuotaSummary | null | undefined,
  pool: "gemini" | "claude",
  window: QuotaDisplayWindow,
): number | undefined {
  const r = getPoolReading(quota, pool);
  if (window === "5h") return r.fiveHour ?? r.weekly;
  if (window === "7d") return r.weekly ?? r.fiveHour;
  if (r.fiveHour != null && r.weekly != null) return Math.min(r.fiveHour, r.weekly);
  return r.fiveHour ?? r.weekly;
}

export interface ModelQuotaBreakdownItem {
  key: string;
  label: string;
  percentage: number;
  reset_time?: string | null;
  isClaude: boolean;
}

export interface ModelQuotaBreakdown {
  primary: ModelQuotaBreakdownItem[];
  secondary: ModelQuotaBreakdownItem[];
}

function stripModelTierSuffix(label: string): string {
  return label.replace(/\s*\((?:xhigh|high|medium|low)\)\s*$/i, "").trim();
}

function extractGroupModelOrder(quota: QuotaSummary): string[] {
  const seen = new Set<string>();
  const ordered: string[] = [];
  for (const group of quota.quota_groups ?? []) {
    const desc = group.description?.trim();
    if (!desc) continue;
    const match = desc.match(/(?:models\s+within\s+this\s+group|models)\s*:\s*(.+)$/i);
    if (!match) continue;
    for (const part of match[1].split(",")) {
      const normalized = stripModelTierSuffix(part.trim()).toLowerCase();
      if (normalized && !seen.has(normalized)) {
        seen.add(normalized);
        ordered.push(normalized);
      }
    }
  }
  return ordered;
}

function isLegacyOrAuxiliaryModelLabel(label: string): boolean {
  const lower = label.toLowerCase();
  return (
    /(?:^|\b)(?:gemini\s+)?(?:2\.\d|3(?:\.\d+)?)\b/.test(lower) ||
    lower.includes("flash lite") ||
    lower.includes("flash image") ||
    lower.includes("nano banana") ||
    lower.includes("(orchestrator)")
  );
}

/**
 * Normalizes raw `fetchAvailableModels` rows into deduplicated model families,
 * prioritizing active models declared in `quota_groups` over legacy aliases.
 */
export function buildModelQuotaBreakdown(
  quota: QuotaSummary | null | undefined,
): ModelQuotaBreakdown {
  if (!quota?.models?.length) {
    return { primary: [], secondary: [] };
  }

  const grouped = new Map<string, ModelQuotaBreakdownItem>();
  for (const m of quota.models) {
    const lowerId = m.name.toLowerCase();
    const rawDisplay = m.display_name?.trim() ?? "";
    if (lowerId.startsWith("tab_") || lowerId.endsWith("-disabled")) continue;
    if (!rawDisplay && (lowerId.includes("-tiered") || lowerId.endsWith("-sonar"))) continue;

    const label = stripModelTierSuffix(rawDisplay || m.name);
    const key = label.toLowerCase();
    const isClaude = lowerId.includes("claude") || lowerId.includes("gpt");
    const existing = grouped.get(key);

    if (!existing) {
      grouped.set(key, {
        key,
        label,
        percentage: m.percentage,
        reset_time: m.reset_time,
        isClaude,
      });
      continue;
    }

    existing.isClaude = existing.isClaude || isClaude;
    if (m.percentage < existing.percentage) {
      existing.percentage = m.percentage;
      if (m.reset_time) existing.reset_time = m.reset_time;
    } else if (!existing.reset_time && m.reset_time) {
      existing.reset_time = m.reset_time;
    } else if (m.percentage === existing.percentage && m.reset_time && existing.reset_time) {
      const candidateMs = Date.parse(m.reset_time);
      const currentMs = Date.parse(existing.reset_time);
      if (!Number.isNaN(candidateMs) && !Number.isNaN(currentMs) && candidateMs < currentMs) {
        existing.reset_time = m.reset_time;
      }
    }
  }

  const allItems = [...grouped.values()];
  if (allItems.length === 0) {
    return { primary: [], secondary: [] };
  }

  const compareFallback = (a: ModelQuotaBreakdownItem, b: ModelQuotaBreakdownItem) => {
    const aLegacy = isLegacyOrAuxiliaryModelLabel(a.label) ? 1 : 0;
    const bLegacy = isLegacyOrAuxiliaryModelLabel(b.label) ? 1 : 0;
    if (aLegacy !== bLegacy) return aLegacy - bLegacy;
    if (a.isClaude !== b.isClaude) return a.isClaude ? 1 : -1;
    return a.label.localeCompare(b.label);
  };

  const groupOrder = extractGroupModelOrder(quota);
  let primary: ModelQuotaBreakdownItem[] = [];
  let secondary: ModelQuotaBreakdownItem[] = [];

  if (groupOrder.length > 0) {
    const rank = new Map(groupOrder.map((k, idx) => [k, idx]));
    for (const item of allItems) {
      if (rank.has(item.key)) {
        primary.push(item);
      } else {
        secondary.push(item);
      }
    }
    primary.sort((a, b) => (rank.get(a.key) ?? 0) - (rank.get(b.key) ?? 0));
    secondary.sort(compareFallback);
  } else {
    for (const item of allItems) {
      if (isLegacyOrAuxiliaryModelLabel(item.label)) {
        secondary.push(item);
      } else {
        primary.push(item);
      }
    }
    primary.sort(compareFallback);
    secondary.sort(compareFallback);
  }

  if (primary.length === 0) {
    primary = secondary;
    secondary = [];
  }

  return { primary, secondary };
}

export function getAccountTier(account: Account): SubscriptionTier {
  const raw = (account.quota?.subscription_tier ?? account.quota?.raw_tier ?? "").toUpperCase();
  if (raw.includes("ULTRA") || raw.includes("HELIUM")) return "ULTRA";
  if (raw.includes("ENTERPRISE") || raw.includes("PAYGO")) return "ENTERPRISE";
  if (raw.includes("PRO") || raw.includes("PREMIUM") || raw.includes("STANDARD")) return "PRO";
  return "FREE";
}

export function isAccountRestricted(account: Account): boolean {
  return (
    account.disabled ||
    account.banned ||
    account.validation_blocked ||
    account.quota?.is_forbidden === true
  );
}

export function getRestrictionBadge(account: Account): string | null {
  if (account.banned) return "已封禁";
  if (account.validation_blocked) return "需验证";
  if (account.quota?.is_forbidden) return "拒绝访问";
  if (account.disabled) return "已禁用";
  return null;
}

export function effectiveAccountScore(account: Account, pref: ModelPoolPreference): number {
  const g = getPoolPercent(account.quota, "gemini", "bottleneck");
  const c = getPoolPercent(account.quota, "claude", "bottleneck");
  if (pref === "claude") return c ?? g ?? 0;
  if (pref === "gemini") return g ?? c ?? 0;
  if (g != null && c != null) return (g + c) / 2;
  return g ?? c ?? 0;
}

export function sortAccounts(
  accounts: Account[],
  order: AccountSortOrder,
  pref: ModelPoolPreference,
): Account[] {
  return [...accounts].sort((a, b) => {
    let diff = 0;
    switch (order) {
      case "quota-desc":
        diff = effectiveAccountScore(b, pref) - effectiveAccountScore(a, pref);
        break;
      case "quota-asc":
        diff = effectiveAccountScore(a, pref) - effectiveAccountScore(b, pref);
        break;
      case "priority-desc":
        diff = b.priority - a.priority;
        break;
      case "last-used-asc":
        diff = a.last_used - b.last_used;
        break;
      case "last-used-desc":
        diff = b.last_used - a.last_used;
        break;
      case "created-desc":
        diff = b.created_at - a.created_at;
        break;
      case "email-asc":
        diff = a.email.toLowerCase().localeCompare(b.email.toLowerCase());
        break;
    }
    return diff !== 0 ? diff : a.email.toLowerCase().localeCompare(b.email.toLowerCase());
  });
}

// MARK: - Human Formatters

export function formatQuotaPercent(val?: number | null): string {
  if (val == null || Number.isNaN(val)) return "—";
  if (val >= 99.95) return "100%";
  if (val <= 0.05) return "0%";
  if (val < 10 && Math.abs(val - Math.round(val)) >= 0.05) {
    return `${val.toFixed(1)}%`;
  }
  return `${Math.round(val)}%`;
}

export function formatCompactNumber(n: number): string {
  if (n >= 1_000_000_000) return `${(n / 1_000_000_000).toFixed(2)}B`;
  if (n >= 1_000_000) return `${(n / 1_000_000).toFixed(2)}M`;
  if (n >= 10_000) return `${(n / 1_000).toFixed(1)}K`;
  if (n >= 1_000) return `${(n / 1_000).toFixed(2)}K`;
  return String(Math.round(n));
}

export function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
}

export function formatResetCountdown(iso?: string | null): string {
  if (!iso) return "";
  const ms = Date.parse(iso) - Date.now();
  if (Number.isNaN(ms)) return "";
  if (ms <= 0) return "即将重置";
  const mins = Math.floor(ms / 60_000);
  const days = Math.floor(mins / 1440);
  const hours = Math.floor((mins % 1440) / 60);
  const remMins = mins % 60;
  if (days > 0) return `${days}d ${hours}h`;
  if (hours > 0) return `${hours}h ${remMins}m`;
  return `${Math.max(1, remMins)}m`;
}

export function formatRelativeTimestamp(tsSeconds?: number | null): string {
  if (!tsSeconds) return "从未";
  const diff = Math.floor(Date.now() / 1000) - tsSeconds;
  if (diff < 60) return "刚刚";
  if (diff < 3600) return `${Math.floor(diff / 60)} 分钟前`;
  if (diff < 86400) return `${Math.floor(diff / 3600)} 小时前`;
  return `${Math.floor(diff / 86400)} 天前`;
}
