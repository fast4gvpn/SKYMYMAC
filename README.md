# ⚡ SkyMyMac — All-in-One Toolkit cho macOS & Windows

**SkyMyMac v2.3.2** là hệ sinh thái công cụ hệ thống tất-cả-trong-một siêu nhẹ dành cho **macOS 14.0+ (Apple Silicon M1/M2/M3/M4 — `arm64`, Native Liquid Glass 2.0 trên macOS 26 Tahoe)** và **Windows 10/11 (x64, có Auto-Update)** — tích hợp **Native Liquid Glass 2.0 + Bảng Tổng quan NotchNeik (Thời tiết, Lịch Âm Việt Nam, Theo dõi uống nước, 5 Linh vật tương tác)**, **Đọc/Ghi NTFS tốc độ cao USB 3.0 (`/dev/rdisk` Raw DMA)**, **Trợ lý AI `SkyAI` giọng nói Neural Zero-Key** trên **Dynamic Island `SkyIsland`**, **Mac Mouse Fix lò xo 120Hz dừng cứng**, **Clipboard chuẩn Maccy (Carbon HotKey + TeamViewer)**, **Bộ gõ Tiếng Việt Gõ Nhanh chuẩn IDE**, **Lưu XMP Camera Raw 1 chạm**, và hơn **35 tiện ích thiết yếu** khác.

<p align="center">
  <a href="https://github.com/fast4gvpn/SKYMYMAC/releases/latest"><b>⬇️ Tải bản macOS (SkyMyMac.zip) & Windows (SkyMyMac-Windows-x64.exe)</b></a><br/>
  <a href="CHANGELOG.md"><b>📜 Lịch sử phiên bản</b></a><br/>
  <a href="https://zalo.me/0868326832"><b>💬 Hỗ trợ Zalo (08 6832 6832)</b></a> • <a href="https://zalo.me/g/ds7ajncilihx3uzd1syg"><b>👥 Box Zalo Hỗ Trợ Cộng Đồng</b></a>
</p>

---

## ✨ Tính năng nổi bật

### 1. 🖥️ Quản lý Màn hình & Màn hình ảo (`BetterDisplay-style`)
- **Điều chỉnh độ sáng phần cứng & màn hình rời:** Chỉnh sáng màn hình MacBook (`DisplayServices`) và màn hình ngoài qua `ColorSync Gamma` + phím `F1 / F2` thông minh theo màn hình đang đặt con trỏ chuột.
- **Độ phân giải HiDPI (Retina), Tần số quét & Xoay màn hình:** Chuyển đổi mượt mà `60Hz / 120Hz ProMotion / 144Hz`, chế độ Retina HiDPI, xoay `0° / 90° / 180° / 270°` và tắt riêng từng màn hình kèm phím khẩn cấp khôi phục `⌃⌥⌘1`.
- **Màn hình ảo (`Dummy Display / CGVirtualDisplay`):** Tạo màn hình ảo tăng tốc GPU cho điều khiển từ xa (Parsec, TeamViewer, RustDesk, Mac mini headless) với 8 preset (`1080p`, `2K QHD`, `4K UHD`, `MacBook 16:10`, `iPad Retina 4:3`, `1080p 120Hz`, `Ultrawide`) kèm chế độ làm tối màn hình thật.

### 2. 🔋 Hệ thống, Khóa sạc Pin, Quạt & Đọc/Ghi Trực Tiếp Ổ NTFS
- **Giám sát Thời gian thực (`iStat Menus-style`):** Hiển thị `% CPU`, `% RAM (+ Cache)`, `% GPU`, nhiệt độ SoC, biểu đồ công suất `60s`, tốc độ Mạng + **Speedtest trực tiếp**, **Xem & Copy mật khẩu Wi-Fi đang kết nối** (hỗ trợ macOS 14/15), và trình **Quản lý Tác vụ (Task Manager)** đo RAM, Cache đĩa, CPU, GPU, mức tiêu thụ điện (Watt) từng ứng dụng.
- **Khóa sạc Pin thông minh (`AlDente-style`):** Giới hạn mức sạc (`60%–100%`) qua AppleSMC (`CHTE / bfF0 / CH0B / BCLM`), sơ đồ dòng điện trực quan (`Adapter W → System W + Battery W`), tự động xả pin về ngưỡng đặt sẵn sau khi mở máy.
- **Điều khiển Quạt tản nhiệt (`Macs Fan Control-style`):** Chế độ Tự động, Trung bình, Cao hoặc chỉnh tay tốc độ quạt theo `% / RPM`.
- **Quản lý Ổ đĩa & Đọc/Ghi Trực tiếp Ổ cứng NTFS (`Tuxera / Mounty-style`):**
  - Tự động nhận diện và mở khóa **Đọc/Ghi đồng bộ (`sync`)** ngay khi cắm ổ cứng/USB định dạng **NTFS** thông qua `DiskArbitration` (hỗ trợ driver mã nguồn mở **FUSE-T + NTFS-3G** không cần vào Recovery tắt SIP, hoặc tận dụng driver Tuxera/Paragon sẵn có).
  - Tích hợp công cụ gỡ khóa **Windows Fast Startup / Hibernate**, tự xả bộ nhớ đệm (`/bin/sync`) trước khi tháo, **tuỳ chọn tự ngắt ổ NTFS trước khi gập máy (Sleep)** để tránh treo `IOMediaBSDClient` lúc Wake, chống rút nhầm khi ổ đang chép dữ liệu và báo rõ ứng dụng nào đang giữ ổ (`lsof`).
