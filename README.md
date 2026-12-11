# ⚡ SkyMyMac — All-in-One Toolkit cho macOS & Windows

**SkyMyMac** là hệ sinh thái công cụ hệ thống tất-cả-trong-một siêu nhẹ dành cho cả **macOS 14.0+ (Apple Silicon & Intel)** và **Windows 10/11 (x64)** — gom hơn **22 tiện ích thiết yếu** cùng cầu nối **SkyLink (Universal Clipboard 2 chiều, Handoff Web & Gửi Tệp giữa Mac ↔ Windows ↔ iPhone)** vào một ứng dụng gọn nhẹ duy nhất.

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
- **Giám sát Thời gian thực (`iStat Menus-style`):** Hiển thị `% CPU`, `% RAM (+ Cache)`, `% GPU`, nhiệt độ SoC, biểu đồ công suất `60s`, tốc độ Mạng + **Speedtest trực tiếp**, và trình **Quản lý Tác vụ (Task Manager)** đo RAM, Cache đĩa, CPU, GPU, mức tiêu thụ điện (Watt) từng ứng dụng.
- **Khóa sạc Pin thông minh (`AlDente-style`):** Giới hạn mức sạc (`60%–100%`) qua AppleSMC (`CHTE / bfF0 / CH0B / BCLM`), sơ đồ dòng điện trực quan (`Adapter W → System W + Battery W`), tự động xả pin về ngưỡng đặt sẵn sau khi mở máy.
- **Điều khiển Quạt tản nhiệt (`Macs Fan Control-style`):** Chế độ Tự động, Trung bình, Cao hoặc chỉnh tay tốc độ quạt theo `% / RPM`.
- **Quản lý Ổ đĩa & Đọc/Ghi Trực tiếp Ổ cứng NTFS (`Tuxera / Mounty-style`):**
  - Tự động nhận diện và mở khóa **Đọc/Ghi đồng bộ (`sync`)** ngay khi cắm ổ cứng/USB định dạng **NTFS** thông qua `DiskArbitration` (hỗ trợ driver mã nguồn mở **FUSE-T + NTFS-3G** không cần vào Recovery tắt SIP, hoặc tận dụng driver Tuxera/Paragon sẵn có).
  - Tích hợp công cụ gỡ khóa **Windows Fast Startup / Hibernate**, tự xả bộ nhớ đệm (`/bin/sync`) trước khi tháo, **tuỳ chọn tự ngắt ổ NTFS trước khi gập máy (Sleep)** để tránh treo `IOMediaBSDClient` lúc Wake, chống rút nhầm khi ổ đang chép dữ liệu và báo rõ ứng dụng nào đang giữ ổ (`lsof`).
- **Tiện ích Thiết bị & Sức khỏe:**
  - **AirPods thông minh:** Tự hiện mức pin `L / R / Case` khi kết nối, khóa cố định chế độ **Chống ồn (ANC)** chống tự nhảy sang Xuyên âm, và **Ngắt âm 1 bên tai (`Tắt âm Trái / Phải`)** mà vẫn giữ nguyên chống ồn cả 2 tai.
  - **Chuyển nhanh Loa / Micro & Tắt Mic toàn cục (`⌃⇧M`)** bằng `CoreAudio`.
  - **Đèn nền bàn phím (`CoreBrightness`)**, **Chống ngủ màn hình (`Caffeinate`)**, **Hẹn giờ Ngủ / Tắt máy (`1–720 phút`)**, và **Nhắc nghỉ mắt `20-20-20`**.

### 3. ⌨️ Năng suất, Bộ gõ Tiếng Việt & Menu Chuột Phải Finder
- **Bộ gõ Tiếng Việt `Gõ Nhanh` siêu nhẹ (`Telex / VNI`):**
  - Hỗ trợ gõ tắt (`Snippets`), bỏ dấu tự do, chuyển mũ/móc linh hoạt, tương thích hoàn hảo trình duyệt, Spotlight, IDE và bộ Office.
  - **Tự động chuyển `EN` theo từng ứng dụng:** Tự về `EN` khi vào các ứng dụng dựng phim, đồ họa, Terminal, IDE để không bao giờ kẹt phím tắt đơn, và tự nhớ chế độ `VI / EN` riêng cho từng phần mềm.
