import { type CSSProperties, useEffect, useMemo, useState } from "react";
import { open as openDialog, save as saveDialog } from "@tauri-apps/plugin-dialog";
import {
  Ban,
  ChevronDown,
  ChevronUp,
  Cpu,
  Download,
  Eye,
  EyeOff,
  LayoutGrid,
  List,
  LockOpen,
  PauseCircle,
  PlayCircle,
  Plus,
  RefreshCw,
  RotateCcw,
  Search,
  ShieldAlert,
  ShieldCheck,
  Trash2,
  Upload,
  X,
} from "lucide-react";
import { api } from "../api";
import {
  BrandMark,
  DualPoolTrack,
  HostAvatar,
  HostRelayButton,
  TierBadge,
} from "../components/QuotaWidgets";
import type {
  Account,
  AccountSortOrder,
  AppSnapshot,
  DeviceProfileSnapshot,
  IndividualHost,
} from "../types";
import {
  buildModelQuotaBreakdown,
  formatQuotaPercent,
  formatRelativeTimestamp,
  formatResetCountdown,
  getAccountTier,
  getRestrictionBadge,
  HOST_LABELS,
  INDIVIDUAL_HOSTS,
  isAccountRestricted,
  maskDisplayTitle,
  maskEmail,
  maskIdentifier,
  sortAccounts,
} from "../utils/format";

type FilterKind = "all" | "healthy" | "restricted" | "ultra" | "pro";