- **Tiện ích Thiết bị & Sức khỏe:**
  - **AirPods & Pin Phụ kiện Bluetooth (`BluetoothBatteryManager`):** Hiển thị `% pin` thời gian thực cho Magic Mouse, Magic Keyboard, Magic Trackpad, Logitech, Keychron, AirPods ngay trong tab *Thiết bị*, khóa cố định chế độ **Chống ồn (ANC)**, ngắt âm 1 bên tai, và **tự động cảnh báo lên Tai Thỏ khi pin phụ kiện tụt dưới `15%`**.
  - **Chuyển nhanh Loa / Micro & Tắt Mic toàn cục (`⌃⇧M`)** bằng `CoreAudio`.
  - **Đèn nền bàn phím (`CoreBrightness`)**, **Chống ngủ màn hình (`Caffeinate`)**, **Hẹn giờ Ngủ / Tắt máy (`1–720 phút`)**, và **Nhắc nghỉ mắt `20-20-20` theo thao tác chuột/phím thật** (tự tạm dừng khi treo máy quá `30s` và tự reset sau `2 phút` rời máy).

### 3. ⌨️ Năng suất, Bộ gõ Tiếng Việt & Menu Chuột Phải Finder
- **Bộ gõ Tiếng Việt `Gõ Nhanh` siêu nhẹ (`Telex / VNI`):**
  - Hỗ trợ gõ tắt (`Snippets`), bỏ dấu tự do, chuyển mũ/móc linh hoạt, **khôi phục từ khi xóa dấu cách hoặc dấu câu (`viêt ` + `Backspace` + `j` → `việt`)**, tương thích hoàn hảo trình duyệt, Spotlight, IDE và bộ Office.
  - **Tự động chuyển `EN` theo từng ứng dụng:** Tự về `EN` khi vào các ứng dụng dựng phim, đồ họa, Terminal, IDE để không bao giờ kẹt phím tắt đơn, và tự nhớ chế độ `VI / EN` riêng cho từng phần mềm.
- **Menu Chuột Phải Finder (`MouseBoost Pro-style`):**
  - Kích hoạt bằng `⌥ + Chuột phải` (hoặc `⌃ + Chuột phải` / `Chuột giữa` / `⌃⇧F` / menu `Services` gốc của Finder).
  - Tạo nhanh tệp mới (`.txt`, `.md`, `.docx`, `.csv` chuẩn tiếng Việt Excel, `.sh`, `.py`, `.json`, `.html`), tạo nhanh cây thư mục dự án, sao chép đường dẫn POSIX/Terminal, mở thư mục bằng Terminal/VS Code/Cursor, cắt-chuyển file bằng chuột, gỡ chặn Gatekeeper (`xattr -cr`) và xóa vĩnh viễn bỏ qua Thùng rác.
  - **Nén & Giải nén đa định dạng (`.zip`, `.tar.gz`, `.7z`) & Giải nén tại đây**, kèm phím tắt tuỳ biến **`⌃⇧Z`** nén nhanh mục đang chọn.
  - **Đổi tên hàng loạt (`Batch Rename`), Tạo lối tắt ra Desktop & Gửi qua AirDrop** ngay trong menu chuột phải.