- **Menu Chuột Phải Finder (`MouseBoost Pro-style`):**
  - Kích hoạt bằng `⌥ + Chuột phải` (hoặc `⌃ + Chuột phải` / `Chuột giữa` / `⌃⇧F` / menu `Services` gốc của Finder).
  - Tạo nhanh tệp mới (`.txt`, `.md`, `.docx`, `.csv` chuẩn tiếng Việt Excel, `.sh`, `.py`, `.json`, `.html`), tạo nhanh cây thư mục dự án, sao chép đường dẫn POSIX/Terminal, mở thư mục bằng Terminal/VS Code/Cursor, cắt-chuyển file bằng chuột, gỡ chặn Gatekeeper (`xattr -cr`) và xóa vĩnh viễn bỏ qua Thùng rác.
  - **Nén & Giải nén đa định dạng (`.zip`, `.tar.gz`, `.7z`) & Giải nén tại đây**, kèm phím tắt tuỳ biến **`⌃⇧Z`** nén nhanh mục đang chọn.
  - **Đổi tên hàng loạt (`Batch Rename`), Tạo lối tắt ra Desktop & Gửi qua AirDrop** ngay trong menu chuột phải.
- **🏝️ Dynamic Island Tai Thỏ (`SkyIsland` — Liquid Glass iOS 27):**
  - Tự đo kích thước tai thỏ phần cứng trên từng dòng MacBook (`auxiliaryTopLeftArea` / `auxiliaryTopRightArea`), tuỳ chỉnh **Độ mờ Glass (`0%–90%`)**, **Độ dài & độ dày Tai Thỏ tỉ lệ 1×3 (`75%–220%`)**, và **Kích thước Popup (`75%–170%`)**.
  - **Đồng bộ nhạc thời gian thực (`<50ms` qua `MediaRemote` Stream + đồng bộ 1:1 Spotify/Apple Music):** Hiển thị ảnh bìa, tên bài hát chạy chữ vô tận (`Marquee`), **thanh tiến độ hỗ trợ bấm/kéo tua trực tiếp (`MM:SS / MM:SS`)**, nút Play/Pause/Prev/Next và **Live Synced Lyrics** từ `lrclib.net` (hỗ trợ cả `plainLyrics` dự phòng và nút bù trễ **`-0.5s / +0.5s`**) cho mọi trình phát (Spotify, Apple Music, YouTube, TikTok, trình duyệt...).
  - **Kéo chữ thả vào Tai Thỏ để Dịch nhanh** (tự nhận diện ngôn ngữ → Tiếng Việt hoặc Việt → Anh, khung cuộn mượt) & **Đếm ngược `SkyTimer` (`5p / 15p / 25p`)** chạy từng giây ở cánh phải tai thỏ.
  - Dải nút thao tác nhanh ngay trên đảo: `OCR`, `Dịch ảnh`, `HEX`, `Khay kéo-thả`, `Mic`, `Quay MP4`.
- **🛡️ Chặn Quảng Cáo Toàn Máy (`System-Wide AdBlock`):**
  - Chặn quảng cáo & tracker trên toàn hệ thống (trình duyệt & app) bằng tệp `/etc/hosts` kết hợp DNS AdGuard / Cloudflare với 3 mức lọc (*Cơ bản*, *Chuẩn ~80k+ domain*, *Mạnh*) và danh sách **Ngoại lệ (Whitelist)**.
- **🔗 SkyLink — Đồng bộ Mac ↔ Windows ↔ iPhone (`AES-256-GCM`):**
  - Copy–Paste 2 chiều tự động (Văn bản & Ảnh Full HD), gửi Link Handoff và gửi Tệp qua mạng Wi-Fi/LAN bằng mã PIN 6 số (hiển thị sẵn IP LAN trên máy Mac); bản Windows hỗ trợ thêm **cổng QR kết nối trực tiếp iPhone/iPad**.
- **Studio Nhanh (OCR • OCR + Dịch • Chấm Màu • Quay MP4 • Nén Ảnh):**
  - **Bóc chữ màn hình tức thì (`Screen OCR` — `⌘⇧O`):** Quét vùng bất kỳ trên màn hình (video, PDF khóa copy, ảnh) bằng Neural Engine `Vision.framework`, nhận diện chuẩn Tiếng Việt có dấu & Tiếng Anh và chép thẳng vào Clipboard.
  - **Quét ảnh & Dịch sang Tiếng Việt (`OCR + Dịch` — `⌥⇧O`, tuỳ biến phím tắt):** Bóc chữ đa ngôn ngữ (Việt, Anh, Trung, Nhật, Hàn), tự động dịch sang Tiếng Việt, chép vào Clipboard và hiển thị ngay trên **Tai Thỏ `SkyIsland`**.
  - **Kính lúp Chấm mã màu Pixel (`#HEX` — `⌘⇧P`):** Hút màu bất kỳ điểm ảnh nào trên màn hình (`NSColorSampler`), tự lưu lịch sử màu gần đây và chép mã `#HEX`.
  - **Quay màn hình / vùng chọn trực tiếp ra `.MP4` nhẹ (`⌘⇧R`):** Sử dụng `ScreenCaptureKit` + phần cứng Apple Silicon H.264 xuất thẳng ra `.mp4` gọn nhẹ ngoài Desktop và tự chép vào Clipboard để gửi ngay qua Zalo/Telegram.
  - **Đổi đuôi & Nén ảnh nhanh ngay trong Chuột phải Finder:** Chọn 1 hoặc hàng loạt ảnh `.heic / .webp / .png / .tiff` → nén giảm ~70% dung lượng, thu nhỏ chuẩn Full HD `1920px`, đổi sang `.jpg` / `.png` hoặc bóc chữ OCR ngay lập tức.
  - **Thông báo nổi siêu gọn (`HUD Toast`):** Hiển thị viên thuốc trong suốt xuyên chuột khi chuyển `Gõ VI ↔ Gõ EN`, `Tắt/Bật Mic`, `OCR`, `Chấm màu`.
