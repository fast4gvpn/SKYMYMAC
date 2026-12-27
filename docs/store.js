/**
 * SkyMyMac Showcase Website — Shared No-DB Storage, Theme & Utility Layer
 * Works seamlessly on HTTP(S), localhost, GitHub Pages, Netlify, AND local file:// preview.
 */
window.SkySiteStore = (function () {
  const STORAGE_KEY = "skymymac_web_cms_override_v230";
  const THEME_KEY = "skymymac_user_theme_v230";

  const THEME_PRESETS = [
    { id: "oceanBlue", name: "Ocean Blue", color: "#2485ff" },
    { id: "cyberNeon", name: "Cyber Neon", color: "#ad46ff" },
    { id: "emeraldMint", name: "Emerald Mint", color: "#10b981" },
    { id: "sunsetAmber", name: "Sunset Amber", color: "#ff7a29" },
    { id: "roseQuartz", name: "Rose Quartz", color: "#f43f7e" },
    { id: "obsidianMono", name: "Obsidian Mono", color: "#94a3b8" }
  ];

  function deepClone(obj) {
    return JSON.parse(JSON.stringify(obj));
  }

  function mergeDeep(base, override) {
    if (!override || typeof override !== "object") return deepClone(base);
    if (Array.isArray(base)) return Array.isArray(override) ? deepClone(override) : deepClone(base);
    const out = deepClone(base);
    for (const k of Object.keys(override)) {
      const val = override[k];
      if (
        val &&
        typeof val === "object" &&
        !Array.isArray(val) &&
        base[k] &&
        typeof base[k] === "object" &&
        !Array.isArray(base[k])
      ) {
        out[k] = mergeDeep(base[k], val);
      } else if (val !== undefined) {
        out[k] = deepClone(val);
      }
    }
    return out;
  }

  function loadConfig() {
    try {
      const raw = localStorage.getItem(STORAGE_KEY);
      if (!raw) return deepClone(window.SKYMAC_DEFAULT_CONFIG);
      const parsed = JSON.parse(raw);
      return mergeDeep(window.SKYMAC_DEFAULT_CONFIG, parsed);
    } catch {
      return deepClone(window.SKYMAC_DEFAULT_CONFIG);
    }
  }

  function saveConfig(cfg) {
    localStorage.setItem(STORAGE_KEY, JSON.stringify(cfg));
  }

  function hasLocalOverride() {
    try {
      return !!localStorage.getItem(STORAGE_KEY);
    } catch {
      return false;
    }
  }

  function resetConfig() {
    try {
      localStorage.removeItem(STORAGE_KEY);
    } catch {
      // ignore
    }
    return deepClone(window.SKYMAC_DEFAULT_CONFIG);
  }

  function getSavedUserTheme(fallback) {
    try {
      return localStorage.getItem(THEME_KEY) || fallback || "cyberNeon";
    } catch {
      return fallback || "cyberNeon";
    }
  }

  function applyTheme(themeId, persist) {
    const valid = THEME_PRESETS.some((t) => t.id === themeId) ? themeId : "cyberNeon";
    document.documentElement.setAttribute("data-theme", valid);
    if (persist) {
      try {
        localStorage.setItem(THEME_KEY, valid);
      } catch {
        // ignore
      }
    }
    document.querySelectorAll(".theme-dot").forEach((dot) => {
      dot.classList.toggle("active", dot.dataset.theme === valid);
    });
    return valid;
  }

  // Pure-JS SHA-256 fallback so Admin PIN works even when opened directly via file://
  function sha256Fallback(ascii) {
    const rightRotate = (value, amount) => (value >>> amount) | (value << (32 - amount));
    const maxWord = Math.pow(2, 32);
    const words = [];
    const bytes = new TextEncoder().encode(ascii);
    const asciiBitLength = bytes.length * 8;

    const hash = [];
    const k = [];
    let primeCounter = 0;
    const isComposite = {};
    for (let candidate = 2; primeCounter < 64; candidate++) {
      if (!isComposite[candidate]) {
        for (let i = 0; i < 313; i += candidate) isComposite[i] = candidate;
        hash[primeCounter] = (Math.pow(candidate, 0.5) * maxWord) | 0;
        k[primeCounter++] = (Math.pow(candidate, 1 / 3) * maxWord) | 0;
      }
    }

    const padded = Array.from(bytes);
    padded.push(0x80);
    while ((padded.length % 64) - 56) padded.push(0);
    for (let i = 0; i < padded.length; i++) {
      words[i >> 2] |= padded[i] << (((3 - i) % 4) * 8);
    }
    words[words.length] = (asciiBitLength / maxWord) | 0;
    words[words.length] = asciiBitLength;

    for (let j = 0; j < words.length; ) {
      const w = words.slice(j, (j += 16));
      const oldHash = hash.slice(0);
      for (let i = 0; i < 64; i++) {
        const w15 = w[i - 15], w2 = w[i - 2];
        const a = hash[0], e = hash[4];
        const temp1 =
          hash[7] +
          (rightRotate(e, 6) ^ rightRotate(e, 11) ^ rightRotate(e, 25)) +
          ((e & hash[5]) ^ (~e & hash[6])) +
          k[i] +
          (w[i] =
            i < 16
              ? w[i]
              : (w[i - 16] +
                  (rightRotate(w15, 7) ^ rightRotate(w15, 18) ^ (w15 >>> 3)) +
                  w[i - 7] +
                  (rightRotate(w2, 17) ^ rightRotate(w2, 19) ^ (w2 >>> 10))) |
                0);
        const temp2 =
          (rightRotate(a, 2) ^ rightRotate(a, 13) ^ rightRotate(a, 22)) +
          ((a & hash[1]) ^ (a & hash[2]) ^ (hash[1] & hash[2]));
        hash.unshift((temp1 + temp2) | 0);
        hash[4] = (hash[4] + temp1) | 0;
        hash.pop();
      }
      for (let i = 0; i < 8; i++) hash[i] = (hash[i] + oldHash[i]) | 0;
    }

    let result = "";
    for (let i = 0; i < 8; i++) {
      for (let j = 3; j + 1; j--) {
        const b = (hash[i] >> (j * 8)) & 255;
        result += (b < 16 ? "0" : "") + b.toString(16);
      }
    }
    return result;
  }

  async function sha256Hex(text) {
    try {
      if (window.crypto && window.crypto.subtle) {
        const data = new TextEncoder().encode(text);
        const hashBuffer = await window.crypto.subtle.digest("SHA-256", data);
        return Array.from(new Uint8Array(hashBuffer))
          .map((b) => b.toString(16).padStart(2, "0"))
          .join("");
      }
    } catch {
      // Fallback to pure JS implementation
    }
    return sha256Fallback(text);
  }

  function generateExportJS(cfg) {
    const header = [
      "/**",
      " * SkyMyMac Showcase Website — Single-File No-Database Configuration",
      " * Xuất từ Admin Studio lúc: " + new Date().toLocaleString("vi-VN"),
      " * Chép đè file này vào `docs/site-config.js` rồi push GitHub Pages / deploy Netlify.",
      " */"
    ].join("\n");
    return header + "\nwindow.SKYMAC_DEFAULT_CONFIG = " + JSON.stringify(cfg, null, 2) + ";\n";
  }

  function downloadTextFile(filename, content, mimeType) {
    const blob = new Blob([content], { type: mimeType || "application/javascript;charset=utf-8" });
    const url = URL.createObjectURL(blob);
    const a = document.createElement("a");
    a.href = url;
    a.download = filename;
    document.body.appendChild(a);
    a.click();
    a.remove();
    setTimeout(() => URL.revokeObjectURL(url), 1000);
  }

  function escapeHtml(str) {
    return String(str ?? "")
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  let toastTimer = null;
  function showToast(msg) {
    let el = document.getElementById("skyToast");
    if (!el) {
      el = document.createElement("div");
      el.id = "skyToast";
      el.className = "toast";
      document.body.appendChild(el);
    }
    el.textContent = msg;
    el.classList.add("show");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove("show"), 2600);
  }

  async function copyText(text, okMsg) {
    try {
      await navigator.clipboard.writeText(text);
      showToast(okMsg || "Đã sao chép vào Clipboard!");
    } catch {
      const ta = document.createElement("textarea");
      ta.value = text;
      ta.style.position = "fixed";
      ta.style.opacity = "0";
      document.body.appendChild(ta);
      ta.select();
      document.execCommand("copy");
      ta.remove();
      showToast(okMsg || "Đã sao chép!");
    }
  }

  return {
    STORAGE_KEY,
    THEME_PRESETS,
    deepClone,
    loadConfig,
    saveConfig,
    hasLocalOverride,
    resetConfig,
    getSavedUserTheme,
    applyTheme,
    sha256Hex,
    generateExportJS,
    downloadTextFile,
    escapeHtml,
    showToast,
    copyText
  };
})();