- **🤖 Trợ lý AI Đa Phương Thức `SkyAI Hybrid Pro` ngay trên Tai Thỏ (`✨`):**
  - **2 Tầng thông minh:** Tầng 1 chạy **Offline tức thì (`0ms`, không cần API Key)** để ra lệnh giọng nói / gõ chữ điều khiển máy (*khóa sạc 80%, chỉnh độ sáng, hẹn giờ, bật chống ngủ, tắt mic, mở gương, dọn rác, mở app, tính toán nhanh...*) + mở nhanh ChatGPT/Gemini Web; Tầng 2 hỗ trợ **Google Gemini (có Key miễn phí, tự nối Google Search cho câu hỏi thời gian thực & đồng bộ đúng ngày/giờ máy)**, **OpenAI ChatGPT**, **Ollama Local Offline**, và **Custom API (DeepSeek / Groq / OpenRouter)**; kèm nút **Xoá (`Clear`)** và tự thu gọn thông minh khi không dùng.
  - **Nhìn màn hình (`Screen Vision`) & Đọc trang Web đang duyệt:** Bấm `📸 Nhìn màn hình` / `✂️ Chọn vùng` để hỏi *"Đây là gì?"*, giải thích lỗi, hoặc bấm `🌐 Tóm tắt Web` để tự đọc tab Chrome/Edge/Safari/Arc đang mở và rút gọn gạch đầu dòng Tiếng Việt.
  - **Writing Tools & Dán thay thế trực tiếp:** Bôi đen đoạn chữ ở bất kỳ app nào → 1 chạm **`Tóm tắt / Viết lại / Gợi ý trả lời / Dịch chuẩn / Giải thích`**, kèm nút **`✨ Dán thay thế`** đè thẳng vào ô đang soạn và **`🔊 Đọc to`**.
  - **Lắng nghe giọng nói Tiếng Việt / Anh trực tiếp** (`Speech.framework`) kèm vòng sóng âm thanh Siri Glow.
- **🏝️ Dynamic Island Tai Thỏ (`SkyIsland` v2.2 — Animation 120 FPS, HUD Neon, Gương Camera & Nén Video):**
  - **HUD Âm lượng & Độ sáng Neon trên Tai Thỏ:** Tự hiện thanh trượt ánh sáng Neon mượt mà ngay trong Tai Thỏ mỗi khi tăng/giảm âm lượng hoặc độ sáng.
  - **Gương soi Camera nhanh (`Notch Mirror`):** Bấm `🪞 Cam` để mở khung webcam lật gương sắc nét ngay trên Tai Thỏ trước khi họp, tự ngắt camera ngay khi đóng.
  - **Kéo-thả Nén Video / Đổi GIF / Tách nhạc MP3/M4A:** Thả thẳng tệp `.mp4 / .mov / .mkv` lên Tai Thỏ để nén nhẹ gửi Zalo/Telegram (GPU Apple Silicon), xuất `.GIF` mượt hoặc tách nhạc `.MP3 / .M4A` trong 1 chạm.
  - **Cơ chế Canvas cố định siêu mượt 60–120 FPS ProMotion** + **4 Hiệu ứng Viền Neon** (*Neon Orbit 360° / Bass Pulse / Aurora Flow / Liquid Minimal*) + **12 Chủ đề & Skin phong cảnh**.
  - **Đồng bộ nhạc thời gian thực (`<50ms` qua `MediaRemote` Stream + đồng bộ 1:1 Spotify/Apple Music):** Hiển thị ảnh bìa, tên bài hát chạy chữ vô tận (`Marquee`), **thanh tiến độ hỗ trợ bấm/kéo tua trực tiếp (`MM:SS / MM:SS`)**, nút Play/Pause/Prev/Next và **Karaoke Synced Lyrics** từ `lrclib.net` (chạy chữ sáng theo nhịp, hỗ trợ `plainLyrics` dự phòng & nút bù trễ **`-0.5s / +0.5s`**). **Tự động ẩn sau 10 giây tạm dừng** để tab YouTube treo không chiếm chỗ tai thỏ.
  - **Live Activities ngoài màn hình khóa (Alcove-style):** Hiện nhạc đang phát và đếm ngược ngay trên màn hình khóa Lock Screen.
  - **Lịch họp (`EventKit` Apple/Google Calendar), Pomodoro (`25p / 5p`) & Nhắc uống nước:** Tự hiện đếm ngược cuộc họp sắp tới, đồng hồ Pomodoro tự chuyển chu kỳ nghỉ giải lao và nhắc uống nước định kỳ.
  - **Báo kết nối & Pin phụ kiện trực quan:** Hiện banner hiệu ứng khi kết nối AirPods (kèm `% Pin L/R/Hộp`) hoặc khi cắm / rút sạc.
  - **Kéo-thả tệp trực tiếp lên Tai Thỏ để Chuyển đổi & Nén:** Kéo ảnh hoặc tệp bất kỳ thả lên notch để đổi sang `JPG / PNG`, resize `1920px`, nén giảm dung lượng, nén `.ZIP` hoặc cất vào Khay kéo-thả.
  - **Ghi chú nhanh & Việc cần làm (`Quick Notes / To-Do Scratchpad`):** Gõ nhanh ý tưởng, số điện thoại và danh sách việc cần làm ngay trong tai thỏ mà không cần mở app Notes.
  - **Kéo chữ thả vào Tai Thỏ để Dịch nhanh** (tự nhận diện ngôn ngữ → Tiếng Việt hoặc Việt → Anh, khung cuộn mượt) + dải nút nhanh `OCR`, `Dịch ảnh`, `HEX`, `Khay kéo-thả`, `Mic`, `Quay MP4`.
