using System.Text.Json;

namespace CatchMoonCore;

public enum BridgeEventKind
{
    Ready,
    StorageSet,
    StorageRemove,
    ThemeChanged,
    TimerReminder,
    DailyReminder,
    SaveFile,
    ToggleFloatingTimer,
    PageChanged,
    OpenCloudSync,
}

public sealed record BridgeEvent(
    BridgeEventKind Kind,
    string? Key = null,
    string? Value = null,
    bool Dark = false,
    string? Id = null,
    string? Title = null,
    string? Message = null,
    string? ReminderKind = null,
    string? Date = null,
    string? Filename = null,
    string? Content = null,
    string? MimeType = null,
    string? Page = null);

public static class DesktopBridgeScript
{
    public const string VirtualHostName = "app.catchmoon.local";
    public const string EntryUrl = "https://app.catchmoon.local/index.html";
    public const string StudyStorageKey = "yantu.22408.v1";
    public const string DailyTimeKey = "catchmoon.daily.time.v1";
    public const string DailyShownKey = "catchmoon.daily.shown.v1";

    public static string MakeDocumentStartScript(
        string? initialStudyJson,
        string dailyTime,
        string dailyShownDate)
    {
        var studyLiteral = JsonLiteral(initialStudyJson);
        var dailyTimeLiteral = JsonLiteral(dailyTime ?? "");
        var dailyShownLiteral = JsonLiteral(dailyShownDate ?? "");
        var studyKeyLiteral = JsonLiteral(StudyStorageKey);
        var dailyTimeKeyLiteral = JsonLiteral(DailyTimeKey);
        var dailyShownKeyLiteral = JsonLiteral(DailyShownKey);

        return $$"""
        (function () {
          'use strict';
          if (window.__catchmoonBridgeInstalled) return;
          window.__catchmoonBridgeInstalled = true;

          const STUDY_KEY = {{studyKeyLiteral}};
          const DAILY_TIME_KEY = {{dailyTimeKeyLiteral}};
          const DAILY_SHOWN_KEY = {{dailyShownKeyLiteral}};
          const WATCHED_KEYS = new Set([STUDY_KEY, DAILY_TIME_KEY, DAILY_SHOWN_KEY]);

          const INITIAL_STUDY_JSON = {{studyLiteral}};
          const INITIAL_DAILY_TIME = {{dailyTimeLiteral}};
          const INITIAL_DAILY_SHOWN = {{dailyShownLiteral}};

          function post(payload) {
            try {
              if (window.chrome && window.chrome.webview && typeof window.chrome.webview.postMessage === 'function') {
                window.chrome.webview.postMessage(payload);
              }
            } catch (_) {}
          }

          window.__catchmoonPost = post;
          window.__catchmoonFloatingActive = false;

          if (document.documentElement) {
            document.documentElement.classList.add('cm-desktop');
          }

          let usingFallbackStorage = false;
          try {
            const probeKey = '__catchmoon_storage_probe__';
            window.localStorage.setItem(probeKey, '1');
            window.localStorage.removeItem(probeKey);
          } catch (_) {
            usingFallbackStorage = true;
            const memory = Object.create(null);
            const fallbackStorage = {
              get length() { return Object.keys(memory).length; },
              key(index) {
                const keys = Object.keys(memory);
                return index >= 0 && index < keys.length ? keys[index] : null;
              },
              getItem(key) {
                const k = String(key);
                return Object.prototype.hasOwnProperty.call(memory, k) ? memory[k] : null;
              },
              setItem(key, value) {
                memory[String(key)] = String(value);
              },
              removeItem(key) {
                delete memory[String(key)];
              },
              clear() {
                for (const k of Object.keys(memory)) delete memory[k];
              }
            };
            try {
              Object.defineProperty(window, 'localStorage', {
                value: fallbackStorage,
                configurable: true,
                enumerable: true
              });
            } catch (_) {}
          }

          try {
            window.sessionStorage.removeItem(STUDY_KEY + '.exited');
          } catch (_) {}

          try {
            if (typeof INITIAL_STUDY_JSON === 'string' && INITIAL_STUDY_JSON.length > 0) {
              window.localStorage.setItem(STUDY_KEY, INITIAL_STUDY_JSON);
            }
            if (typeof INITIAL_DAILY_TIME === 'string' && INITIAL_DAILY_TIME.length > 0) {
              window.localStorage.setItem(DAILY_TIME_KEY, INITIAL_DAILY_TIME);
            }
            if (typeof INITIAL_DAILY_SHOWN === 'string' && INITIAL_DAILY_SHOWN.length > 0) {
              window.localStorage.setItem(DAILY_SHOWN_KEY, INITIAL_DAILY_SHOWN);
            }
          } catch (_) {}

          let setLocalStorageRaw;
          if (usingFallbackStorage) {
            const origSet = window.localStorage.setItem.bind(window.localStorage);
            const origRemove = window.localStorage.removeItem.bind(window.localStorage);
            setLocalStorageRaw = function (key, value) {
              origSet(String(key), String(value));
            };
            window.localStorage.setItem = function (key, value) {
              const k = String(key);
              const v = String(value);
              origSet(k, v);
              if (WATCHED_KEYS.has(k)) {
                post({ type: 'storageSet', key: k, value: v });
              }
            };
            window.localStorage.removeItem = function (key) {
              const k = String(key);
              origRemove(k);
              if (WATCHED_KEYS.has(k)) {
                post({ type: 'storageRemove', key: k });
              }
            };
          } else {
            const origSetItem = Storage.prototype.setItem;
            const origRemoveItem = Storage.prototype.removeItem;
            setLocalStorageRaw = function (key, value) {
              origSetItem.call(window.localStorage, String(key), String(value));
            };
            Storage.prototype.setItem = function (key, value) {
              origSetItem.call(this, key, value);
              if (this === window.localStorage) {
                const k = String(key);
                if (WATCHED_KEYS.has(k)) {
                  post({ type: 'storageSet', key: k, value: String(value) });
                }
              }
            };
            Storage.prototype.removeItem = function (key) {
              origRemoveItem.call(this, key);
              if (this === window.localStorage) {
                const k = String(key);
                if (WATCHED_KEYS.has(k)) {
                  post({ type: 'storageRemove', key: k });
                }
              }
            };
          }

          const blobRegistry = new Map();
          const origCreateObjectURL = URL.createObjectURL.bind(URL);
          const origRevokeObjectURL = URL.revokeObjectURL.bind(URL);
          URL.createObjectURL = function (obj) {
            const url = origCreateObjectURL(obj);
            if (obj instanceof Blob) {
              blobRegistry.set(url, obj);
            }
            return url;
          };
          URL.revokeObjectURL = function (url) {
            if (blobRegistry.has(url)) {
              setTimeout(function () {
                blobRegistry.delete(url);
                try { origRevokeObjectURL(url); } catch (_) {}
              }, 5000);
              return;
            }
            origRevokeObjectURL(url);
          };

          const origAnchorClick = HTMLAnchorElement.prototype.click;
          HTMLAnchorElement.prototype.click = function () {
            if (this.hasAttribute('download') && typeof this.href === 'string' && this.href.startsWith('blob:')) {
              const blob = blobRegistry.get(this.href);
              if (blob) {
                const filename = this.download || 'CatchMoon_Study-export.json';
                const mimeType = blob.type || 'application/octet-stream';
                blob.text().then(function (content) {
                  post({
                    type: 'saveFile',
                    filename: String(filename),
                    content: String(content),
                    mimeType: String(mimeType)
                  });
                }).catch(function () {});
                return;
              }
            }
            return origAnchorClick.apply(this, arguments);
          };

          window.addEventListener('yantu:reminder', function (event) {
            const detail = event && event.detail;
            if (!detail) return;
            post({
              type: 'timerReminder',
              id: String(detail.id || ''),
              title: String(detail.title || ''),
              message: String(detail.message || ''),
              kind: String(detail.kind || 'focus')
            });
          });

          window.addEventListener('catchmoon:reminder', function (event) {
            const detail = event && event.detail;
            if (!detail) return;
            post({
              type: 'dailyReminder',
              id: String(detail.id || ''),
              title: String(detail.title || ''),
              message: String(detail.message || ''),
              date: String(detail.date || '')
            });
          });

          function localDayKey(date) {
            const d = date || new Date();
            const y = d.getFullYear();
            const m = String(d.getMonth() + 1).padStart(2, '0');
            const day = String(d.getDate()).padStart(2, '0');
            return y + '-' + m + '-' + day;
          }

          function readStudy() {
            try {
              const raw = window.localStorage.getItem(STUDY_KEY);
              return raw ? JSON.parse(raw) : null;
            } catch (_) {
              return null;
            }
          }

          function writeStudy(data) {
            try {
              const raw = JSON.stringify(data);
              window.localStorage.setItem(STUDY_KEY, raw);
              window.dispatchEvent(new StorageEvent('storage', {
                key: STUDY_KEY,
                newValue: raw
              }));
              return true;
            } catch (_) {
              return false;
            }
          }

          function closeOpenDialog(next) {
            const openDialog = document.querySelector('dialog[open]');
            if (openDialog) {
              const closeBtn = openDialog.querySelector('button[aria-label="关闭弹窗"]');
              if (closeBtn) {
                closeBtn.click();
              } else if (typeof openDialog.close === 'function') {
                openDialog.close();
              }
              if (typeof next === 'function') {
                setTimeout(next, 40);
              }
              return;
            }
            if (typeof next === 'function') {
              next();
            }
          }

          function openQuickMenuAndClick(labelText) {
            const quickBtn = document.querySelector('.quick-menu button[aria-label="快速添加"]');
            if (!quickBtn) return;
            const clickItem = function () {
              const buttons = Array.from(document.querySelectorAll('.quick-menu .dropdown button'));
              const target = buttons.find(function (btn) {
                return (btn.textContent || '').includes(labelText);
              });
              if (target) target.click();
            };
            if (document.querySelector('.quick-menu .dropdown')) {
              clickItem();
            } else {
              quickBtn.click();
              setTimeout(clickItem, 45);
            }
          }

          function openSettingsAndClick(matchText) {
            const settingsBtn = document.querySelector('aside button[aria-label="设置"]');
            if (!settingsBtn) return;
            settingsBtn.click();
            setTimeout(function () {
              const buttons = Array.from(document.querySelectorAll('dialog[open] .backup button'));
              const target = buttons.find(function (btn) {
                return (btn.textContent || '').includes(matchText);
              });
              if (target) target.click();
            }, 65);
          }

          function finishTimerObject(data) {
            const t = data.timer;
            const mode = t.mode || 0;
            const nextMode = mode ? 0 : 1;
            const nextLength = (data.lengths && data.lengths[nextMode]) ? data.lengths[nextMode] : 25;
            const completedMinutes = (data.lengths && data.lengths[mode]) ? data.lengths[mode] : 25;
            const endedAt = t.end;

            data.timer = {
              mode: nextMode,
              subject: t.subject,
              plan: t.plan,
              label: t.label,
              remaining: nextLength * 60000,
              end: 0
            };

            if (!mode) {
              const log = {
                id: 'focus-' + endedAt,
                date: localDayKey(new Date(endedAt)),
                minutes: completedMinutes,
                title: t.label || '番茄专注',
                subject: t.subject,
                focused: true
              };
              const logs = Array.isArray(data.logs) ? data.logs.filter(function (l) { return l.id !== log.id; }) : [];
              logs.push(log);
              data.logs = logs;
            }

            return {
              id: 'timer-' + endedAt,
              endedAt: endedAt,
              page: 'focus',
              kind: mode ? 'break' : 'focus',
              title: mode ? '休息结束' : '专注完成',
              message: mode ? '休息结束，可以开始下一次专注了' : ('专注完成，已记录 ' + completedMinutes + ' 分钟！')
            };
          }

          window.__catchmoonDesktop = {
            dispatch: function (action, arg) {
              switch (action) {
                case 'navigate': {
                  const allowed = new Set(['overview', 'plans', 'subjects', 'focus', 'stats', 'calendar', 'mistakes']);
                  const target = allowed.has(arg) ? arg : 'overview';
                  closeOpenDialog(function () {
                    window.location.hash = target;
                  });
                  break;
                }
                case 'openDialog': {
                  closeOpenDialog(function () {
                    switch (arg) {
                      case 'settings': {
                        const btn = document.querySelector('aside button[aria-label="设置"]');
                        if (btn) btn.click();
                        break;
                      }
                      case 'reminders': {
                        const btn = document.querySelector('button[aria-label="学习提醒"]');
                        if (btn) btn.click();
                        break;
                      }
                      case 'daily': {
                        const bell = document.querySelector('button[aria-label="学习提醒"]');
                        if (!bell) break;
                        bell.click();
                        setTimeout(function () {
                          const dailyBtn = document.querySelector('dialog[open] button.daily-settings');
                          if (dailyBtn) dailyBtn.click();
                        }, 55);
                        break;
                      }
                      case 'timer': {
                        const existing = document.querySelector('button[aria-label="计时设置"]');
                        if (existing) {
                          existing.click();
                        } else {
                          window.location.hash = 'focus';
                          setTimeout(function () {
                            const btn = document.querySelector('button[aria-label="计时设置"]');
                            if (btn) btn.click();
                          }, 90);
                        }
                        break;
                      }
                      case 'plan':
                        openQuickMenuAndClick('添加计划');
                        break;
                      case 'log':
                        openQuickMenuAndClick('记录学习时长');
                        break;
                      case 'mistake':
                        openQuickMenuAndClick('添加错题');
                        break;
                      case 'export':
                        openSettingsAndClick('导出');
                        break;
                      case 'import':
                        openSettingsAndClick('导入备份');
                        break;
                      default:
                        break;
                    }
                  });
                  break;
                }
                case 'toggleTheme': {
                  const data = readStudy();
                  if (!data) break;
                  data.dark = !data.dark;
                  writeStudy(data);
                  break;
                }
                case 'toggleTimer': {
                  const data = readStudy();
                  if (!data || !data.timer || !Array.isArray(data.lengths)) break;
                  const t = data.timer;
                  const now = Date.now();
                  const maxMs = (data.lengths[t.mode] || 25) * 60000;
                  if (t.end > 0) {
                    if (now >= t.end) {
                      const detail = finishTimerObject(data);
                      if (writeStudy(data)) {
                        window.dispatchEvent(new CustomEvent('yantu:reminder', { detail: detail }));
                      }
                      break;
                    }
                    const remaining = Math.max(0, Math.min(maxMs, Math.round(t.end - now)));
                    data.timer = Object.assign({}, t, { end: 0, remaining: remaining });
                  } else {
                    const remaining = Math.max(0, Math.min(maxMs, Math.round(t.remaining)));
                    data.timer = Object.assign({}, t, { remaining: remaining, end: now + remaining });
                  }
                  writeStudy(data);
                  break;
                }
                case 'resetTimer': {
                  const data = readStudy();
                  if (!data || !data.timer || !Array.isArray(data.lengths)) break;
                  const t = data.timer;
                  const mode = t.mode || 0;
                  const totalMs = (data.lengths[mode] || 25) * 60000;
                  data.timer = {
                    mode: mode,
                    subject: t.subject,
                    plan: t.plan,
                    label: t.label,
                    remaining: totalMs,
                    end: 0
                  };
                  writeStudy(data);
                  break;
                }
                case 'completeTimerIfDue': {
                  const data = readStudy();
                  if (!data || !data.timer) break;
                  const t = data.timer;
                  if (t.end > 0 && Date.now() >= t.end) {
                    const detail = finishTimerObject(data);
                    if (writeStudy(data)) {
                      window.dispatchEvent(new CustomEvent('yantu:reminder', { detail: detail }));
                    }
                  }
                  break;
                }
                case 'checkInToday': {
                  const data = readStudy();
                  if (!data) break;
                  const today = localDayKey(new Date());
                  const checkins = Array.isArray(data.checkins) ? data.checkins : [];
                  const examples = Array.isArray(data.examples) ? data.examples : [];
                  if (!checkins.includes(today) && !examples.includes(today)) {
                    data.checkins = checkins.concat([today]);
                    writeStudy(data);
                  }
                  break;
                }
                case 'setFloatingState': {
                  const active = arg === 'true' || arg === true;
                  window.__catchmoonFloatingActive = active;
                  const btn = document.querySelector('[data-cm-float-btn="1"]');
                  if (btn) {
                    btn.classList.toggle('active-float', active);
                    btn.setAttribute('aria-pressed', active ? 'true' : 'false');
                  }
                  break;
                }
                case 'applyRemoteStudy': {
                  if (typeof arg !== 'string' || arg.length === 0) break;
                  try {
                    JSON.parse(arg);
                    setLocalStorageRaw(STUDY_KEY, arg);
                    window.dispatchEvent(new StorageEvent('storage', {
                      key: STUDY_KEY,
                      newValue: arg
                    }));
                  } catch (_) {}
                  break;
                }
                default:
                  break;
              }
            }
          };
        })();
        """;
    }

