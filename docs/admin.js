/**
 * SkyMyMac Admin Studio — Zero-Database Static CMS Controller
 * Supports SHA-256 PIN Gate, Live Preview (localStorage), 1-Click GitHub Sync,
 * CRUD Features/Changelog/FAQ, JSON Backup/Restore, and 1-Click site-config.js Export.
 */
(function () {
  const Store = window.SkySiteStore;
  const esc = Store.escapeHtml;
  const AUTH_SESSION_KEY = "skymymac_admin_authed_v230";

  let cfg = Store.loadConfig();
  let adminFeatCat = "all";

  // Apply site theme to Admin Studio too
  Store.applyTheme(cfg.meta.defaultTheme, false);
  document.body.classList.toggle("no-aurora", cfg.meta.enableAurora === false);

  // =========================================================================
  // 1. AUTH GATE (SHA-256 PIN)
  // =========================================================================
  const loginScreen = document.getElementById("loginScreen");
  const adminShell = document.getElementById("adminShell");
  const pinHintBox = document.getElementById("pinHintBox");
  const pinHintVal = document.getElementById("pinHintVal");

  if (cfg.admin && cfg.admin.defaultPinHint) {
    pinHintVal.textContent = cfg.admin.defaultPinHint;
  } else if (pinHintBox) {
    pinHintBox.style.display = "none";
  }

  function unlockStudio() {
    loginScreen.style.display = "none";
    adminShell.style.display = "grid";
    hydrateAllForms();
    fetchAdminGitHubStats();
  }

  if (sessionStorage.getItem(AUTH_SESSION_KEY) === "1") {
    unlockStudio();
  }

  document.getElementById("loginForm").addEventListener("submit", async (e) => {
    e.preventDefault();
    const entered = document.getElementById("pinInput").value.trim();
    const errEl = document.getElementById("loginError");
    const hashed = await Store.sha256Hex(entered);
    const expected = (cfg.admin && cfg.admin.pinSha256) || "";

    if (hashed === expected) {
      errEl.style.display = "none";
      sessionStorage.setItem(AUTH_SESSION_KEY, "1");
      unlockStudio();
      Store.showToast("🔓 Chào mừng bạn vào SkyMyMac Admin Studio!");
    } else {
      errEl.textContent = "❌ Mã PIN chưa đúng. Vui lòng kiểm tra lại.";
      errEl.style.display = "block";
    }
  });

  document.getElementById("btnLogout").addEventListener("click", () => {
    sessionStorage.removeItem(AUTH_SESSION_KEY);
    location.reload();
  });

  // =========================================================================
  // 2. NAVIGATION TABS & SAVE HELPER
  // =========================================================================
  document.querySelectorAll(".admin-nav-btn").forEach((btn) => {
    btn.addEventListener("click", () => {
      const target = btn.dataset.pane;
      document.querySelectorAll(".admin-nav-btn").forEach((b) => b.classList.toggle("active", b === btn));
      document.querySelectorAll(".admin-pane").forEach((p) => p.classList.toggle("active", p.id === target));
    });
  });

  function updateStatusBadges() {
    const isDraft = Store.hasLocalOverride();
    const sideBadge = document.getElementById("sidebarStatusBadge");
    const topPill = document.getElementById("overridePill");
    if (isDraft) {
      sideBadge.textContent = "● Đã lưu nháp cục bộ";
      sideBadge.style.color = "var(--warn)";
      topPill.textContent = "● Có thay đổi chưa xuất file";
      topPill.className = "badge-soft warn";
    } else {
      sideBadge.textContent = "✓ Bản gốc site-config.js";
      sideBadge.style.color = "var(--good)";
      topPill.textContent = "● Đồng bộ với site-config.js";
      topPill.className = "badge-soft";
    }
    document.getElementById("kpiVersion").textContent = cfg.meta.version || "—";
    document.getElementById("kpiFeatureCount").textContent = String((cfg.features || []).length);
    document.getElementById("syncRepoLabel").textContent = cfg.meta.repoSlug || "fast4gvpn/SKYMYMAC";
  }

  function persist(message) {
    Store.saveConfig(cfg);
    Store.applyTheme(cfg.meta.defaultTheme, false);
    document.body.classList.toggle("no-aurora", cfg.meta.enableAurora === false);
    updateStatusBadges();
    Store.showToast(message || "✅ Đã lưu nháp! Bấm 'Xem trang User' để kiểm tra ngay.");
  }

  // =========================================================================
  // 3. HYDRATE ALL FORMS
  // =========================================================================
  function hydrateAllForms() {
    updateStatusBadges();

    // Hero & Theme
    document.getElementById("f_showAnnouncement").checked = !!cfg.meta.showAnnouncement;
    document.getElementById("f_enableAurora").checked = cfg.meta.enableAurora !== false;
    document.getElementById("f_defaultTheme").value = cfg.meta.defaultTheme || "cyberNeon";
    document.getElementById("f_announcementBadge").value = cfg.meta.announcementBadge || "";
    document.getElementById("f_announcementText").value = cfg.meta.announcementText || "";
    document.getElementById("f_siteName").value = cfg.meta.siteName || "";
    document.getElementById("f_repoSlug").value = cfg.meta.repoSlug || "";
    document.getElementById("f_tagline").value = cfg.meta.tagline || "";
    document.getElementById("f_eyebrow").value = cfg.hero.eyebrow || "";
    document.getElementById("f_titleLine1").value = cfg.hero.titleLine1 || "";
    document.getElementById("f_titleGradient").value = cfg.hero.titleGradient || "";
    document.getElementById("f_subtitle").value = cfg.hero.subtitle || "";
    document.getElementById("f_primaryCta").value = cfg.hero.primaryCtaText || "";
    document.getElementById("f_secondaryCta").value = cfg.hero.secondaryCtaText || "";

    // 4 Hero Stats
    const statsWrap = document.getElementById("heroStatsEditor");
    statsWrap.innerHTML = (cfg.hero.stats || [])
      .map(
        (s, i) => `
      <div class="admin-list-row" style="flex-direction:column;gap:8px;margin-bottom:0;">
        <strong style="font-size:12px;color:var(--accent-3);">Thẻ #${i + 1}</strong>
        <div class="field" style="margin-bottom:0;width:100%;">
          <label>Số liệu lớn</label>
          <input type="text" data-stat-val="${i}" value="${esc(s.value)}" />
        </div>
        <div class="field" style="margin-bottom:0;width:100%;">
          <label>Nhãn mô tả</label>
          <input type="text" data-stat-lbl="${i}" value="${esc(s.label)}" />
        </div>
      </div>`
      )
      .join("");

    // Downloads
    document.getElementById("d_version").value = cfg.meta.version || "";
    document.getElementById("d_releaseDate").value = cfg.meta.releaseDate || "";
    document.getElementById("d_macUrl").value = cfg.downloads.macUrl || "";
    document.getElementById("d_macSize").value = cfg.downloads.macSize || "";
    document.getElementById("d_macSha256").value = cfg.downloads.macSha256 || "";
    document.getElementById("d_winExeUrl").value = cfg.downloads.winExeUrl || "";
    document.getElementById("d_winZipUrl").value = cfg.downloads.winZipUrl || "";
    document.getElementById("d_winSize").value = cfg.downloads.winSize || "";
    document.getElementById("d_releasesUrl").value = cfg.downloads.releasesUrl || "";
    document.getElementById("d_gatekeeperCmd").value = cfg.downloads.gatekeeperCmd || "";

    // Services
    const s = cfg.services || {};
    document.getElementById("s_enabled").checked = !!s.enabled;
    document.getElementById("s_showPricingPoster").checked = !!s.showPricingPoster;
    document.getElementById("s_sectionTitle").value = s.sectionTitle || "";
    document.getElementById("s_sectionSubtitle").value = s.sectionSubtitle || "";
    document.getElementById("s_zaloPhone").value = s.zaloPhone || "";
    document.getElementById("s_zaloUrl").value = s.zaloUrl || "";
    document.getElementById("s_zaloGroupUrl").value = s.zaloGroupUrl || "";
    document.getElementById("s_facebookUrl").value = s.facebookUrl || "";
    document.getElementById("s_bankName").value = s.bankName || "";
    document.getElementById("s_bankAccount").value = s.bankAccount || "";

    renderFeaturesAdminList();
    renderChangelogAdminList();
    renderFaqAdminList();
  }

  // =========================================================================
  // 4. SAVE HANDLERS (HERO, DOWNLOADS, SERVICES)
  // =========================================================================
  document.getElementById("f_defaultTheme").addEventListener("change", (e) => {
    Store.applyTheme(e.target.value, false);
  });

  document.getElementById("btnSaveHero").addEventListener("click", () => {
    cfg.meta.showAnnouncement = document.getElementById("f_showAnnouncement").checked;
    cfg.meta.enableAurora = document.getElementById("f_enableAurora").checked;
    cfg.meta.defaultTheme = document.getElementById("f_defaultTheme").value;
    cfg.meta.announcementBadge = document.getElementById("f_announcementBadge").value.trim();
    cfg.meta.announcementText = document.getElementById("f_announcementText").value.trim();
    cfg.meta.siteName = document.getElementById("f_siteName").value.trim() || "SkyMyMac";
    cfg.meta.repoSlug = document.getElementById("f_repoSlug").value.trim() || "fast4gvpn/SKYMYMAC";
    cfg.meta.tagline = document.getElementById("f_tagline").value.trim();

    cfg.hero.eyebrow = document.getElementById("f_eyebrow").value.trim();
    cfg.hero.titleLine1 = document.getElementById("f_titleLine1").value.trim();
    cfg.hero.titleGradient = document.getElementById("f_titleGradient").value.trim();
    cfg.hero.subtitle = document.getElementById("f_subtitle").value.trim();
    cfg.hero.primaryCtaText = document.getElementById("f_primaryCta").value.trim();
    cfg.hero.secondaryCtaText = document.getElementById("f_secondaryCta").value.trim();

    (cfg.hero.stats || []).forEach((s, i) => {
      const v = document.querySelector(`[data-stat-val="${i}"]`);
      const l = document.querySelector(`[data-stat-lbl="${i}"]`);
      if (v) s.value = v.value.trim();
      if (l) s.label = l.value.trim();
    });

    persist("✅ Đã lưu Hero & Giao diện!");
  });

  document.getElementById("btnSaveDownloads").addEventListener("click", () => {
    cfg.meta.version = document.getElementById("d_version").value.trim();
    cfg.meta.releaseDate = document.getElementById("d_releaseDate").value.trim();
    cfg.downloads.macUrl = document.getElementById("d_macUrl").value.trim();
    cfg.downloads.macSize = document.getElementById("d_macSize").value.trim();
    cfg.downloads.macSha256 = document.getElementById("d_macSha256").value.trim();
    cfg.downloads.winExeUrl = document.getElementById("d_winExeUrl").value.trim();
    cfg.downloads.winZipUrl = document.getElementById("d_winZipUrl").value.trim();
    cfg.downloads.winSize = document.getElementById("d_winSize").value.trim();
    cfg.downloads.releasesUrl = document.getElementById("d_releasesUrl").value.trim();
    cfg.downloads.gatekeeperCmd = document.getElementById("d_gatekeeperCmd").value.trim();

    // Also read edited changelog entries
    document.querySelectorAll("[data-cl-idx]").forEach((row) => {
      const idx = Number(row.dataset.clIdx);
      if (!cfg.changelog[idx]) return;
      cfg.changelog[idx].version = row.querySelector(".cl-ver").value.trim();
      cfg.changelog[idx].date = row.querySelector(".cl-date").value.trim();
      cfg.changelog[idx].title = row.querySelector(".cl-title").value.trim();
      cfg.changelog[idx].bullets = row
        .querySelector(".cl-bullets")
        .value.split("\n")
        .map((x) => x.trim())
        .filter(Boolean);
    });

    persist("✅ Đã lưu link tải & lịch sử phiên bản!");
  });

  document.getElementById("btnSaveServices").addEventListener("click", () => {
    cfg.services.enabled = document.getElementById("s_enabled").checked;
    cfg.services.showPricingPoster = document.getElementById("s_showPricingPoster").checked;
    cfg.services.sectionTitle = document.getElementById("s_sectionTitle").value.trim();
    cfg.services.sectionSubtitle = document.getElementById("s_sectionSubtitle").value.trim();
    cfg.services.zaloPhone = document.getElementById("s_zaloPhone").value.trim();
    cfg.services.zaloUrl = document.getElementById("s_zaloUrl").value.trim();
    cfg.services.zaloGroupUrl = document.getElementById("s_zaloGroupUrl").value.trim();
    cfg.services.facebookUrl = document.getElementById("s_facebookUrl").value.trim();
    cfg.services.bankName = document.getElementById("s_bankName").value.trim();
    cfg.services.bankAccount = document.getElementById("s_bankAccount").value.trim();

    document.querySelectorAll("[data-faq-idx]").forEach((row) => {
      const idx = Number(row.dataset.faqIdx);
      if (!cfg.faqs[idx]) return;
      cfg.faqs[idx].q = row.querySelector(".faq-q-in").value.trim();
      cfg.faqs[idx].a = row.querySelector(".faq-a-in").value.trim();
    });

    persist("✅ Đã lưu thông tin Hỗ trợ, Liên hệ & FAQ!");
  });

  // =========================================================================
  // 5. FEATURES CRUD MANAGER
  // =========================================================================
  const catNames = {
    everyday: "⭐ Phổ thông",
    power: "⚡ Chuyên sâu",
    hardware: "🖥️ Phần cứng",
    windows: "🪟 Windows"
  };

  function renderFeaturesAdminList() {
    const container = document.getElementById("featuresAdminList");
    const items = (cfg.features || [])
      .map((f, realIdx) => ({ f, realIdx }))
      .filter(({ f }) => adminFeatCat === "all" || f.category === adminFeatCat);

    if (!items.length) {
      container.innerHTML = `<div class="glass-card" style="color:var(--text-muted);text-align:center;">Chưa có tính năng nào trong nhóm này.</div>`;
      return;
    }

    container.innerHTML = items
      .map(
        ({ f, realIdx }) => `
      <div class="admin-list-row">
        <div style="flex:1;min-width:0;">
          <div style="display:flex;flex-wrap:wrap;align-items:center;gap:8px;margin-bottom:4px;">
            <span style="font-size:18px;">${esc(f.icon || "✨")}</span>
            <strong>${esc(f.title)}</strong>
            <span class="feat-badge">${esc(catNames[f.category] || f.category)}</span>
            ${f.badge ? `<span class="feat-shortcut">${esc(f.badge)}</span>` : ""}
          </div>
          <div style="font-size:12.5px;color:var(--text-muted);">${esc(f.summary)}</div>
        </div>
        <div style="display:flex;gap:6px;flex-shrink:0;">
          <button type="button" class="btn btn-sm" data-feat-up="${realIdx}" title="Đưa lên">↑</button>
          <button type="button" class="btn btn-sm" data-feat-edit="${realIdx}">Sửa</button>
          <button type="button" class="btn btn-sm" data-feat-del="${realIdx}" style="color:#fca5a5;">Xoá</button>
        </div>
      </div>`
      )
      .join("");
  }

  document.querySelectorAll("#adminFeatFilter .filter-pill").forEach((btn) => {
    btn.addEventListener("click", () => {
      adminFeatCat = btn.dataset.cat;
      document.querySelectorAll("#adminFeatFilter .filter-pill").forEach((b) => b.classList.toggle("active", b === btn));
      renderFeaturesAdminList();
    });
  });

  function openFeatureEditor(idx) {
    const card = document.getElementById("featureEditorCard");
    card.style.display = "block";
    document.getElementById("fe_index").value = String(idx);
    if (idx >= 0 && cfg.features[idx]) {
      const f = cfg.features[idx];
      document.getElementById("featEditorHeading").textContent = `Chỉnh sửa: ${f.title}`;
      document.getElementById("fe_title").value = f.title || "";
      document.getElementById("fe_category").value = f.category || "everyday";
      document.getElementById("fe_icon").value = f.icon || "✨";
      document.getElementById("fe_badge").value = f.badge || "";
      document.getElementById("fe_shortcut").value = f.shortcut || "";
      document.getElementById("fe_summary").value = f.summary || "";
      document.getElementById("fe_highlights").value = (f.highlights || []).join("\n");
    } else {
      document.getElementById("featEditorHeading").textContent = "Thêm tính năng mới";
      document.getElementById("fe_title").value = "";
      document.getElementById("fe_category").value = adminFeatCat === "all" ? "everyday" : adminFeatCat;
      document.getElementById("fe_icon").value = "✨";
      document.getElementById("fe_badge").value = "MỚI";
      document.getElementById("fe_shortcut").value = "";
      document.getElementById("fe_summary").value = "";
      document.getElementById("fe_highlights").value = "";
    }
    card.scrollIntoView({ behavior: "smooth", block: "nearest" });
  }

  document.getElementById("btnNewFeature").addEventListener("click", () => openFeatureEditor(-1));
  document.getElementById("btnCancelFeatEdit").addEventListener("click", () => {
    document.getElementById("featureEditorCard").style.display = "none";
  });

  document.getElementById("btnCommitFeat").addEventListener("click", () => {
    const idx = Number(document.getElementById("fe_index").value);
    const title = document.getElementById("fe_title").value.trim();
    if (!title) {
      Store.showToast("⚠️ Vui lòng nhập tên tính năng!");
      return;
    }
    const obj = {
      id: idx >= 0 && cfg.features[idx] ? cfg.features[idx].id : `feat_${Date.now()}`,
      category: document.getElementById("fe_category").value,
      icon: document.getElementById("fe_icon").value.trim() || "✨",
      badge: document.getElementById("fe_badge").value.trim(),
      shortcut: document.getElementById("fe_shortcut").value.trim(),
      title,
      summary: document.getElementById("fe_summary").value.trim(),
      highlights: document
        .getElementById("fe_highlights")
        .value.split("\n")
        .map((x) => x.trim())
        .filter(Boolean)
    };
    if (idx >= 0) {
      cfg.features[idx] = obj;
    } else {
      cfg.features.unshift(obj);
    }
    document.getElementById("featureEditorCard").style.display = "none";
    renderFeaturesAdminList();
    persist(idx >= 0 ? "✅ Đã cập nhật tính năng!" : "✅ Đã thêm tính năng mới!");
  });

  document.getElementById("featuresAdminList").addEventListener("click", (e) => {
    const editBtn = e.target.closest("[data-feat-edit]");
    if (editBtn) {
      openFeatureEditor(Number(editBtn.dataset.featEdit));
      return;
    }
    const upBtn = e.target.closest("[data-feat-up]");
    if (upBtn) {
      const i = Number(upBtn.dataset.featUp);
      if (i > 0) {
        const tmp = cfg.features[i - 1];
        cfg.features[i - 1] = cfg.features[i];
        cfg.features[i] = tmp;
        renderFeaturesAdminList();
        persist("⬆️ Đã đẩy thứ tự tính năng lên!");
      }
      return;
    }
    const delBtn = e.target.closest("[data-feat-del]");
    if (delBtn) {
      const i = Number(delBtn.dataset.featDel);
      if (confirm(`Xoá tính năng "${cfg.features[i]?.title}"?`)) {
        cfg.features.splice(i, 1);
        renderFeaturesAdminList();
        persist("🗑️ Đã xoá tính năng!");
      }
    }
  });

  // =========================================================================
  // 6. CHANGELOG & FAQ INLINE LISTS
  // =========================================================================
  function renderChangelogAdminList() {
    const el = document.getElementById("changelogAdminList");
    el.innerHTML = (cfg.changelog || [])
      .map(
        (c, i) => `
      <div class="admin-list-row" data-cl-idx="${i}" style="flex-direction:column;">
        <div class="field-grid" style="width:100%;">
          <div class="field" style="margin-bottom:0;"><label>Version</label><input type="text" class="cl-ver" value="${esc(c.version)}" /></div>
          <div class="field" style="margin-bottom:0;"><label>Ngày</label><input type="text" class="cl-date" value="${esc(c.date)}" /></div>
        </div>
        <div class="field" style="width:100%;margin-bottom:0;"><label>Tiêu đề bản cập nhật</label><input type="text" class="cl-title" value="${esc(c.title)}" /></div>
        <div class="field" style="width:100%;margin-bottom:0;"><label>Nội dung thay đổi (mỗi dòng 1 ý)</label><textarea class="cl-bullets">${esc((c.bullets || []).join("\n"))}</textarea></div>
        <button type="button" class="btn btn-sm" data-cl-del="${i}" style="color:#fca5a5;">Xoá bản này</button>
      </div>`
      )
      .join("");
  }

  document.getElementById("btnAddChangelog").addEventListener("click", () => {
    cfg.changelog.unshift({
      version: cfg.meta.version || "v2.4.0",
      date: new Date().toLocaleDateString("vi-VN"),
      title: "Cập nhật mới",
      bullets: ["Mô tả cải tiến mới tại đây..."]
    });
    renderChangelogAdminList();
    persist("✅ Đã thêm mục Changelog mới!");
  });

  document.getElementById("changelogAdminList").addEventListener("click", (e) => {
    const btn = e.target.closest("[data-cl-del]");
    if (!btn) return;
    cfg.changelog.splice(Number(btn.dataset.clDel), 1);
    renderChangelogAdminList();
    persist("🗑️ Đã xoá mục Changelog!");
  });

  function renderFaqAdminList() {
    const el = document.getElementById("faqAdminList");
    el.innerHTML = (cfg.faqs || [])
      .map(
        (f, i) => `
      <div class="admin-list-row" data-faq-idx="${i}" style="flex-direction:column;">
        <div class="field" style="width:100%;margin-bottom:0;"><label>Câu hỏi #${i + 1}</label><input type="text" class="faq-q-in" value="${esc(f.q)}" /></div>
        <div class="field" style="width:100%;margin-bottom:0;"><label>Câu trả lời</label><textarea class="faq-a-in">${esc(f.a)}</textarea></div>
        <button type="button" class="btn btn-sm" data-faq-del="${i}" style="color:#fca5a5;">Xoá FAQ</button>
      </div>`
      )
      .join("");
  }

  document.getElementById("btnAddFaq").addEventListener("click", () => {
    cfg.faqs.push({ q: "Câu hỏi mới?", a: "Câu trả lời chi tiết tại đây." });
    renderFaqAdminList();
    persist("✅ Đã thêm câu hỏi FAQ mới!");
  });

  document.getElementById("faqAdminList").addEventListener("click", (e) => {
    const btn = e.target.closest("[data-faq-del]");
    if (!btn) return;
    cfg.faqs.splice(Number(btn.dataset.faqDel), 1);
    renderFaqAdminList();
    persist("🗑️ Đã xoá câu hỏi FAQ!");
  });

  // =========================================================================
  // 7. LIVE GITHUB STATS & 1-CLICK RELEASE SYNC
  // =========================================================================
  async function fetchAdminGitHubStats() {
    const slug = cfg.meta.repoSlug || "fast4gvpn/SKYMYMAC";
    const reportEl = document.getElementById("ghAssetsReport");
    try {
      const [repoRes, relRes] = await Promise.all([
        fetch(`https://api.github.com/repos/${slug}`),
        fetch(`https://api.github.com/repos/${slug}/releases?per_page=10`)
      ]);
      if (repoRes.ok) {
        const repo = await repoRes.json();
        document.getElementById("kpiStars").textContent = (repo.stargazers_count ?? 0).toLocaleString("vi-VN");
      }
      if (relRes.ok) {
        const releases = await relRes.json();
        let totalDl = 0;
        releases.forEach((r) => (r.assets || []).forEach((a) => (totalDl += Number(a.download_count || 0))));
        document.getElementById("kpiDownloads").textContent = totalDl.toLocaleString("vi-VN");

        if (releases[0]) {
          const latest = releases[0];
          const assetLines = (latest.assets || [])
            .map((a) => `• ${a.name} (${(a.size / 1048576).toFixed(1)} MB) — ${a.download_count} lượt tải`)
            .join("<br/>");
          reportEl.innerHTML = `Release mới nhất trên GitHub: <strong style="color:var(--accent-3);">${esc(latest.tag_name)}</strong><br/>${assetLines || "Chưa có file đính kèm."}`;
        }
      }
    } catch {
      reportEl.textContent = "Không thể kết nối GitHub API (offline hoặc hết hạn mức API tạm thời). Bạn vẫn có thể chỉnh thủ công bình thường.";
    }
  }

  document.getElementById("btnSyncGitHub").addEventListener("click", async () => {
    const slug = cfg.meta.repoSlug || "fast4gvpn/SKYMYMAC";
    Store.showToast("🔄 Đang đồng bộ từ GitHub Releases...");
    try {
      const res = await fetch(`https://api.github.com/repos/${slug}/releases/latest`);
      if (!res.ok) throw new Error(`HTTP ${res.status}`);
      const rel = await res.json();

      cfg.meta.version = rel.tag_name || cfg.meta.version;
      if (rel.published_at) {
        cfg.meta.releaseDate = new Date(rel.published_at).toLocaleDateString("vi-VN");
      }
      cfg.downloads.releasesUrl = rel.html_url || cfg.downloads.releasesUrl;

      for (const a of rel.assets || []) {
        const name = (a.name || "").toLowerCase();
        if (name === "skymymac.zip" || (name.includes("mac") && name.endsWith(".zip") && !name.includes("win"))) {
          cfg.downloads.macUrl = a.browser_download_url;
          cfg.downloads.macSize = `~${(a.size / 1048576).toFixed(1)} MB`;
        } else if (name.endsWith(".exe")) {
          cfg.downloads.winExeUrl = a.browser_download_url;
          cfg.downloads.winSize = `~${(a.size / 1048576).toFixed(0)} MB (Trọn gói .NET 8)`;
        } else if (name.includes("win") && name.endsWith(".zip")) {
          cfg.downloads.winZipUrl = a.browser_download_url;
        }
      }

      hydrateAllForms();
      persist(`🎉 Đã đồng bộ thành công bản ${cfg.meta.version} từ GitHub!`);
    } catch (err) {
      Store.showToast(`❌ Đồng bộ thất bại: ${err.message}`);
    }
  });

  // =========================================================================
  // 8. EXPORT site-config.js, JSON BACKUP/RESTORE, CHANGE PIN & RESET
  // =========================================================================
  function exportConfigJS() {
    const code = Store.generateExportJS(cfg);
    Store.downloadTextFile("site-config.js", code, "application/javascript;charset=utf-8");
    Store.showToast("💾 Đã tải về site-config.js — hãy chép đè vào thư mục docs/!");
  }

  document.getElementById("btnExportConfigJS").addEventListener("click", exportConfigJS);
  document.getElementById("btnSidebarExport").addEventListener("click", exportConfigJS);
  document.getElementById("btnCopyConfigJS").addEventListener("click", () => {
    Store.copyText(Store.generateExportJS(cfg), "📋 Đã sao chép toàn bộ nội dung site-config.js!");
  });

  document.getElementById("btnExportJson").addEventListener("click", () => {
    Store.downloadTextFile(
      `skymymac-backup-${cfg.meta.version || "config"}.json`,
      JSON.stringify(cfg, null, 2),
      "application/json;charset=utf-8"
    );
    Store.showToast("🗂️ Đã xuất bản sao lưu JSON!");
  });

  document.getElementById("importJsonFile").addEventListener("change", (e) => {
    const file = e.target.files?.[0];
    if (!file) return;
    const reader = new FileReader();
    reader.onload = () => {
      try {
        const parsed = JSON.parse(String(reader.result));
        if (!parsed.meta || !parsed.hero) throw new Error("Cấu trúc JSON không hợp lệ");
        cfg = parsed;
        hydrateAllForms();
        persist("📥 Đã khôi phục cấu hình từ file JSON!");
      } catch (err) {
        Store.showToast(`❌ Lỗi đọc JSON: ${err.message}`);
      }
    };
    reader.readAsText(file);
    e.target.value = "";
  });

  document.getElementById("btnChangePin").addEventListener("click", async () => {
    const cur = document.getElementById("pinCurrent").value.trim();
    const next = document.getElementById("pinNew").value.trim();
    if (next.length < 4) {
      Store.showToast("⚠️ Mã PIN mới cần tối thiểu 4 ký tự!");
      return;
    }
    const curHash = await Store.sha256Hex(cur);
    if (curHash !== cfg.admin.pinSha256) {
      Store.showToast("❌ Mã PIN hiện tại không chính xác!");
      return;
    }
    cfg.admin.pinSha256 = await Store.sha256Hex(next);
    cfg.admin.defaultPinHint = "";
    document.getElementById("pinCurrent").value = "";
    document.getElementById("pinNew").value = "";
    persist("🔐 Đã đổi mã PIN thành công! Nhớ bấm 'Xuất site-config.js' để lưu vĩnh viễn.");
  });

  document.getElementById("btnHardReset").addEventListener("click", () => {
    if (!confirm("Xoá toàn bộ bản chỉnh sửa nháp trong trình duyệt và quay về bản gốc site-config.js?")) return;
    cfg = Store.resetConfig();
    hydrateAllForms();
    Store.showToast("♻️ Đã khôi phục về cấu hình gốc!");
  });
})();