- **🛡️ Chặn Quảng Cáo Toàn Máy (`System-Wide AdBlock`):**
  - Chặn quảng cáo & tracker trên toàn hệ thống (trình duyệt & app) bằng tệp `/etc/hosts` kết hợp DNS AdGuard / Cloudflare với 3 mức lọc (*Cơ bản*, *Chuẩn ~80k+ domain*, *Mạnh*) và danh sách **Ngoại lệ (Whitelist)**.
- **🔗 SkyLink v2.0 — Chia sẻ tệp & Clipboard đa thiết bị (`Mac ↔ Windows ↔ Android ↔ iOS`):**
  - Copy–Paste 2 chiều tự động (Văn bản & Ảnh Full HD), gửi Link Handoff và gửi Tệp qua mạng Wi-Fi/LAN bằng mã PIN 6 số (`AES-256-GCM`).
  - **Cổng Web Drop & Mã QR tích hợp sẵn trên cả macOS & Windows (cổng `49590`):** Chỉ cần quét mã QR bằng điện thoại Android / iPhone cùng Wi-Fi để gửi/nhận tệp và đồng bộ Clipboard tức thì **không cần cài ứng dụng trên điện thoại**.
- **Studio Nhanh (OCR • OCR + Dịch • Chấm Màu • Quay MP4 • Nén Ảnh):**
  - **Bóc chữ màn hình tức thì (`Screen OCR` — `⌘⇧O`):** Quét vùng bất kỳ trên màn hình (video, PDF khóa copy, ảnh) bằng Neural Engine `Vision.framework`, nhận diện chuẩn Tiếng Việt có dấu & Tiếng Anh và chép thẳng vào Clipboard.
  - **Quét ảnh & Dịch sang Tiếng Việt (`OCR + Dịch` — `⌥⇧O`, tuỳ biến phím tắt):** Bóc chữ đa ngôn ngữ (Việt, Anh, Trung, Nhật, Hàn), tự động dịch sang Tiếng Việt, chép vào Clipboard và hiển thị ngay trên **Tai Thỏ `SkyIsland`**.
  - **Kính lúp Chấm mã màu Pixel (`#HEX` — `⌘⇧P`):** Hút màu bất kỳ điểm ảnh nào trên màn hình (`NSColorSampler`), tự lưu lịch sử màu gần đây và chép mã `#HEX`.
  - **Quay màn hình / vùng chọn trực tiếp ra `.MP4` nhẹ (`⌘⇧R`):** Sử dụng `ScreenCaptureKit` + phần cứng Apple Silicon H.264 xuất thẳng ra `.mp4` gọn nhẹ ngoài Desktop và tự chép vào Clipboard để gửi ngay qua Zalo/Telegram.
  - **Đổi đuôi & Nén ảnh nhanh ngay trong Chuột phải Finder:** Chọn 1 hoặc hàng loạt ảnh `.heic / .webp / .png / .tiff` → nén giảm ~70% dung lượng, thu nhỏ chuẩn Full HD `1920px`, đổi sang `.jpg` / `.png` hoặc bóc chữ OCR ngay lập tức.
  - **Thông báo nổi siêu gọn (`HUD Toast`):** Hiển thị viên thuốc trong suốt xuyên chuột khi chuyển `Gõ VI ↔ Gõ EN`, `Tắt/Bật Mic`, `OCR`, `Chấm màu`.
