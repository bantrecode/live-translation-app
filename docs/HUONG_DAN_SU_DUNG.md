# Hướng dẫn sử dụng Live Translation (Windows & Android)

**Live Translation** là ứng dụng phiên dịch thời gian thực hai chiều Anh – Việt, tự động nhận diện giọng nói bằng AI Whisper, dịch tức thì và tóm tắt thông minh qua Gemini / Claude.

Ứng dụng được tối ưu hóa chuyên biệt cho hai nền tảng: **Windows Desktop** (máy tính) và **Android Mobile** (điện thoại / máy tính bảng).

---

## 1. Hướng dẫn sử dụng trên Windows Desktop

### 1.1. Cài đặt và khởi chạy
- **Cách 1 – Bản cài đặt tự động (Khuyên dùng):** Tải `LiveTranslation_Setup_v1.5.0.exe` ở trang Releases trên GitHub rồi chạy, bấm *Next* để cài đặt. App sẽ tạo shortcut trên Desktop và Start Menu.
- **Cách 2 – Bản Portable (Không cần cài đặt):** Giải nén file `dist/LiveTranslation_v1.5.0_Portable.zip`, mở thư mục và chạy trực tiếp `live_translation.exe`.
- *Lưu ý SmartScreen:* Nếu Windows hiển thị cảnh báo "Windows protected your PC", hãy bấm **More info** → **Run anyway** (do app chưa đăng ký chữ ký số thương mại).

### 1.2. Ba chế độ hoạt động trên Windows
Trên thanh chọn chế độ ở đầu trang **Trực tiếp**, bạn có thể chọn:

| Chế độ | Mục đích sử dụng | Nguồn thu âm | Luồng dịch |
| :--- | :--- | :--- | :--- |
| **Học** *(Mặc định PC)* | Xem video YouTube, bài giảng video, nghe giảng trên Zoom / Teams / Google Meet. | **Chỉ âm thanh loa máy tính** (WASAPI Loopback). Tắt micro hoàn toàn. | Tiếng Anh phát từ máy → Dịch sang **tiếng Việt**. |
| **Họp online** | Tham gia cuộc họp song ngữ trực tuyến (Zoom, Teams). | **Âm thanh loa** (đối tác) + **Micro của bạn** (nên cắm tai nghe). | Đối tác nói tiếng Anh → Dịch sang **tiếng Việt**.<br>Bạn nói tiếng Việt → Dịch sang **tiếng Anh**. |
| **Gặp mặt** | Trò chuyện trực tiếp ngoài đời thực với người nước ngoài. | **Chỉ Micro máy tính**, đặt laptop giữa hai người (khoảng cách 0,5–1 m). | Tự động nhận diện hai chiều: Anh dịch sang Việt và Việt dịch sang Anh. |

### 1.3. Các tính năng đặc quyền trên Windows
1. **Cửa sổ phụ đề nổi (Mini Subtitle / PiP):**
   - Bấm vào biểu tượng **Phụ đề nổi** trên thanh điều khiển.
   - Cửa sổ nhỏ gọn trong suốt sẽ luôn nổi trên cùng màn hình (*Always-On-Top*). Bạn có thể kéo đặt thanh phụ đề này ngay bên dưới video Zoom / Teams để tiện theo dõi.
   - Tùy chỉnh màu chữ, cỡ chữ, độ trong suốt trong mục **Cài đặt → Phụ đề nổi trên Zoom**.
2. **Dịch khung chat (OCR Màn hình):**
   - Bấm biểu tượng **OCR Màn hình** trên thanh công cụ, quét chọn vùng khung chat tiếng Anh trong Zoom hoặc Teams. App sẽ tự động nhận diện chữ và dịch trực tiếp.
3. **AI chạy trên máy hoàn toàn (Offline 100%):**
   - Khi không có kết nối Internet hoặc muốn bảo mật tuyệt đối, app có thể chuyển sang dùng mô hình dịch offline **EnViT5** và LLM tóm tắt cục bộ trên máy tính.

---

## 2. Hướng dẫn sử dụng trên Điện thoại Android