    public static string MakeDocumentEndScript()
    {
        var studyKeyLiteral = JsonLiteral(StudyStorageKey);

        return $$"""
        (function () {
          'use strict';
          if (window.__catchmoonEndInstalled) return;
          window.__catchmoonEndInstalled = true;

          const STUDY_KEY = {{studyKeyLiteral}};
          const post = window.__catchmoonPost || function (payload) {
            try {
              if (window.chrome && window.chrome.webview && typeof window.chrome.webview.postMessage === 'function') {
                window.chrome.webview.postMessage(payload);
              }
            } catch (_) {}
          };

          document.documentElement.classList.add('cm-desktop');

          if (!document.getElementById('catchmoon-desktop-css')) {
            const style = document.createElement('style');
            style.id = 'catchmoon-desktop-css';
            style.textContent = [
              'html.cm-desktop .exit-button, html.cm-desktop .header-tools .divider { display: none !important; }',
              'html.cm-desktop header, html.cm-desktop aside, html.cm-desktop button, html.cm-desktop nav { -webkit-user-select: none; user-select: none; }',
              'html.cm-desktop input, html.cm-desktop textarea, html.cm-desktop .solution, html.cm-desktop .question p { -webkit-user-select: text; user-select: text; }',
              'html.cm-desktop .cm-float-btn.active-float { color: var(--brand); background: var(--soft); border-color: var(--brand); }',
              'html.cm-desktop ::-webkit-scrollbar { width: 8px; height: 8px; }',
              'html.cm-desktop ::-webkit-scrollbar-track { background: transparent; }',
              'html.cm-desktop ::-webkit-scrollbar-thumb { background: var(--border); border-radius: 999px; border: 2px solid var(--bg); }',
              'html.cm-desktop ::-webkit-scrollbar-thumb:hover { background: var(--muted); }'
            ].join('\n');
            (document.head || document.documentElement).appendChild(style);
          }

          function injectFloatButton() {
            const tools = document.querySelector('.header-tools');
            if (!tools) return;
            if (tools.querySelector('[data-cm-float-btn="1"]')) return;

            const btn = document.createElement('button');
            btn.type = 'button';
            btn.className = 'icon cm-float-btn' + (window.__catchmoonFloatingActive ? ' active-float' : '');
            btn.setAttribute('data-cm-float-btn', '1');
            btn.setAttribute('title', '专注浮窗');
            btn.setAttribute('aria-label', '专注浮窗');
            btn.setAttribute('aria-pressed', window.__catchmoonFloatingActive ? 'true' : 'false');
            btn.innerHTML = '<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><rect x="3" y="4" width="18" height="16" rx="3"/><rect x="11" y="11" width="8" height="6" rx="1.5" fill="currentColor" fill-opacity="0.18"/></svg>';
            btn.addEventListener('click', function () {
              post({ type: 'toggleFloatingTimer' });
            });

            const quickMenu = tools.querySelector('.quick-menu');
            if (quickMenu) {
              tools.insertBefore(btn, quickMenu);
            } else {
              tools.appendChild(btn);
            }
          }

          const domObserver = new MutationObserver(function () {
            injectFloatButton();
          });
          const observeRoot = document.body || document.documentElement;
          if (observeRoot) {
            domObserver.observe(observeRoot, { childList: true, subtree: true });
          }

          function currentThemeIsDark() {
            return document.documentElement.dataset.theme === 'dark';
          }

          const themeObserver = new MutationObserver(function () {
            post({ type: 'themeChanged', dark: currentThemeIsDark() });
          });
          themeObserver.observe(document.documentElement, {
            attributes: true,
            attributeFilter: ['data-theme']
          });

          function currentPage() {
            const raw = (window.location.hash || '').replace(/^#/, '');
            return raw || 'overview';
          }

          window.addEventListener('hashchange', function () {
            post({ type: 'pageChanged', page: currentPage() });
          });

          let brandTapCount = 0;
          let brandTapFirstAt = 0;
          document.addEventListener('click', function (event) {
            const target = event && event.target;
            if (!target || typeof target.closest !== 'function') return;
            if (!target.closest('aside .brand')) return;
            const now = Date.now();
            if (brandTapCount === 0 || (now - brandTapFirstAt) > 2200) {
              brandTapCount = 1;
              brandTapFirstAt = now;
            } else {
              brandTapCount += 1;
            }
            if (brandTapCount >= 5) {
              brandTapCount = 0;
              brandTapFirstAt = 0;
              post({ type: 'openCloudSync' });
            }
          }, true);

          window.addEventListener('keydown', function (event) {
            if (event.ctrlKey && event.altKey && event.shiftKey && !event.metaKey) {
              const key = (event.key || '').toLowerCase();
              if (event.code === 'KeyS' || key === 's') {
                event.preventDefault();
                event.stopPropagation();
                post({ type: 'openCloudSync' });
              }
            }
          }, true);

          function notifyReady() {
            injectFloatButton();
            post({ type: 'themeChanged', dark: currentThemeIsDark() });
            post({ type: 'pageChanged', page: currentPage() });
            try {
              const raw = window.localStorage.getItem(STUDY_KEY);
              if (typeof raw === 'string' && raw.length > 0) {
                post({ type: 'storageSet', key: STUDY_KEY, value: raw });
              }
            } catch (_) {}
            post({ type: 'ready' });
          }

          if (document.readyState === 'loading') {
            document.addEventListener('DOMContentLoaded', notifyReady, { once: true });
          } else {
            notifyReady();
          }
        })();
        """;
    }