- **Khay Kéo-Thả Tệp Tạm Thời (`Dropover / Yoink-style` — `⌃⇧D`):** Lắc nhẹ chuột khi đang kéo file để mở khay nổi, gom nhiều tệp từ nhiều thư mục rồi kéo thả một lượt sang ứng dụng đích.
- **Chụp & Vẽ chú thích nâng cao (`⌘⇧1`) & Chụp Ghim Nổi (`⌘⇧2`):** Bộ công cụ 7 món gồm **Mũi tên, Khung chữ nhật, Hình tròn/Elip, Bút vẽ tự do, Bút dạ quang (Highlighter), Chữ chú thích, và Che mờ khảm Mosaic thực tế (`CIPixellate`)** kèm bảng 7 màu, 3 cỡ nét, Hoàn tác / Làm lại, Ghim nổi, Lưu PNG và Chép Clipboard.
- **📸 Lưu nhanh XMP Camera Raw không cần Done (`⌥⇧S`, tuỳ biến phím tắt):**
  - Tích hợp sẵn ngay trong SkyMyMac (dùng chung quyền Trợ năng, không cần cài app ngoài hay cấp thêm quyền) cho **Adobe Camera Raw (Photoshop & Bridge)** chống mất màu khi văng app.
  - **2 chế độ an toàn:** (1) Nhấn phím tắt **`⌥⇧S`** để tự động `⌘A` → mở menu `•••` mép phải → xác minh & bấm `Export Settings to XMP` cho toàn bộ ảnh đang mở → chờ Camera Raw ghi xong hoàn toàn → tự trả về đúng 1 ảnh chính (`⌘⇧A`) + âm báo; (2) **Thẻ nhắc nổi định kỳ (`2 / 3 / 5 / 10 phút`)** không cướp chuột và chỉ lưu khi bạn bấm xác nhận (`Lưu tất cả` / `Chỉ ảnh này` / `Để sau`).
  - Hỗ trợ tự dò nút `•••`, **Định vị thủ công 3 giây**, **tuyệt đối không gửi phím `Escape`** (tránh đóng nhầm Camera Raw), và tự sao lưu lịch sử tối đa 10 phiên bản `.xmp` vào thư mục `.xmp_backup/`.
- **🎨 Giao diện Kính Lỏng Aurora & Nút Chế độ Siêu Mượt (`v2.1.1`):** Nền hào quang Aurora theo màu chủ đề, thanh Tab trượt mượt kèm **Cache Tab tức thì (`0ms`)**, 6 bảng màu chủ đề, Sáng/Tối/Tự động, 6 kiểu Icon ứng dụng và **nút 1 chạm tắt hiệu ứng (`✨` ↔ `⚡`) ngay trên thanh tiêu đề** (cả macOS & Windows) cho trải nghiệm tối giản siêu nhẹ.
- **Lịch sử Clipboard (`Maccy-style` — `⌘⇧C`):** Lưu văn bản, liên kết, mã màu, hình ảnh, tệp tin; tự lọc mật khẩu nhạy cảm; **giữ chuột `0.4s` trên dòng bất kỳ để hiện bảng xem trước nội dung lớn bên cạnh**.
- **Mac Mouse Fix & Quản lý Cửa sổ:** **Cuộn mượt 120Hz có quán tính & gia tốc động cho chuột rời** (chuyển đổi bước cuộn rời sang dòng pixel liên tục mượt như Trackpad/Windows, **fix triệt để tình trạng cuộn chuột ngoài siêu chậm trong Adobe Camera Raw** mà vẫn giữ nguyên Trackpad & zoom `⌘+Scroll` sắc nét), đảo chiều cuộn riêng chuột rời, **tuỳ chỉnh tốc độ cuộn con lăn độc lập `0.5x–8.0x`**, nút hông chuột Back/Forward, **bấm đồng thời Chuột Trái + Phải để mở Mission Control (như vuốt 3 ngón Trackpad)**, thu gọn icon Menu Bar (`Hidden Bar — ⌥⌘B`), chia cửa sổ nhanh (`Rectangle`), chuyển cửa sổ có ảnh xem trước (`Alt+Tab`), cắt dán `⌘X → ⌘V` trong Finder và **Khóa bàn phím vệ sinh máy (`⌃⌥⌘L`)**.

