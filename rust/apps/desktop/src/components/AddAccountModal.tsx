import { useEffect, useState } from "react";
import { open as openDialog } from "@tauri-apps/plugin-dialog";
import { ExternalLink, FileUp, Loader2, ShieldCheck, X } from "lucide-react";
import { api } from "../api";
import { BrandMark } from "./QuotaWidgets";
import type { OAuthClientProfile, OAuthProgressEvent } from "../types";

type Mode = "auto" | "manual" | "refresh";

export function AddAccountModal({
  open,
  onClose,
}: {
  open: boolean;
  onClose: () => void;
}) {
  const [mode, setMode] = useState<Mode>("auto");
  const [profile, setProfile] = useState<OAuthClientProfile>("antigravity");
  const [tagsText, setTagsText] = useState("");
  const [credentialInput, setCredentialInput] = useState("");
  const [authUrl, setAuthUrl] = useState<string | null>(null);
  const [redirectUri, setRedirectUri] = useState<string | undefined>(undefined);
  const [oauthProgress, setOauthProgress] = useState<OAuthProgressEvent | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const parsedTags = tagsText
    .split(/[,，]/)
    .map((t) => t.trim())
    .filter(Boolean);

  useEffect(() => {
    if (!open) return;
    let unlisten: (() => void) | undefined;
    api
      .onOAuthProgress((ev) => {
        setOauthProgress(ev);
        if (ev.status === "success") {
          setBusy(false);
          onClose();
        } else if (ev.status === "error") {
          setBusy(false);
          setError(ev.message);
        }
      })
      .then((fn) => {
        unlisten = fn;
      });
    return () => {
      unlisten?.();
      api.cancelAutoOAuth().catch(() => {});
    };
  }, [open, onClose]);

  if (!open) return null;

  const handleStartAutoOAuth = async () => {
    setError(null);
    setBusy(true);
    try {
      const res = await api.startAutoOAuth(profile, parsedTags);
      setAuthUrl(res.authUrl);
      setRedirectUri(res.redirectUri);
      await api.openExternalUrl(res.authUrl);
    } catch (e) {
      setError(String(e));
      setBusy(false);
    }
  };

  const handleOpenManualUrl = async () => {
    setError(null);
    try {
      const res = await api.buildManualOAuthUrl(profile);
      setAuthUrl(res.authUrl);
      setRedirectUri(res.redirectUri);
      await api.openExternalUrl(res.authUrl);
    } catch (e) {
      setError(String(e));
    }
  };

  const handleManualSubmit = async () => {
    if (!credentialInput.trim()) {
      setError("请输入授权码、回调 URL 或 Refresh Token");
      return;
    }
    setError(null);
    setBusy(true);
    try {
      if (mode === "manual") {
        await api.completeOAuthCode({
          rawCodeOrUrl: credentialInput.trim(),
          redirectUri,
          profile,
          tags: parsedTags,
        });
      } else {
        await api.addAccountRefreshToken({
          refreshToken: credentialInput.trim(),
          profile,
          tags: parsedTags,
        });
      }
      setCredentialInput("");
      setTagsText("");
      onClose();
    } catch (e) {
      setError(String(e));
    } finally {
      setBusy(false);
    }
  };

  const handleImportJson = async () => {
    setError(null);
    try {
      const selected = await openDialog({
        multiple: false,
        filters: [{ name: "JSON Backup", extensions: ["json"] }],
      });
      if (typeof selected === "string") {
        await api.importBackupFromFile(selected, true);
        onClose();
      }
    } catch (e) {
      setError(String(e));
    }
  };

  return (
    <div className="fixed inset-0 z-50 flex items-center justify-center bg-black/45 p-4 backdrop-blur-xs">
      <div className="surface-card animate-pop-down w-full max-w-[500px] rounded-[14px] p-5 shadow-2xl">
        <div className="flex items-center justify-between border-b border-[var(--border-hairline)] pb-3">
          <div className="flex items-center gap-2.5">
            <BrandMark size={24} />
            <div>
              <h2 className="text-[14px] font-semibold">添加 Google 账号</h2>
              <p className="text-[11.5px] text-[var(--text-muted)]">
                自动回调登录、手动授权码、Refresh Token 或 JSON 备份导入
              </p>
            </div>
          </div>
          <button
            type="button"
            onClick={onClose}
            aria-label="关闭弹窗"
            className="rounded-lg p-1.5 text-[var(--text-muted)] hover:bg-[var(--bg-hover)] hover:text-[var(--text-primary)]"
          >
            <X className="h-4 w-4" />
          </button>
        </div>

        <div className="mt-4 space-y-3.5">
          <div className="apple-segmented grid grid-cols-3 text-[12px] font-medium">
            {(
              [
                ["auto", "自动 OAuth"],
                ["manual", "手动授权码"],
                ["refresh", "Refresh Token"],
              ] as const
            ).map(([k, label]) => (
              <button
                key={k}
                type="button"
                onClick={() => {
                  setMode(k);
                  setError(null);
                }}
                className={`rounded-[7px] py-1.5 transition ${
                  mode === k
                    ? "apple-segmented-active font-semibold"
                    : "text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
                }`}
              >
                {label}
              </button>
            ))}
          </div>

          <div className="flex items-center justify-between rounded-[11px] border border-[var(--border-hairline)] bg-[var(--bg-surface-tinted)] px-3 py-2 text-[12px]">
            <span className="text-[var(--text-secondary)]">OAuth 客户端</span>
            <div className="apple-segmented flex gap-0.5">
              {(
                [
                  ["antigravity", "标准个人版"],
                  ["antigravity_gcp", "企业 GCP / Vertex"],
                ] as const
              ).map(([p, lbl]) => (
                <button
                  key={p}
                  type="button"
                  onClick={() => setProfile(p)}
                  className={`rounded-[7px] px-2.5 py-1 text-[11.5px] font-medium transition ${
                    profile === p
                      ? "apple-segmented-active font-semibold"
                      : "text-[var(--text-secondary)] hover:text-[var(--text-primary)]"
                  }`}
                >
                  {lbl}
                </button>
              ))}
            </div>
          </div>

          {mode === "auto" ? (
            <div className="space-y-3 rounded-[10px] border border-[var(--border-hairline)] bg-[var(--bg-surface-subtle)] p-3.5">
              <div className="flex items-start gap-2 text-[12px] leading-relaxed text-[var(--text-secondary)]">
                <ShieldCheck className="mt-0.5 h-4 w-4 shrink-0 text-emerald-600 dark:text-emerald-400" />
                <span>
                  在 127.0.0.1 启动一次性随机回调端口并打开默认浏览器，授权后自动落盘并拉取配额。
                </span>
              </div>
              {oauthProgress && (
                <div className="flex items-center gap-2 rounded-lg border border-[var(--border-hairline)] bg-[var(--bg-surface)] px-3 py-2 text-[12px]">
                  {(oauthProgress.status === "listening" ||
                    oauthProgress.status === "exchanging") && (
                    <Loader2 className="h-3.5 w-3.5 animate-spin" />
                  )}
                  <span>{oauthProgress.message}</span>
                </div>
              )}
              <div className="flex items-center gap-2">
                <button
                  type="button"
                  onClick={handleStartAutoOAuth}
                  disabled={busy}
                  className="btn-primary inline-flex flex-1 items-center justify-center gap-2 rounded-full px-4 py-2 text-[12.5px] font-semibold disabled:opacity-55"
                >
                  {busy ? (
                    <Loader2 className="h-3.5 w-3.5 animate-spin" />
                  ) : (
                    <ExternalLink className="h-3.5 w-3.5" />
                  )}
                  <span>{busy ? "等待浏览器回调…" : "在浏览器中登录 Google"}</span>
                </button>
                {authUrl && (
                  <button
                    type="button"
                    onClick={() => navigator.clipboard.writeText(authUrl)}
                    className="btn-secondary rounded-[9px] px-3 py-2 text-[12px] font-medium"
                  >
                    复制链接
                  </button>
                )}
              </div>
            </div>
          ) : (
            <div className="space-y-2">
              {mode === "manual" && (
                <button
                  type="button"
                  onClick={handleOpenManualUrl}
                  className="inline-flex items-center gap-1.5 text-[12px] font-medium hover:underline"
                  style={{ color: "var(--accent-gemini)" }}
                >
                  <ExternalLink className="h-3.5 w-3.5" />
                  <span>打开授权链接（完成后粘贴回调 URL 或授权码）</span>
                </button>
              )}
              <textarea
                rows={3}
                value={credentialInput}
                onChange={(e) => setCredentialInput(e.target.value)}
                placeholder={
                  mode === "manual"
                    ? "粘贴回调 URL 或授权码"
                    : "粘贴 Google OAuth Refresh Token（1//...）"
                }
                className="w-full rounded-[10px] border border-[var(--border-hairline)] bg-[var(--bg-surface-subtle)] p-3 font-mono text-[12px] outline-none focus:border-[var(--border-strong)]"
              />
            </div>
          )}

          <div>
            <label className="mb-1 block text-[11.5px] font-medium text-[var(--text-secondary)]">
              标签（可选，逗号分隔）
            </label>
            <input
              type="text"
              value={tagsText}
              onChange={(e) => setTagsText(e.target.value)}
              placeholder="例如：主力, Ultra, 备用"
              className="w-full rounded-[9px] border border-[var(--border-hairline)] bg-[var(--bg-surface-subtle)] px-3 py-2 text-[12.5px] outline-none focus:border-[var(--border-strong)]"
            />
          </div>

          {error && (
            <div
              className="rounded-[9px] border border-red-500/30 bg-red-500/10 px-3 py-2 text-[12px]"
              style={{ color: "var(--accent-danger)" }}
            >
              {error}
            </div>
          )}
        </div>

        <div className="mt-5 flex items-center justify-between border-t border-[var(--border-hairline)] pt-3.5">
          <button
            type="button"
            onClick={handleImportJson}
            className="btn-secondary inline-flex items-center gap-1.5 rounded-[9px] px-3 py-1.5 text-[12px] font-medium"
          >
            <FileUp className="h-3.5 w-3.5" />
            <span>导入 JSON 备份</span>
          </button>
          <div className="flex items-center gap-2">
            <button
              type="button"
              onClick={onClose}
              className="rounded-[9px] px-3.5 py-1.5 text-[12px] font-medium text-[var(--text-secondary)] hover:bg-[var(--bg-hover)]"
            >
              取消
            </button>
            {mode !== "auto" && (
              <button
                type="button"
                onClick={handleManualSubmit}
                disabled={busy}
                className="btn-primary inline-flex items-center gap-1.5 rounded-[9px] px-4 py-1.5 text-[12px] font-semibold disabled:opacity-55"
              >
                {busy && <Loader2 className="h-3.5 w-3.5 animate-spin" />}
                <span>确认添加</span>
              </button>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}