### 2.1. Cài đặt trên điện thoại
1. Chép file cài đặt `LiveTranslation_v1.5.0_arm64-v8a.apk` (tải ở trang Releases trên GitHub) vào điện thoại (qua dây cáp USB, Zalo, Google Drive...).
2. Mở file APK trên điện thoại để cài đặt. Nếu máy hỏi quyền "Cài đặt ứng dụng từ nguồn không xác định", hãy chọn **Cho phép**.
3. **Cấp quyền Micro:** Ở lần mở đầu tiên, app sẽ hiện hộp thoại xin quyền ghi âm. Vui lòng chọn **"Khi dùng ứng dụng"** hoặc **"Luôn cho phép"**.

### 2.2. Hai chế độ hoạt động trên Android
Do chính sách bảo mật của hệ điều hành Android, ứng dụng di động tập trung vào thế mạnh thu âm qua Microphone:

| Chế độ | Mục đích sử dụng | Nguồn thu âm | Luồng dịch |
| :--- | :--- | :--- | :--- |
| **Gặp mặt 2 chiều** *(Mặc định)* | Đặt điện thoại giữa hai người (khoảng cách 0,5–1 m) để nói chuyện trực tiếp. | **Microphone điện thoại** | Tự động phân tích giọng nói:<br>• Người nước ngoài nói tiếng Anh → Dịch sang **tiếng Việt**.<br>• Bạn nói tiếng Việt → Dịch sang **tiếng Anh**. |
| **Nghe giảng (Micro)** | Nghe giảng viên, diễn giả hoặc thuyết trình viên nói tiếng Anh trực tiếp trong hội trường, phòng học. | **Microphone điện thoại** | Thu tiếng Anh của người nói → Dịch phụ đề sang **tiếng Việt**. |

> [!IMPORTANT]
> **Lưu ý quan trọng về âm thanh trên Android:**
> Hệ điều hành Android cấm các ứng dụng bên thứ ba tự do thu lại âm thanh nội bộ phát ra từ các ứng dụng khác (như YouTube, cuộc gọi điện thoại thông thường, Zalo, Zoom). Vì vậy, phiên bản trên điện thoại chỉ thu âm thanh thực tế qua **Microphone**, không dùng để nghe âm thanh từ video phát trên chính chiếc điện thoại đó.

### 2.3. Thiết lập tối ưu trên Android
Vào tab **Cài đặt** trên điện thoại để tùy chỉnh:
1. **Chọn mô hình nhận diện giọng nói (AI Offline):**
   - **`base` (Khuyên dùng):** Dung lượng ~140 MB, nhận diện 2 chiều Anh – Việt nhanh gấp 3 lần, tiết kiệm RAM và pin.
   - **`tiny` (Siêu nhẹ):** Dung lượng ~75 MB, tải rất nhanh, phù hợp máy cấu hình cũ hoặc bộ nhớ hạn chế.
   - **`small` (Chính xác cao):** Dung lượng ~460 MB, chính xác hơn trong môi trường nhiều tạp âm.
   *(Lần đầu chọn mô hình mới, màn hình sẽ hiển thị thanh phần trăm và số MB đã tải cụ thể).*
2. **Khuếch đại tín hiệu Micro (Software Gain):**
   - Khi ngồi cách người nói 1–2 mét, hãy vào **Cài đặt → Âm lượng & Micro di động** và chọn độ khuếch đại **2.0x** hoặc **2.5x** để micro bắt tiếng rõ nét hơn.
3. **Thước đo tín hiệu Micro:**
   - Dưới chân màn hình luôn có thanh đo mức tín hiệu âm thanh (`Mic`). Khi nói, thanh này sẽ nhảy màu xanh; nếu thanh không nhảy, hãy kiểm tra lại quyền Micro trong Cài đặt máy.

---

## 3. Bảng so sánh chi tiết: Windows vs Android

