(function () {
  const LANG_KEY = "poyocraft_lang";
  const THEME_KEY = "poyocraft_theme";
  const root = document.documentElement;

  function resolveInitialLang() {
    const params = new URLSearchParams(window.location.search);
    const queryLang = (params.get("lang") || "").toLowerCase();
    if (queryLang === "zh" || queryLang === "en") return queryLang;
    try {
      const saved = localStorage.getItem(LANG_KEY);
      if (saved === "zh" || saved === "en") return saved;
    } catch (_) {}
    const navLang = (navigator.language || "en").toLowerCase();
    return navLang.startsWith("zh") ? "zh" : "en";
  }

  function applyLang(lang) {
    root.setAttribute("data-lang", lang);
    root.setAttribute("lang", lang === "zh" ? "zh-CN" : "en");
    const btn = document.getElementById("lang-toggle");
    if (btn) {
      btn.textContent = lang === "zh" ? "English" : "中文";
      btn.setAttribute(
        "aria-label",
        lang === "zh" ? "Switch language to English" : "切换为简体中文"
      );
    }
    const titleEn = root.getAttribute("data-title-en");
    const titleZh = root.getAttribute("data-title-zh");
    if (lang === "zh" && titleZh) document.title = titleZh;
    if (lang === "en" && titleEn) document.title = titleEn;
  }

  function resolveInitialTheme() {
    const params = new URLSearchParams(window.location.search);
    const queryTheme = (params.get("theme") || "").toLowerCase();
    if (queryTheme === "dark" || queryTheme === "light") return queryTheme;
    try {
      const saved = localStorage.getItem(THEME_KEY);
      if (saved === "dark" || saved === "light") return saved;
    } catch (_) {}
    return window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches
      ? "dark"
      : "light";
  }

  function applyTheme(theme) {
    root.setAttribute("data-theme", theme);
    const btn = document.getElementById("theme-toggle");
    if (btn) {
      const isDark = theme === "dark";
      btn.textContent = isDark ? "Light" : "Dark";
      btn.setAttribute("aria-label", isDark ? "Switch to light mode" : "Switch to dark mode");
    }
  }

  applyLang(resolveInitialLang());
  applyTheme(resolveInitialTheme());

  document.addEventListener("DOMContentLoaded", function () {
    applyLang(root.getAttribute("data-lang") || "en");
    applyTheme(root.getAttribute("data-theme") || "light");

    const langBtn = document.getElementById("lang-toggle");
    if (langBtn) {
      langBtn.addEventListener("click", function () {
        const next = root.getAttribute("data-lang") === "zh" ? "en" : "zh";
        try {
          localStorage.setItem(LANG_KEY, next);
        } catch (_) {}
        applyLang(next);
      });
    }

    const themeBtn = document.getElementById("theme-toggle");
    if (themeBtn) {
      themeBtn.addEventListener("click", function () {
        const next = root.getAttribute("data-theme") === "dark" ? "light" : "dark";
        try {
          localStorage.setItem(THEME_KEY, next);
        } catch (_) {}
        applyTheme(next);
      });
    }
  });
})();
