(() => {
  const DEFAULTS = {
    mode: "redirect", // "redirect" | "banner" | "off"
    handleItems: true,
    handleUsers: true,
    handleFeeds: true
  };

  const BANNER_ID = "toilet-hacker-open-banner";
  const REDIRECT_GUARD_PREFIX = "th_redirected_";

  function parseHNTarget(rawURL) {
    let url;
    try {
      url = new URL(rawURL);
    } catch {
      return null;
    }

    const host = url.hostname.toLowerCase();
    if (host !== "news.ycombinator.com") return null;

    const path = url.pathname.replace(/^\/+|\/+$/g, "").toLowerCase();
    const params = url.searchParams;

    // Never hijack auth/write/moderation forms on the web.
    const ignoredPaths = new Set([
      "login",
      "logout",
      "submit",
      "reply",
      "edit",
      "delete-confirm",
      "vote",
      "fave",
      "flag",
      "hide",
      "forgot",
      "changepw",
      "dmca",
      "security.html"
    ]);
    if (ignoredPaths.has(path)) return null;

    if (path === "item") {
      const id = params.get("id");
      if (id && /^\d+$/.test(id)) {
        return { category: "item", deepLink: `toilethacker://item/${id}` };
      }
      return null;
    }

    if (path === "user") {
      const username = params.get("id");
      if (username) {
        return {
          category: "user",
          deepLink: `toilethacker://user/${encodeURIComponent(username)}`
        };
      }
      return null;
    }

    const feedMap = {
      "": "top",
      news: "top",
      front: "top",
      best: "best",
      newest: "new",
      ask: "ask",
      show: "show",
      jobs: "jobs",
      active: "active",
      classic: "classic",
      pool: "pool"
    };

    if (Object.prototype.hasOwnProperty.call(feedMap, path)) {
      return { category: "feed", deepLink: `toilethacker://feed/${feedMap[path]}` };
    }

    return null;
  }

  function isCategoryEnabled(category, prefs) {
    if (category === "item") return prefs.handleItems !== false;
    if (category === "user") return prefs.handleUsers !== false;
    if (category === "feed") return prefs.handleFeeds !== false;
    return false;
  }

  function removeBanner() {
    const existing = document.getElementById(BANNER_ID);
    if (existing) existing.remove();
  }

  function showBanner(deepLink) {
    if (document.getElementById(BANNER_ID)) return;

    const mount = () => {
      if (!document.body || document.getElementById(BANNER_ID)) return;

      const wrap = document.createElement("div");
      wrap.id = BANNER_ID;
      wrap.style.cssText = [
        "position: fixed",
        "left: 16px",
        "right: 16px",
        "bottom: max(18px, env(safe-area-inset-bottom))",
        "z-index: 2147483647",
        "display: flex",
        "align-items: center",
        "justify-content: space-between",
        "gap: 10px",
        "padding: 10px 14px",
        "border-radius: 999px",
        "background: rgba(24, 25, 30, 0.94)",
        "backdrop-filter: blur(18px)",
        "-webkit-backdrop-filter: blur(18px)",
        "border: 1px solid rgba(255, 255, 255, 0.14)",
        "box-shadow: 0 10px 30px rgba(0, 0, 0, 0.35)",
        "font-family: -apple-system, BlinkMacSystemFont, sans-serif",
        "max-width: 420px",
        "margin: 0 auto"
      ].join(";");

      const openBtn = document.createElement("a");
      openBtn.href = deepLink;
      openBtn.textContent = "Open in Toilet Hacker";
      openBtn.style.cssText = [
        "flex: 1",
        "text-align: center",
        "padding: 8px 14px",
        "border-radius: 999px",
        "background: #FF6600",
        "color: #FFFFFF",
        "font-size: 14px",
        "font-weight: 600",
        "text-decoration: none",
        "letter-spacing: -0.01em"
      ].join(";");

      const closeBtn = document.createElement("button");
      closeBtn.type = "button";
      closeBtn.textContent = "×";
      closeBtn.setAttribute("aria-label", "Dismiss");
      closeBtn.style.cssText = [
        "width: 30px",
        "height: 30px",
        "border-radius: 999px",
        "border: none",
        "background: rgba(255, 255, 255, 0.12)",
        "color: #FFFFFF",
        "font-size: 18px",
        "line-height: 1",
        "cursor: pointer",
        "flex-shrink: 0"
      ].join(";");
      closeBtn.addEventListener("click", () => wrap.remove());

      wrap.appendChild(openBtn);
      wrap.appendChild(closeBtn);
      document.body.appendChild(wrap);
    };

    if (document.body) {
      mount();
    } else {
      document.addEventListener("DOMContentLoaded", mount, { once: true });
    }
  }

  function applyBehavior(prefs, { allowRedirect = true } = {}) {
    const target = parseHNTarget(window.location.href);
    if (!target) {
      removeBanner();
      return;
    }

    const url = new URL(window.location.href);
    const stayRequested = url.searchParams.get("stay") === "1";

    if (prefs.mode === "off" || !isCategoryEnabled(target.category, prefs)) {
      removeBanner();
      return;
    }

    if (prefs.mode === "banner" || stayRequested) {
      showBanner(target.deepLink);
      return;
    }

    if (prefs.mode === "redirect") {
      // Never trigger an immediate redirect while the Safari extension popup is still open,
      // otherwise Safari's "Open this page in Toilet Hacker?" prompt appears clipped behind the popup.
      if (!allowRedirect) {
        removeBanner();
        return;
      }

      // Loop guard: if the user already redirected on this URL in this tab and came back to Safari,
      // show the subtle banner instead of trapping them in a redirect loop.
      const guardKey = REDIRECT_GUARD_PREFIX + window.location.href;
      try {
        if (sessionStorage.getItem(guardKey) === "1") {
          showBanner(target.deepLink);
          return;
        }
        sessionStorage.setItem(guardKey, "1");
      } catch {
        // Ignore storage restrictions
      }
      window.location.replace(target.deepLink);
    }
  }

  async function init() {
    let prefs = { ...DEFAULTS };
    try {
      const stored = await browser.storage.local.get(DEFAULTS);
      prefs = { ...DEFAULTS, ...stored };
    } catch {
      // Fall back to defaults
    }
    applyBehavior(prefs, { allowRedirect: true });
  }

  if (typeof browser !== "undefined" && browser.runtime && browser.runtime.onMessage) {
    browser.runtime.onMessage.addListener((message) => {
      if (!message || typeof message !== "object") return;
      if (message.type === "openNow") {
        const target = parseHNTarget(window.location.href);
        if (!target) return Promise.resolve({ ok: false });
        // Delay navigation slightly so iOS Safari finishes dismissing the extension popup sheet
        // before presenting the native "Open this page in Toilet Hacker?" confirmation dialog.
        const delayMs = typeof message.delayMs === "number" ? message.delayMs : 450;
        setTimeout(() => {
          window.location.href = target.deepLink;
        }, delayMs);
        return Promise.resolve({ ok: true });
      } else if (message.type === "settingsChanged" && message.prefs) {
        applyBehavior({ ...DEFAULTS, ...message.prefs }, { allowRedirect: false });
        return Promise.resolve({ ok: true });
      }
    });
  }

  init();
})();
