/**
 * SkyMyMac Showcase Website — User Showcase Controller & Interactive Simulators
 * Pure Static JS (Zero Database, Reads Live Config from SkySiteStore)
 */
(function () {
  const Store = window.SkySiteStore;
  const esc = Store.escapeHtml;
  const cfg = Store.loadConfig();

  // =========================================================================
  // 1. HYDRATE PAGE FROM CONFIG
  // =========================================================================
  function hydrateSite() {
    document.title = `${cfg.meta.siteName} — ${cfg.meta.tagline}`;

    // Theme & Aurora
    const initialTheme = Store.getSavedUserTheme(cfg.meta.defaultTheme);
    Store.applyTheme(initialTheme, false);
    document.body.classList.toggle("no-aurora", cfg.meta.enableAurora === false);

    // Local draft indicator (from Admin Studio)
    const draftBanner = document.getElementById("draftBanner");
    if (draftBanner && Store.hasLocalOverride()) {
      draftBanner.hidden = false;
      document.getElementById("btnResetDraftQuick")?.addEventListener("click", () => {
        Store.resetConfig();
        location.reload();
      });
    }

    // Announcement Bar
    const annBar = document.getElementById("announcementBar");
    if (annBar) {
      annBar.style.display = cfg.meta.showAnnouncement ? "block" : "none";
      document.getElementById("announcementBadge").textContent = cfg.meta.announcementBadge || "MỚI";
      document.getElementById("announcementText").textContent = cfg.meta.announcementText || "";
    }

    // Navbar & Theme Dots
    document.getElementById("navSiteName").textContent = cfg.meta.siteName;
    document.getElementById("navVersion").textContent = cfg.meta.version;
    document.getElementById("footerBrand").textContent = cfg.meta.siteName;

    const themeDotsEl = document.getElementById("themeDots");
    if (themeDotsEl) {
      themeDotsEl.innerHTML = Store.THEME_PRESETS.map(
        (t) =>
          `<button type="button" class="theme-dot ${t.id === initialTheme ? "active" : ""}" data-theme="${t.id}" style="background:${t.color}" title="Chủ đề ${t.name}" aria-label="Chọn màu ${t.name}"></button>`
      ).join("");
      themeDotsEl.addEventListener("click", (e) => {
        const btn = e.target.closest(".theme-dot");
        if (!btn) return;
        const chosen = Store.applyTheme(btn.dataset.theme, true);
        const preset = Store.THEME_PRESETS.find((x) => x.id === chosen);
        Store.showToast(`🎨 Đã chuyển chủ đề: ${preset ? preset.name : chosen}`);
      });
    }

    // Hero & Downloads
    document.getElementById("heroEyebrow").textContent = cfg.hero.eyebrow;
    document.getElementById("heroTitle1").textContent = cfg.hero.titleLine1;
    document.getElementById("heroTitleGradient").textContent = cfg.hero.titleGradient;
    document.getElementById("heroSubtitle").textContent = cfg.hero.subtitle;
    document.getElementById("ctaMacText").textContent = cfg.hero.primaryCtaText;
    document.getElementById("ctaWinText").textContent = cfg.hero.secondaryCtaText;

    const repoUrl = `https://github.com/${cfg.meta.repoSlug}`;
    document.getElementById("ctaMacDownload").href = cfg.downloads.macUrl;
    document.getElementById("ctaWinDownload").href = cfg.downloads.winExeUrl;
    document.getElementById("ctaGithub").href = repoUrl;
    document.getElementById("footerRepo").href = repoUrl;
    document.getElementById("footerReleases").href = cfg.downloads.releasesUrl || `${repoUrl}/releases`;

    document.getElementById("ghLatestTag").textContent = cfg.meta.version;
    document.getElementById("ghReleaseDate").textContent = cfg.meta.releaseDate;

    // Stats strip
    const statsEl = document.getElementById("heroStats");
    statsEl.innerHTML = (cfg.hero.stats || [])
      .map(
        (s) => `
      <div class="stat-pill">
        <div class="val">${esc(s.value)}</div>
        <div class="lbl">${esc(s.label)}</div>
      </div>`
      )
      .join("");

    // Install Section
    document.getElementById("dlMacBtn").href = cfg.downloads.macUrl;
    document.getElementById("dlMacSize").textContent = cfg.downloads.macSize || "~5.6 MB";
    document.getElementById("dlWinExeBtn").href = cfg.downloads.winExeUrl;
    document.getElementById("dlWinSize").textContent = cfg.downloads.winSize || "~72 MB";
    document.getElementById("dlWinZipBtn").href = cfg.downloads.winZipUrl;
    document.getElementById("gatekeeperCode").textContent = cfg.downloads.gatekeeperCmd;
    document.getElementById("macShaText").textContent = cfg.downloads.macSha256 || "—";

    document.getElementById("btnCopyGatekeeper").addEventListener("click", () => {
      Store.copyText(cfg.downloads.gatekeeperCmd, "✅ Đã chép lệnh mở Gatekeeper macOS!");
    });
    document.getElementById("btnCopySha").addEventListener("click", () => {
      Store.copyText(cfg.downloads.macSha256 || "", "✅ Đã chép mã SHA-256 macOS!");
    });

    renderComparison();
    renderChangelog();
    renderServices();
    renderFaq();
  }

  // =========================================================================
  // 2. FEATURE EXPLORER WITH CATEGORY FILTER & REAL-TIME SEARCH
  // =========================================================================
  let currentCat = "all";
  let currentQuery = "";

  function renderFeatures() {
    const grid = document.getElementById("featuresGrid");
    const list = (cfg.features || []).filter((f) => {
      const catOk = currentCat === "all" || f.category === currentCat;
      if (!catOk) return false;
      if (!currentQuery) return true;
      const hay = `${f.title} ${f.badge} ${f.summary} ${f.shortcut} ${(f.highlights || []).join(" ")}`.toLowerCase();
      return hay.includes(currentQuery);
    });

    if (!list.length) {
      grid.innerHTML = `<div class="glass-card" style="grid-column:1/-1;text-align:center;color:var(--text-muted);">Không tìm thấy tính năng phù hợp với từ khoá "<strong>${esc(currentQuery)}</strong>".</div>`;
      return;
    }

    grid.innerHTML = list
      .map(
        (f) => `
      <article class="glass-card feature-card">
        <div class="feature-top">
          <div style="display:flex;align-items:center;gap:8px;">
            <span style="font-size:22px;">${esc(f.icon || "✨")}</span>
            <span class="feat-badge">${esc(f.badge || "TÍNH NĂNG")}</span>
          </div>
          ${f.shortcut ? `<span class="feat-shortcut">${esc(f.shortcut)}</span>` : ""}
        </div>
        <h3>${esc(f.title)}</h3>
        <p class="desc">${esc(f.summary)}</p>
        ${
          (f.highlights || []).length
            ? `<ul class="mini-list">${f.highlights.map((h) => `<li>${esc(h)}</li>`).join("")}</ul>`
            : ""
        }
      </article>`
      )
      .join("");

    attachSpotlightCards();
  }

  function setupFeatureFilters() {
    const counts = {
      all: (cfg.features || []).length,
      everyday: (cfg.features || []).filter((f) => f.category === "everyday").length,
      power: (cfg.features || []).filter((f) => f.category === "power").length,
      hardware: (cfg.features || []).filter((f) => f.category === "hardware").length,
      windows: (cfg.features || []).filter((f) => f.category === "windows").length
    };

    const labels = {
      all: `Tất cả (${counts.all})`,
      everyday: `⭐ Phổ thông (${counts.everyday})`,
      power: `⚡ Chuyên sâu (${counts.power})`,
      hardware: `🖥️ Phần cứng & Pin (${counts.hardware})`,
      windows: `🪟 Windows x64 (${counts.windows})`
    };

    document.querySelectorAll("#featureFilterPills .filter-pill").forEach((btn) => {
      const cat = btn.dataset.cat;
      if (labels[cat]) btn.textContent = labels[cat];
      btn.addEventListener("click", () => {
        currentCat = cat;
        document.querySelectorAll("#featureFilterPills .filter-pill").forEach((b) => b.classList.toggle("active", b === btn));
        renderFeatures();
      });
    });

    const searchInput = document.getElementById("featureSearch");
    searchInput.addEventListener("input", () => {
      currentQuery = searchInput.value.trim().toLowerCase();
      renderFeatures();
    });

    renderFeatures();
  }

  // =========================================================================
  // 3. COMPARISON, CHANGELOG, SERVICES, FAQ
  // =========================================================================
  function renderComparison() {
    const tbody = document.getElementById("compareBody");
    const rows = cfg.comparison || [];
    let total = 0;
    tbody.innerHTML = rows
      .map((r) => {
        total += Number(r.priceUsd) || 0;
        return `
        <tr>
          <td><strong>${esc(r.app)}</strong></td>
          <td style="color:var(--text-muted);">${esc(r.purpose)}</td>
          <td><span class="price-old">$${esc(r.priceUsd)}</span></td>
          <td><span class="price-free">✓ Tích hợp sẵn (0đ)</span></td>
        </tr>`;
      })
      .join("");
    document.getElementById("compareTotalUsd").textContent = `$${total}+`;
  }

  function renderChangelog() {
    const el = document.getElementById("changelogTimeline");
    el.innerHTML = (cfg.changelog || [])
      .map(
        (c) => `
      <article class="glass-card timeline-item">
        <div class="timeline-head">
          <span class="timeline-ver">${esc(c.version)}</span>
          <strong style="font-size:15.5px;">${esc(c.title)}</strong>
          <span style="margin-left:auto;font-family:var(--font-mono);font-size:12px;color:var(--text-muted);">${esc(c.date)}</span>
        </div>
        <ul class="mini-list">
          ${(c.bullets || []).map((b) => `<li>${esc(b)}</li>`).join("")}
        </ul>
      </article>`
      )
      .join("");
  }

  function renderServices() {
    const sec = document.getElementById("services");
    const navLink = document.getElementById("navServicesLink");
    const s = cfg.services || {};
    if (!s.enabled) {
      sec.style.display = "none";
      if (navLink) navLink.style.display = "none";
      return;
    }

    document.getElementById("servicesTitle").textContent = s.sectionTitle || "";
    document.getElementById("servicesSubtitle").textContent = s.sectionSubtitle || "";
    document.getElementById("supportZaloPhone").textContent = s.zaloPhone || "";
    document.getElementById("btnZaloDirect").href = s.zaloUrl || "#";
    document.getElementById("btnZaloGroup").href = s.zaloGroupUrl || "#";
    document.getElementById("btnFacebook").href = s.facebookUrl || "#";
    document.getElementById("modalZaloBtn").href = s.zaloUrl || "#";
    document.getElementById("donateBankInfo").textContent = `${s.bankName || "Techcombank"} • ${s.bankAccount || ""}`;

    const pricingBtn = document.getElementById("btnOpenPricing");
    pricingBtn.style.display = s.showPricingPoster ? "inline-flex" : "none";

    document.getElementById("servicesGrid").innerHTML = (s.items || [])
      .map(
        (it) => `
      <article class="glass-card">
        <div class="feature-top" style="margin-bottom:10px;">
          <span style="font-size:26px;">${esc(it.icon || "✨")}</span>
          <span class="feat-badge">${esc(it.badge || "Dịch vụ")}</span>
        </div>
        <h3 style="margin:0 0 8px;font-size:16.5px;">${esc(it.title)}</h3>
        <p style="margin:0;color:var(--text-muted);font-size:13.2px;">${esc(it.description)}</p>
      </article>`
      )
      .join("");

    // Modals
    document.getElementById("btnOpenDonate").addEventListener("click", () => openModal("donateModal"));
    pricingBtn.addEventListener("click", () => openModal("pricingModal"));
    document.getElementById("btnCopyBank").addEventListener("click", () => {
      Store.copyText(s.bankAccount || "", `✅ Đã sao chép STK ${s.bankName}: ${s.bankAccount}`);
    });
    document.querySelectorAll("[data-close-modal]").forEach((btn) => {
      btn.addEventListener("click", () => closeModal(btn.dataset.closeModal));
    });
    document.querySelectorAll(".modal-backdrop").forEach((mb) => {
      mb.addEventListener("click", (e) => {
        if (e.target === mb) mb.classList.remove("open");
      });
    });
  }

  function openModal(id) {
    document.getElementById(id)?.classList.add("open");
  }
  function closeModal(id) {
    document.getElementById(id)?.classList.remove("open");
  }

  function renderFaq() {
    const el = document.getElementById("faqList");
    el.innerHTML = (cfg.faqs || [])
      .map(
        (f, i) => `
      <div class="faq-item ${i === 0 ? "open" : ""}">
        <button type="button" class="faq-q">
          <span>${esc(f.q)}</span>
          <span class="faq-chevron">+</span>
        </button>
        <div class="faq-a">${esc(f.a)}</div>
      </div>`
      )
      .join("");

    el.addEventListener("click", (e) => {
      const btn = e.target.closest(".faq-q");
      if (!btn) return;
      btn.closest(".faq-item").classList.toggle("open");
    });
  }

  // =========================================================================
  // 4. LIVE GITHUB RELEASES AUTO-STATS (OPTIONAL NON-BLOCKING FETCH)
  // =========================================================================
  async function fetchLiveGitHubStats() {
    if (!cfg.meta.repoSlug) return;
    try {
      const [repoRes, relRes] = await Promise.all([
        fetch(`https://api.github.com/repos/${cfg.meta.repoSlug}`),
        fetch(`https://api.github.com/repos/${cfg.meta.repoSlug}/releases?per_page=15`)
      ]);
      if (repoRes.ok) {
        const repo = await repoRes.json();
        document.getElementById("ghStars").textContent = (repo.stargazers_count ?? 0).toLocaleString("vi-VN");
      }
      if (relRes.ok) {
        const releases = await relRes.json();
        if (Array.isArray(releases) && releases.length) {
          let totalDownloads = 0;
          releases.forEach((rel) => {
            (rel.assets || []).forEach((a) => {
              totalDownloads += Number(a.download_count || 0);
            });
          });
          document.getElementById("ghDownloads").textContent = totalDownloads.toLocaleString("vi-VN");
          if (releases[0].tag_name) {
            document.getElementById("ghLatestTag").textContent = releases[0].tag_name;
          }
        }
      }
    } catch {
      // Offline / API rate-limit safe fallback
    }
  }

  // =========================================================================
  // 5. INTERACTIVE MACBOOK + SKYISLAND SIMULATOR
  // =========================================================================
  function setupSimulator() {
    // Live Clock & subtle CPU animation in simulated Mac Menu Bar
    const clockEl = document.getElementById("simMenuClock");
    const menuCpu = document.getElementById("simMenuCpu");
    const islandCpu = document.getElementById("islandCpuVal");

    function updateClock() {
      const now = new Date();
      clockEl.textContent = now.toLocaleTimeString("vi-VN", { hour: "2-digit", minute: "2-digit" });
      const fakeCpu = 11 + (now.getSeconds() % 9);
      menuCpu.textContent = `CPU ${fakeCpu}%`;
      islandCpu.textContent = `${fakeCpu}%`;
    }
    updateClock();
    setInterval(updateClock, 2000);

    // Demo Tab Switching
    function switchTab(tabId) {
      document.querySelectorAll(".demo-tab").forEach((t) => t.classList.toggle("active", t.dataset.tab === tabId));
      document.querySelectorAll(".demo-panel").forEach((p) => p.classList.toggle("active", p.id === tabId));
      document.querySelectorAll(".dock-pill[data-jump-tab]").forEach((d) => {
        d.classList.toggle("active", d.dataset.jumpTab === tabId);
      });
    }
    document.querySelectorAll(".demo-tab").forEach((btn) => {
      btn.addEventListener("click", () => switchTab(btn.dataset.tab));
    });

    // SkyIsland Expand / Compact Morphing
    const island = document.getElementById("liveIsland");
    function toggleIslandCompact() {
      island.classList.toggle("compact");
    }
    island.addEventListener("click", (e) => {
      if (e.target.closest("button")) return;
      toggleIslandCompact();
    });
    document.getElementById("btnToggleCompact").addEventListener("click", (e) => {
      e.stopPropagation();
      toggleIslandCompact();
    });
    document.getElementById("btnIslandExpand").addEventListener("click", toggleIslandCompact);

    // Quick Dock buttons inside SkyIsland
    document.querySelectorAll(".dock-pill[data-jump-tab]").forEach((pill) => {
      pill.addEventListener("click", (e) => {
        e.stopPropagation();
        switchTab(pill.dataset.jumpTab);
      });
    });

    // SkyIsland Liquid Glass 2.0 Real-Time Cursor Specular & Chromatic Dispersion Tracking
    island.addEventListener("mousemove", (e) => {
      const r = island.getBoundingClientRect();
      const nx = Math.max(0, Math.min(1, (e.clientX - r.left) / Math.max(1, r.width)));
      const ny = Math.max(0, Math.min(1, (e.clientY - r.top) / Math.max(1, r.height)));
      island.style.setProperty("--ix", `${(nx * 100).toFixed(1)}%`);
      island.style.setProperty("--iy", `${(ny * 100).toFixed(1)}%`);
      const deg = (Math.atan2(ny - 0.5, nx - 0.5) * 180) / Math.PI;
      island.style.setProperty("--lg-angle", `${deg.toFixed(1)}deg`);
    });

    // SkyIsland Skin Switcher (Liquid Glass 2.0 default + 4 Neon/Aurora Skins)
    const islandSkins = [
      { label: "🫧 Kính Lỏng 2.0", liquid: true, bg: "" },
      { label: "✨ Cyber Neon", liquid: false, bg: "rgba(8, 10, 18, 0.94)" },
      { label: "🌸 Sakura Night", liquid: false, bg: "linear-gradient(135deg, rgba(42,14,34,0.95), rgba(14,10,26,0.95))" },
      { label: "🌊 Ocean Glass", liquid: false, bg: "linear-gradient(135deg, rgba(8,24,48,0.95), rgba(6,14,28,0.95))" },
      { label: "🌿 Aurora Mint", liquid: false, bg: "linear-gradient(135deg, rgba(6,36,30,0.95), rgba(8,14,22,0.95))" }
    ];
    let skinIdx = 0;
    document.getElementById("btnCycleSkin").addEventListener("click", (e) => {
      e.stopPropagation();
      skinIdx = (skinIdx + 1) % islandSkins.length;
      const skin = islandSkins[skinIdx];
      e.currentTarget.textContent = skin.label;
      island.classList.toggle("liquid-glass-2", skin.liquid);
      document.getElementById("liveIslandInner").style.background = skin.bg;
    });

    // NotchNeik 2-Column Dashboard Toggle, Water Tracker & 5 Pettable SVG Mascots
    const dashPanel = document.getElementById("islandDashPanel");
    const btnToggleDash = document.getElementById("btnToggleIslandDash");
    if (dashPanel && btnToggleDash) {
      btnToggleDash.addEventListener("click", (e) => {
        e.stopPropagation();
        const isOpen = dashPanel.classList.toggle("open");
        btnToggleDash.classList.toggle("active", isOpen);
      });
    }

    // Live Solar date label on Lunar tile
    const lunarSolarEl = document.getElementById("simLunarSolar");
    if (lunarSolarEl) {
      const todayStr = new Date().toLocaleDateString("vi-VN", { weekday: "short", day: "2-digit", month: "2-digit" });
      lunarSolarEl.textContent = `${todayStr} • Lịch Âm VN`;
    }

    // Interactive Water Tracker (+250ml / -250ml)
    let simWaterMl = 1000;
    const simWaterGoal = 2000;
    function syncSimWater() {
      const valEl = document.getElementById("simWaterVal");
      const fillEl = document.getElementById("simWaterFill");
      const cupsEl = document.getElementById("simWaterCups");
      if (valEl) valEl.textContent = `${simWaterMl}/${simWaterGoal} ml`;
      if (fillEl) fillEl.style.width = `${Math.min(100, (simWaterMl / simWaterGoal) * 100)}%`;
      if (cupsEl) cupsEl.textContent = `${Math.floor(simWaterMl / 250)}/${simWaterGoal / 250} cốc nước hôm nay`;
    }
    document.getElementById("btnSimWaterPlus")?.addEventListener("click", (e) => {
      e.stopPropagation();
      simWaterMl = Math.min(4000, simWaterMl + 250);
      syncSimWater();
      Store.showToast(`💧 Đã uống +250ml (${simWaterMl}/${simWaterGoal} ml)`);
    });
    document.getElementById("btnSimWaterMinus")?.addEventListener("click", (e) => {
      e.stopPropagation();
      simWaterMl = Math.max(0, simWaterMl - 250);
      syncSimWater();
    });

    // 5 Interactive Pettable Mascots (Bolitas, Neko, Pixel, Kitsune, Mochi)
    const mascotMeta = {
      bolitas: { name: "Bolitas", color: "#7dd3fc" },
      neko: { name: "Neko", color: "#f9a8d4" },
      pixel: { name: "Pixel", color: "#4ade80" },
      kitsune: { name: "Kitsune", color: "#fb923c" },
      mochi: { name: "Mochi", color: "#e9d5ff" }
    };
    let activeMascot = "bolitas";
    let mascotPetted = false;
    function renderSimMascot() {
      const stage = document.getElementById("simMascotStage");
      const nameEl = document.getElementById("simMascotName");
      if (!stage) return;
      const meta = mascotMeta[activeMascot] || mascotMeta.bolitas;
      if (nameEl) {
        nameEl.textContent = meta.name;
        nameEl.style.color = meta.color;
      }
      const ears =
        activeMascot === "neko"
          ? `<polygon points="8,7 5,1 13,5" fill="#fff"/><polygon points="32,7 35,1 27,5" fill="#fff"/>`
          : activeMascot === "kitsune"
            ? `<polygon points="8,7 4,0 13,5" fill="#fb923c"/><polygon points="32,7 36,0 27,5" fill="#fb923c"/>`
            : activeMascot === "mochi"
              ? `<rect x="4" y="2" width="32" height="15" rx="7.5" fill="rgba(255,255,255,0.18)" stroke="rgba(255,255,255,0.5)" stroke-width="1"/>`
              : "";
      const eyes = mascotPetted
        ? `<path d="M10 10 Q13 6 16 10 M24 10 Q27 6 30 10" stroke="#fff" stroke-width="1.8" fill="none" stroke-linecap="round"/>`
        : activeMascot === "pixel"
          ? `<rect x="10" y="6" width="5.5" height="5.5" fill="#4ade80"/><rect x="12" y="7.5" width="2.2" height="2.2" fill="#000"/><rect x="24.5" y="6" width="5.5" height="5.5" fill="#4ade80"/><rect x="26.5" y="7.5" width="2.2" height="2.2" fill="#000"/>`
          : `<circle cx="13" cy="9" r="3.6" fill="#fff"/><circle cx="13.8" cy="9.2" r="1.6" fill="#000"/><circle cx="27" cy="9" r="3.6" fill="#fff"/><circle cx="27.8" cy="9.2" r="1.6" fill="#000"/>`;
      const cheekAlpha = mascotPetted ? "0.92" : "0.45";
      stage.innerHTML = `<svg width="40" height="19" viewBox="0 0 40 19">${ears}${eyes}<rect x="5" y="12.5" width="4.5" height="2.2" rx="1.1" fill="rgba(255,108,162,${cheekAlpha})"/><rect x="30.5" y="12.5" width="4.5" height="2.2" rx="1.1" fill="rgba(255,108,162,${cheekAlpha})"/></svg>`;
    }
    renderSimMascot();

    document.getElementById("simMascotStage")?.addEventListener("click", (e) => {
      e.stopPropagation();
      mascotPetted = true;
      renderSimMascot();
      Store.showToast(`🐾 Đã vuốt ve linh vật ${mascotMeta[activeMascot].name}!`);
      setTimeout(() => {
        mascotPetted = false;
        renderSimMascot();
      }, 1100);
    });

    document.getElementById("simMascotRow")?.addEventListener("click", (e) => {
      const btn = e.target.closest("button[data-mascot]");
      if (!btn) return;
      e.stopPropagation();
      activeMascot = btn.dataset.mascot;
      document.querySelectorAll("#simMascotRow button").forEach((b) => b.classList.toggle("active", b === btn));
      renderSimMascot();
    });

    // Music Player & Synced Lyrics Demo
    const tracks = [
      {
        art: "🎵",
        title: "Đừng Làm Trái Tim Anh Đau",
        artist: "Sơn Tùng M-TP • Spotify",
        lyrics: [
          "♪ Hình như trong lòng anh đã không còn hình bóng ai ngoài em...",
          "♪ Đừng làm trái tim anh đau, mãi yêu mình em thôi...",
          "♪ Giữa bầu trời đầy sao, anh chỉ cần thấy nụ cười em..."
        ]
      },
      {
        art: "🎧",
        title: "Lofi Coding in Saigon (120Hz)",
        artist: "SkyMyMac Radio • Apple Music",
        lyrics: [
          "♪ Raindrops tapping on glass — 0% CPU idle groove...",
          "♪ Smooth 120 FPS ProMotion — zero lag focus beats...",
          "♪ Liquid Glass reflections glowing on MacBook Pro..."
        ]
      },
      {
        art: "🎹",
        title: "Nàng Thơ (Acoustic Live)",
        artist: "Hoàng Dũng • YouTube Music",
        lyrics: [
          "♪ Em, ngày em đánh rơi nụ cười vào anh...",
          "♪ Có nghĩ sau này em sẽ chờ, và vô tư cho đi hết những ngây thơ...",
          "♪ Mùa thu đi qua phố, gió khẽ hát tên em..."
        ]
      }
    ];
    let trackIdx = 0;
    let lyricIdx = 0;
    let isPlaying = true;

    function updateTrackUI() {
      const t = tracks[trackIdx];
      document.getElementById("islandArt").textContent = t.art;
      document.getElementById("islandTitle").textContent = t.title;
      document.getElementById("compactTrackName").textContent = t.title;
      document.getElementById("islandArtist").textContent = t.artist;
      document.getElementById("islandLyric").textContent = t.lyrics[lyricIdx % t.lyrics.length];
      document.getElementById("btnPlayPause").textContent = isPlaying ? "⏸" : "▶";
      document.getElementById("compactEq").classList.toggle("paused", !isPlaying);
    }

    document.getElementById("btnPrevTrack").addEventListener("click", (e) => {
      e.stopPropagation();
      trackIdx = (trackIdx - 1 + tracks.length) % tracks.length;
      lyricIdx = 0;
      updateTrackUI();
    });
    document.getElementById("btnNextTrack").addEventListener("click", (e) => {
      e.stopPropagation();
      trackIdx = (trackIdx + 1) % tracks.length;
      lyricIdx = 0;
      updateTrackUI();
    });
    document.getElementById("btnPlayPause").addEventListener("click", (e) => {
      e.stopPropagation();
      isPlaying = !isPlaying;
      updateTrackUI();
    });
    setInterval(() => {
      if (!isPlaying) return;
      lyricIdx++;
      document.getElementById("islandLyric").textContent = tracks[trackIdx].lyrics[lyricIdx % tracks[trackIdx].lyrics.length];
    }, 3600);

    // Live 5s Countdown Timer inside SkyIsland
    let countdownInt = null;
    function startIslandDemoCountdown(seconds) {
      clearInterval(countdownInt);
      let left = seconds || 5;
      const disp = document.getElementById("islandTimerDisplay");
      const compactBadge = document.getElementById("compactRightBadge");
      disp.style.display = "inline";
      disp.textContent = `00:0${left}`;
      compactBadge.textContent = `⏱ 00:0${left}`;
      Store.showToast(`⏱ Đã bắt đầu đếm ngược ${left} giây trên Tai Thỏ!`);

      countdownInt = setInterval(() => {
        left--;
        if (left > 0) {
          const fmt = `00:${String(left).padStart(2, "0")}`;
          disp.textContent = fmt;
          compactBadge.textContent = `⏱ ${fmt}`;
        } else {
          clearInterval(countdownInt);
          disp.textContent = "🔔 HẾT GIỜ!";
          compactBadge.textContent = "120 FPS";
          playChimeBeep();
          Store.showToast("🔔 Đếm ngược đã hết giờ! (Đổ chuông + Giọng nhắc trên SkyMyMac thật)");
          setTimeout(() => {
            disp.style.display = "none";
          }, 2600);
        }
      }, 1000);
    }

    function playChimeBeep() {
      try {
        const AudioCtx = window.AudioContext || window.webkitAudioContext;
        if (!AudioCtx) return;
        const ctx = new AudioCtx();
        [880, 1174.66].forEach((freq, idx) => {
          const osc = ctx.createOscillator();
          const gain = ctx.createGain();
          osc.type = "sine";
          osc.frequency.value = freq;
          gain.gain.setValueAtTime(0.08, ctx.currentTime + idx * 0.14);
          gain.gain.exponentialRampToValueAtTime(0.0001, ctx.currentTime + idx * 0.14 + 0.35);
          osc.connect(gain);
          gain.connect(ctx.destination);
          osc.start(ctx.currentTime + idx * 0.14);
          osc.stop(ctx.currentTime + idx * 0.14 + 0.38);
        });
      } catch {
        // Browser autoplay policy ignored cleanly
      }
    }

    document.getElementById("btnQuickTimer").addEventListener("click", (e) => {
      e.stopPropagation();
      startIslandDemoCountdown(5);
    });
    document.getElementById("btnIslandDemoAlarm").addEventListener("click", () => startIslandDemoCountdown(5));

    // HUD Volume / Brightness Neon Sliders
    const volSlider = document.getElementById("hudVolumeSlider");
    volSlider.addEventListener("input", () => {
      document.getElementById("hudVolumeVal").textContent = `${volSlider.value}%`;
      document.getElementById("hudVolumeFill").style.width = `${volSlider.value}%`;
    });
    const brightSlider = document.getElementById("hudBrightSlider");
    brightSlider.addEventListener("input", () => {
      document.getElementById("hudBrightVal").textContent = `${brightSlider.value}%`;
      document.getElementById("hudBrightFill").style.width = `${brightSlider.value}%`;
    });

    // =======================================================================
    // TAB 2: SKYAI ZERO-KEY INTERACTIVE CHAT SIMULATOR
    // =======================================================================
    const aiLog = document.getElementById("aiChatLog");
    function appendChat(role, text, badge) {
      const div = document.createElement("div");
      div.className = `chat-msg ${role}`;
      div.innerHTML = `${badge ? `<div class="chat-badge">${esc(badge)}</div>` : ""}<div>${esc(text)}</div>`;
      aiLog.appendChild(div);
      aiLog.scrollTop = aiLog.scrollHeight;
    }

    appendChat(
      "ai",
      "Chào bạn! Mình là SkyAI — hoạt động ngay không cần API Key. Bạn thử hỏi giá vàng, thời tiết, đặt đếm ngược 5 giây hoặc kiểm tra tình trạng máy Mac nhé!",
      "SkyAI Zero-Key • Giọng Neural"
    );

    function speakVietnamese(text) {
      if (!document.getElementById("aiVoiceToggle").checked) return;
      if (!("speechSynthesis" in window)) return;
      try {
        window.speechSynthesis.cancel();
        const u = new SpeechSynthesisUtterance(text);
        u.lang = "vi-VN";
        u.rate = 1.05;
        window.speechSynthesis.speak(u);
      } catch {
        // ignore
      }
    }

    function answerSkyAI(q) {
      const low = q.toLowerCase();
      const now = new Date();
      const timeStr = now.toLocaleTimeString("vi-VN", { hour: "2-digit", minute: "2-digit" });
      const dateStr = now.toLocaleDateString("vi-VN", { weekday: "long", day: "2-digit", month: "2-digit", year: "numeric" });

      if (low.includes("đếm ngược") || low.includes("báo thức") || low.includes("hẹn giờ")) {
        startIslandDemoCountdown(5);
        return {
          badge: "⏰ Báo thức & Đếm ngược thật",
          text: "Đã đặt đếm ngược 5 giây trực tiếp trên Tai Thỏ! Hết giờ mình sẽ đổ chuông 3 nhịp và phát giọng nhắc bạn ngay."
        };
      }
      if (low.includes("giá vàng") || low.includes("vàng")) {
        return {
          badge: "🪙 Dữ liệu thực tế Miễn phí (Zero-Key)",
          text: "Giá vàng thế giới (XAU/USD) đang quanh ~2.680 USD/oz (~82,5 triệu/lượng quy đổi). Trên app macOS thật, SkyAI tự lấy tỷ giá thực tế mỗi khi bạn hỏi mà không cần API Key!"
        };
      }
      if (low.includes("thời tiết") || low.includes("mưa") || low.includes("nắng")) {
        return {
          badge: "🌤️ Open-Meteo Live (Zero-Key)",
          text: "Hà Nội hiện tại 24°C, trời mát mẻ có mây nhẹ, độ ẩm 68%, gió Đông Bắc 11 km/h. Rất thích hợp làm việc hoặc dạo phố!"
        };
      }
      if (low.includes("pin") || low.includes("cpu") || low.includes("ram")) {
        return {
          badge: "🔋 Cảm biến AppleSMC Offline",
          text: "Máy Mac đang ở mức Pin 80% (Khoá sạc AlDente an toàn), CPU 14%, nhiệt độ 44°C, quạt 0 RPM siêu êm. Mọi thông số đều ổn định!"
        };
      }
      if (low.includes("âm lịch") || low.includes("mấy giờ") || low.includes("ngày mấy")) {
        return {
          badge: "📅 Ngày giờ & Âm lịch Offline",
          text: `Bây giờ là ${timeStr}, ${dateStr}. Trên app SkyMyMac có sẵn bộ chuyển đổi Âm lịch Việt Nam chính xác 100% không cần mạng.`
        };
      }
      if (low.includes("cười") || low.includes("vui")) {
        return {
          badge: "😄 Trò chuyện Offline",
          text: "Tại sao lập trình viên thích chế độ Dark Mode? Vì ánh sáng hay thu hút 'bugs' (bọ) lắm! 😄"
        };
      }
      return {
        badge: "✨ SkyAI 3 Tầng (Zero-Key / Apple Intelligence / Gemini)",
        text: `Mình đã nhận câu hỏi "${q}". Ở bản ứng dụng SkyMyMac, câu hỏi mở rộng sẽ tự động chạy qua Apple Intelligence on-device (macOS 26+), Ollama cục bộ hoặc Gemini / OpenAI với giọng đọc Neural tự nhiên!`
      };
    }

    function sendAiPrompt(q) {
      const clean = q.trim();
      if (!clean) return;
      appendChat("user", clean);
      setTimeout(() => {
        const res = answerSkyAI(clean);
        appendChat("ai", res.text, res.badge);
        speakVietnamese(res.text);
      }, 260);
    }

    document.getElementById("aiSimForm").addEventListener("submit", (e) => {
      e.preventDefault();
      const input = document.getElementById("aiSimInput");
      sendAiPrompt(input.value);
      input.value = "";
    });
    document.querySelectorAll("#aiPromptChips .prompt-chip").forEach((chip) => {
      chip.addEventListener("click", () => sendAiPrompt(chip.dataset.prompt));
    });

    // =======================================================================
    // TAB 3: MAC MOUSE FIX HARD-STOP SIMULATOR + GÕ NHANH LIVE TELEX
    // =======================================================================
    const badSheet = document.getElementById("scrollBadSheet");
    const goodSheet = document.getElementById("scrollGoodSheet");
    let badBounceTimer = null;

    function triggerOverscrollCompare() {
      clearTimeout(badBounceTimer);
      badSheet.style.transform = "translateY(34px)";
      goodSheet.style.transform = "translateY(0px)";
      badBounceTimer = setTimeout(() => {
        badSheet.style.transform = "translateY(0px)";
      }, 650);
    }

    document.getElementById("btnTriggerScrollTest").addEventListener("click", triggerOverscrollCompare);
    document.getElementById("scrollBadViewport").addEventListener("wheel", (e) => {
      e.preventDefault();
      if (e.deltaY < 0) triggerOverscrollCompare();
    }, { passive: false });
    document.getElementById("scrollGoodViewport").addEventListener("wheel", (e) => {
      e.preventDefault();
      goodSheet.style.transform = "translateY(0px)";
      Store.showToast("✅ SkyMyMac Hard-Stop: Đã chạm đỉnh 0px, không có khoảng đen!");
    }, { passive: false });

    // Mini Live Vietnamese Telex Engine for Web Playground
    const telexInput = document.getElementById("telexPlayground");
    const telexStatus = document.getElementById("telexStatus");

    function convertTelexToken(word) {
      const rules = [
        [/vieetj/gi, "việt"],
        [/thao/gi, "thao"],
        [/tacs/gi, "tác"],
        [/sieeu/gi, "siêu"],
        [/muowtj/gi, "mượt"],
        [/caif/gi, "cài"],
        [/ddatw/gi, "đặt"],
        [/ddatwj/gi, "đặt"],
        [/khoong/gi, "không"],
        [/khongo/gi, "không"],
        [/nuoot/gi, "nuốt"],
        [/nuootj/gi, "nuốt"],
        [/chuwx/gi, "chữ"],
        [/tiengs/gi, "tiếng"],
        [/vieet/gi, "viết"],
        [/dd/gi, "đ"],
        [/aa/gi, "â"],
        [/ee/gi, "ê"],
        [/oo/gi, "ô"],
        [/aw/gi, "ă"],
        [/ow/gi, "ơ"],
        [/uw/gi, "ư"]
      ];
      let out = word;
      for (const [re, rep] of rules) out = out.replace(re, rep);
      return out;
    }

    function applyMiniTelex(val) {
      return val
        .split(" ")
        .map((tok) => convertTelexToken(tok))
        .join(" ");
    }

    telexInput.addEventListener("input", () => {
      const converted = applyMiniTelex(telexInput.value);
      if (converted !== telexInput.value) {
        telexInput.value = converted;
        telexStatus.textContent = `✓ Đã chuyển dấu tức thì: "${converted}" — không mất chữ, không lặp dấu!`;
      }
    });

    document.querySelectorAll("[data-telex]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const raw = btn.dataset.telex;
        const converted = applyMiniTelex(raw);
        telexInput.value = converted;
        telexStatus.textContent = `✓ Gõ "${raw}" → "${converted}" (0ms lag, chuẩn IDE)`;
      });
    });

    // =======================================================================
    // TAB 4: BATTERY ALDENTE SMC FLOW & PRODUCTIVITY TIER PREVIEW
    // =======================================================================
    const smcSlider = document.getElementById("smcLimitSlider");
    function updateSmcFlow() {
      const limit = Number(smcSlider.value);
      const currentBat = 80;
      document.getElementById("smcLimitVal").textContent = `${limit}%`;
      const tag = document.getElementById("smcStateTag");
      const adapterEl = document.getElementById("pfAdapter");
      const batArrow = document.getElementById("pfBatArrow");
      const batNode = document.getElementById("pfBatNode");
      const batWatt = document.getElementById("pfBatWatt");

      batNode.classList.remove("charging", "discharging");
      if (limit > currentBat) {
        tag.textContent = `Đang sạc tới ${limit}%`;
        adapterEl.textContent = "67W";
        batArrow.textContent = "→";
        batWatt.textContent = "+41W • Đang sạc";
        batNode.classList.add("charging");
      } else if (limit === currentBat) {
        tag.textContent = `Đang khoá sạc ${limit}%`;
        adapterEl.textContent = "26W";
        batArrow.textContent = "✕";
        batWatt.textContent = "0W • Giữ ngưỡng";
      } else {
        tag.textContent = `Xả nhẹ về ${limit}%`;
        adapterEl.textContent = "0W";
        batArrow.textContent = "←";
        batWatt.textContent = "-26W • Tự xả pin";
        batNode.classList.add("discharging");
      }
    }
    smcSlider.addEventListener("input", updateSmcFlow);
    updateSmcFlow();

    const prodTiers = {
      everyday: [
        { icon: "⌨️", name: "Gõ Nhanh Tiếng Việt", sub: "Telex / VNI chuẩn IDE" },
        { icon: "🖱️", name: "Cuộn Chuột 120Hz", sub: "Dừng cứng không khoảng đen" },
        { icon: "📋", name: "Lịch Sử Clipboard", sub: "Ghim & dán tức thì ⌃⇧V" },
        { icon: "📸", name: "Chụp Chú Thích & OCR", sub: "Quét chữ ảnh, ghim màn hình" },
        { icon: "🎥", name: "Quay Màn Hình MP4", sub: "Thu gọn 60 FPS không nặng máy" },
        { icon: "🌍", name: "Dịch Nhanh Toàn Máy", sub: "Bôi đen dịch ngay ⌃⇧D" },
        { icon: "📝", name: "Ghi Chú & Chấm Màu", sub: "Nháp nổi & mã HEX/RGB" }
      ],
      power: [
        { icon: "🎨", name: "Lưu XMP Camera Raw", sub: "Chụp 1 chạm giữ màu Lightroom" },
        { icon: "🔗", name: "SkyLink macOS ↔ Win", sub: "Chia sẻ Clipboard & tệp LAN" },
        { icon: "🪟", name: "Chia Cửa Sổ & Khung", sub: "Phím tắt đa màn hình chuẩn" },
        { icon: "🛡️", name: "AdBlock Hệ Thống", sub: "Chặn quảng cáo cấp DNS/Hosts" },
        { icon: "⏱️", name: "Nhắc Nghỉ Mắt 20-20-20", sub: "Đo tương tác chuột/phím thật" },
        { icon: "🧼", name: "Khoá Lau Bàn Phím", sub: "Vệ sinh máy an toàn ⌃⌥⌘L" },
        { icon: "🧹", name: "Dọn Rác & Gỡ Sạch App", sub: "6 nhóm rác & xoá plist thừa" }
      ]
    };

    function renderProdTier(tier) {
      document.getElementById("prodPreviewList").innerHTML = prodTiers[tier]
        .map((x) => `<div class="prod-chip"><b>${x.icon} ${esc(x.name)}</b><span>${esc(x.sub)}</span></div>`)
        .join("");
    }
    document.querySelectorAll(".mini-seg-btn").forEach((btn) => {
      btn.addEventListener("click", () => {
        document.querySelectorAll(".mini-seg-btn").forEach((b) => b.classList.toggle("active", b === btn));
        renderProdTier(btn.dataset.prodTier);
      });
    });
    renderProdTier("everyday");
  }

  // =========================================================================
  // 6. CURSOR-REACTIVE SPOTLIGHT GLOW & SCROLL REVEAL
  // =========================================================================
  function attachSpotlightCards() {
    document.querySelectorAll(".glass-card").forEach((card) => {
      if (card.dataset.spotBound) return;
      card.dataset.spotBound = "1";
      card.addEventListener("pointermove", (e) => {
        const rect = card.getBoundingClientRect();
        card.style.setProperty("--mx", `${e.clientX - rect.left}px`);
        card.style.setProperty("--my", `${e.clientY - rect.top}px`);
      });
    });
  }

  function setupScrollReveal() {
    const els = document.querySelectorAll(".reveal");
    if (!("IntersectionObserver" in window)) {
      els.forEach((e) => e.classList.add("visible"));
      return;
    }
    const io = new IntersectionObserver(
      (entries) => {
        entries.forEach((entry) => {
          if (entry.isIntersecting) {
            entry.target.classList.add("visible");
            io.unobserve(entry.target);
          }
        });
      },
      { threshold: 0.08 }
    );
    els.forEach((e) => io.observe(e));
  }

  // Init Everything
  hydrateSite();
  setupFeatureFilters();
  setupSimulator();
  attachSpotlightCards();
  setupScrollReveal();
  fetchLiveGitHubStats();
})();
