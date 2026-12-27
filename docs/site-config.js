/**
 * SkyMyMac Showcase Website — Single-File No-Database Configuration
 * Mọi chỉnh sửa từ trang Admin Studio (admin.html) có thể xuất trực tiếp ra file này
 * và thay thế vào thư mục `docs/` để cập nhật toàn cầu mà không cần Database hay Backend.
 */
window.SKYMAC_DEFAULT_CONFIG = {
  meta: {
    siteName: "SkyMyMac",
    tagline: "All-in-One Super Toolkit cho macOS & Windows",
    repoSlug: "fast4gvpn/SKYMYMAC",
    version: "v2.3.2",
    releaseDate: "28/12/2026",
    defaultTheme: "cyberNeon",
    enableAurora: true,
    showAnnouncement: true,
    announcementText: "Mới ra mắt v2.3.2 — Native Liquid Glass 2.0 (macOS 26 Tahoe), Bảng Tổng quan NotchNeik (Thời tiết, Lịch Âm VN, Uống nước, 5 Linh vật) & Auto-Update cho cả Windows!",
    announcementBadge: "MỚI v2.3.2"
  },

  hero: {
    eyebrow: "macOS 14–26 Tahoe Native Liquid Glass • Windows 10/11 x64 Auto-Update • Mã nguồn mở MIT",
    titleLine1: "Biến máy Mac & Windows thành",
    titleGradient: "Siêu Công Cụ All-in-One",
    subtitle: "Thay thế hơn 12 phần mềm trả phí trong 1 ứng dụng siêu nhẹ 5.5 MB: Native Liquid Glass 2.0 (NSGlassEffectView macOS 26), Bảng Tổng quan NotchNeik (Thời tiết, Lịch Âm VN, Uống nước, 5 Linh vật tương tác), Đọc/Ghi NTFS USB 3.0 (/dev/rdisk DMA gấp 3–8x), Chuột mượt lò xo 120Hz, Clipboard chuẩn Maccy & Auto-Update cho cả macOS lẫn Windows.",
    primaryCtaText: "Tải bản macOS (Apple Silicon)",
    secondaryCtaText: "Tải bản Windows x64",
    stats: [
      { value: "38+", label: "Tiện ích thiết yếu" },
      { value: "5.5 MB", label: "Siêu nhẹ, 0% CPU chờ" },
      { value: "120 FPS", label: "Native Liquid Glass 2.0" },
      { value: "0đ", label: "Miễn phí • Mã nguồn mở" }
    ]
  },

  downloads: {
    macUrl: "https://github.com/fast4gvpn/SKYMYMAC/releases/download/v2.3.2/SkyMyMac.zip",
    macFileName: "SkyMyMac.zip",
    macSize: "~5.5 MB",
    macSha256: "b7e71898c934af45a474557a433f1d93074e3aa087058cbaa712951c7bf4530f",
    winExeUrl: "https://github.com/fast4gvpn/SKYMYMAC/releases/download/v2.3.2/SkyMyMac-Windows-x64.exe",
    winZipUrl: "https://github.com/fast4gvpn/SKYMYMAC/releases/download/v2.3.2/SkyMyMac-Windows-x64.zip",
    winSize: "~72 MB (Trọn gói .NET 8)",
    releasesUrl: "https://github.com/fast4gvpn/SKYMYMAC/releases/latest",
    gatekeeperCmd: "xattr -cr /Applications/SkyMyMac.app && open /Applications/SkyMyMac.app"
  },

  features: [
    // === PHỔ THÔNG (EVERYDAY) ===
    {
      id: "skyai",
      category: "everyday",
      badge: "MỚI v2.3",
      icon: "✨",
      title: "SkyAI — Trợ lý Tai Thỏ Giọng Nói Neural",
      shortcut: "Tai Thỏ ✨",
      summary: "Trò chuyện giọng nói tự nhiên ngay lần đầu cài KHÔNG cần API Key: hỏi thời tiết thực tế, giá vàng, tỷ giá, tin tức, lịch họp, âm lịch, tình trạng pin/CPU máy Mac & đặt báo thức thật đổ chuông. Hỗ trợ Apple Intelligence (macOS 26+), Ollama cục bộ & Gemini/OpenAI đa lượt.",
      highlights: ["Giọng Neural miễn phí (Edge/Google/macOS Enhanced)", "Báo thức & Đếm ngược thật đổ chuông + giọng nhắc", "Nhìn màn hình 'Đây là gì?' & 5 nút Writing Tools dán thay thế"]
    },
    {
      id: "skyisland",
      category: "everyday",
      badge: "MỚI v2.3.2",
      icon: "🫧",
      title: "SkyIsland — Native Liquid Glass 2.0 & Bảng Tổng Quan NotchNeik",
      shortcut: "Hover Tai Thỏ",
      summary: "Kính lỏng phần cứng NSGlassEffectView gốc của macOS 26 Tahoe (khúc xạ SDF thật & tán sắc RGB bám chuột ở 120 FPS, 0% CPU app) kèm Bảng Tổng quan 2 cột trên cả macOS & Windows: Thời tiết trực tiếp Open-Meteo, Lịch Âm Việt Nam (Can Chi/Rằm/Tết), Theo dõi uống nước, 5 Linh vật tương tác (Bolitas, Neko, Pixel, Kitsune, Mochi), Lyrics ±0.5s & Gương soi Camera.",
      highlights: ["Native Liquid Glass 2.0 + 12 chủ đề phong cảnh & viền tán sắc", "Lịch Âm Việt Nam GMT+7, Thời tiết không cần API Key & Uống nước", "5 Linh vật tương tác liếc theo chuột & bấm để vuốt ve"]
    },
    {
      id: "mousefix",
      category: "everyday",
      badge: "120HZ SPRING",
      icon: "🖱️",
      title: "Mac Mouse Fix — Lò Xo Tắt Dần 120Hz & Kéo Timeline Mịn",
      shortcut: "Shift + Lăn",
      summary: "Động cơ lò xo Critically-Damped Spring (ζ = 1.0, 120Hz) mượt chuẩn Mac Mouse Fix, dừng cứng mép trang không khoảng đen. Thanh tốc độ 0.20x–4.00x, giảm chấn riêng 0.5x cho Shift + Lăn ngang (Premiere, CapCut, DaVinci, Figma) & Option + Lăn zoom từng nấc chuẩn.",
      highlights: ["Dừng cứng tại đỉnh/đáy trang, 0% giật quá đà", "Shift + Lăn ngang cực mịn cho edit timeline & Option + Lăn zoom", "Loại trừ từng app (Parsec, RustDesk, VM, Game)"]
    },
    {
      id: "gonhanh",
      category: "everyday",
      badge: "CHUẨN IDE",
      icon: "⌨️",
      title: "Bộ Gõ Tiếng Việt (Gõ Nhanh Telex / VNI)",
      shortcut: "⌃Space",
      summary: "Thuần Swift siêu nhẹ không lag, gõ tắt Snippets, bỏ dấu tự do, chuyển mũ/móc linh hoạt. Tự chuyển EN khi vào Adobe/Terminal/Code và hỗ trợ tuỳ chỉnh Delay theo từng app (Cao / Rất cao) chống nuốt chữ trên Android Studio, VS Code, Cursor & Electron.",
      highlights: ["Chống nuốt chữ & dư dấu trong IDE / JCEF / Electron", "Tự chuyển EN thông minh khi vào app thiết kế/code", "Tuỳ chỉnh Delay 5 mức & Kiểu chèn riêng từng app"]
    },
    {
      id: "clipboard",
      category: "everyday",
      badge: "CHUẨN MACCY",
      icon: "📋",
      title: "Lịch Sử Clipboard — Carbon HotKey & TeamViewer 1 Phát Ăn Ngay",
      shortcut: "⌘⇧C",
      summary: "Đăng ký phím tắt toàn cục tầng WindowServer (không lọt ⌘⇧C ra Chrome F12 trong ô Password), cửa sổ HUD nổi không cướp tiêu điểm trên mọi app Full-Screen, sửa triệt để lỗi dán ra chữ 'v' trên TeamViewer/AnyDesk/RustDesk & tự chặn lưu mật khẩu.",
      highlights: ["Hoạt động ổn định trong ô Password & app Full-Screen", "Dán chuẩn 1 lần trên TeamViewer / AnyDesk / RustDesk", "Xem trước ảnh, ghim mục & đồng bộ ngược Maccy SQLite"]
    },
    {
      id: "windowsnap",
      category: "everyday",
      badge: "CƠ BẢN",
      icon: "🪟",
      title: "Chia Cửa Sổ, Alt+Tab & Cắt/Dán Finder",
      shortcut: "⌃⌥ + Mũi tên",
      summary: "Chia đôi / chia tư / phóng to cửa sổ như Rectangle, chuyển đổi cửa sổ trực quan kèm xem trước (Alt+Tab), và mở khoá thao tác Cắt & Dán (⌘X → ⌘V) quen thuộc ngay trong Finder.",
      highlights: ["Lưu lịch sử vị trí cửa sổ & hoàn tác nhanh", "Chụp vùng màn hình & vẽ mũi tên/làm mờ Mosaic", "Tuỳ biến toàn bộ phím tắt toàn cục"]
    },
    {
      id: "menubar",
      category: "everyday",
      badge: "GỌN SẠCH",
      icon: "➖",
      title: "Thu Gọn Thanh Menu Bar (Hidden Bar)",
      shortcut: "⌥⌘B",
      summary: "Ẩn gọn các biểu tượng thừa trên thanh Menu Bar chỉ với 1 chạm hoặc phím tắt ⌥⌘B — giải phóng hoàn toàn không gian hai bên tai thỏ MacBook.",
      highlights: ["Kéo thả icon tự nhiên bằng phím ⌘", "Tự động thu gọn gọn gàng sau khi dùng"]
    },

    // === CHUYÊN SÂU (POWER USER) ===
    {
      id: "studio",
      category: "power",
      badge: "STUDIO",
      icon: "🎬",
      title: "Studio Nhanh: OCR • Chấm Màu • Quay MP4 • Nén Ảnh",
      shortcut: "⌘⇧O / ⌘⇧P / ⌘⇧R",
      summary: "Bóc chữ ảnh màn hình chuẩn Tiếng Việt/Anh bằng Apple Vision (OCR + Dịch tức thì), kính lúp chấm mã màu #HEX, quay vùng chọn màn hình xuất thẳng .MP4 60fps bằng ScreenCaptureKit & chuyển đổi/nén ảnh WebP/JPG/PNG.",
      highlights: ["OCR Tiếng Việt 0ms Offline trên Apple Silicon", "Quay vùng màn hình trực tiếp ra .MP4 mượt nhẹ", "Kính lúp chấm mã màu #HEX lưu lịch sử gần đây"]
    },
    {
      id: "skylink",
      category: "power",
      badge: "AES-256",
      icon: "🔗",
      title: "SkyLink & Cổng QR Web Drop Đa Thiết Bị",
      shortcut: "LAN / QR",
      summary: "Đồng bộ Copy–Paste 2 chiều (chữ & ảnh), Handoff mở link web và gửi tệp mã hoá AES-256-GCM tốc độ mạng LAN giữa Mac ↔ Windows ↔ iPhone ↔ Android. Quét QR bằng Camera điện thoại là gửi file ngay không cần cài app!",
      highlights: ["Mã hoá đầu-cuối AES-256-GCM + xác thực PIN 6 số", "Gửi file từ iPhone/Android qua QR không cần cài app", "Chạy hoàn toàn trong mạng nội bộ, không qua máy chủ ngoài"]
    },
    {
      id: "cameraraw",
      category: "power",
      badge: "NHIẾP ẢNH",
      icon: "📸",
      title: "Lưu XMP Camera Raw 1 Chạm (Không Cần Done)",
      shortcut: "⌥⇧S",
      summary: "Dành riêng cho nhiếp ảnh gia dùng Adobe Camera Raw (Photoshop / Bridge): lưu toàn bộ chỉnh màu XMP chỉ với 1 phím tắt mà không cần bấm Done thoát cửa sổ, kèm tự sao lưu xoay vòng XMP và nhắc lưu định kỳ chống treo máy mất công.",
      highlights: ["Chống mất hàng trăm ảnh chỉnh màu khi văng Photoshop", "Tự sao lưu xoay vòng file .xmp bảo hiểm", "Có mặt đồng bộ trên cả macOS & Windows"]
    },
    {
      id: "mouseboost",
      category: "power",
      badge: "FINDER PRO",
      icon: "⚡",
      title: "Menu Chuột Phải Finder (MouseBoost)",
      shortcut: "⌃⇧F / ⌥+Click",
      summary: "Bổ sung sức mạnh cho Finder như Windows: Tạo tệp mới (Word, Excel, Markdown, Code), dựng cây thư mục dự án, Copy đường dẫn tức thì, Mở Terminal / VS Code tại đây, Đổi tên hàng loạt & Tìm tệp trùng lặp.",
      highlights: ["Tạo nhanh file & bộ thư mục mẫu trong 1 click", "Đổi tên hàng loạt (Batch Rename) & tìm ảnh/file trùng", "Mở Terminal / Editor ngay đúng thư mục đang xem"]
    },
    {
      id: "dropshelf",
      category: "power",
      badge: "SÁNG TẠO",
      icon: "📥",
      title: "Khay Kéo-Thả (Dropover) & Ghim Ảnh Nổi",
      shortcut: "⌃⇧D / ⌘⇧2",
      summary: "Lắc nhẹ chuột khi đang kéo tệp để mở khay kính mờ chứa tạm file gom từ nhiều thư mục; và chụp bất kỳ vùng màn hình nào ghim nổi trên mọi ứng dụng để đối chiếu thiết kế, số liệu hoặc mã màu.",
      highlights: ["Gom tệp từ nhiều thư mục thả đi 1 lần cực tiện", "Ghim ảnh tham chiếu có thể zoom/chỉnh độ mờ", "Tự dọn khay gọn gàng sau khi kéo thả xong"]
    },
    {
      id: "adblock",
      category: "power",
      badge: "TOÀN MÁY",
      icon: "🛡️",
      title: "Chặn Quảng Cáo & Tracker Toàn Máy (AdBlock)",
      shortcut: "Hosts DNS",
      summary: "Chặn quảng cáo, mã theo dõi và tên miền độc hại ở tầng hệ thống (tác dụng trên mọi trình duyệt & ứng dụng), hỗ trợ chọn mức lọc, cập nhật bộ lọc tự động và quản lý danh sách ngoại lệ Whitelist.",
      highlights: ["Chặn quảng cáo không tốn RAM trình duyệt", "Bật/tắt tức thì, hỗ trợ Whitelist theo tên miền"]
    },
    {
      id: "quickactions",
      category: "power",
      badge: "HỆ THỐNG",
      icon: "🧰",
      title: "Thao Tác Nhanh & Khoá Lau Bàn Phím",
      shortcut: "⌃⌥⌘L",
      summary: "Khoá toàn bộ bàn phím & Trackpad trong 30s/60s để lau chùi vệ sinh máy không lo bấm nhầm, bật/tắt nhanh tệp ẩn Finder, làm sạch DNS Cache, tắt màn hình nhanh và khởi động lại Finder.",
      highlights: ["Khoá phím vệ sinh máy mở bằng ⌘⌥U an toàn", "Dọn rác hệ thống 6 nhóm & gỡ ứng dụng sạch triệt để"]
    },

    // === MÀN HÌNH & PHẦN CỨNG ===
    {
      id: "display",
      category: "hardware",
      badge: "BETTERDISPLAY",
      icon: "🖥️",
      title: "Quản Lý Màn Hình, HiDPI & Màn Hình Ảo (Dummy)",
      shortcut: "F1 / F2 Thông Minh",
      summary: "Chỉnh độ sáng màn hình ngoài ngay bằng phím F1/F2 theo vị trí con trỏ chuột, bật độ phân giải Retina HiDPI, chuyển 60Hz/120Hz/144Hz, xoay màn hình & tạo Màn hình ảo GPU cho điều khiển từ xa (Parsec, RustDesk, Mac mini headless).",
      highlights: ["8 preset màn hình ảo (1080p, 2K, 4K, 120Hz, Ultrawide)", "Phím khẩn cấp ⌃⌥⌘1 khôi phục màn hình tức thì"]
    },
    {
      id: "battery",
      category: "hardware",
      badge: "ALDENTE-STYLE",
      icon: "🔋",
      title: "Khoá Sạc Pin SMC, Điều Khiển Quạt & Giám Sát",
      shortcut: "60%–100%",
      summary: "Giới hạn mức sạc tối ưu trực tiếp qua AppleSMC giúp chống chai pin cho người cắm sạc lâu dài, sơ đồ công suất dòng điện thời gian thực (Adapter W → Máy + Pin), điều khiển tốc độ quạt & Task Manager đo RAM/CPU/GPU/Watt từng app.",
      highlights: ["Tự động xả pin về ngưỡng đặt sẵn thông minh", "Nhắc nghỉ mắt 20-20-20 dựa trên thao tác chuột/phím thật"]
    },
    {
      id: "ntfs",
      category: "hardware",
      badge: "DMA GẤP 3–8X",
      icon: "💾",
      title: "Đọc/Ghi NTFS USB 3.0 Tốc Độ Cao (/dev/rdisk Raw DMA)",
      shortcut: "Helper v17",
      summary: "Lõi ntfs-3g-macfuse biên dịch riêng cho Apple Silicon chạy /dev/rdisk Raw DMA (110–128 KB/t) kèm bộ cờ macFUSE tối ưu (nosyncwrites, auto_xattr, big_writes) — tăng tốc ghi ổ NTFS USB 3.0 gấp 3–8 lần, hết lỗi -8062 trên Finder và tự xả cache an toàn khi rút ổ/Sleep.",
      highlights: ["Tốc độ thực tế 60–70+ MB/s trên HDD và 250–680 MB/s trên SSD", "Cài 1 chạm không cần Brew/Terminal, hết lỗi -8062 khi copy thư mục"]
    },
    {
      id: "bluetooth",
      category: "hardware",
      badge: "AIRPODS & BT",
      icon: "🎧",
      title: "Pin Phụ Kiện Bluetooth & Khoá Chống Ồn AirPods",
      shortcut: "Auto Alert 15%",
      summary: "Hiển thị % pin thời gian thực của Magic Mouse, Magic Keyboard, Logitech, Keychron, AirPods và tự bật cảnh báo lên Tai Thỏ khi phụ kiện tụt pin dưới 15%. Khoá cố định ANC & tắt/bật Micro toàn cục (⌃⇧M).",
      highlights: ["Cảnh báo pin yếu nổi bật trên SkyIsland", "Chuyển nhanh Loa / Micro CoreAudio & Tắt Mic ⌃⇧M"]
    },

    // === WINDOWS COMPANION ===
    {
      id: "windows",
      category: "windows",
      badge: "AUTO-UPDATE",
      icon: "🪟",
      title: "SkyMyMac cho Windows 10/11 (Liquid Glass 2.0 + Auto-Update)",
      shortcut: "Alt+Space",
      summary: "Phiên bản native WPF .NET 8 trọn gói 1 tệp .exe duy nhất: SkyIsland Liquid Glass 2.0 + Bảng Tổng quan NotchNeik (Thời tiết, Lịch Âm VN, Uống nước, 5 Linh vật, Alt+Kéo vị trí), Tự động cập nhật GitHub Releases 6 giờ/lần có rollback .bak, SkyLauncher, SkyAI, Camera Raw XMP & SkyLink đồng bộ 2 chiều với Mac.",
      highlights: ["Auto-Update tự động tải & cài bản mới kèm sao lưu .bak an toàn", "SkyIsland Liquid Glass 2.0, Lịch Âm VN, 5 Linh vật & Lyrics ±0.5s"]
    }
  ],

  comparison: [
    { app: "BetterDisplay Pro", purpose: "Màn hình HiDPI, Độ sáng rời, Dummy Display", priceUsd: 18 },
    { app: "AlDente Pro", purpose: "Khoá sạc Pin SMC & Xả pin thông minh", priceUsd: 24 },
    { app: "CleanShot X", purpose: "Chụp chú thích, Ghim ảnh, OCR, Quay MP4", priceUsd: 29 },
    { app: "Alcove / Boring Notch", purpose: "Dynamic Island Tai Thỏ & Live Music", priceUsd: 16 },
    { app: "Tuxera / Paragon NTFS", purpose: "Đọc & Ghi trực tiếp ổ cứng Windows NTFS", priceUsd: 15 },
    { app: "iStat Menus", purpose: "Giám sát CPU/RAM/GPU/Pin/Quạt/Mạng", priceUsd: 12 },
    { app: "Rectangle Pro + AltTab", purpose: "Chia cửa sổ & Chuyển cửa sổ trực quan", priceUsd: 10 },
    { app: "MouseBoost Pro", purpose: "Menu chuột phải nâng cao trong Finder", priceUsd: 10 },
    { app: "Mac Mouse Fix + Dropover", purpose: "Cuộn mượt 120Hz & Khay kéo-thả tệp", priceUsd: 8 },
    { app: "Maccy + Hidden Bar + Gõ Nhanh", purpose: "Clipboard, Ẩn Menu Bar & Bộ gõ Tiếng Việt", priceUsd: 10 }
  ],

  changelog: [
    {
      version: "v2.3.2",
      date: "28/12/2026",
      tag: "Mới nhất",
      title: "Native Liquid Glass 2.0 (macOS 26 & Windows), Bảng Tổng Quan NotchNeik, Tối Ưu RAM/Lag & Windows Auto-Update",
      bullets: [
        "Kích hoạt lớp kính lỏng phần cứng NSGlassEffectView gốc của macOS 26 Tahoe (khúc xạ SDF thật, 120Hz ProMotion, ~0% CPU app) cho cả SkyIsland, Popover & cửa sổ mở rộng; bổ sung hiệu ứng Kính Lỏng 2.0 tán sắc RGB & quầng sáng bám chuột cho cả macOS & Windows.",
        "Thêm Bảng Tổng quan 2 cột chuẩn NotchNeik trên cả macOS & Windows: Thời tiết trực tiếp Open-Meteo (không cần API Key), Lịch Âm Việt Nam GMT+7 (Can Chi, Mùng 1/Rằm/Tết/Trung Thu), Theo dõi uống nước tương tác & 5 Linh vật Notch vuốt ve được (Bolitas, Neko, Pixel, Kitsune, Mochi).",
        "Sửa triệt để lag & tối ưu RAM/CPU macOS (tách hover tracking khỏi @Published, giải phóng tab ẩn, hạ timer nền xuống 2Hz khi nghỉ).",
        "Bổ sung Tự động cập nhật cho Windows (WindowsAutoUpdaterService) kiểm tra GitHub Releases định kỳ mỗi 6 giờ kèm sao lưu rollback .bak."
      ]
    },
    {
      version: "v2.3.1",
      date: "27/12/2026",
      tag: "Ổn định",
      title: "Tăng Tốc NTFS USB 3.0 (/dev/rdisk DMA), Cuộn Chuột Lò Xo 120Hz & Clipboard Chuẩn Maccy",
      bullets: [
        "Biên dịch mới lõi ntfs-3g-macfuse chạy /dev/rdisk Raw DMA (110–128 KB/t) kèm Helper v17 (nosyncwrites, nosynconclose, auto_xattr), tăng tốc ghi NTFS USB 3.0 gấp 3–8 lần và không còn lỗi -8062.",
        "Nâng cấp Mac Mouse Fix lên vật lý lò xo tắt dần tới hạn 120Hz, chuẩn hoá tốc độ 0.20x–4.00x, giảm chấn Shift+Lăn ngang cho timeline edit & Option+Lăn zoom chuẩn.",
        "Clipboard History dùng Carbon RegisterEventHotKey (không lọt ⌘⇧C ra Chrome F12 trong ô Password), cửa sổ nổi không cướp tiêu điểm và sửa dán ra chữ v trên TeamViewer.",
        "Tự động kiểm tra cập nhật định kỳ mỗi 6 giờ cho máy mở lâu ngày."
      ]
    },
    {
      version: "v2.3.0",
      date: "19/12/2026",
      tag: "Ổn định",
      title: "SkyAI Giọng Nói Neural Zero-Key, Chuột Mượt Không Khoảng Đen, Gõ Nhanh Chuẩn IDE & Phân Nhóm Tiện Ích",
      bullets: [
        "Tách Tab Tiện ích thành 2 nhóm Phổ thông (7) & Chuyên sâu (7) gọn gàng dễ dùng.",
        "SkyAI lột xác: giọng Neural miễn phí không cần API Key, hỏi thời tiết/giá vàng/tỷ giá/tin tức/lịch/máy Mac, đặt báo thức thật đổ chuông, sẵn sàng Apple Intelligence (macOS 26+) & sửa triệt để lỗi 429 Gemini Free Tier.",
        "Mac Mouse Fix 120Hz dừng cứng tại mép trang hết khoảng đen, thêm 3 mức độ mượt, Shift+Lăn cuộn ngang & ngoại lệ từng app.",
        "Bộ gõ Tiếng Việt đồng bộ chuẩn Gõ Nhanh (chống nuốt chữ trong Android Studio/VS Code/Electron + chỉnh Delay theo app) & Lưu XMP Camera Raw 1 chạm."
      ]
    },
    {
      version: "v2.2.1",
      date: "16/12/2026",
      tag: "Ổn định",
      title: "Tự dò model Gemini mới nhất, Khôi phục ⌘V & Tối ưu macOS 26 Tahoe",
      bullets: [
        "Tự động chọn model Gemini Flash Lite mới nhất & kiểm tra kết nối 1 chạm.",
        "Khôi phục hoàn chỉnh ⌘C/⌘V/⌘A trong Popover & Tai Thỏ, sửa lỗi vỡ chiều rộng Popover trên macOS 26."
      ]
    },
    {
      version: "v2.2.0",
      date: "16/12/2026",
      tag: "Tính năng lớn",
      title: "SkyAI Hybrid Pro, HUD Tai Thỏ Neon, Gương Camera & Báo Pin Bluetooth",
      bullets: [
        "Ra mắt SkyAI trực tiếp trên Tai Thỏ, HUD âm lượng/độ sáng Neon & Gương soi Camera.",
        "Kéo-thả nén Video MP4/GIF/tách nhạc trên đảo và cảnh báo pin phụ kiện Bluetooth < 15%."
      ]
    },
    {
      version: "v2.1.0",
      date: "14/12/2026",
      tag: "Đồ hoạ",
      title: "120 FPS SkyIsland Morphing, Viền Neon 360° & 12 Chủ Đề Liquid Glass",
      bullets: [
        "Thiết kế lại hoàn toàn chuyển động 120Hz ProMotion không giật khung, thêm chế độ Siêu Mượt (Reduce Effects)."
      ]
    }
  ],

  services: {
    enabled: true,
    sectionTitle: "Cộng Đồng Hỗ Trợ & Dịch Vụ Đồng Hành",
    sectionSubtitle: "SkyMyMac hoàn toàn miễn phí & mã nguồn mở. Bạn có thể tham gia cộng đồng Zalo hỗ trợ hoặc ủng hộ tác giả qua các gói tài khoản bản quyền chính hãng bảo hành Full-time.",
    zaloPhone: "08 6832 6832",
    zaloUrl: "https://zalo.me/0868326832",
    zaloGroupUrl: "https://zalo.me/g/ds7ajncilihx3uzd1syg",
    facebookUrl: "https://facebook.com/doanhphoto",
    bankName: "Techcombank",
    bankAccount: "71728888888",
    bankOwner: "Doanh (Tác giả SkyMyMac)",
    showPricingPoster: true,
    items: [
      {
        icon: "🎨",
        badge: "Phổ biến nhất",
        title: "Adobe Creative Cloud Full 20+ App + GenFill AI",
        description: "Photoshop, Premiere, After Effects, Lightroom, Illustrator... Có gói Cấp TK tiết kiệm & gói Add Chính Chủ 100GB Cloud không quét/out."
      },
      {
        icon: "☁️",
        badge: "100GB – 5TB",
        title: "Google Drive / Google One Chính Chủ",
        description: "Nâng cấp dung lượng 100GB / 200GB / 2TB / 5TB trực tiếp trên Gmail cá nhân, dữ liệu riêng tư tuyệt đối, bảo hành trọn gói."
      },
      {
        icon: "🤖",
        badge: "AI Pro",
        title: "ChatGPT Plus & Tài khoản AI / Làm việc",
        description: "ChatGPT Plus, Canva Pro, CapCut Pro và các tài khoản bản quyền phục vụ thiết kế, dựng phim, lập trình & văn phòng."
      }
    ]
  },

  faqs: [
    {
      q: "SkyMyMac có thật sự miễn phí 100% không?",
      a: "Có! Toàn bộ mã nguồn và các gói phát hành macOS & Windows đều miễn phí 100% theo giấy phép mã nguồn mở MIT, không quảng cáo, không thu phí ẩn, không thu thập dữ liệu người dùng."
    },
    {
      q: "Mở lần đầu macOS báo ứng dụng từ nhà phát triển chưa xác minh (Gatekeeper) thì làm sao?",
      a: "Vì app là dự án mã nguồn mở miễn phí chưa mua chứng chỉ Apple Developer $99/năm, bạn chỉ cần kéo SkyMyMac.app vào /Applications rồi mở Terminal chạy đúng 1 dòng lệnh: xattr -cr /Applications/SkyMyMac.app && open /Applications/SkyMyMac.app là mở bình thường mãi mãi."
    },
    {
      q: "SkyAI chưa nhập API Key có trò chuyện và nói được không?",
      a: "Có ngay lập tức! Từ bản v2.3.0, SkyAI tích hợp sẵn giọng đọc Neural tiếng Việt tự nhiên không cần Key và bộ trợ lý 3 tầng giúp hỏi giờ/âm lịch, thời tiết thực tế, tỷ giá, giá vàng, tin tức, lịch họp, kiểm tra pin/CPU máy Mac và đặt báo thức đổ chuông ngay từ lần đầu mở app."
    },
    {
      q: "Ứng dụng có chạy nặng hay hao pin không?",
      a: "Không hề. SkyMyMac viết thuần Swift / AppKit / CoreGraphics cho Apple Silicon (~5.6 MB), cơ chế dừng hoàn toàn timer khi nghỉ (0% CPU ở trạng thái chờ) và chỉ bật module nào bạn sử dụng."
    },
    {
      q: "Làm sao để chỉnh sửa nội dung website này mà không cần Database?",
      a: "Chủ website chỉ cần bấm vào nút Admin ở góc trên/cuối trang (admin.html), đăng nhập bằng mã PIN quản trị để chỉnh chữ, link tải, tính năng hoặc đồng bộ 1 chạm từ GitHub Release, rồi bấm Xuất file site-config.js thay thế vào thư mục docs/ là xong."
    }
  ],

  admin: {
    // SHA-256 của mã PIN mặc định "2026" (có thể đổi ngay trong trang Admin Studio)
    pinSha256: "158a323a7ba44870f23d96f1516dd70aa48e9a72db4ebb026b0a89e212a208ab",
    defaultPinHint: "2026"
  }
};