| Tiêu chí | Windows Desktop | Android Mobile | Lý do kỹ thuật |
| :--- | :--- | :--- | :--- |
| **Mục đích chính** | Dịch bài giảng video, học Zoom, họp online, làm việc văn phòng. | Đàm thoại trực tiếp ngoài đời, nghe giảng trực tiếp trong phòng học/hội thảo. | Tính cơ động của điện thoại vs màn hình lớn làm việc của PC. |
| **Thu âm thanh loa hệ thống (Internal Audio)** | **Hỗ trợ 100%** (WASAPI Loopback). Thu trọn vẹn tiếng Zoom, YouTube, Teams mà không cần mic. | **Không hỗ trợ**. | Android áp dụng chính sách bảo mật nghiêm ngặt (chống nghe lén app khác). |
| **Thu âm Microphone ngoài** | Có (Mic laptop, tai nghe USB, webcam mic). | **Tối ưu hóa cao độ** cho Micro điện thoại, tích hợp khuếch đại Software Gain. | Điện thoại dùng cảm biến mic thu âm đa hướng và lọc ồn phần cứng. |
| **Các chế độ hoạt động** | 3 chế độ: *Học*, *Họp online*, *Gặp mặt*. | 2 chế độ: *Gặp mặt 2 chiều*, *Nghe giảng (Micro)*. | Ẩn chế độ "Họp online" trên điện thoại để tránh gây nhầm lẫn với tính năng bắt tiếng loa PC. |
| **Mô hình Whisper mặc định** | `distil-large-v3.5` hoặc `small.en` (chính xác cao, chuyên giọng Anh-Ấn). | `base` đa ngôn ngữ (~140 MB, tốc độ cao, tiết kiệm RAM/pin). | CPU máy tính x64 mạnh hơn nhiều so với chip di động ARM tiết kiệm điện. |
| **Cửa sổ phụ đề nổi (Always-On-Top)** | **Có** (Cửa sổ phụ đề mini trong suốt đè lên Zoom). | Không (chỉ hiển thị giao diện toàn màn hình). | Cơ chế quản lý cửa sổ di động Android không phù hợp dạng thanh phụ đề tự do. |
| **OCR quét dịch vùng màn hình** | **Có** (Chụp và dịch vùng chat Zoom/Teams). | Không. | Tính năng chuyên dụng cho không gian làm việc máy tính đa cửa sổ. |
| **Bộ dịch ngoại tuyến (Offline Translation)** | Mô hình EnViT5 trên máy tính. | Google ML Kit on-device translation (~30MB/ngôn ngữ). | Tối ưu hóa kích thước cài đặt nhẹ nhàng cho bộ nhớ điện thoại. |
| **Tóm tắt nội dung thông minh** | Gemini / Claude / LLM nội bộ (Llama, Qwen). | Gemini / Claude API. | Điện thoại không chạy mô hình LLM 7B/14B nặng hàng chục GB để tránh nóng máy. |
| **Xuất file bản ghi** | TXT, Markdown, SRT, DOCX (Microsoft Word). | TXT, Markdown, SRT. | Windows hỗ trợ mở và quản lý tệp Word trực tiếp. |

---

## 4. Quản lý bản ghi (cả hai nền tảng)

> Trong app có sẵn tab **Hướng dẫn** với các bước ngắn gọn cho từng tính năng dưới đây.

1. **Lưu tự động:** khi đang dịch, bản nháp được lưu mỗi 30 giây. Bấm **Dừng** để lưu bản hoàn chỉnh vào `Documents/LiveTranslation` (hoặc thư mục dữ liệu app trên Android).
2. **Gom bản ghi vào thư mục:**
   - Trước khi ghi, bấm ô thư mục cạnh nút micro (ban đầu ghi "Chung"), chọn thư mục có sẵn hoặc "Thư mục mới…" (ví dụ *Netgear*, *Dante*). Bản ghi tự lưu vào đó và app nhớ lựa chọn cho lần sau.
   - Có thể chuyển bản ghi sau khi ghi: tab **Bản ghi** → dấu ⋮ → "Chuyển vào thư mục…". Đổi tên, xoá thư mục đều không làm mất bản ghi.
   - Tóm tắt, tài liệu học và file xuất luôn đi theo bản ghi khi chuyển, đổi tên hoặc xoá.
3. **Tìm kiếm:** ô tìm ở đầu tab **Bản ghi** tìm trong mọi bản ghi và thư mục, không cần gõ dấu, không phân biệt hoa thường; nhiều từ thì bản ghi phải chứa đủ các từ.
4. **Xuất file:** dấu ⋮ của bản ghi → Word (.docx), Markdown (.md), phụ đề (.srt).
5. **Sao lưu và chuyển máy:** ở tab **Bản ghi** (ngoài thư mục) có nút *Mở thư mục bản ghi*, *Sao lưu (zip)* và *Khôi phục* (chỉ thêm bản ghi còn thiếu, không ghi đè).

