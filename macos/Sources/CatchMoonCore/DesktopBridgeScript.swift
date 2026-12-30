import Foundation

public enum BridgeEvent: Equatable, Sendable {
    case ready
    case storageSet(key: String, value: String)
    case storageRemove(key: String)
    case themeChanged(dark: Bool)
    case timerReminder(id: String, title: String, message: String, kind: String)
    case dailyReminder(id: String, title: String, message: String, date: String)
    case saveFile(filename: String, content: String, mimeType: String)
    case toggleFloatingTimer
    case startWindowDrag
    case titlebarDoubleClick
    case pageChanged(page: String)
    case openCloudSync
}

public enum DesktopBridgeScript {
    public static let messageHandlerName = "catchmoon"
    public static let studyStorageKey = "yantu.22408.v1"
    public static let dailyTimeKey = "catchmoon.daily.time.v1"
    public static let dailyShownKey = "catchmoon.daily.shown.v1"

    public static func makeDocumentStartScript(
        initialStudyJSON: String?,
        dailyTime: String,
        dailyShownDate: String
    ) -> String {
        let studyLiteral = jsonLiteral(initialStudyJSON)
        let dailyTimeLiteral = jsonLiteral(dailyTime)
        let dailyShownLiteral = jsonLiteral(dailyShownDate)
        let handlerLiteral = jsonLiteral(messageHandlerName)
        let studyKeyLiteral = jsonLiteral(studyStorageKey)
        let dailyTimeKeyLiteral = jsonLiteral(dailyTimeKey)
        let dailyShownKeyLiteral = jsonLiteral(dailyShownKey)

        return """
        (function () {
          'use strict';
          if (window.__catchmoonBridgeInstalled) return;
          window.__catchmoonBridgeInstalled = true;

          const HANDLER_NAME = \(handlerLiteral);
          const STUDY_KEY = \(studyKeyLiteral);
          const DAILY_TIME_KEY = \(dailyTimeKeyLiteral);
          const DAILY_SHOWN_KEY = \(dailyShownKeyLiteral);
          const WATCHED_KEYS = new Set([STUDY_KEY, DAILY_TIME_KEY, DAILY_SHOWN_KEY]);

          const INITIAL_STUDY_JSON = \(studyLiteral);
          const INITIAL_DAILY_TIME = \(dailyTimeLiteral);
          const INITIAL_DAILY_SHOWN = \(dailyShownLiteral);

          function post(payload) {
            try {
              const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers[HANDLER_NAME];
              if (handler && typeof handler.postMessage === 'function') {
                handler.postMessage(payload);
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

          let writeStorageSilently = function (key, value) {
            window.localStorage.setItem(key, value);
          };

          if (usingFallbackStorage) {
            const origSet = window.localStorage.setItem.bind(window.localStorage);
            const origRemove = window.localStorage.removeItem.bind(window.localStorage);
            writeStorageSilently = function (key, value) {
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
            writeStorageSilently = function (key, value) {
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
                const filename = this.download || 'CatchMoon-export.json';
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
                  let parsed = null;
                  try {
                    parsed = JSON.parse(arg);
                  } catch (_) {
                    break;
                  }
                  if (!parsed || typeof parsed !== 'object') break;
                  try {
                    const prevDark = document.documentElement.dataset.theme === 'dark';
                    writeStorageSilently(STUDY_KEY, arg);
                    window.dispatchEvent(new StorageEvent('storage', {
                      key: STUDY_KEY,
                      newValue: arg
                    }));
                    if (typeof parsed.dark === 'boolean' && parsed.dark !== prevDark) {
                      post({ type: 'themeChanged', dark: parsed.dark });
                    }
                  } catch (_) {}
                  break;
                }
                default:
                  break;
              }
            }
          };
        })();
        """
    }