### 4. 🧹 Quản lý Khởi động & Dọn dẹp Hệ thống (Kleaner-style)
- **Quản lý `LaunchAgents` & Khởi động cùng macOS (`SMAppService`).**
- **Quét & Dọn rác chuyên sâu:** Bộ nhớ đệm ứng dụng, Media/Render Cache, Logs, Xcode DerivedData, **Cache Lập trình (`npm / pip / uv / CocoaPods / Gradle / Cargo / Yarn / Homebrew / pnpm`)**, **Cache Mô hình AI (`HuggingFace / Ollama`)**, **Bộ cài cũ (`.dmg / .pkg`)** và Thùng rác.
- **Phân tích Cây thư mục (`Folder Space Analyzer`):** Soi trực quan các thư mục/tệp chiếm nhiều dung lượng nhất kèm thanh tỉ lệ, duyệt sâu từng cấp và đưa vào Thùng rác 1 chạm.
- **Gỡ ứng dụng sạch (`AppCleaner-style`):** Tự quét kèm dữ liệu/cache tàn dư trong `~/Library` với nút kiểm tra trực tiếp trên Finder.
- **Tìm tệp dung lượng lớn:** Chọn quét bất kỳ thư mục hoặc ổ cứng rời nào, lọc theo dung lượng (`≥ 50MB` đến `≥ 1GB`), quét đa luồng không gây đơ ứng dụng.
- **Quét tệp & ảnh trùng lặp (`SHA-256`):** Chọn thư mục bất kỳ (`Downloads`, `Pictures`, `Desktop`...), nhóm chính xác các tệp giống hệt nhau và xoá hàng loạt bản thừa vào Thùng rác.

### 5. 🪟 Phiên bản cho Windows 10/11 (`SkyMyMac-Windows-x64.exe` — SkyAI & SkyLauncher)
- **🔍 `SkyLauncher` — Thanh Tìm nhanh Spotlight cho Windows (`Alt+Space`, đổi được phím tắt):**
  - Giao diện **Liquid Glass** nổi giữa màn hình, đồng bộ màu chủ đề & chế độ Siêu Mượt.
  - **Tìm tức thì ứng dụng, tệp, thư mục & Bookmark trình duyệt** (Edge, Chrome, Cốc Cốc, Brave, Vivaldi — đủ mọi profile), hỗ trợ **gõ Tiếng Việt không dấu** (`bao cao` → `Báo cáo`), **tìm viết tắt / fuzzy** (`vsc` → `Visual Studio Code`), **lọc theo đuôi tệp** (`report .pdf`, `.docx .xlsx`), tự học tần suất dùng và tự cập nhật chỉ mục thời gian thực (`FileSystemWatcher`).
  - **4 chế độ nhanh (`Ctrl+1..4`):** Ứng dụng • Tệp mở gần đây • Lệnh hệ thống & Cài đặt Windows (`ms-settings:`) • Lịch sử Clipboard.
  - **Tìm nội dung bên trong tài liệu (`in:` / `nd:` / `text:`):** Quét trực tiếp văn bản, mã nguồn và tệp Office (`.docx`, `.xlsx`, `.pptx`) theo yêu cầu kèm trích đoạn khớp.
  - **Máy tính, Đổi đơn vị & Hệ cơ số tức thì:** `200 * 15%`, `sqrt(144)`, `2.5 gb to mb`, `37 c to f`, `0xff`, `255 to hex`, mở đường dẫn trực tiếp (`D:\Projects`, `%appdata%`, `~\Downloads`), mở URL & phím tắt tìm Web (`yt`, `gg`, `maps`, `wiki`, `gh`, `tr`, `gpt`).
  - **Thao tác bàn phím & Kéo-thả mạnh mẽ:** `Enter` mở/chép, `Ctrl+Enter` mở trong Explorer, `Ctrl+Shift+Enter` chạy quyền Admin, `Ctrl+C` chép tệp/kết quả, `Ctrl+Shift+C` chép đường dẫn, menu chuột phải & **kéo-thả tệp thẳng từ khung tìm kiếm sang ứng dụng khác**; tự xác nhận trước các lệnh nguy hiểm (Sleep/Restart/Shutdown/Dọn Thùng rác).