## 4b. Tóm tắt và tự học bằng AI

Lấy key Gemini miễn phí tại [Google AI Studio](https://aistudio.google.com/apikey) và dán vào **Cài đặt → Gemini API key** (hoặc dùng Claude, hoặc AI chạy trên máy).

1. **Tóm tắt bằng AI:** *Chi tiết đầy đủ* (biên bản dài, giữ số liệu và từng bước) hoặc *Ngắn gọn*.
2. **Học tập ▾** (nút cạnh Tóm tắt), tạo 5 loại tài liệu lưu cạnh bản ghi:
   - **Từ vựng chuyên ngành:** thuật ngữ, nghĩa, giải thích, ví dụ lấy từ chính bài giảng.
   - **Bài học chi tiết:** bài giảng viết lại như giáo trình.
   - **Thẻ ôn tập hỏi - đáp:** có nút *Xuất cho Anki* (file import được vào Anki).
   - **Trắc nghiệm:** 10 câu có đáp án và giải thích.
   - **Tóm tắt 1 trang:** ôn nhanh trước buổi họp hoặc kỳ thi.
3. **Từ điển riêng theo thư mục:** trong thư mục, bấm biểu tượng kiểm tra chính tả, mỗi dòng `sai=đúng` (ví dụ `dante control=Dante Controller`). Áp dụng cho các lần ghi sau vào thư mục đó, cộng với từ điển chung.
4. **Tóm tắt cả thư mục:** trong thư mục, bấm biểu tượng quyển sách để gộp mọi buổi thành một tài liệu ôn tập (lưu thành `_Tong_hop.summary.md`).

Gemini hoặc Claude cho kết quả tốt nhất; AI chạy trên máy dùng được nhưng yếu hơn, nhất là với trắc nghiệm và bài học chi tiết.

## 4c. Cài đặt thông minh và cập nhật

- **Cấu hình máy này** (Cài đặt): app đọc RAM, CPU, card đồ họa, ổ đĩa, đề xuất mô hình nhận diện phù hợp; nút *Áp dụng đề xuất* chọn giúp. Nút *Sao chép thông tin máy* tạo đoạn chữ để gửi cho người hỗ trợ (không chứa API key hay nội dung bản ghi).
- **Quét lại mô hình:** sau khi chép mô hình offline vào thư mục `models` (hoặc thư mục `offline_models` ở gốc một ổ đĩa bất kỳ), bấm nút này để app nhận ngay, không cần mở lại.
- **Cập nhật ứng dụng:** app tự kiểm tra bản mới khi mở (tối đa 12 giờ một lần) và báo nếu có. Vào **Cài đặt → Cập nhật ứng dụng → Kiểm tra cập nhật**. Windows: *Tải và cài đặt* rồi app tự đóng để cài. Android: nút mở trang tải APK. App kiểm tra mã SHA-256 của file tải về nếu bản phát hành có đính kèm file `.sha256`.

---

## 5. Khắc phục sự cố thường gặp (Troubleshooting)

- **Điện thoại không nghe thấy gì / Thước đo âm lượng không nhảy:**
  1. Kiểm tra bạn đang ở chế độ **"Gặp mặt 2 chiều"** hoặc **"Nghe giảng (Micro)"**.
  2. Vào Cài đặt điện thoại → *Ứng dụng* → *Live Translation* → *Quyền* → Đảm bảo quyền **Micro** đã được BẬT.
  3. Tăng mức khuếch đại micro lên `2.0x` hoặc `2.5x` trong tab Cài đặt.
- **Máy tính không thu được tiếng YouTube / Zoom:**
  1. Đảm bảo đang chọn chế độ **"Học"** hoặc **"Họp online"**.
  2. Nếu dùng tai nghe Bluetooth, hãy kết nối tai nghe với máy tính **trước khi** mở ứng dụng Live Translation.
- **Mô hình tải lâu hoặc báo lỗi mạng:**
  1. Đảm bảo thiết bị có kết nối mạng ổn định trong lần bấm "Bắt đầu" đầu tiên để tải mô hình Whisper.
  2. Trên điện thoại, khuyên dùng mô hình **`base`** hoặc **`tiny`** để tải về chỉ trong 10–30 giây.