export function AccountsView({
  snap,
  selectedAccountId,
  onSelectAccount,
  onOpenAddAccount,
}: {
  snap: AppSnapshot;
  selectedAccountId: string | null;
  onSelectAccount: (id: string | null) => void;
  onOpenAddAccount: () => void;
}) {
  const [search, setSearch] = useState("");
  const [filter, setFilter] = useState<FilterKind>("all");
  const [sortOrder, setSortOrder] = useState<AccountSortOrder>("quota-desc");
  const [viewMode, setViewMode] = useState<"table" | "grid">("table");
  const [revealInInspector, setRevealInInspector] = useState(false);
  const [showAllModels, setShowAllModels] = useState(false);
  const [confirmDeleteId, setConfirmDeleteId] = useState<string | null>(null);

  const [editPriority, setEditPriority] = useState(50);
  const [editTags, setEditTags] = useState("");
  const [deviceHistory, setDeviceHistory] = useState<DeviceProfileSnapshot[]>([]);

  const masked = snap.config.mask_account_info;
  const winMode = snap.config.quota_display_window;

  const selectedAccount = useMemo(
    () => snap.accounts.find((a) => a.id === selectedAccountId) ?? null,
    [snap.accounts, selectedAccountId],
  );

  const modelBreakdown = useMemo(
    () => buildModelQuotaBreakdown(selectedAccount?.quota),
    [selectedAccount?.quota],
  );

  useEffect(() => {
    setRevealInInspector(false);
    setShowAllModels(false);
    setConfirmDeleteId(null);
    if (!selectedAccount) {
      setDeviceHistory([]);
      return;
    }
    setEditPriority(selectedAccount.priority);
    setEditTags(selectedAccount.tags.join(", "));
    api
      .loadDeviceHistory(selectedAccount.id)
      .then(setDeviceHistory)
      .catch(() => setDeviceHistory([]));
  }, [selectedAccount?.id, selectedAccount?.priority, selectedAccount?.tags.join(",")]);

  const installedHosts = useMemo(() => {
    const map: Record<IndividualHost, boolean> = {
      app: false,
      ide: false,
      plugin: false,
      agy: false,
    };
    for (const h of snap.hostStatuses) {
      if (h.host !== "all") map[h.host] = h.installed;
    }
    return map;
  }, [snap.hostStatuses]);

  const activeHostsByAccount = useMemo(() => {
    const map = new Map<string, Set<IndividualHost>>();
    for (const h of snap.hostStatuses) {
      if (h.host === "all") continue;
      const matched =
        h.matched_account_id ??
        snap.accounts.find(
          (a) => h.active_email && a.email.toLowerCase() === h.active_email.toLowerCase(),
        )?.id;
      if (matched) {
        if (!map.has(matched)) map.set(matched, new Set());
        map.get(matched)!.add(h.host);
      }
    }
    return map;
  }, [snap.accounts, snap.hostStatuses]);

  const filteredAccounts = useMemo(() => {
    const q = search.trim().toLowerCase();
    const list = snap.accounts.filter((acc) => {
      if (filter === "healthy" && isAccountRestricted(acc)) return false;
      if (filter === "restricted" && !isAccountRestricted(acc)) return false;
      if (filter === "ultra" && getAccountTier(acc) !== "ULTRA") return false;
      if (filter === "pro" && getAccountTier(acc) !== "PRO") return false;
      if (q) {
        const hay = [acc.email, acc.name ?? "", ...acc.tags, getAccountTier(acc)]
          .join(" ")
          .toLowerCase();
        if (!hay.includes(q)) return false;
      }
      return true;
    });
    return sortAccounts(list, sortOrder, snap.config.default_pool_preference);
  }, [snap.accounts, filter, search, sortOrder, snap.config.default_pool_preference]);

  const handleSaveInspectorMeta = async (acc: Account) => {
    const tags = editTags
      .split(/[,，]/)
      .map((t) => t.trim())
      .filter(Boolean);
    await api.updateAccount({
      ...acc,
      priority: Math.min(Math.max(Number(editPriority) || 50, 1), 100),
      tags,
    });
  };

  const handleExportBackup = async () => {
    const path = await saveDialog({
      defaultPath: "antigravity-accounts-backup.json",
      filters: [{ name: "JSON", extensions: ["json"] }],
    });
    if (path) {
      await api.exportBackupToFile(path);
    }
  };

  const handleImportBackup = async () => {
    const selected = await openDialog({
      multiple: false,
      filters: [{ name: "JSON", extensions: ["json"] }],
    });
    if (typeof selected === "string") {
      await api.importBackupFromFile(selected, true);
    }
  };

  const inspectorMasked = masked && !revealInInspector;

  if (snap.accounts.length === 0) {
    return (
      <div className="animate-fade-up flex h-full flex-col items-center justify-center py-12 text-center">
        <BrandMark size={44} />
        <h2 className="mt-4 text-[15px] font-semibold">账号库为空</h2>
        <p className="mt-1 text-[13px] text-[var(--text-secondary)]">
          添加 Google 账号或导入现有 JSON 备份以开始管理。
        </p>
        <div className="mt-4 flex items-center gap-2">
          <button
            type="button"
            onClick={onOpenAddAccount}
            className="btn-primary inline-flex items-center gap-1.5 rounded-[9px] px-4 py-2 text-[12.5px] font-semibold"
          >
            <Plus className="h-4 w-4" />
            <span>添加 Google 账号</span>
          </button>
          <button
            type="button"
            onClick={handleImportBackup}
            className="btn-secondary inline-flex items-center gap-1.5 rounded-[9px] px-3.5 py-2 text-[12.5px] font-medium"
          >
            <Upload className="h-3.5 w-3.5" />
            <span>导入 JSON 备份</span>
          </button>
        </div>
      </div>
    );
  }

  return (
    <div className="animate-fade-up flex min-h-0 flex-1 gap-4">
      {/* Main List / Grid Column */}
      <div className="flex min-w-0 flex-1 flex-col gap-3">
        {/* Unified Apple macOS single-row toolbar (consistent 30px height + 8px control geometry) */}
        <div className="flex flex-nowrap items-center justify-between gap-2">
          <div className="flex min-w-0 items-center gap-2">
            <div className="apple-segmented flex h-[32px] shrink-0 items-center rounded-[8px] text-[11.5px] font-medium">
              {(
                [
                  ["all", `全部 ${snap.accounts.length}`],
                  ["healthy", "健康"],
                  ["ultra", "ULTRA"],
                  ["pro", "PRO"],
                  ["restricted", "受限"],
                ] as const
              ).map(([k, lbl]) => (
                <button
                  key={k}
                  type="button"
                  onClick={() => setFilter(k)}
                  className={`h-full rounded-[6px] px-2.5 whitespace-nowrap transition ${
                    filter === k
                      ? "apple-segmented-active font-semibold"
                      : "text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
                  }`}
                >
                  {lbl}
                </button>
              ))}
            </div>

            <div className={`relative min-w-[110px] ${selectedAccount ? "w-[136px]" : "w-[188px]"}`}>
              <Search className="pointer-events-none absolute left-2.5 top-1/2 h-3.5 w-3.5 -translate-y-1/2 text-[var(--text-muted)]" />
              <input
                type="text"
                aria-label="搜索邮箱"
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                placeholder="搜索邮箱…"
                className={`h-[32px] w-full rounded-[8px] border border-[var(--border-hairline)] bg-[var(--bg-surface)] pl-8 text-[12px] text-[var(--text-primary)] placeholder:text-[var(--text-muted)] shadow-[inset_0_1px_1.5px_rgba(0,0,0,0.04)] outline-none transition focus:border-[var(--apple-accent)] focus:ring-2 focus:ring-[var(--apple-accent)]/20 ${
                  search ? "pr-7" : "pr-2.5"
                }`}
              />
              {search && (
                <button
                  type="button"
                  aria-label="清空搜索"
                  onClick={() => setSearch("")}
                  className="absolute right-1.5 top-1/2 flex h-5 w-5 -translate-y-1/2 cursor-pointer items-center justify-center rounded-full text-[var(--text-muted)] transition hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)]"
                >
                  <X className="h-3 w-3" />
                </button>
              )}
            </div>
          </div>

          <div className="flex shrink-0 items-center gap-1.5">
            <select
              aria-label="排序方式"
              value={sortOrder}
              onChange={(e) => setSortOrder(e.target.value as AccountSortOrder)}
              className="btn-secondary select-precision h-[32px] rounded-[8px] px-2.5 text-[12px] font-medium outline-none"
            >
              <option value="quota-desc">配额从高到低</option>
              <option value="quota-asc">配额从低到高</option>
              <option value="priority-desc">优先级优先</option>
              <option value="last-used-asc">最久未使用</option>
              <option value="last-used-desc">最近使用</option>
              <option value="created-desc">最新添加</option>
              <option value="email-asc">邮箱 A–Z</option>
            </select>

            <div className="apple-segmented flex h-[32px] items-center rounded-[8px]">
              <button
                type="button"
                aria-label="列表视图"
                onClick={() => setViewMode("table")}
                className={`flex h-full items-center justify-center rounded-[6px] px-2 transition ${
                  viewMode === "table"
                    ? "apple-segmented-active"
                    : "text-[var(--text-muted)]"
                }`}
              >
                <List className="h-3.5 w-3.5" />
              </button>
              <button
                type="button"
                aria-label="网格视图"
                onClick={() => setViewMode("grid")}
                className={`flex h-full items-center justify-center rounded-[6px] px-2 transition ${
                  viewMode === "grid"
                    ? "apple-segmented-active"
                    : "text-[var(--text-muted)]"
                }`}
              >
                <LayoutGrid className="h-3.5 w-3.5" />
              </button>
            </div>

            <button
              type="button"
              disabled={snap.isProbingAllBans || snap.isRefreshingAll}
              onClick={() => api.probeAllBans()}
              title="对全部账号执行数据面封禁探针"
              className="btn-secondary inline-flex h-[32px] items-center gap-1.5 rounded-[8px] px-2.5 text-[12px] font-medium disabled:opacity-45"
            >
              <ShieldCheck className="h-3.5 w-3.5 text-[#34c759]" />
              <span className="hidden xl:inline">
                {snap.isProbingAllBans ? "检测中…" : "封禁探针"}
              </span>
            </button>

            <button
              type="button"
              onClick={handleImportBackup}
              aria-label="导入备份"
              title="导入 JSON 备份"
              className="btn-secondary flex h-[32px] w-[32px] items-center justify-center rounded-[8px]"
            >
              <Upload className="h-3.5 w-3.5" />
            </button>
            <button
              type="button"
              onClick={handleExportBackup}
              aria-label="导出备份"
              title="导出 JSON 备份"
              className="btn-secondary flex h-[32px] w-[32px] items-center justify-center rounded-[8px]"
            >
              <Download className="h-3.5 w-3.5" />
            </button>
          </div>
        </div>

        {/* Content List / Grid */}
        <div className="thin-scrollbar min-h-0 flex-1 overflow-y-auto pr-0.5">
          {filteredAccounts.length === 0 ? (
            <div className="surface-card flex flex-col items-center justify-center rounded-[14px] py-14 text-center">
              <p className="text-[13.5px] font-medium text-[var(--text-primary)]">没有匹配的账号</p>
              <button
                type="button"
                onClick={() => {
                  setSearch("");
                  setFilter("all");
                }}
                className="btn-secondary mt-3 rounded-full px-3.5 py-1.5 text-[12px] font-medium"
              >
                重置筛选
              </button>
            </div>
          ) : viewMode === "table" ? (
            <div className="surface-card overflow-x-auto rounded-[14px]">
              {/* Apple Table Header */}
              <div
                className={`grid items-center border-b border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] py-2 text-[11.5px] font-semibold text-[var(--text-muted)] ${
                  selectedAccount
                    ? "grid-cols-[minmax(144px,1fr)_92px_92px_152px] gap-2 px-3.5"
                    : "grid-cols-[minmax(200px,1fr)_140px_140px_168px] gap-3 px-4"
                }`}
              >
                <span>账号 / 等级</span>
                <span>Gemini</span>
                <span>Claude</span>
                <span className="text-right">四宿主直切</span>
              </div>

              <div className="divide-y divide-[var(--border-hairline)]">
                {filteredAccounts.map((acc) => {
                  const restricted = isAccountRestricted(acc);
                  const badge = getRestrictionBadge(acc);
                  const activeHosts = activeHostsByAccount.get(acc.id);
                  const isSelected = acc.id === selectedAccountId;
                  const isRefreshing = snap.refreshingAccountIds.includes(acc.id);
                  const hasAnyBound = (activeHosts?.size ?? 0) > 0;

                  return (
                    <div
                      key={acc.id}
                      onClick={() => onSelectAccount(isSelected ? null : acc.id)}
                      className={`grid cursor-pointer items-center py-3 transition-colors ${
                        selectedAccount
                          ? "grid-cols-[minmax(144px,1fr)_92px_92px_152px] gap-2 px-3.5"
                          : "grid-cols-[minmax(200px,1fr)_140px_140px_168px] gap-3 px-4"
                      } ${
                        isSelected
                          ? "bg-[var(--bg-selected)]"
                          : "hover:bg-[var(--bg-hover)]"
                      }`}
                    >
                      <div className="flex min-w-0 items-center gap-2.5">
                        <span
                          className={`h-[7px] w-[7px] shrink-0 rounded-full ${
                            restricted
                              ? "bg-[#ff3b30]"
                              : hasAnyBound
                                ? "bg-[#34c759]"
                                : "bg-transparent"
                          }`}
                        />
                        <div className="min-w-0">
                          <div className="flex items-center gap-1.5">
                            <span className="truncate text-[13px] font-semibold text-[var(--text-primary)]">
                              {maskDisplayTitle(acc, masked)}
                            </span>
                            <TierBadge tier={getAccountTier(acc)} />
                            <span className="apple-numeric text-[11px] text-[var(--text-muted)]">
                              P{acc.priority}
                            </span>
                            {badge && (
                              <span
                                className="rounded-full bg-[#ff3b30]/12 px-1.5 py-[1px] text-[11px] font-semibold"
                                style={{ color: "var(--accent-danger)" }}
                              >
                                {badge}
                              </span>
                            )}
                          </div>
                          <div className="mt-0.5 truncate text-[12px] text-[var(--text-secondary)]">
                            {maskEmail(acc.email, masked)}
                          </div>
                        </div>
                      </div>

                      {restricted ? (
                        <div
                          title={acc.banned_reason || acc.disabled_reason || "受限不可切换"}
                          className="col-span-2 truncate text-[12px]"
                          style={{ color: "var(--accent-danger)" }}
                        >
                          {acc.banned_reason || acc.disabled_reason || "受限不可切换"}
                        </div>
                      ) : (
                        <>
                          <DualPoolTrack pool="gemini" quota={acc.quota} windowMode={winMode} />
                          <DualPoolTrack pool="claude" quota={acc.quota} windowMode={winMode} />
                        </>
                      )}

                      <div className="flex items-center justify-end gap-1">
                        {restricted ? (
                          <span className="inline-flex items-center gap-1 rounded-[6px] border border-[var(--border-hairline)] bg-[var(--bg-surface-subtle)] px-2 py-1 text-[11px] font-medium text-[var(--text-muted)]">
                            <Ban className="h-3 w-3" />
                            <span>已禁切</span>
                          </span>
                        ) : (
                          INDIVIDUAL_HOSTS.map((h) => (
                            <HostRelayButton
                              key={h}
                              host={h}
                              active={activeHosts?.has(h) ?? false}
                              installed={installedHosts[h]}
                              disabled={snap.switchingHost != null}
                              onClick={() => api.switchAccount(acc.id, h).catch(() => {})}
                            />
                          ))
                        )}
                        <button
                          type="button"
                          disabled={isRefreshing}
                          aria-label="刷新该账号配额"
                          onClick={(e) => {
                            e.stopPropagation();
                            api.refreshQuota(acc.id);
                          }}
                          className="ml-0.5 flex h-7 w-7 items-center justify-center rounded-[7px] text-[var(--text-muted)] hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)]"
                        >
                          <RefreshCw className={`h-3.5 w-3.5 ${isRefreshing ? "animate-spin" : ""}`} />
                        </button>
                      </div>
                    </div>
                  );
                })}
              </div>
            </div>
          ) : (
            <div className="grid grid-cols-1 gap-3 md:grid-cols-2 xl:grid-cols-3">
              {filteredAccounts.map((acc) => {
                const restricted = isAccountRestricted(acc);
                const badge = getRestrictionBadge(acc);
                const activeHosts = activeHostsByAccount.get(acc.id);
                const isSelected = acc.id === selectedAccountId;

                return (
                  <div
                    key={acc.id}
                    onClick={() => onSelectAccount(isSelected ? null : acc.id)}
                    className={`surface-card cursor-pointer rounded-[14px] p-4 transition ${
                      isSelected
                        ? "border-[var(--apple-accent)]/55 ring-2 ring-[var(--apple-accent)]/20"
                        : "hover:border-[var(--border-strong)]"
                    }`}
                  >
                    <div className="flex items-start justify-between gap-2">
                      <div className="min-w-0">
                        <div className="flex items-center gap-1.5">
                          <span className="truncate text-[13px] font-semibold">
                            {maskDisplayTitle(acc, masked)}
                          </span>
                          <TierBadge tier={getAccountTier(acc)} />
                        </div>
                        <div className="mt-0.5 truncate text-[12px] text-[var(--text-secondary)]">
                          {maskEmail(acc.email, masked)}
                        </div>
                      </div>
                      {badge && (
                        <span
                          className="shrink-0 rounded-[5px] bg-red-500/12 px-1.5 py-[1px] text-[11px] font-semibold"
                          style={{ color: "var(--accent-danger)" }}
                        >
                          {badge}
                        </span>
                      )}
                    </div>
                    <div className="mt-3.5 grid grid-cols-2 gap-3 border-t border-[var(--border-hairline)] pt-3">
                      <DualPoolTrack pool="gemini" quota={acc.quota} windowMode={winMode} />
                      <DualPoolTrack pool="claude" quota={acc.quota} windowMode={winMode} />
                    </div>
                    <div className="mt-3 flex items-center justify-between border-t border-[var(--border-hairline)] pt-2.5">
                      <div className="flex items-center gap-0.5">
                        {INDIVIDUAL_HOSTS.map((h) => (
                          <HostRelayButton
                            key={h}
                            host={h}
                            active={activeHosts?.has(h) ?? false}
                            installed={installedHosts[h]}
                            disabled={restricted || snap.switchingHost != null}
                            onClick={() => api.switchAccount(acc.id, h).catch(() => {})}
                          />
                        ))}
                      </div>
                      <span className="apple-numeric text-[11px] font-medium text-[var(--text-muted)]">
                        P{acc.priority}
                      </span>
                    </div>
                  </div>
                );
              })}
            </div>
          )}
        </div>
      </div>

      {/* On-demand Slide-in Right Account Inspector (macOS Inspector Sheet — intact bottom corners) */}
      {selectedAccount && (
        <aside className="surface-card animate-slide-right relative flex min-h-0 w-[316px] shrink-0 flex-col overflow-hidden rounded-[14px]">
          <div className="flex items-center justify-between border-b border-[var(--border-hairline)] px-4 py-3">
            <div className="min-w-0">
              <div className="flex items-center gap-1.5">
                <span className="truncate text-[13.5px] font-semibold">
                  {maskDisplayTitle(selectedAccount, inspectorMasked)}
                </span>
                <TierBadge tier={getAccountTier(selectedAccount)} />
              </div>
              <div className="truncate text-[12px] text-[var(--text-secondary)]">
                {maskEmail(selectedAccount.email, inspectorMasked)}
              </div>
            </div>
            <div className="flex items-center gap-1">
              {masked && (
                <button
                  type="button"
                  onClick={() => setRevealInInspector((v) => !v)}
                  aria-label="临时明文查看"
                  className="rounded-lg p-1.5 text-[var(--text-secondary)] hover:bg-[var(--bg-hover)]"
                >
                  {revealInInspector ? (
                    <EyeOff className="h-3.5 w-3.5" />
                  ) : (
                    <Eye className="h-3.5 w-3.5" />
                  )}
                </button>
              )}
              <button
                type="button"
                aria-label="关闭检查器"
                onClick={() => onSelectAccount(null)}
                className="rounded-lg p-1.5 text-[var(--text-muted)] hover:bg-[var(--bg-hover)]"
              >
                <X className="h-3.5 w-3.5" />
              </button>
            </div>
          </div>

          <div className="thin-scrollbar min-h-0 flex-1 space-y-3 overflow-y-auto p-3.5 pb-6 text-[12.5px]">
            {/* Unified macOS 9px Action Buttons */}
            <div className="grid grid-cols-2 gap-2">
              <button
                type="button"
                disabled={isAccountRestricted(selectedAccount) || snap.switchingHost != null}
                onClick={() => api.switchAccount(selectedAccount.id, "all").catch(() => {})}
                className="btn-primary rounded-[9px] py-1.5 font-semibold disabled:opacity-45"
              >
                切至全部宿主
              </button>
              <button
                type="button"
                onClick={() => api.refreshQuota(selectedAccount.id)}
                className="btn-secondary rounded-[9px] py-1.5 font-medium"
              >
                刷新配额
              </button>
              <button
                type="button"
                onClick={() => api.probeBan(selectedAccount.id)}
                className="btn-secondary inline-flex items-center justify-center gap-1 rounded-[9px] py-1.5 font-medium"
              >
                <ShieldCheck className="h-3.5 w-3.5 text-[#34c759]" />
                <span>数据面探针</span>
              </button>
              {isAccountRestricted(selectedAccount) ? (
                <button
                  type="button"
                  onClick={() => api.unblockAccount(selectedAccount.id)}
                  className="btn-secondary inline-flex items-center justify-center gap-1 rounded-[9px] py-1.5 font-medium"
                  style={{ color: "var(--accent-healthy)" }}
                >
                  <LockOpen className="h-3.5 w-3.5" />
                  <span>解除锁定</span>
                </button>
              ) : (
                <button
                  type="button"
                  onClick={() => api.setAccountDisabled(selectedAccount.id, true)}
                  className="btn-secondary inline-flex items-center justify-center gap-1 rounded-[9px] py-1.5 font-medium"
                >
                  <PauseCircle className="h-3.5 w-3.5" />
                  <span>手动禁用</span>
                </button>
              )}
            </div>

            {/* Four-host single-target switch row inside Inspector */}
            <div className="space-y-1.5 border-t border-[var(--border-hairline)] pt-3">
              <div className="flex items-center justify-between text-[11.5px]">
                <span className="font-semibold text-[var(--text-primary)]">单宿主绑定与直切</span>
                <span className="text-[var(--text-muted)]">点击即切换</span>
              </div>
              <div className="grid grid-cols-4 gap-1.5">
                {INDIVIDUAL_HOSTS.map((h) => {
                  const installed = installedHosts[h];
                  const isBound = activeHostsByAccount.get(selectedAccount.id)?.has(h) ?? false;
                  const blocked = !installed || isAccountRestricted(selectedAccount) || snap.switchingHost != null;
                  return (
                    <button
                      key={h}
                      type="button"
                      disabled={blocked}
                      onClick={() => api.switchAccount(selectedAccount.id, h).catch(() => {})}
                      title={
                        !installed
                          ? `${HOST_LABELS[h].short} 未安装`
                          : isBound
                            ? `${HOST_LABELS[h].short} 当前已绑定`
                            : `切至 ${HOST_LABELS[h].short}`
                      }
                      className={`flex flex-col items-center gap-1 rounded-[9px] border py-1.5 text-[11px] font-medium transition ${
                        isBound
                          ? "border-[#007aff]/35 bg-[#007aff]/10 text-[var(--apple-accent-text)] dark:border-[#0a84ff]/45 dark:bg-[#0a84ff]/16"
                          : !blocked
                            ? "border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] text-[var(--text-secondary)] hover:border-[var(--border-strong)] hover:text-[var(--text-primary)]"
                            : "cursor-not-allowed border-dashed border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] text-[var(--text-muted)]"
                      }`}
                    >
                      <HostAvatar host={h} size={15} dimmed={!installed} />
                      <span className="inline-flex items-center gap-1">
                        {isBound && <span className="h-1.5 w-1.5 rounded-full bg-[#34c759]" />}
                        <span>{HOST_LABELS[h].short}</span>
                      </span>
                    </button>
                  );
                })}
              </div>
            </div>

            {/* Restriction detail */}
            {isAccountRestricted(selectedAccount) && (
              <div
                className="rounded-[9px] border border-red-500/30 bg-red-500/[0.08] p-3 text-[12px]"
                style={{ color: "var(--accent-danger)" }}
              >
                <div className="flex items-center gap-1.5 font-semibold">
                  <ShieldAlert className="h-3.5 w-3.5" />
                  <span>受限原因</span>
                </div>
                <p className="mt-1 break-all">
                  {selectedAccount.banned_reason ||
                    selectedAccount.quota?.forbidden_reason ||
                    selectedAccount.disabled_reason ||
                    "账号受限或需验证"}
                </p>
                {(selectedAccount.validation_url || selectedAccount.ban_appeal_url) && (
                  <button
                    type="button"
                    onClick={() =>
                      api.openExternalUrl(
                        selectedAccount.validation_url || selectedAccount.ban_appeal_url || "",
                      )
                    }
                    className="mt-2 font-semibold underline"
                  >
                    打开验证 / 申诉链接
                  </button>
                )}
              </div>
            )}

            {/* Per-model quota breakdown */}
            <div className="space-y-2 border-t border-[var(--border-hairline)] pt-3.5">
              <div className="flex items-center justify-between">
                <span className="font-semibold">分模型配额明细</span>
                <span className="apple-numeric text-[11px] text-[var(--text-muted)]">
                  上次使用 {formatRelativeTimestamp(selectedAccount.last_used)}
                </span>
              </div>
              {modelBreakdown.primary.length ? (
                <div className="divide-y divide-[var(--border-hairline)] rounded-[9px] border border-[var(--border-hairline)]">
                  {(showAllModels
                    ? [...modelBreakdown.primary, ...modelBreakdown.secondary]
                    : modelBreakdown.primary
                  ).map((m) => (
                    <div key={m.key} className="px-2.5 py-1.5">
                      <div className="flex items-center justify-between gap-2 text-[12px]">
                        <span className="truncate font-medium">{m.label}</span>
                        <span className="apple-numeric font-semibold">
                          {formatQuotaPercent(m.percentage)}
                        </span>
                      </div>
                      <div className="mt-1 flex items-center gap-2">
                        <div className="h-[3.5px] flex-1 overflow-hidden rounded-full bg-slate-500/15">
                          <div
                            className="h-full rounded-full"
                            style={{
                              width: `${Math.min(Math.max(m.percentage, 0), 100)}%`,
                              backgroundColor:
                                m.percentage < 15
                                  ? "var(--accent-danger)"
                                  : m.percentage < 35
                                    ? "var(--accent-warning-bar)"
                                    : m.isClaude
                                      ? "var(--accent-claude-bar)"
                                      : "var(--accent-gemini-bar)",
                            }}
                          />
                        </div>
                        {m.reset_time && (
                          <span className="apple-numeric text-[11px] text-[var(--text-muted)]">
                            {formatResetCountdown(m.reset_time)}
                          </span>
                        )}
                      </div>
                    </div>
                  ))}
                  {modelBreakdown.secondary.length > 0 && (
                    <button
                      type="button"
                      onClick={() => setShowAllModels((v) => !v)}
                      className="flex w-full cursor-pointer items-center justify-center gap-1 px-2.5 py-1.5 text-[11px] font-medium text-[var(--text-muted)] transition hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)]"
                    >
                      <span>
                        {showAllModels
                          ? "收起兼容 / 辅助模型"
                          : `展开其余 ${modelBreakdown.secondary.length} 个兼容 / 辅助模型`}
                      </span>
                      {showAllModels ? (
                        <ChevronUp className="h-3 w-3" />
                      ) : (
                        <ChevronDown className="h-3 w-3" />
                      )}
                    </button>
                  )}
                </div>
              ) : (
                <div className="text-[12px] text-[var(--text-muted)]">暂无分模型数据</div>
              )}
            </div>

            {/* Priority & Tags */}
            <div className="space-y-2 border-t border-[var(--border-hairline)] pt-3">
              <div className="flex items-center justify-between">
                <span className="font-semibold">优先级与标签</span>
                <span className="apple-numeric min-w-[40px] rounded-[6px] border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-1.5 py-[1px] text-center text-[11.5px] font-semibold">
                  P{editPriority}
                </span>
              </div>
              <input
                type="range"
                aria-label="账号优先级"
                min={1}
                max={100}
                value={editPriority}
                onChange={(e) => setEditPriority(Number(e.target.value))}
                style={{ "--slider-pct": `${((editPriority - 1) / 99) * 100}%` } as CSSProperties}
                className="apple-slider w-full"
              />
              <input
                type="text"
                aria-label="账号标签"
                value={editTags}
                onChange={(e) => setEditTags(e.target.value)}
                placeholder="标签（逗号分隔）"
                className="w-full rounded-[9px] border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-2.5 py-1.5 text-[12px] text-[var(--text-primary)] placeholder:text-[var(--text-muted)] outline-none transition focus:border-[var(--apple-accent)] focus:ring-2 focus:ring-[var(--apple-accent)]/20"
              />
              <button
                type="button"
                onClick={() => handleSaveInspectorMeta(selectedAccount)}
                className="btn-secondary mt-1.5 w-full cursor-pointer rounded-[9px] py-1.5 text-[12px] font-medium"
              >
                保存更改
              </button>
            </div>

            {/* Device Fingerprint */}
            <div className="space-y-1.5 border-t border-[var(--border-hairline)] pt-3">
              <div className="flex items-center justify-between">
                <span className="inline-flex items-center gap-1.5 font-semibold">
                  <Cpu className="h-3.5 w-3.5 text-[var(--text-muted)]" />
                  <span>设备指纹隔离</span>
                </span>
                <button
                  type="button"
                  onClick={async () => {
                    const next = await api.generateAndBindDeviceProfile(
                      selectedAccount.id,
                      "Generated",
                    );
                    setDeviceHistory(next);
                  }}
                  className="cursor-pointer text-[12px] font-medium hover:underline"
                  style={{ color: "var(--accent-gemini)" }}
                >
                  生成新指纹
                </button>
              </div>
              {selectedAccount.device_profile ? (
                <div className="space-y-1 rounded-[9px] border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] p-2.5 text-[11px]">
                  <div className="flex items-center justify-between gap-2">
                    <span className="shrink-0 text-[var(--text-muted)]">Machine ID</span>
                    <span className="truncate font-mono text-[var(--text-secondary)]">
                      {maskIdentifier(selectedAccount.device_profile.machine_id, inspectorMasked)}
                    </span>
                  </div>
                  <div className="flex items-center justify-between gap-2">
                    <span className="shrink-0 text-[var(--text-muted)]">Device ID</span>
                    <span className="truncate font-mono text-[var(--text-secondary)]">
                      {maskIdentifier(selectedAccount.device_profile.dev_device_id, inspectorMasked)}
                    </span>
                  </div>
                </div>
              ) : (
                <div className="text-[12px] text-[var(--text-muted)]">尚未绑定独立指纹</div>
              )}
              {deviceHistory.slice(0, 3).map((snapItem) => (
                <div
                  key={snapItem.id}
                  className="flex items-center justify-between rounded-[7px] bg-[var(--bg-surface-subtle)] px-2.5 py-1.5 text-[11px]"
                >
                  <span className="truncate font-mono">
                    {snapItem.label} · {maskIdentifier(snapItem.profile.dev_device_id, inspectorMasked)}
                  </span>
                  <button
                    type="button"
                    onClick={async () => {
                      const next = await api.bindDeviceProfile(
                        selectedAccount.id,
                        snapItem.profile,
                        "Rollback",
                      );
                      setDeviceHistory(next);
                    }}
                    className="inline-flex items-center gap-0.5 font-medium hover:underline"
                    style={{ color: "var(--accent-gemini)" }}
                  >
                    <RotateCcw className="h-3 w-3" />
                    <span>回滚</span>
                  </button>
                </div>
              ))}
            </div>

            {/* Footer actions with inline 2-step delete guard */}
            <div className="flex items-center justify-between border-t border-[var(--border-hairline)] pt-3">
              {selectedAccount.disabled ? (
                <button
                  type="button"
                  onClick={() => api.setAccountDisabled(selectedAccount.id, false)}
                  className="inline-flex items-center gap-1 text-[12px] font-medium text-emerald-700 hover:underline dark:text-emerald-400"
                >
                  <PlayCircle className="h-3.5 w-3.5" />
                  <span>重新启用</span>
                </button>
              ) : (
                <span className="font-mono text-[11px] text-[var(--text-muted)]">
                  ID {maskIdentifier(selectedAccount.id, inspectorMasked)}
                </span>
              )}

              {confirmDeleteId === selectedAccount.id ? (
                <div className="flex items-center gap-2 text-[12px]">
                  <button
                    type="button"
                    onClick={() => setConfirmDeleteId(null)}
                    className="text-[var(--text-secondary)] hover:underline"
                  >
                    取消
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      api.deleteAccounts([selectedAccount.id]);
                      onSelectAccount(null);
                    }}
                    className="font-semibold hover:underline"
                    style={{ color: "var(--accent-danger)" }}
                  >
                    确认删除
                  </button>
                </div>
              ) : (
                <button
                  type="button"
                  onClick={() => setConfirmDeleteId(selectedAccount.id)}
                  className="inline-flex items-center gap-1 text-[12px] font-medium hover:underline"
                  style={{ color: "var(--accent-danger)" }}
                >
                  <Trash2 className="h-3.5 w-3.5" />
                  <span>删除</span>
                </button>
              )}
            </div>
          </div>
          <div
            className="pointer-events-none absolute inset-x-0 bottom-0 h-5 rounded-b-[14px]"
            style={{
              background:
                "linear-gradient(to bottom, transparent, var(--bg-surface))",
            }}
          />
        </aside>
      )}
    </div>
  );
}
