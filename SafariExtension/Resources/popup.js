const DEFAULTS = {
  mode: "redirect",
  handleItems: true,
  handleUsers: true,
  handleFeeds: true
};

const HINTS = {
  redirect: "Automatically opens Hacker News links in Toilet Hacker.",
  banner: "Shows a quiet 'Open in Toilet Hacker' button without leaving Safari.",
  off: "Disabled. Hacker News links stay in Safari."
};

let prefs = { ...DEFAULTS };

function render() {
  document.querySelectorAll(".seg-btn").forEach((btn) => {
    btn.classList.toggle("active", btn.dataset.mode === prefs.mode);
  });
  document.getElementById("mode-hint").textContent = HINTS[prefs.mode] || HINTS.redirect;
  document.getElementById("toggle-items").checked = prefs.handleItems !== false;
  document.getElementById("toggle-users").checked = prefs.handleUsers !== false;
  document.getElementById("toggle-feeds").checked = prefs.handleFeeds !== false;
  document.getElementById("types-card").style.opacity = prefs.mode === "off" ? "0.45" : "1";
}

async function saveAndNotify() {
  await browser.storage.local.set(prefs);
  try {
    const [tab] = await browser.tabs.query({ active: true, currentWindow: true });
    if (tab && tab.id) {
      await browser.tabs.sendMessage(tab.id, { type: "settingsChanged", prefs });
    }
  } catch {
    // Active tab may not be news.ycombinator.com
  }
}

async function init() {
  try {
    const stored = await browser.storage.local.get(DEFAULTS);
    prefs = { ...DEFAULTS, ...stored };
  } catch {
    prefs = { ...DEFAULTS };
  }
  render();

  document.querySelectorAll(".seg-btn").forEach((btn) => {
    btn.addEventListener("click", async () => {
      prefs.mode = btn.dataset.mode;
      render();
      await saveAndNotify();
    });
  });

  document.getElementById("toggle-items").addEventListener("change", async (e) => {
    prefs.handleItems = e.target.checked;
    await saveAndNotify();
  });

  document.getElementById("toggle-users").addEventListener("change", async (e) => {
    prefs.handleUsers = e.target.checked;
    await saveAndNotify();
  });

  document.getElementById("toggle-feeds").addEventListener("change", async (e) => {
    prefs.handleFeeds = e.target.checked;
    await saveAndNotify();
  });

  try {
    const [tab] = await browser.tabs.query({ active: true, currentWindow: true });
    const isHN = Boolean(tab && tab.url && new URL(tab.url).hostname === "news.ycombinator.com");
    const openBtn = document.getElementById("open-now-btn");
    const siteNote = document.getElementById("site-note");
    if (isHN) {
      openBtn.hidden = false;
      openBtn.addEventListener("click", async () => {
        openBtn.disabled = true;
        openBtn.textContent = "Opening Toilet Hacker...";
        try {
          await browser.tabs.sendMessage(tab.id, { type: "openNow", delayMs: 450 });
        } catch {
          // Ignore messaging errors if page is not ready
        }
        window.close();
      });
    } else {
      siteNote.hidden = false;
    }
  } catch {
    // Ignore tab query errors
  }
}

init();