- **Khay Kéo-Thả Tệp Tạm Thời (`Dropover / Yoink-style` — `⌃⇧D`):** Lắc nhẹ chuột khi đang kéo file để mở khay nổi, gom nhiều tệp từ nhiều thư mục rồi kéo thả một lượt sang ứng dụng đích.
- **Chụp & Ghim Ảnh Nổi Trên Cùng (`⌘⇧2`) & Chụp Chú Thích (`⌘⇧1`):** Ghim ảnh tham chiếu nổi trên mọi cửa sổ với thanh chỉnh độ mờ và chế độ **Xuyên chuột** (giữ phím `⌥` để tương tác lại).
- **Lịch sử Clipboard (`Maccy-style` — `⌘⇧C`):** Lưu văn bản, liên kết, mã màu, hình ảnh, tệp tin; tự lọc mật khẩu nhạy cảm; **giữ chuột `0.4s` trên dòng bất kỳ để hiện bảng xem trước nội dung lớn bên cạnh**.
- **Mac Mouse Fix & Quản lý Cửa sổ:** Đảo chiều cuộn riêng chuột rời (giữ nguyên Trackpad), nút hông chuột Back/Forward, **bấm đồng thời Chuột Trái + Phải để mở Mission Control (như vuốt 3 ngón Trackpad)**, thu gọn icon Menu Bar (`Hidden Bar — ⌥⌘B`), chia cửa sổ nhanh (`Rectangle`), chuyển cửa sổ có ảnh xem trước (`Alt+Tab`), cắt dán `⌘X → ⌘V` trong Finder và **Khóa bàn phím vệ sinh máy (`⌃⌥⌘L`)**.

### 4. 🧹 Quản lý Khởi động & Dọn dẹp Hệ thống
- **Quản lý `LaunchAgents` & Khởi động cùng macOS (`SMAppService`).**
- **Quét & Dọn rác an toàn:** Bộ nhớ đệm ứng dụng, Media/Render Cache, Logs, Xcode DerivedData, Thùng rác.
- **Gỡ ứng dụng sạch (`AppCleaner-style`):** Tự quét kèm dữ liệu/cache tàn dư trong `~/Library` với nút kiểm tra trực tiếp trên Finder.
- **Tìm tệp dung lượng lớn:** Chọn quét bất kỳ thư mục hoặc ổ cứng rời nào, lọc theo dung lượng (`≥ 50MB` đến `≥ 1GB`), quét đa luồng không gây đơ ứng dụng.
- **Quét tệp & ảnh trùng lặp (`SHA-256`):** Chọn thư mục bất kỳ (`Downloads`, `Pictures`, `Desktop`...), nhóm chính xác các tệp giống hệt nhau và xoá hàng loạt bản thừa vào Thùng rác.

### 5. 🪟 Phiên bản cho Windows 10/11 (`SkyMyMac-Windows-x64.exe`)
- Thiết kế đồng bộ 5 tab như bản Mac (`Màn hình`, `Hệ thống`, `Tiện ích`, `Khởi động`, `Dọn dẹp`) dạng cửa sổ gọn cạnh System Tray.
- Tự nhận biết **Máy tính bàn (Desktop PC)** vs **Laptop** trong `Pin & Nguồn`, chỉnh độ sáng, Night Light, độ phân giải/Hz, chia cửa sổ, **Lịch sử Copy đổi được phím tắt toàn cục**, OCR, Chấm màu `#HEX`, Nén ảnh, AdBlock toàn máy, Quản lý khởi động, Dọn rác & Tìm tệp lớn, và **SkyLink** đồng bộ với Mac/iPhone.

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