    public static BridgeEvent? ParseMessageJson(string json)
    {
        if (string.IsNullOrWhiteSpace(json))
        {
            return null;
        }

        try
        {
            using var doc = JsonDocument.Parse(json);
            var root = doc.RootElement;
            if (root.ValueKind != JsonValueKind.Object)
            {
                return null;
            }

            if (!TryGetString(root, "type", out var type))
            {
                return null;
            }

            return type switch
            {
                "ready" => new BridgeEvent(BridgeEventKind.Ready),
                "storageSet" when TryGetString(root, "key", out var key)
                    && TryGetString(root, "value", out var value)
                    => new BridgeEvent(BridgeEventKind.StorageSet, Key: key, Value: value),
                "storageRemove" when TryGetString(root, "key", out var key)
                    => new BridgeEvent(BridgeEventKind.StorageRemove, Key: key),
                "themeChanged" when TryGetBool(root, "dark", out var dark)
                    => new BridgeEvent(BridgeEventKind.ThemeChanged, Dark: dark),
                "timerReminder" when TryGetString(root, "id", out var id)
                    && TryGetString(root, "title", out var title)
                    && TryGetString(root, "message", out var message)
                    && TryGetString(root, "kind", out var kind)
                    => new BridgeEvent(BridgeEventKind.TimerReminder, Id: id, Title: title, Message: message, ReminderKind: kind),
                "dailyReminder" when TryGetString(root, "id", out var id)
                    && TryGetString(root, "title", out var title)
                    && TryGetString(root, "message", out var message)
                    && TryGetString(root, "date", out var date)
                    => new BridgeEvent(BridgeEventKind.DailyReminder, Id: id, Title: title, Message: message, Date: date),
                "saveFile" when TryGetString(root, "filename", out var filename)
                    && TryGetString(root, "content", out var content)
                    && TryGetString(root, "mimeType", out var mimeType)
                    => new BridgeEvent(BridgeEventKind.SaveFile, Filename: filename, Content: content, MimeType: mimeType),
                "toggleFloatingTimer" => new BridgeEvent(BridgeEventKind.ToggleFloatingTimer),
                "pageChanged" when TryGetString(root, "page", out var page)
                    => new BridgeEvent(BridgeEventKind.PageChanged, Page: page),
                "openCloudSync" => new BridgeEvent(BridgeEventKind.OpenCloudSync),
                _ => null,
            };
        }
        catch (JsonException)
        {
            return null;
        }
    }

    public static string JsDispatchCommand(string action, string? arg = null) =>
        $"window.__catchmoonDesktop?.dispatch({JsonLiteral(action)}, {JsonLiteral(arg)});";

    private static bool TryGetString(JsonElement root, string propertyName, out string value)
    {
        if (root.TryGetProperty(propertyName, out var prop) && prop.ValueKind == JsonValueKind.String)
        {
            value = prop.GetString() ?? "";
            return true;
        }

        value = "";
        return false;
    }

    private static bool TryGetBool(JsonElement root, string propertyName, out bool value)
    {
        if (root.TryGetProperty(propertyName, out var prop)
            && (prop.ValueKind == JsonValueKind.True || prop.ValueKind == JsonValueKind.False))
        {
            value = prop.GetBoolean();
            return true;
        }

        value = false;
        return false;
    }

    private static string JsonLiteral(string? value)
    {
        if (value is null)
        {
            return "null";
        }

        return JsonSerializer.Serialize(value)
            .Replace("</", "<\\/", StringComparison.Ordinal)
            .Replace("\u2028", "\\u2028", StringComparison.Ordinal)
            .Replace("\u2029", "\\u2029", StringComparison.Ordinal);
    }
}