- **📸 Lưu nhanh XMP Adobe Camera Raw trên Windows (`Alt+Shift+S`, đổi được phím tắt):** Tự động `Ctrl+A` → mở menu `•••` bên phải → xác minh `Export Settings to XMP` qua Windows UI Automation → chờ Camera Raw ghi xong → tự `Ctrl+Shift+A` trả về đúng 1 ảnh chính (tuyệt đối không gửi `Escape`), kèm **thẻ nhắc nổi không cướp chuột (`WS_EX_NOACTIVATE`)**, Định vị `•••` 3 giây và tự sao lưu lịch sử `.xmp_backup/`.
- **✨ Trợ lý `SkyAI Hybrid Pro` trên Windows Dynamic Island:** Hỗ trợ lệnh hệ thống Windows tức thì (giải phóng RAM, hẹn giờ, Power Plan, Flush DNS, dọn rác, tính toán), **Nhìn màn hình (`Screen Vision`)**, 4 nút **Writing Tools** (*Tóm tắt / Viết lại / Dịch chuẩn / Đây là gì?*), **Dán thay thế trực tiếp**, hỗ trợ Gemini Free Key / OpenAI / Ollama / Custom API.
- **🏝️ Dynamic Island `SkyIsland` cho Windows (60 FPS Animation & Video Drop):** Hiệu ứng mở đàn hồi `BackEase` / thu gọn `CubicEase`, **viền Neon 4 sắc xoay 360°**, 4 chế độ hiệu ứng viền, 12 chủ đề màu, sóng nhạc 30 FPS + Spotify/YouTube/Chrome/Edge + lời bài hát, Pomodoro, Ghi chú/To-Do, và **kéo-thả nén ảnh / Video MP4 / GIF / Tách MP3 / Nén `.ZIP`**.
- **🎧 Báo Pin Phụ kiện Bluetooth trên Windows** (Chuột / Bàn phím / Tai nghe qua Windows PnP) kèm cảnh báo pin yếu (`≤ 15%`) lên Dynamic Island + nút 1 chạm **Chế độ Siêu Mượt (`✨` ↔ `⚡`)**.
- **📸 Chụp ảnh & Chú thích nâng cao trên Windows:** Kéo chọn vùng màn hình → vẽ Mũi tên, Khung, Bút vẽ tự do, Chữ chú thích và **Che mờ khảm Mosaic thực tế**, Hoàn tác, Chép Clipboard hoặc Lưu PNG.
- **🚀 Bộ tối ưu Windows & Dọn rác Kleaner:** **Giải phóng RAM tức thì (`EmptyWorkingSet`)**, **Cập nhật toàn bộ ứng dụng qua `Winget`**, chuyển Power Plan (`Tiết kiệm / Cân bằng / Hiệu năng cao`), làm sạch DNS, khởi động lại Explorer, dọn rác 6 nhóm (**Temp, Trình duyệt, Dev Cache `npm/pip/uv/Cargo/Gradle`, AI Models `HuggingFace/Ollama`, Bộ cài cũ >30 ngày, Thùng rác**) & đổi 6 màu giao diện Accent ngay trên header.
- Thiết kế đồng bộ 5 tab như bản Mac (`Màn hình`, `Hệ thống`, `Tiện ích`, `Khởi động`, `Dọn dẹp`), tự nhận biết **Desktop PC vs Laptop**, **Lịch sử Copy đổi được phím tắt toàn cục**, OCR, Chấm màu `#HEX`, Nén ảnh, AdBlock toàn máy, và **SkyLink + QR Web Drop** đồng bộ Mac/Android/iOS.

---

## 🚀 Hướng dẫn Cài đặt Nhanh (Dành cho người dùng)