    public static func makeDocumentEndScript() -> String {
        let studyKeyLiteral = jsonLiteral(studyStorageKey)
        return """
        (function () {
          'use strict';
          if (window.__catchmoonEndInstalled) return;
          window.__catchmoonEndInstalled = true;

          const STUDY_KEY = \(studyKeyLiteral);
          const post = window.__catchmoonPost || function (payload) {
            try {
              const handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.catchmoon;
              if (handler && typeof handler.postMessage === 'function') {
                handler.postMessage(payload);
              }
            } catch (_) {}
          };

          document.documentElement.classList.add('cm-desktop');

          if (!document.getElementById('catchmoon-desktop-css')) {
            const style = document.createElement('style');
            style.id = 'catchmoon-desktop-css';
            style.textContent = [
              'html.cm-desktop aside { padding-top: 30px; }',
              'html.cm-desktop .exit-button, html.cm-desktop .header-tools .divider { display: none !important; }',
              'html.cm-desktop header, html.cm-desktop aside, html.cm-desktop button, html.cm-desktop nav { -webkit-user-select: none; user-select: none; }',
              'html.cm-desktop input, html.cm-desktop textarea, html.cm-desktop .solution, html.cm-desktop .question p { -webkit-user-select: text; user-select: text; }',
              'html.cm-desktop .cm-float-btn.active-float { color: var(--brand); background: var(--soft); border-color: var(--brand); }',
              'html.cm-desktop ::-webkit-scrollbar { width: 8px; height: 8px; }',
              'html.cm-desktop ::-webkit-scrollbar-track { background: transparent; }',
              'html.cm-desktop ::-webkit-scrollbar-thumb { background: var(--border); border-radius: 999px; border: 2px solid var(--bg); }',
              'html.cm-desktop ::-webkit-scrollbar-thumb:hover { background: var(--muted); }'
            ].join('\\n');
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
          if (document.body) {
            domObserver.observe(document.body, { childList: true, subtree: true });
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

          function isWindowDragTarget(event) {
            if (!event || event.button !== 0) return false;
            if (event.metaKey || event.ctrlKey || event.altKey || event.shiftKey) return false;
            const target = event.target;
            if (!(target instanceof Element)) return false;
            if (target.closest('button, a, input, select, textarea, label, [role="button"], dialog, .dropdown, aside .brand')) {
              return false;
            }
            if (event.clientY <= 38) return true;
            if (target.closest('header')) return true;
            if (target.tagName === 'ASIDE') return true;
            return false;
          }

          document.addEventListener('mousedown', function (event) {
            if (isWindowDragTarget(event)) {
              post({ type: 'startWindowDrag' });
            }
          });

          document.addEventListener('dblclick', function (event) {
            if (isWindowDragTarget(event)) {
              post({ type: 'titlebarDoubleClick' });
            }
          });

          let brandClickTimes = [];
          document.addEventListener('click', function (event) {
            const target = event && event.target;
            if (!(target instanceof Element)) return;
            if (!target.closest('aside .brand')) return;
            const now = Date.now();
            brandClickTimes = brandClickTimes.filter(function (ts) {
              return now - ts <= 2200;
            });
            brandClickTimes.push(now);
            if (brandClickTimes.length >= 5) {
              brandClickTimes = [];
              post({ type: 'openCloudSync' });
            }
          });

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
        """
    }

    public static func parseMessage(_ body: Any) -> BridgeEvent? {
        guard let dict = body as? [String: Any],
              let type = dict["type"] as? String else {
            return nil
        }

        switch type {
        case "ready":
            return .ready
        case "storageSet":
            guard let key = dict["key"] as? String,
                  let value = dict["value"] as? String else {
                return nil
            }
            return .storageSet(key: key, value: value)
        case "storageRemove":
            guard let key = dict["key"] as? String else {
                return nil
            }
            return .storageRemove(key: key)
        case "themeChanged":
            guard let dark = dict["dark"] as? Bool else {
                return nil
            }
            return .themeChanged(dark: dark)
        case "timerReminder":
            guard let id = dict["id"] as? String,
                  let title = dict["title"] as? String,
                  let message = dict["message"] as? String,
                  let kind = dict["kind"] as? String else {
                return nil
            }
            return .timerReminder(id: id, title: title, message: message, kind: kind)
        case "dailyReminder":
            guard let id = dict["id"] as? String,
                  let title = dict["title"] as? String,
                  let message = dict["message"] as? String,
                  let date = dict["date"] as? String else {
                return nil
            }
            return .dailyReminder(id: id, title: title, message: message, date: date)
        case "saveFile":
            guard let filename = dict["filename"] as? String,
                  let content = dict["content"] as? String,
                  let mimeType = dict["mimeType"] as? String else {
                return nil
            }
            return .saveFile(filename: filename, content: content, mimeType: mimeType)
        case "toggleFloatingTimer":
            return .toggleFloatingTimer
        case "startWindowDrag":
            return .startWindowDrag
        case "titlebarDoubleClick":
            return .titlebarDoubleClick
        case "pageChanged":
            guard let page = dict["page"] as? String else {
                return nil
            }
            return .pageChanged(page: page)
        case "openCloudSync":
            return .openCloudSync
        default:
            return nil
        }
    }

    public static func jsDispatchCommand(_ action: String, arg: String? = nil) -> String {
        "window.__catchmoonDesktop && window.__catchmoonDesktop.dispatch(\(jsonLiteral(action)), \(jsonLiteral(arg)));"
    }

    private static func jsonLiteral(_ value: String?) -> String {
        guard let value else { return "null" }
        guard let data = try? JSONEncoder().encode([value]),
              let arrayString = String(data: data, encoding: .utf8),
              arrayString.count >= 2 else {
            return "null"
        }
        let inner = String(arrayString.dropFirst().dropLast())
        return inner
            .replacingOccurrences(of: "</", with: "<\\/")
            .replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }
}
