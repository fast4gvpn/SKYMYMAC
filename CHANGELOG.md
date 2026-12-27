# 📜 Lịch sử phiên bản SkyMyMac (macOS & Windows)

Tài liệu này ghi nhận toàn bộ tính năng mới, bản sửa lỗi và cải tiến qua từng phiên bản phát hành chính thức tại [GitHub Releases](https://github.com/fast4gvpn/SKYMYMAC/releases).

---

## v2.3.2 (2026-12-28) — Native Liquid Glass 2.0, Bảng Tổng Quan NotchNeik (macOS & Windows), Giảm RAM/Lag & Windows Auto-Update

### Native Liquid Glass 2.0 (macOS 26 Tahoe & Windows)
- **macOS 26+ (`NSGlassEffectView` gốc cấp WindowServer):** Tự động dùng lớp kính lỏng phần cứng của Apple cho cả SkyIsland (`style = .clear`), Popover và cửa sổ mở rộng (`style = .regular`) — khúc xạ SDF thật & tán sắc quang học thật ở 120 Hz ProMotion với ~0% CPU app, tự fallback mượt sang `NSVisualEffectView` trên macOS 14–15.
- **Chế độ viền mới `Kính Lỏng 2.0` (`liquidPrism`) trên cả macOS & Windows:** Mặt vát thấu kính SDF, tán sắc RGB theo pháp tuyến viền, phản xạ hai thùy (mặt đón sáng + 85% thành sau đối diện) và quầng tụ sáng chạy theo con trỏ chuột theo thời gian thực.

### Nâng cấp Tai Thỏ theo phong cách NotchNeik (đồng bộ cả macOS & Windows)
- **Bảng Tổng quan 2 cột (Notch Dashboard):** Xem nhanh **Thời tiết trực tiếp** (Open-Meteo miễn phí không cần API Key, tự định vị IP hoặc đổi thành phố), **Lịch Âm Việt Nam** chuẩn GMT+7 (Can Chi năm/ngày, Mùng 1, Ngày Rằm, Tết, Trung Thu, Giỗ Tổ), **Theo dõi uống nước tương tác** (`+250ml / −250ml`, thanh tiến độ, tự reset mỗi ngày) và **5 Linh vật Notch tương tác** (`Bolitas`, `Neko`, `Pixel`, `Kitsune`, `Mochi` — chớp mắt, liếc theo chuột, nhún theo nhịp nhạc và bấm để vuốt ve).
- **Windows SkyIsland nâng cấp:** Bổ sung chỉnh bù độ trễ lời bài hát `−0.5s / +0.5s`, giữ `Alt + kéo chuột trái` để di chuyển tự do vị trí Notch, nhấp chuột phải đổi nhanh hiệu ứng viền.

### Tối ưu RAM / CPU & Windows Auto-Update
- **Khắc phục triệt để giật lag & tối ưu bộ nhớ macOS:** Tách tracking chuột sang `@State` nội bộ (dừng bắn `objectWillChange` 120 Hz toàn app), giải phóng cây View các tab không mở khỏi RAM, bỏ `TimelineView` 30fps ở chế độ Kính Lỏng 2.0 và hạ nhịp timer nền xuống 2 Hz khi không phát nhạc.
- **Tự động cập nhật cho Windows (`WindowsAutoUpdaterService`):** Tự kiểm tra bản mới từ GitHub Releases lúc khởi động và định kỳ mỗi 6 giờ, kiểm tra host HTTPS + header PE (`MZ`), tải & thay thế `.exe` an toàn kèm sao lưu `.bak` rollback tự động.
- Nâng bộ kiểm thử tự động lên **85/85 unit tests pass**.

---

## v2.3.1 (2026-12-27) — Tăng Tốc NTFS USB 3.0 Gấp 3–8x (/dev/rdisk Raw DMA), Chuột Mượt Lò Xo 120Hz & Clipboard Chuẩn Maccy

### Tăng tốc Đọc/Ghi Ổ NTFS USB 3.0 (`/dev/rdisk` Raw DMA + Helper v17)
- **Biên dịch lại lõi `ntfs-3g-macfuse` cho Apple Silicon (Universal `arm64 + x86_64`):** Tự động chuyển luồng I/O từ `/dev/diskXsY` (bị XNU chặt gói 16 KB/lần gây tụt còn ~11–25 MB/s) sang **`/dev/rdiskXsY` Raw DMA** (kích thước gói tăng lên `110–128 KB/t`, đo thực tế tăng gấp 3–8 lần — đạt `60–70+ MB/s` trên HDD cơ và `250–680+ MB/s` trên ảnh đĩa/SSD) kèm lớp căn chỉnh sector 512B/4KB an toàn và `DKIOCSYNCHRONIZECACHE`.
- **Tối ưu cờ mount macFUSE (`Helper v17`):** Dùng đúng cặp cờ thật của macFUSE `nosyncwrites,nosynconclose,auto_xattr,big_writes,iosize=1048576,max_write=131072,noatime,daemon_timeout=600` (tắt hẳn ghi đồng bộ cưỡng bức nhưng giữ `auto_xattr` để Finder copy thư mục mượt không lỗi `-8062`, vẫn tự chạy `/bin/sync` khi Eject và trước khi Sleep).
- **Cập nhật 1 chạm cho mọi máy đang dùng bản cũ:** Khi bấm **"Cài lại Helper"** (v17), bộ cài sẽ tự thay luôn `/usr/local/bin/ntfs-3g-macfuse` sang bản `/dev/rdisk` tốc độ cao mà không cần cài lại macFUSE.

### Nâng cấp Mac Mouse Fix — Vật lý Lò Xo Tắt Dần Tới Hạn 120Hz & Kéo Timeline Chính Xác
- **Động cơ cuộn lò xo `Critically-Damped Spring` (ζ = 1.0, 120Hz):** Trượt mượt chuẩn Mac Mouse Fix, không giật frame đầu, 0% quá đà, vẫn giữ dừng cứng tại đỉnh/đáy trang không tạo khoảng đen.
- **Chuẩn hoá nấc con lăn về đơn vị `±1`** (loại bỏ lỗi nhân đôi gia tốc của macOS HID), mở rộng thanh tốc độ xuống **`0.20x – 4.00x`** (mặc định `1.00x`), giảm chấn riêng **`0.5x` cho `Shift + Lăn` ngang** (kéo timeline Premiere / CapCut / DaVinci / Figma cực mịn) và tự bỏ qua đà trượt khi giữ **`Option + Lăn`** để zoom timeline từng nấc chuẩn.

### Sửa triệt để Clipboard History (Chuẩn Maccy — Ô Password, Full-Screen & TeamViewer)
- **Đăng ký phím tắt toàn cục qua Carbon `RegisterEventHotKey`:** Hoạt động ở tầng WindowServer ngay cả trong ô nhập mật khẩu (`IsSecureEventInputEnabled()`), khắc phục hoàn toàn lỗi bấm `⌘⇧C` bị lọt sang Chrome mở DevTools (`F12`).
- **Khung `ClipboardHUDPanel` không cướp tiêu điểm (`.nonactivatingPanel`):** Đè lên mọi ứng dụng Full-Screen, mọi Space, luôn mở đúng màn hình có con trỏ chuột mà không làm mất focus app phía sau.
- **Dán 1 phát ăn ngay trên TeamViewer / AnyDesk / RustDesk:** Chờ đồng bộ clipboard thích ứng (`160ms` cho remote desktop), nhả phím dư và gửi đầy đủ chuỗi `flagsChanged` Left Command (`NX_DEVICELCMDKEYMASK`) → `V` Down → `V` Up → Command Up, hết hẳn lỗi dán lần đầu ra chữ `v`.

### Tự Động Cập Nhật & Website Giới Thiệu
- **Kiểm tra cập nhật định kỳ mỗi 6 giờ** trong `AppUpdaterManager` (bên cạnh lần kiểm tra lúc mở máy) để máy Mac mở liên tục nhiều ngày vẫn nhận thông báo bản mới tự động.
- Bổ sung website giới thiệu tĩnh + Admin Studio không cần database trong thư mục `docs/` và nâng bộ kiểm thử lên **82/82 unit tests pass**.

---

## v2.3.0 (2026-12-19) — SkyAI Giọng Nói Neural Zero-Key, Chuột Mượt Không Khoảng Đen, Gõ Nhanh Chuẩn IDE, Phân Nhóm Tiện Ích & Camera Raw XMP 🚀

### 🧭 Sắp Xếp Lại Tab *Tiện Ích* Gọn Gàng Theo Mức Độ Người Dùng
- **Tách gọn 14 thẻ tiện ích thành 2 phân nhóm cân đối (`UniformSegmentedBar`)** ngay trên đầu tab *Tiện ích*:
  - **Phổ thông (7):** *Bộ gõ Tiếng Việt (Gõ Nhanh), Mac Mouse Fix, SkyAI, Dynamic Island Tai Thỏ, Lịch sử Clipboard, Cửa sổ & Phím tắt, Thu gọn Menu Bar* — gọn nhẹ, bật là dùng ngay hằng ngày.
  - **Chuyên sâu (7):** *Studio Nhanh (OCR / Chấm màu / Quay MP4 / Nén ảnh), SkyLink & QR đa thiết bị, Menu Chuột Phải Finder (MouseBoost), Khay Kéo-Thả & Ghim ảnh nổi, Lưu XMP Camera Raw, Chặn quảng cáo AdBlock, Thao tác nhanh Mac*.

### 🤖 Lột Xác `SkyAI` — Trò Chuyện Giọng Nói Tự Nhiên Zero-Key, Báo Thức Thật & Apple Intelligence
- **Giọng nói Neural mượt ngay từ lần đầu cài (KHÔNG cần API Key):** Tự động sử dụng chuỗi giọng đọc **Edge Neural (`Hoài My` / `Nam Minh` / `Ava`) → Google Voice MP3 → macOS Premium/Enhanced Offline** (lọc sạch Markdown/emoji, sửa lỗi kẹt nút Dừng, có nút **▶ Nghe thử**), kèm tùy chọn nâng cao **Gemini Native Voice** & **OpenAI Voice**.
- **Trò chuyện & hỏi đáp thực tế 3 tầng (chạy tốt cả khi chưa nhập Key):**
  - **Tầng 1 (0ms Offline):** Trò chuyện thân thiện, ngày giờ & **Âm lịch Việt Nam**, đọc **Lịch họp hôm nay/ngày mai** (`EventKit`), hỏi tình trạng thật máy Mac (Pin/độ chai, Nhiệt độ CPU, RAM & top app nặng, Pin phụ kiện Bluetooth, Wi-Fi, bài nhạc đang phát), toán nói tự nhiên & đổi đơn vị (`°C/°F`, `km/dặm`, `inch/cm`, `%`).
  - **Tầng 1.5 (Online miễn phí 100%, không cần Key):** Thời tiết thực tế (`Open-Meteo`), tỷ giá ngoại tệ (`open.er-api.com`), giá vàng thế giới + tin tức Google News VN RSS, dịch nhanh, điểm tin VnExpress RSS và Wikipedia Tiếng Việt.
  - **Tầng 2:** Tích hợp sẵn **Apple Intelligence On-Device (`FoundationModels` cho macOS 26+)**, tự phát hiện **Ollama cục bộ**, cùng **hội thoại nhiều lượt (Multi-turn)** cho Gemini / OpenAI / Custom API.
- **Sửa triệt để lỗi Gemini Free Tier báo hết hạn mức oan (HTTP 429) khi hỏi tin thực tế:** Tự động nhận diện giới hạn `google_search` trả phí của Free Tier, chuyển sang nạp dữ liệu tìm kiếm thực tế miễn phí (Google News VN + Giá vàng XAU live) rồi gọi `gemini-3.5-flash-lite` hoàn toàn miễn phí kèm nguồn tham khảo bấm mở được.
- **Thao tác Báo thức & Đếm ngược thật trên Tai Thỏ:** Hỗ trợ đặt báo thức theo giờ thực (*"Đặt báo thức 7 giờ 30 sáng"*), đếm ngược đủ giây/phút/giờ (*"Đếm ngược 30 giây"*, *"Hẹn 1 phút 30 giây"*), đổ chuông 3 hồi + đọc giọng nhắc khi tới giờ, và hỗ trợ Gemini tự đặt qua thẻ lệnh `[[ACTION:alarm:...]]` / `[[ACTION:countdown_sec:...]]`.
- **Chế độ Trò chuyện rảnh tay (Hands-free Voice Chat) & sửa lỗi gửi trùng 2 lần** từ callback `SFSpeechRecognizer`.

### 🖱️ Nâng Cấp `Mac Mouse Fix` — Cuộn Mượt 120Hz Không Khoảng Đen Kịch Trần
- **Hết hoàn toàn khoảng đen kéo giãn quá mép trang (Rubber-banding):** Đặt mặc định `scrollPhase = 0` & `momentumPhase = 0` (vẫn giữ cuộn mượt từng pixel 120Hz), chạm đỉnh/đáy dừng cứng chuẩn Mac Mouse Fix và hết lỗi lỡ vuốt Back/Forward trình duyệt; bổ sung công tắc bật lại hiệu ứng nảy mép kiểu Trackpad cho ai thích.
- **Đường cong gia tốc mượt liên tục + 3 preset độ mượt** (*Sắc nét / Mượt chuẩn / Trượt dài*), **Giữ `Shift + Lăn` để cuộn ngang mượt** (Excel / Figma / Timeline / Camera Raw), và **Ngoại lệ theo ứng dụng** (mặc định loại trừ Parsec / RustDesk / TeamViewer / VM + nút 1 chạm loại trừ app vừa dùng).

### ⌨️ Sửa Bộ Gõ Tiếng Việt (`Gõ Nhanh`) Chuẩn IDE & Chống Nuốt / Dư Chữ
- **Sửa lỗi đẩy dấu sang nguyên âm lặp (`caìi`, `maýy`)** trong `VietnameseInputEngine` khi lỡ gõ dư nguyên âm sau từ đã bỏ dấu.
- **Đồng bộ cơ chế chèn phím 1:1 theo Gõ Nhanh (`khaphanspace/gonhanh.org`):** Khôi phục gửi qua `.cgSessionEventTap` với cụm Unicode nguyên khối + mức delay **Rất cao `(12/25/12ms + 20ms settle)`** cho Android Studio / Antigravity / Notion / Claude Desktop và **Cao `(8/25/8ms)`** cho JetBrains / VS Code / Cursor / Terminal — trị dứt điểm lỗi nuốt chữ (`thao tacs → thao tc`) và rớt Backspace (`caài / maáy`).
- **Thêm tuỳ chỉnh Delay & Kiểu chèn theo từng App** (`Không / Thấp / Vừa / Cao / Rất cao`) ngay trong thẻ Bộ gõ Tiếng Việt.

### 📸 Camera Raw XMP, Bảo Mật Hệ Thống & Nâng Cấp Windows
- **Lưu XMP Adobe Camera Raw 1 chạm (`⌥⇧S` — macOS & Windows):** Lưu toàn bộ ảnh trong Camera Raw không cần bấm Done, chống mất màu khi treo Photoshop/Bridge, kèm tự động sao lưu xoay vòng XMP và nhắc lưu định kỳ.
- **SkyLauncher Spotlight (`Alt+Space`) trên Windows**, nâng cấp mã hoá **AES-GCM + AAD** cho SkyLink & Web Drop, gia cố bảo mật bộ cập nhật / Helper phần cứng / Dọn dẹp hệ thống (bổ sung bộ kiểm thử `AuditHardeningTests`, `CameraRawXmpTests`, `WebDropSafetyTests` — tổng **80/80 unit tests pass**).

---

## v2.2.1 (2026-12-16) — Sửa lỗi kết nối SkyAI Gemini, phím tắt `⌘V` & vỡ Popover trên macOS 26 Tahoe 🛠️
### 🤖 Nâng cấp & Sửa lỗi kết nối `SkyAI` (macOS & Windows)
- **Tự động nâng cấp & tự dò model Google Gemini:** Chuyển model mặc định sang `gemini-3.5-flash-lite` (khắc phục lỗi Google ngừng hỗ trợ `gemini-2.5-flash` cho key mới), đồng thời tự động gọi `/v1beta/models` dò model khả dụng và thử lại ngầm khi Google đổi tên model trong tương lai.
- **Giao diện cài đặt SkyAI tinh gọn & rõ ràng hơn:**
  - Bỏ chữ `Copilot`, đổi tên gọn thành **`SkyAI`** / **`SkyAI — Trợ lý Tai Thỏ`**.
  - Ẩn ô nhập `Model` mặc định cho Gemini & OpenAI (chỉ cần dán API Key là dùng ngay; tuỳ chọn chỉnh tay nằm gọn trong mục **`Nâng cao ▾`**).
  - Thêm nút **`Lưu & Kiểm tra`** (test kết nối thật, tự báo model đang dùng hoặc cảnh báo lỗi Tiếng Việt rõ ràng), nút **con mắt (`👁`)** hiện/ẩn key và nút **`Dán`** 1 chạm.

### ⌨️ Sửa phím tắt `⌘V` / `⌘C` / `⌘A` & Lỗi vỡ Popover trên macOS 26 (Tahoe)
- **Khôi phục đầy đủ `⌘V`, `⌘C`, `⌘X`, `⌘A`, `⌘Z`** trong mọi ô nhập liệu của ứng dụng Menu Bar (cả Popover chính lẫn cửa sổ Tai Thỏ `SkyIslandPanel`).
- **Sửa triệt để lỗi giao diện Popover bị kéo giãn ngang trên macOS 26 (Tahoe) ở tab *Tiện ích*:** Gỡ `.containerRelativeFrame(.horizontal)` khỏi `LazyVStack`, khoá `sizingOptions = []` và khung `380×570` + `.clipped()` cố định cho `NSPopover`, đồng thời sắp xếp lại lưới 2 cột cân đối cho các tuỳ chọn Dynamic Island.

---

## v2.2.0 (2026-12-16) — SkyAI Hybrid Pro, HUD Âm Lượng/Độ Sáng Tai Thỏ, Gương Camera, Nén Video/GIF/MP3 & Báo Pin Bluetooth 🚀
### 🤖 Trợ Lý AI Đa Phương Thức `SkyAI Hybrid Pro` (macOS & Windows)
- **Kích hoạt ngay trên nút `✨` của Tai Thỏ `SkyIsland`:** Lắng nghe giọng nói Tiếng Việt / Anh trực tiếp (`Speech.framework` + sóng âm thanh Siri Glow) hoặc gõ chữ nhanh.
- **Tầng 1 (Offline `0ms`, không cần API Key):** Ra lệnh điều khiển hệ thống tức thì (khóa sạc, chỉnh độ sáng, hẹn giờ/Pomodoro, bật giữ sáng, tắt mic, mở gương, quét OCR/dịch, dọn rác, mở app, giải phóng RAM trên Win, tính toán nhanh) + đẩy nhanh sang ChatGPT / Gemini Web nếu chưa gắn Key.
- **Tầng 2 (Multimodal AI + Tool Calling):** Hỗ trợ **Google Gemini (có Key Free)**, **OpenAI ChatGPT**, **Ollama Local Offline**, và **Custom API (DeepSeek / Groq / OpenRouter)**.
- **3 Siêu năng lực chuyên sâu:** **Nhìn màn hình (`Screen Vision`)** hỏi *"Đây là gì?"*, **Đọc & Tóm tắt trang web đang duyệt** (Chrome/Edge/Safari/Arc), và **Writing Tools 1 chạm** (*Tóm tắt / Viết lại / Gợi ý trả lời / Dịch chuẩn / Giải thích*) kèm nút **`✨ Dán thay thế trực tiếp`** vào ô đang gõ và **`🔊 Đọc to`**.

### 🏝️ Nâng Cấp Tai Thỏ `SkyIsland` & Phụ Kiện Bluetooth
- **🔊☀️ HUD Âm lượng & Độ sáng Neon trên Tai Thỏ (macOS):** Thanh tiến độ ánh sáng Neon trượt mượt ngay trong Tai Thỏ mỗi khi tăng/giảm âm lượng hoặc độ sáng (có thể bật/tắt trong cài đặt SkyIsland).
- **🪞 Gương soi Camera nhanh (`Notch Mirror` — macOS):** Nút `Cam` mở khung webcam lật gương bo tròn ngay trên Tai Thỏ để chỉnh góc mặt trước khi họp, tự ngắt hoàn toàn phần cứng camera ngay khi đóng.
- **🎬 Kéo-thả Nén Video / Đổi GIF / Tách nhạc trực tiếp trên Tai Thỏ (macOS & Windows):** Thả tệp `.mp4 / .mov / .mkv` lên đảo để nén nhẹ gửi Zalo/Telegram (GPU Apple Silicon trên Mac / `ffmpeg` trên Win), xuất ảnh động `.GIF`, hoặc tách nhạc `.M4A / .MP3` chỉ với 1 chạm.
- **🔋 Báo Pin Chuột / Bàn phím / Tai nghe Bluetooth + Cảnh báo Pin yếu (macOS & Windows):** Đọc `% pin` toàn bộ phụ kiện Bluetooth (Magic Mouse, Magic Keyboard, Logitech, Keychron, AirPods...) trong mục *Hệ thống* và tự động bật banner nhắc lên Tai Thỏ khi thiết bị tụt dưới `15%`.
- **🛠 Sửa lỗi hiển thị chữ `VI` và `Gõ VI` bị gập xuống 2 dòng** trên thanh tiêu đề macOS (`Components.swift`).

---

## v2.1.1 (2026-12-16) — Tối Ưu Tốc Độ Chuyển Tab Tức Thì (`0ms`) & Nút Chế Độ Siêu Mượt (Tắt Hiệu Ứng) ⚡
- **⚡ Khắc phục triệt để độ trễ khi chuyển giữa các Tab (macOS):**
  - Sửa lỗi `DynamicIslandManager` ghi lặp `beatEnergy` & `livePlaybackSecs` **16 lần/giây ngay cả khi không phát nhạc** (trước đó làm toàn bộ tab *Tiện ích* bị ép render lại liên tục) và tách riêng `@ObservedObject` khỏi gốc `ProductivityTabView`.
  - **Cache Tab lười (Lazy Tab Caching):** Giữ lại trạng thái các tab đã mở thay vì hủy và dựng lại hàng nghìn dòng giao diện mỗi lần bấm chuyển tab, đồng thời chuyển *Tiện ích* và *Màn hình* sang `LazyVStack` để mở tức thì.
  - **Loại bỏ 100+ `NSTrackingArea` & bóng đổ offscreen thừa** trên từng thẻ/nút giúp khung hình ổn định tuyệt đối ở 120 FPS.
- **⚡ Thêm nút 1 chạm *Chế độ Siêu Mượt / Tắt hiệu ứng* (`✨` ↔ `⚡`) ngay trên thanh tiêu đề (cả macOS & Windows):** Bấm 1 chạm để tắt toàn bộ nền Aurora, viền Neon xoay và hiệu ứng động, đưa ứng dụng về tốc độ tối giản siêu nhẹ giống các phiên bản trước bất cứ lúc nào.

---

## v2.1.0 (2026-12-16) — Đại Tu Hiệu Ứng Animation 120 FPS, Viền Neon Xoay & Giao Diện Kính Lỏng (macOS & Windows) ✨
### 🏝️ Dynamic Island `SkyIsland` Siêu Mượt & Viền Neon Xoay 360° (macOS)
- **Cơ chế Canvas cố định 60–120 FPS ProMotion:** Loại bỏ việc resize khung `NSWindow` gây giật khi bung/thu gọn — mọi thao tác mở rộng, thu gọn về tai thỏ, mở ghi chú, thả tệp hay hiện banner đều morph trực tiếp bằng Spring Physics mượt mà, hào quang tỏa viền không bao giờ bị cắt cạnh.
- **4 Chế độ Hiệu ứng Viền & Ánh sáng (`IslandBorderEffect`):** **Viền Neon Xoay 360° (`Neon Orbit`)**, **Sóng Nhún Theo Bass (`Bass Pulse`)**, **Cực Quang Aurora (`Aurora Flow`)** và **Kính Lỏng Tối Giản (`Liquid Minimal`)** — kèm 2 quầng sáng Aurora trôi bên trong kính, ánh sáng specular trên đỉnh và bầu trời sao lấp lánh ở các skin phong cảnh.
- **Sóng nhạc & Bìa nhạc sống động hơn:** Tăng tần số vật lý sóng nhạc, thêm quầng sáng ambient phía sau ảnh bìa album, hiệu ứng trượt dọc từng câu lời bài hát Karaoke, thanh tua neon phát sáng và nút bấm nảy đàn hồi khi rê/bấm (`IslandTactileButtonStyle`).
- **Bộ sưu tập 12 Chủ đề trực quan:** Thay menu thả đơn điệu bằng lưới 12 ô xem trước màu & viền neon thực tế ngay trong tab *Tiện ích* + nút đổi nhanh cả Theme và Hiệu ứng viền ngay trên Tai Thỏ.

### 🎨 Nâng cấp Toàn Bộ Giao Diện Ứng Dụng macOS
- **Nền hào quang Aurora theo Theme** ở phần đầu cửa sổ, tự chuyển sắc mượt mà khi đổi màu chủ đạo.
- **Thanh Tab & Sub-Tab trượt chất lỏng (`matchedGeometryEffect` Spring):** Hiệu ứng viên thuốc trượt mượt giữa 5 Tab chính và các Tab con trong *Hệ thống* & *Dọn dẹp*, kèm chuyển cảnh nội dung mượt mà.
- **Thẻ kính tương tác (`InteractiveGlassCard`):** Thêm ánh kính specular phía trên và viền sáng Neon dịu nhẹ khi rê chuột qua từng thẻ; chip chọn & nút chính chuyển sang dải màu Gradient có bóng tỏa nhẹ.

### 🪟 Đại Tu Animation & Giao Diện cho Windows (`SkyMyMac-Windows-x64.exe` v2.1.0)
- **Windows Dynamic Island 60 FPS:** Bung/thu gọn đàn hồi `BackEase` / `CubicEase`, **viền Neon 4 sắc xoay 360° liên tục** kèm hào quang thở theo nhịp nhạc, 4 chế độ hiệu ứng viền chọn trực tiếp trên đảo hoặc trong app, sóng nhạc nội suy mượt 30 FPS và biểu tượng nhạc xoay khi phát.
- **Giao diện Windows Popup & Tab mượt mà:** Cửa sổ chính trượt nổi đàn hồi khi mở từ khay hệ thống và thu gọn êm khi ẩn; chuyển đổi mượt giữa các tab (fade + slide), nền hào quang Aurora đổi sắc theo 6 Theme Gradient Accent và thẻ kính có viền sáng khi rê chuột.

---

## v2.0.0 (2026-12-15) — BIG UPDATE Toàn Diện cho macOS & Windows 🚀
### 🏝️ Dynamic Island `SkyIsland` Thế Hệ Mới (macOS & Windows)
- **12 Chủ đề ánh sáng & Skin phong cảnh (`Neon Pulse`, `Aurora Wave`, `Cyber Bass`, `Sunset Glow`, `Ocean Deep`, `Sakura Night`, `Starlight`, `Matrix Glow`, `Fire Beat`, `After Dark` phong cảnh đêm, `Liquid Glass`, `Monochrome Pro`):** Đổi nhanh 1 chạm ngay trên đảo hoặc trong tab *Tiện ích*, kèm viền sáng neon và sóng nhạc 5 cột nhún theo nhịp bass/drop đối xứng hai bên tai thỏ.
- **Karaoke Synced Lyrics & Tự ẩn tab YouTube đang tạm dừng:** Nâng cấp hiển thị lời bài hát chạy chữ theo nhịp nhạc, đồng thời tự động thu gọn media trên tai thỏ sau `10s` tạm dừng để tab YouTube mở sẵn không chiếm chỗ notch.
- **Live Activities ngoài màn hình khóa (macOS, Alcove-style):** Hiển thị thẻ nhạc & đếm ngược ngay trên màn hình khóa Lock Screen.
- **Lịch họp (`EventKit` Apple/Google Calendar), Pomodoro (`25p → nghỉ 5p`) & Nhắc uống nước:** Đếm ngược cuộc họp sắp tới, chu kỳ tập trung Pomodoro tự động và nhắc uống nước định kỳ ngay trên tai thỏ.
- **Báo kết nối & Pin phụ kiện:** Hiện thông báo hiệu ứng kèm `% pin` khi kết nối AirPods hoặc cắm / rút sạc.
- **Kéo-thả tệp trực tiếp lên Tai Thỏ để Đổi đuôi & Nén:** Thả ảnh/tệp bất kỳ lên notch để đổi sang `JPG / PNG`, resize `1920px`, nén giảm dung lượng, nén `.ZIP` hoặc lưu vào Khay kéo-thả.
- **Ghi chú nhanh & Việc cần làm (`Quick Notes / To-Do`):** Mở ghi chú & danh sách To-Do ngay trong tai thỏ, tự động lưu cục bộ.

### 📸 Chụp màn hình & Chú thích nâng cao (macOS & Windows)
- **7 công cụ vẽ & Che mờ Mosaic thực tế:** Mũi tên, Khung chữ nhật, Hình tròn/Elip, Bút vẽ tự do, Bút dạ quang, Chữ chú thích và **Che mờ khảm Mosaic (`CIPixellate` trên macOS / pixel-block averaging trên Windows)** kèm chọn màu, cỡ nét, Hoàn tác / Làm lại, Ghim nổi, Lưu PNG và Chép Clipboard.

### 🔗 Chia sẻ tệp đa nền tảng (`SkyLink` v2.0 — Mac ↔ Windows ↔ Android ↔ iOS)
- **Cổng Web Drop & Mã QR tích hợp sẵn trên macOS (`SkyLinkWebPortal`, cổng `49590`):** Chỉ cần quét mã QR trên màn hình máy Mac bằng điện thoại Android / iPhone (hoặc máy Windows cùng Wi-Fi) để gửi nhiều tệp, tải tệp từ Mac và đồng bộ Clipboard 2 chiều — không cần cài app trên điện thoại.

### 🎨 Giao diện, Tuỳ biến Icon, Bộ gõ Tiếng Việt & Dọn dẹp chuyên sâu
- **6 Chủ đề màu giao diện + 6 kiểu Icon Ứng dụng + Sáng/Tối/Theo hệ thống:** Đổi trực tiếp ngay trên thanh tiêu đề SkyMyMac.
- **Phân tích Cây thư mục (`Folder Space Analyzer`):** Tab thứ 5 trong *Dọn dẹp* giúp soi trực quan các thư mục chiếm nhiều dung lượng nhất kèm thanh tỉ lệ, duyệt sâu nhiều cấp và đưa vào Thùng rác 1 chạm.
- **Bộ gõ Tiếng Việt chuẩn `Gõ Nhanh`:** Hỗ trợ khôi phục từ sau cả dấu cách lẫn dấu câu (`.,!?:;`) khi bấm `Backspace` quay lại gõ thêm dấu.
- **Bao gồm toàn bộ nâng cấp từ `v1.7.9` & `v1.8.0`:** Xem & Copy mật khẩu Wi-Fi (hỗ trợ macOS 15), Nghỉ mắt theo thao tác chuột/phím thật, tốc độ cuộn con lăn chuột rời độc lập `0.5x–8.0x`, và 3 nhóm dọn rác Kleaner (Dev Cache, AI Models, Bộ cài cũ).

### 🪟 BIG UPDATE dành riêng cho Windows (`SkyMyMac-Windows-x64.exe` v2.0.0)
- **Dynamic Island `SkyIsland` cho Windows:** Thanh đảo nổi 12 chủ đề sóng nhạc, nhận diện & điều khiển Spotify/YouTube/Chrome/Edge + lời bài hát `lrclib.net`, Pomodoro, Ghi chú nhanh / To-Do, kéo-thả chuyển đổi & nén ảnh/ZIP trực tiếp lên đảo.
- **Trình Chụp ảnh & Chú thích (có Che mờ Mosaic)** ngay trên Windows.
- **Tối ưu Windows & Dọn rác Kleaner:** **Giải phóng RAM tức thì (`EmptyWorkingSet`)**, **Cập nhật toàn bộ app qua `Winget`**, đổi 6 màu giao diện Accent trên header, và dọn rác 6 nhóm (Temp, Trình duyệt, Dev Cache, AI Models, Bộ cài cũ >30 ngày, Thùng rác).

---

## v1.8.0 (2026-12-14, local) — Sửa Wi-Fi SSID macOS 15, Nghỉ mắt theo thao tác thật, Telex Space+Backspace, Tốc độ cuộn chuột & Dọn dẹp nâng cao (Kleaner)
- **📶 Sửa lỗi báo "Chưa kết nối Wi-Fi" trên macOS 15:** Bổ sung kiểm tra `ifconfig <iface>` (`status: active`) kết hợp `networksetup -listpreferredwirelessnetworks` khi macOS ẩn `<redacted>` ở `ipconfig getsummary` / `CoreWLAN`.
- **👁 Nghỉ mắt (`EyeCareManager`) tính theo thao tác thật:** Sử dụng `CGEventSource.secondsSinceLastEventType` để tạm dừng đếm ngược khi không có thao tác chuột/phím quá `30s` (hiện *"Tạm dừng (đang không thao tác)"*), và tự reset lại chu kỳ làm việc nếu bạn rời máy `≥ 2 phút`.
- **⌨️ Sửa gõ Tiếng Việt khi xóa dấu cách (`Space` → `Backspace` → gõ dấu):** `VietnameseInputEngine` lưu lịch sử các từ vừa cách (`committedHistory`) để khi xóa dấu cách quay lại cuối từ (`viêt` → cách → xóa → `j`), bộ gõ tự khôi phục từ và bỏ dấu chuẩn thành **`việt`** / **`viết`** thay vì `viêtj`.
- **🖱 MacMouseFix — Tốc độ cuộn con lăn độc lập (`0.5x – 8.0x`):** Cho phép chỉnh tốc độ cuộn con lăn chuột rời kể cả khi không bật đảo chiều cuộn, mở rộng mức tối đa lên **`8.0x`**.
- **🧹 Dọn dẹp nâng cao (tham khảo `sonbeat/kleaner`):** Bổ sung 3 nhóm quét mới trong `SystemCleanerManager`: **Cache Dev (`npm / pip / uv / CocoaPods / Gradle / Cargo / Yarn / Homebrew / pnpm`)**, **Model AI (`HuggingFace / Ollama`)**, và **Bộ cài cũ (`.dmg / .pkg` trong Downloads)**.

---

## v1.7.9 (2026-12-11, local) — Xem & Copy mật khẩu Wi-Fi đang kết nối
- **📶 Copy & Hiện mật khẩu Wi-Fi (`Hệ thống → Hiệu năng → Tốc độ Mạng & IP`):** Tự động nhận diện tên Wi-Fi (SSID) đang kết nối (hỗ trợ macOS 14/15 qua `CoreWLAN` + `ipconfig getsummary` + `networksetup`), thêm nút **`Copy Pass`** và nút **👁 (`Hiện/Ẩn`)** đọc an toàn từ `System.keychain` (xác thực Touch ID / mật khẩu máy khi bấm) và tự xóa mật khẩu hiển thị khi đóng cửa sổ.

---

## v1.7.8 (2026-12-10) — Tua nhạc trực tiếp, Đồng bộ vị trí Spotify/Music 1:1 & Bù trễ lời bài hát
- **⏱ Đồng bộ tốc độ & vị trí phát 1:1 với Spotify / Apple Music:** Giữ nguyên luồng `MediaRemote` bắt đổi bài tức thì (`<50ms`), kết hợp tự động nhận diện đúng app (`Spotify` / `Apple Music`) và hiệu chỉnh `player position` mỗi `1.5s` nếu lệch `> 0.7s` — giúp thanh tua và lời bài hát không còn bị lệch giây.
- **⏩ Tua nhạc trực tiếp trên `SkyIsland`:** Thanh tiến độ bài hát hỗ trợ bấm hoặc kéo thả để tua tới bất kỳ vị trí nào (AppleScript chuẩn cho Spotify/Apple Music và `MRMediaRemoteSetElapsedTime` cho trình duyệt/app khác).
- **🎵 Sửa lỗi lúc nhận lúc không lời bài hát + Bù trễ `-0.5s / +0.5s`:** Bỏ ràng buộc `album_name` khi tra `lrclib.net/api/get`, thêm tìm kiếm dự phòng `/api/search` + `plainLyrics`, và thêm 2 nút nhỏ **`-0.5s / +0.5s`** ngay trên dòng lời để chỉnh nhịp nếu file LRC bị sớm/trễ.

---

## v1.7.7 (2026-12-10) — Chống đơ app khi copy 30GB+ sang ổ HDD NTFS & Tối ưu click Tab
- **⚡ Giải phóng hoàn toàn Main Thread khỏi I/O ổ đĩa:**
  - Chuyển `DiskSpeedManager.sample()` sang luồng nền (`DispatchQueue.global(qos: .utility)`) kèm cờ chống chồng chéo `isSampling`.
  - Lọc `MNT_DONTBROWSE` và `/Volumes/` trước khi đọc metadata; bỏ qua `url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])` trên các ổ `ntfs / fuse / nfs / ufsd` (dùng trực tiếp `statfs` trong kernel `MNT_NOWAIT`) trong cả `DiskSpeedManager` và `NTFSManager.scanNTFSVolumes()` để app không bao giờ bị treo UI khi `ntfs-3g` đang ghi 30GB+ lên ổ HDD chậm.
- **🖱 Click toàn vùng ô vuông Tab điều hướng:** Thêm `.contentShape(Rectangle())` cho các nút tab (`Màn hình / Hệ thống / Tiện ích / Khởi động / Dọn dẹp`) để bấm bất kỳ điểm nào trong ô đều nhận, không cần căn đúng chữ hay icon.
- **📝 Sửa mô tả chung cho mọi máy:** Bỏ cụm từ `"SSD 1TB"` ở mô tả chế độ `macFUSE` thành mô tả chung hiển thị trực tiếp trong thanh bên Finder.

---

## v1.7.6 (2026-12-10) — Sửa lỗi cài `macFUSE` 1 chạm báo thất bại sau khi nhập mật khẩu
- **📦 Chọn đúng gói `Extras/macFUSE*.pkg` & chạy qua script `/bin/bash`:** Khi cài `macFUSE` từ `.dmg`, `find` trước đây có thể lấy nhầm `Install macFUSE.pkg` (alias ở thư mục gốc `.dmg`) và chạy chuỗi lệnh lồng qua `osascript` bị thoát im lặng. Nay ứng dụng ưu tiên `Extras/macFUSE*.pkg`, chạy qua file script tạm `/bin/bash` sạch sẽ và giữ nguyên thông báo lỗi chi tiết từ `hdiutil` / `installer`.

---

## v1.7.5 (2026-12-10) — Sửa nhận diện driver NTFS & Cài đặt macFUSE `.dmg` ổn định hơn
- **🔍 Sửa nhận diện sai `FUSE-T` khi `ntfs-3g` đang trỏ `macFUSE`:** Trong `NTFSManager.detectAvailableDriver()`, nếu `/usr/local/bin/ntfs-3g` trỏ về `ntfs-3g-macfuse` nhưng thiếu `macfuse.fs` hoặc `/usr/local/lib/libfuse.2.dylib`, ứng dụng trả về `.none` thay vì báo nhầm `FUSE-T Đã kích hoạt ✓`, giúp người dùng bấm cài lại `FUSE-T` hoặc `macFUSE` được ngay.
- **💿 Cài `macFUSE` `.dmg` an toàn hơn:** Tự động `hdiutil detach -force` điểm mount cũ trước khi gắn `.dmg`, thêm `-noverify -noautoopen` và kiểm tra file `.pkg` trước khi chạy `installer`.

---

## v1.7.4 (2026-12-10) — Sửa lỗi Tự động cập nhật tải nhầm gói Windows `.zip`
- **🔄 Sửa lỗi Tự động cập nhật (`AppUpdaterManager`):** GitHub Releases có cả `SkyMyMac-Windows-x64.zip` (đứng trước `SkyMyMac.zip` theo thứ tự chữ cái) khiến bộ cập nhật macOS trước đây chọn nhầm file `.zip` của Windows và báo lỗi không thấy `SkyMyMac.app`. Từ `v1.7.4`, bộ cập nhật luôn ưu tiên chọn chính xác `SkyMyMac.zip` (bỏ qua các gói `windows`) và hiển thị rõ lý do nếu cập nhật thất bại.

---

## v1.7.3 (2026-12-10) — Sửa lỗi kẹt vòng lặp mở khóa NTFS & Tự ngắt ổ NTFS trước khi Sleep
- **🛡 Tự động ngắt ổ NTFS trước khi gập máy (Sleep):** Thêm tuỳ chọn tích chọn **`Tự ngắt ổ NTFS trước khi gập máy (Sleep)`** trong mục **Đọc/Ghi Ổ NTFS**. Khi Mac chuẩn bị vào chế độ ngủ (`willSleepNotification`), SkyMyMac tự động chạy `sync` và unmount an toàn các ổ NTFS / FUSE-T để tránh treo `IOMediaBSDClient` lúc Wake (nguyên nhân gây Kernel Panic tự khởi động lại máy), sau đó tự quét lại sau khi thức dậy `3s`.
- **🔁 Sửa dứt điểm lỗi mở khóa NTFS nhảy liên tục:** Không còn xoá `failureCounts` trong `NTFSManager.refresh()` khi phân vùng đang tạm unmount trong lúc thử mount; đồng thời phát hiện ngay trường hợp thiếu `/usr/local/lib/libfuse.2.dylib` (khi chọn chế độ `macFUSE` nhưng chưa cài thư viện) để dừng thử lại và báo hướng dẫn rõ ràng.

---

## v1.7.2 (2026-12-10) — Đợt 2: Tỉ lệ 1×3 Tai Thỏ, MouseBoost Pro (Nén/Giải nén/Batch Rename/AirDrop) & Quét trùng lặp
- **📐 Tai Thỏ `SkyIsland` tỉ lệ 1×3:** Kéo thanh kích thước Tai Thỏ giờ đồng thời tăng/giảm cả **độ dày** lẫn **chiều dài** theo tỉ lệ cân đối 1:3.
- **🖱 Nâng cấp `MouseBoost` (Menu chuột phải Finder):**
  - Thêm **Nén & Giải nén đa định dạng** (`.zip`, `.tar.gz`, `.7z`, **Giải nén tại đây**) kèm phím tắt tuỳ biến **`⌃⇧Z`** (`Nén .zip mục đang chọn`).
  - Thêm **Đổi tên hàng loạt (`Batch Rename`)**, **Tạo lối tắt ra Desktop**, và **Gửi qua AirDrop**.
- **🧹 Quét tệp & ảnh trùng lặp (`Dọn dẹp → Trùng lặp`):** Cho phép chọn thư mục (`Downloads / Pictures / Desktop` hoặc thư mục bất kỳ), nhóm chính xác bằng kích thước + `SHA-256` và xoá hàng loạt bản thừa vào Thùng rác (bên cạnh mục **Gỡ ứng dụng tận gốc** 1 nút bấm sẵn có).

---

## v1.7.1 (2026-12-10) — Khung dịch cuộn mượt & Tách riêng Độ dài Tai Thỏ / Kích thước Popup
- **📜 Khung dịch mở rộng có thanh cuộn (`ScrollView`):** Bản dịch dài trên `SkyIsland` giờ hiển thị đầy đủ không còn bị cắt 2 dòng; hỗ trợ lăn chuột/trackpad cuộn mượt và bôi đen copy từng đoạn.
- **🎛 Tách riêng 2 thanh chỉnh kích thước:**
  - **Độ dài Tai Thỏ (`75%–220%`):** Kéo dài riêng thanh thu gọn dọc theo Menu Bar để hiện tên bài hát dài hơn.
  - **Kích thước Popup (`75%–170%`):** Chỉnh riêng độ to/nhỏ của cửa sổ bung xuống phía dưới.

---

## v1.7.0 (2026-12-10) — SkyIsland Đếm ngược giây, Kéo chữ để Dịch, OCR + Dịch ảnh & Thanh tiến độ nhạc
- **🌐 Kéo chữ thả vào Tai Thỏ để Dịch & Nút `OCR + Dịch` (`⌥⇧O`):**
  - Bôi đen đoạn chữ bất kỳ và kéo thả thẳng lên `SkyIsland` để dịch tức thì sang Tiếng Việt (hoặc sang Tiếng Anh nếu chữ gốc là Tiếng Việt) kèm nút **Chép**.
  - Tách riêng 2 nút **`OCR` (`⌘⇧O`)** và **`OCR + Dịch` (`⌥⇧O`, tuỳ biến phím tắt)** — quét ảnh đa ngôn ngữ (Việt, Anh, Trung, Nhật, Hàn), dịch sang Tiếng Việt và hiện ngay trên Tai Thỏ.
- **⏱ Đếm ngược SkyTimer ngay trên Tai Thỏ (`5p / 15p / 25p`):** Chạy từng giây (`MM:SS`) ở cánh phải tai thỏ và báo chuông khi hết giờ.
- **🎚 Mở rộng Độ mờ Glass (`0%–90%`) & Kích thước đảo (`75%–170%`),** siết gọn khoảng trống thừa phía dưới và thêm **thanh tiến độ bài hát (`01:24 / 04:10`)**.

---

## v1.6.9 (2026-12-10) — Đồng bộ nhạc Thời gian thực (<50ms) qua MediaRemote Stream
- **⚡ Luồng Push thời gian thực (`sky_stream_now_playing`):** Thay vì tạo tiến trình hỏi mỗi `1.5s`, SkyIsland giờ mở 1 luồng lắng nghe sự kiện hệ thống (`MRMediaRemoteRegisterForNowPlayingNotifications` + `DistributedNotificationCenter` của Spotify/Apple Music). Chuyển bài, bấm Play/Pause hoặc đổi tab nhạc sẽ cập nhật **tức thì (<50ms)** không còn độ trễ.
- **🖼 Sửa mất ảnh bìa Album:** Cập nhật `updateAlbumArt` ngay cả khi ảnh bìa được Spotify/YouTube gửi tới sau tên bài hát vài trăm mili-giây.

---

## v1.6.8 (2026-12-09) — Cầu nối MediaRemote chuẩn Apple (`libSkyMediaRemote`) cho YouTube, TikTok & mọi Media
- **🎵 Giải quyết triệt để lỗi không nhận YouTube / TikTok trên macOS 15.4+ & 26:** Do `mediaremoted` chặn app bên thứ 3 đọc trực tiếp `MRMediaRemoteGetNowPlayingInfo`, SkyMyMac giờ đóng gói sẵn `libSkyMediaRemote.dylib` gọi qua `/usr/bin/perl` (nhị phân hệ thống do Apple ký). Nhờ đó **mọi media hiện trong Trung tâm điều khiển** (YouTube, TikTok, Facebook Video, Spotify, Apple Music, VLC...) đều đồng bộ 100% kèm ảnh thumbnail & thời gian thực.

---

## v1.6.7 (2026-12-09) — Đồng bộ MediaRemote chuẩn Control Center & Độ trễ rê chuột 0.35s
- **🎧 Đồng bộ trực tiếp qua `MediaRemote.framework`:** Lấy dữ liệu phát nhạc y hệt Trung tâm điều khiển macOS (YouTube, Spotify, Apple Music, trình duyệt, VLC...) kèm **ảnh thumbnail**, thời lượng, tiến độ chạy thực và trạng thái Play/Pause — không còn tình trạng chập chờn lúc nhận lúc mất.
- **🖱 Độ trễ rê chuột mở rộng (`0.35s`):** Lướt chuột ngang qua cạnh trên sẽ không bị bung đảo nhầm; giữ chuột trên tai thỏ `0.35s` đảo mới bung mượt.

---

## v1.6.6 (2026-12-09) — Sửa nhận diện YouTube trên Edge/Chrome & Hiệu ứng thu về Tai Thỏ mượt
- **🎬 Nhận diện YouTube chuẩn trên Microsoft Edge / Chrome / Safari:** Ưu tiên quét tab đang mở của cửa sổ trước nhất, đồng thời tự loại bỏ hậu tố trình duyệt/hồ sơ (`- Cá nhân - Microsoft Edge`, `- Google Chrome`...) trong fallback `CGWindowListCopyWindowInfo` để YouTube đồng bộ ngay lập tức.
- **✨ Hiệu ứng thu gọn về Tai Thỏ mượt mà (`isHiddenIdle`):** Thay vì biến mất đột ngột khi bỏ chuột ra ở chế độ *Khi có nhạc*, cửa sổ `NSPanel` giờ co kích thước và mờ dần theo đường cong `cubic-bezier` kết hợp hiệu ứng Spring Liquid Glass thu nhỏ về đúng tâm tai thỏ.

---

## v1.6.5 (2026-12-09) — Đại tu bản Windows giống hệt Mac, Đổi phím tắt Clipboard & SkyLink IP
- **🪟 Thiết kế lại toàn bộ SkyMyMac cho Windows (`SkyMyMac-Windows-x64.exe`):**
  - Giao diện 5 tab đồng bộ 100% với bản Mac (`Màn hình`, `Hệ thống`, `Tiện ích`, `Khởi động`, `Dọn dẹp`), header gọn + footer `© Doanh` (Box Zalo Hỗ Trợ + Dịch vụ TK).
  - Bỏ phần ổ cứng NTFS; tự động nhận biết **Máy tính bàn (Desktop PC)** vs **Laptop** trong `Pin & Nguồn` (máy Case ẩn phần pin, chỉ hiện công suất Watt nếu có & Power Plan; Laptop hiện pin + ngưỡng nhắc tối ưu).
  - Thêm đầy đủ: Chỉnh độ sáng, Night Light, Đổi độ phân giải/Hz, Chia cửa sổ nhanh, Quản lý tiến trình (`Tác vụ`), Quản lý khởi động (`Khởi động`), Dọn rác & Quét tệp lớn (`Dọn dẹp`).
  - Lịch sử Copy hỗ trợ **đổi phím tắt toàn cục** (bấm trực tiếp nút phím tắt để ghi tổ hợp phím mới), đóng gói kèm **Icon `.ico`** và **`app.manifest`** chuẩn quyền hệ thống.
  - **SkyLink** đẩy xuống cuối tab `Tiện ích`, ẩn nhập IP vào nút `Kết nối thủ công`, chuyển cổng QR iPhone thành tuỳ chọn tích thêm.
- **🍎 Cập nhật bản Mac:**
  - Hiển thị trực tiếp nút **đổi phím tắt Clipboard (`⌘⇧C`)** ngay trên card Lịch sử Clipboard.
  - Hiển thị **IP LAN của máy Mac** (kèm nút Chép) ngay trên card SkyLink để dễ kết nối thủ công khi cần.

---

## v1.6.4 (2026-12-08) — Liquid Glass iOS 27 mượt mà, Chỉnh độ mờ/Kích thước & Chạy chữ vô tận
- **✨ Hiệu ứng Liquid Glass chuẩn iOS 27 (hết viền mờ chữ nhật):** Dùng `NSVisualEffectView` (`.hudWindow`, `.behindWindow`) bo góc `continuous` kết hợp viền phản quang đa sắc + ánh sáng đỉnh kính mờ (`Specular Sheen`) và chừa biên trong suốt cho bóng đổ, loại bỏ hoàn toàn lớp mờ hình chữ nhật bao quanh.
- **🎛 Tuỳ chỉnh Độ mờ Glass & Kích thước đảo (`12%–88%` & `80%–130%`):** Thêm 2 thanh trượt trong **Tiện ích → Dynamic Island Tai Thỏ** để tự chỉnh độ trong suốt kính mờ và độ to/nhỏ phù hợp từng dòng MacBook.
- **📐 Gọn phần đầu & mượt hơn:** Đẩy hàng tiêu đề `SkyIsland / CPU / Pin / Giờ` sang hai bên tai thỏ khi bung rộng để không thừa khoảng đen phía trên; chuyển động bung/thu dùng hiệu ứng Spring mượt mà (`response: 0.36, dampingFraction: 0.78`).
- **📜 Chạy chữ bài hát vô tận (`MarqueeText`):** Tên bài hát & nghệ sĩ dài sẽ tự động cuộn ngang vô tận mượt mà thay vì bị cắt cụt.

---

## v1.6.3 (2026-12-08) — Tự căn theo Tai Thỏ mọi dòng Mac & Đồng bộ nhạc Trình duyệt
- **📐 Tự đo kích thước Tai Thỏ phần cứng theo từng dòng Mac:** Dùng `NSScreen.auxiliaryTopLeftArea` và `auxiliaryTopRightArea` kết hợp `safeAreaInsets.top` để đo chính xác độ rộng & tâm tai thỏ trên từng đời máy (M1/M2/M3/M4 Pro/Max 14"/16", Air 13"/15") và mọi mức Scale màn hình. Chia 2 cánh trái/phải nằm hoàn toàn ngoài vùng tai thỏ ở trạng thái thu gọn và tự đẩy nội dung xuống dưới tai thỏ khi bung rộng, không còn bị lẹm chữ/giờ.
- **🎵 Đồng bộ nhạc cả trên Trình duyệt Web (`BrowserMediaParser`):** Hỗ trợ nhận diện **Spotify Web** (`open.spotify.com`), **YouTube**, **YouTube Music**, **SoundCloud**, **Zing MP3** trên **Microsoft Edge, Google Chrome, Arc, Brave, Safari, Cốc Cốc** (bên cạnh app Spotify / Apple Music và `media-control`), tự động tải lời bài hát `lrclib.net`.

---

## v1.6.2 (2026-12-08) — Sửa lỗi bố cục tràn viền tab Tiện ích
- **🛠 Sửa lỗi giao diện tab Tiện ích (`ProductivityTabView`):** Khắc phục tình trạng `Picker` chế độ hiển thị của `SkyIsland` và mô tả 1 dòng kéo giãn khung `ScrollView` rộng hơn cửa sổ `380px` khiến các card bị dí sát vào viền trái/phải. Bổ sung `.containerRelativeFrame(.horizontal)` và cho phép mô tả xuống dòng gọn gàng.

---

## v1.6.1 (2026-12-08) — Dynamic Island Tai Thỏ (SkyIsland) & Box Zalo Hỗ Trợ
- **🏝 Dynamic Island Tai Thỏ (`SkyIsland` — lấy cảm hứng từ `DynamicRust`):**
  - Tự động ôm sát vùng Tai Thỏ trên MacBook (`NSScreen.safeAreaInsets` / `auxiliaryTopLeftArea`) hoặc hiển thị gọn ở cạnh trên màn hình rời, hiệu ứng kính mờ **Liquid Glass** bo góc mượt mà.
  - **Thu gọn ↔ Mở rộng khi rê chuột / bấm**: Thu gọn hiện ảnh bìa nhỏ + sóng nhạc EQ nhảy nhịp + đồng hồ; mở rộng hiện trình điều khiển nhạc (Prev / Play-Pause / Next cho Spotify, Apple Music & mọi app qua `media-control`/Media Keys), `% CPU`, `% Pin` và dải nút tắt nhanh (**OCR**, **Chấm màu #HEX**, **Khay thả tệp**, **Tắt/Bật Mic**, **Quay .MP4**).
  - **Live Synced Lyrics**: Tự động tìm & đồng bộ lời bài hát theo thời gian thực (`[mm:ss.xx]`) từ `lrclib.net`.
  - Hỗ trợ tùy biến trong **Tiện ích → Dynamic Island Tai Thỏ**: Luôn hiện / Chỉ hiện khi phát nhạc hoặc rê chuột, bật/tắt Live Lyrics, tự ẩn khi Fullscreen.
- **💬 Box Zalo Hỗ Trợ Cộng Đồng:** Thêm nút truy cập trực tiếp nhóm Zalo hỗ trợ (`https://zalo.me/g/ds7ajncilihx3uzd1syg`) trong menu **`© Doanh • Báo lỗi`** và cửa sổ **Dịch vụ TK**.

---

## v1.6.0 (2026-12-08) — Phát hành bản Windows 10/11 & Cầu nối SkyLink (Mac ↔ Win ↔ iPhone)
### 🪟 Lần đầu ra mắt **SkyMyMac cho Windows (`SkyMyMac-Windows-x64.exe`)**
- **Tệp `.exe` độc lập (Single-file Self-contained .NET 8 x64):** Chạy ngay trên mọi máy Windows 10/11 mà không cần cài thêm thư viện ngoài, hoạt động gọn nhẹ dưới khay hệ thống (System Tray).
- **🔗 SkyLink (Universal Clipboard 2 chiều & Handoff Web/File):**
  - Tự động dò tìm máy Mac cùng mạng Wi-Fi/LAN (UDP `49588` + TCP `49589`), ghép đôi bằng mã PIN 6 số và mã hoá đầu-cuối **`AES-256-GCM`**.
  - **Copy–Paste 2 chiều tự động** cho cả **Văn bản (đến 3 MB)** và **Hình ảnh Full HD (PNG)** giữa Windows và Mac *(đồng thời nối tiếp tự nhiên với Universal Clipboard của iPhone/iPad qua máy Mac mà không cần nhập mật khẩu Apple ID vào ứng dụng thứ 3)*.
  - **Handoff Web & Bắn tệp nhanh (AirDrop-style):** Gửi link mở ngay trình duyệt máy bên kia hoặc bắn file thẳng vào thư mục `Downloads`.
  - **📱 Cổng QR Trực tiếp cho iPhone / iPad (ngay cả khi không bật máy Mac):** Quét mã QR trên màn hình Windows để Copy–Paste chữ, mở link Handoff và gửi ảnh/tệp trực tiếp từ Safari iPhone vào Windows.
- **📋 Lịch sử Clipboard thông minh trên Windows (`Ctrl+Shift+V`):** Lưu 200 mục văn bản & hình ảnh, tìm kiếm tức thì, ghim mục quan trọng.
- **🛡 Chặn Quảng Cáo Toàn Hệ Thống Windows & Đổi DNS 1 Chạm:** 3 mức lọc (`Cơ bản` / `Chuẩn StevenBlack` / `Mạnh HaGeZi`) ghi an toàn vào `drivers\etc\hosts`, quản lý Ngoại lệ (Whitelist) và chuyển nhanh **AdGuard DNS / Cloudflare Safe**.
- **✨ Studio Nhanh & Giám sát Hệ thống Windows:**
  - **Bóc chữ OCR vùng màn hình (`Ctrl+Shift+O`)** bằng `Windows.Media.Ocr` gốc của Windows 10/11.
  - **Chấm mã màu `#HEX` (`Ctrl+Shift+P`)**, **Nén ảnh giảm ~70%**, **Đổi sang `.JPG`**, **Dọn rác tạm `%TEMP%`**.
  - Theo dõi `% CPU`, `RAM`, `Tốc độ mạng ↓/↑`, `Pin`, `Ổ đĩa` và chế độ **Giữ sáng chống ngủ máy (`Caffeinate`)**.

### 🍎 Cập nhật trên bản **macOS (`SkyMyMac v1.6.0`)**
- Bổ sung module **`SkyLinkManager`** trong tab **Tiện ích → SkyLink — Đồng bộ Windows & iPhone** tương thích bit-for-bit với bản Windows (`AES-256-GCM`), tự lọc dữ liệu nhạy cảm từ trình quản lý mật khẩu (`ConcealedType`).
- Tự động đính kèm ghi chú thay đổi & lịch sử phiên bản (`CHANGELOG.md`) lên GitHub Release mỗi lần phát hành.

---

## v1.5.1 (2026-12-08) — Chuẩn hoá Khóa Sạc Pin Nguồn Trực Tiếp (AlDente Sailing)
- **Triệt tiêu hoàn toàn nhiễu dòng pin giả (`+0.40 W`):** Khi mạch sạc đã khoá (`BYPASS:1` / `Amperage = 0 mA`), bỏ qua nhiễu ADC cảm biến `PPBR`, hiển thị cố định **`0.00 W · Dùng nguồn trực tiếp (Đã ngắt sạc)`**.
- **Giữ khoá nguồn ngoài chuẩn AlDente:** Khi pin dao động nhẹ quanh ngưỡng (`78%–80%`), giữ nguyên nguồn AC trực tiếp không sạc nhồi lắt nhắt, chỉ sạc bù khi pin thực sự tụt xuống dưới ngưỡng trễ (`≤ 77%`).

---

## v1.5.0 (2026-12-07) — Chặn Quảng Cáo Toàn Hệ Thống macOS (AdBlocker & DNS)
- Thêm module **`AdBlockManager`** trong tab **Tiện ích** với 3 cấp bộ lọc (`Cơ bản Offline`, `Chuẩn StevenBlack + QC Việt Nam`, `Mạnh HaGeZi Multi PRO`), danh sách **Ngoại lệ (Whitelist)** và chuyển nhanh **AdGuard DNS / Cloudflare Safe** 1 chạm.

---

## v1.4.5 – v1.4.7 (2026-12-04) — Bộ cài Đọc/Ghi NTFS 2 Chế độ (Không cần Homebrew)
- Tích hợp cặp nhị phân Universal `ntfs-3g` & `ntfsfix` đi kèm sẵn trong ứng dụng với 2 tab lựa chọn: **Ổ rời chuẩn (`macFUSE`)** hiện từng ổ rời trong thanh bên Finder và **Cài nhanh (`FUSE-T`)** không cần vào Recovery.
- Tự động dọn sạch driver đối lập khi chuyển chế độ để tránh trùng ổ, tăng cường bảo mật thực thi trong `skymac-power`.

---

## v1.4.1 (2026-12-03) — Đồng bộ Chế độ Nghe AirPods Thời Gian Thực
- Chuyển đổi trực tiếp **Chống ồn / Xuyên âm / Tắt / Thích ứng** thông qua cầu nối Control Center Accessibility, đồng bộ 2 chiều trạng thái thực tế với tai nghe (hỗ trợ cả tai nghe chính hãng và chip Hổ Vằn) và tự ẩn thẻ khi chưa kết nối.

---

## v1.4.0 (2026-12-03) — Studio Nhanh (OCR • Chấm Màu • Quay MP4 • Nén Ảnh)
- Thêm **Bóc chữ màn hình OCR (`⌘⇧O`)**, **Kính lúp chấm màu `#HEX` (`⌘⇧P`)**, **Quay màn hình `.MP4` (`⌘⇧R`)**, **Nén & Đổi đuôi ảnh nhanh trong Finder**, **HUD Toast** và tổ hợp **Chuột Trái + Phải mở Mission Control**.

---

## v1.3.1 – v1.3.2 (2026-12-03) — Bản phát hành công khai đầu tiên
- Bộ công cụ Menu Bar macOS hợp nhất: Quản lý màn hình & màn hình ảo HiDPI, Giám sát phần cứng SMC, Khóa sạc pin, Điều khiển quạt, Đọc/Ghi NTFS, Bộ gõ Tiếng Việt Gõ Nhanh, MouseBoost Finder, Dropover, Lịch sử Clipboard Maccy, Quản lý khởi động & Dọn rác hệ thống.