1. Vào mục [**Releases**](https://github.com/fast4gvpn/SKYMYMAC/releases/latest) tải tệp **`SkyMyMac.zip`**.
2. Giải nén và kéo **`SkyMyMac.app`** vào thư mục **`/Applications`**.
3. Nếu mở lần đầu macOS hiển thị cảnh báo ứng dụng từ nhà phát triển độc lập (Gatekeeper), mở **Terminal** và chạy lệnh:
   ```bash
   xattr -cr /Applications/SkyMyMac.app && open /Applications/SkyMyMac.app
   ```
4. Bấm vào biểu tượng ⚡ **SkyMyMac** trên thanh Menu Bar → mở mục **Quyền hệ thống** → bấm **`Cấp tất cả`**:
   - **Trợ năng (Accessibility):** Dành cho bộ gõ Tiếng Việt, chia cửa sổ, phím tắt toàn cục và Clipboard.
   - **Ghi màn hình (Screen Recording):** Dành cho chụp ghim màn hình và xem trước cửa sổ.
   - **Helper Phần cứng (SMC):** Nhập mật khẩu máy 1 lần để kích hoạt khóa sạc pin, điều khiển quạt và mount ổ NTFS tự động.
5. *(Tùy chọn — Ghi trực tiếp ổ cứng NTFS với 2 chế độ, không cần Brew/Terminal):*
   - Vào tab **Hệ thống → Hiệu năng → Đọc/Ghi Ổ NTFS** và chọn 1 trong 2 tab:
     - **`Ổ rời chuẩn (macFUSE)` *(Khuyên dùng)***: Hiện từng ổ rời ngay bên cạnh ổ đĩa hệ thống trong Finder (yêu cầu máy chip M1–M4 đã bật *Reduced Security* trong Recovery 1 lần).
     - **`Cài nhanh (FUSE-T)`**: Không cần vào Recovery tắt bảo mật, dùng được ngay (Finder hiển thị qua mục mạng `fuse-t (NFS)`).
   - Bấm cài 1 chạm và nhập mật khẩu Mac 1 lần duy nhất — mọi ổ NTFS đang cắm sẽ tự động mở **Đọc/Ghi** ngay.
6. **Cập nhật phiên bản mới:** Bấm trực tiếp vào nút phiên bản **`v1.x.x ↻`** ở góc trên giao diện SkyMyMac → chọn **Kiểm tra & Tự động cập nhật từ GitHub**.

---

## ⌨️ Phím tắt mặc định (Có thể tùy biến trong tab *Tiện ích*)

| Tổ hợp phím | Chức năng |
| :--- | :--- |
| `⌃Space` | Bật / Tắt nhanh bộ gõ Tiếng Việt |
| `⌘⇧C` | Mở bảng Lịch sử Clipboard |
| `⌘⇧1` | Chụp vùng màn hình & Chú thích |
| `⌘⇧2` | Chụp vùng màn hình & Ghim nổi trên cùng |
| `⌘⇧O` | Bóc chữ vùng chọn màn hình (OCR Tiếng Việt / Anh) |
| `⌥⇧O` | Quét vùng chọn màn hình & Dịch sang Tiếng Việt (`OCR + Dịch`) |
| `⌘⇧P` | Kính lúp chấm mã màu điểm ảnh (`#HEX`) |
| `⌘⇧R` | Quay vùng chọn / toàn màn hình trực tiếp ra `.MP4` |
| `⌥⇧S` | Lưu XMP toàn bộ ảnh trong Adobe Camera Raw (không cần bấm Done) |
| `Chuột Trái + Phải` | Mở nhanh Mission Control (như vuốt 3 ngón Trackpad) |
| `⌃⇧D` | Mở / Ẩn Khay kéo-thả tệp tạm (Drop Shelf) |
| `⌃⇧M` | Tắt / Bật nhanh Micro toàn cục |
| `⌃⇧F` hoặc `⌥ + Chuột phải` | Mở Menu Chuột phải nâng cao trong Finder |
| `⌃⇧Z` | Nén `.zip` các mục đang chọn trong Finder |
| `⌥⌘B` | Ẩn / Hiện các biểu tượng trên Menu Bar |
| `⌃⌥⌘L` | Khóa bàn phím & Trackpad để vệ sinh máy (`⌘⌥U` để mở) |
| `⌥Tab` | Chuyển đổi cửa sổ trực quan |
| `⌃⌥ + ←/→/↑/↓/↩` | Chia cửa sổ Nửa trái / Phải / Trên / Dưới / Phóng to |

---

## 🛠️ Biên dịch từ mã nguồn (Dành cho lập trình viên)

Yêu cầu: **macOS 14.0+** và **Xcode Command Line Tools (Swift 5.9+)**.

```bash
git clone https://github.com/fast4gvpn/SKYMYMAC.git
cd SKYMYMAC

# Chạy toàn bộ bộ kiểm thử tự động (Swift Testing)
swift test

# Đóng gói bản xuất bản sạch (tạo build/SkyMyMac.app & build/SkyMyMac.zip)
SKYMAC_CLEAN_RELEASE=1 ./build.sh
```

---

## 📬 Bản quyền & Liên hệ Hỗ trợ

- Phát triển & Bản quyền: **© Doanh** — Giấy phép mã nguồn mở [MIT License](LICENSE).
- Báo lỗi / Góp ý tính năng: Bấm trực tiếp vào mục **`© Doanh • Báo lỗi`** ở góc dưới phần mềm, tham gia [**Box Zalo Hỗ Trợ Cộng Đồng**](https://zalo.me/g/ds7ajncilihx3uzd1syg) hoặc liên hệ Zalo: [**08 6832 6832**](https://zalo.me/0868326832).
