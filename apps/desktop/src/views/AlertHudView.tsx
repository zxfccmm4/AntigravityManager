import { AlertTriangle, X, Zap } from "lucide-react";
import { api } from "../api";
import type { AppSnapshot } from "../types";
import { compactMenuBarEmail, formatQuotaPercent } from "../utils/format";

export function AlertHudView({ snap }: { snap: AppSnapshot }) {
  const alert = snap.activeLowQuotaAlert;
  if (!alert) return null;

  const masked = snap.config.mask_account_info;
  const remaining = snap.lowQuotaCountdownRemaining;
  const totalDelay = Math.max(alert.auto_switch_delay_seconds, 1);
  const progress =
    remaining != null ? Math.min(Math.max((remaining / totalDelay) * 100, 0), 100) : 0;
  const isCritical = alert.breaches.some((b) => b.current_percent < 15);

  return (
    <div className="flex h-screen w-screen items-start justify-center p-2">
      <div className="animate-pop-down w-full overflow-hidden rounded-[18px] border border-white/16 bg-[#1c1c1e]/92 text-[#f5f5f7] shadow-[0_14px_34px_rgba(0,0,0,0.42),inset_0_0.5px_0_rgba(255,255,255,0.18)] backdrop-blur-2xl">
        <div className="px-4 pb-2.5 pt-3">
          {/* Top header row */}
          <div className="flex items-center justify-between gap-2">
            <div className="flex min-w-0 items-center gap-2">
              <span
                className={`flex h-6 w-6 shrink-0 items-center justify-center rounded-full ${
                  isCritical
                    ? "bg-[#ff453a]/22 text-[#ff6961]"
                    : "bg-[#ff9f0a]/22 text-[#ffb340]"
                }`}
              >
                <AlertTriangle className="h-3.5 w-3.5" />
              </span>
              <div className="flex min-w-0 items-center gap-1.5 text-[12.5px] font-semibold tracking-[-0.01em]">
                <span className="truncate">
                  5h 配额预警 · {compactMenuBarEmail(alert.account.email, masked)}
                </span>
                {alert.is_preview && (
                  <span className="shrink-0 rounded-full bg-white/14 px-2 py-[1px] text-[11px] font-medium text-[#d1d1d6]">
                    预览
                  </span>
                )}
              </div>
            </div>
            <div className="flex shrink-0 items-center gap-1.5">
              {remaining != null && (
                <span
                  className={`apple-numeric min-w-[32px] text-right text-[12px] font-semibold ${
                    isCritical ? "text-[#ff6961]" : "text-[#ffb340]"
                  }`}
                >
                  {remaining} 秒
                </span>
              )}
              <button
                type="button"
                aria-label="关闭预警"
                onClick={() => api.dismissLowQuotaAlert()}
                className="cursor-pointer rounded-full p-1 text-[#a8a8ae] outline-none transition hover:bg-white/12 hover:text-white focus-visible:ring-2 focus-visible:ring-[#0a84ff]/55"
              >
                <X className="h-3.5 w-3.5" />
              </button>
            </div>
          </div>

          {/* Compact breach summary + Apple Blue prominent pill action */}
          <div className="mt-2.5 flex items-center justify-between gap-3">
            <div className="min-w-0 text-[12px]">
              <div
                className={`apple-numeric truncate font-semibold ${
                  isCritical ? "text-[#ff6961]" : "text-[#ffb340]"
                }`}
              >
                {alert.breaches
                  .map(
                    (b) =>
                      `${b.pool === "gemini5h" ? "Gemini 5h" : "Claude 5h"} ${formatQuotaPercent(b.current_percent)}`,
                  )
                  .join(" · ")}
              </div>
              {alert.recommended_candidate && (
                <div className="mt-0.5 truncate text-[11.5px] text-[#b8b8be]">
                  切换至{" "}
                  <span className="font-medium text-white">
                    {compactMenuBarEmail(alert.recommended_candidate.account.email, masked)}
                  </span>
                </div>
              )}
            </div>

            <div className="flex shrink-0 items-center gap-1.5">
              <button
                type="button"
                onClick={() => api.dismissLowQuotaAlert()}
                className="cursor-pointer rounded-full border border-white/16 bg-white/10 px-3 py-1.5 text-[11.5px] font-medium text-[#f5f5f7] outline-none transition hover:bg-white/16 focus-visible:ring-2 focus-visible:ring-[#0a84ff]/55"
              >
                取消
              </button>
              <button
                type="button"
                onClick={() => api.confirmLowQuotaSwitch()}
                className="btn-primary inline-flex cursor-pointer items-center gap-1 rounded-full px-3.5 py-1.5 text-[11.5px] font-semibold outline-none focus-visible:ring-2 focus-visible:ring-[#0a84ff]/65"
              >
                <Zap className="h-3.5 w-3.5" />
                <span>立即热切</span>
              </button>
            </div>
          </div>
        </div>

        {/* Inset smooth progress bar */}
        {remaining != null && (
          <div className="mx-4 mb-2.5 h-[3px] overflow-hidden rounded-full bg-white/12">
            <div
              className={`h-full rounded-full transition-all duration-1000 ease-linear ${
                isCritical ? "bg-[#ff453a]" : "bg-[#ff9f0a]"
              }`}
              style={{ width: `${progress}%` }}
            />
          </div>
        )}
      </div>
    </div>
  );
}
