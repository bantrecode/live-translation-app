# Nhật ký phát triển – Live Translation

Ghi lại những gì đã làm, quyết định và lý do. Mới nhất ở cuối. Mã bản Python cũ được lưu trong `_python_version_archive.zip`.

---

## 2026-10-20 – Giai đoạn Python (đã thay thế)

**Bước 1 – Khung Windows bằng Python/PyQt6.** Ghi âm mic + loa (WASAPI loopback qua `PyAudioWPatch`; `sounddevice` không hỗ trợ loopback), Whisper API, Google Translate, Claude tóm tắt, xuất TXT.

**Bước 2 – Bản Android bằng Flutter** (viết nhưng chưa build, vì chưa cài Flutter). Dịch vụ Kotlin thu mic + `AudioPlaybackCapture`.

**Bước 3 – Kế hoạch tính năng** chia 3 giai đoạn (xem `PHAT_TRIEN.md`).

**Bước 4 – Miễn phí, hai chiều, tách người nói.** Whisper chạy trên máy (`faster-whisper`), mic = "Tôi" (Việt → Anh), loa = "Đối tác" (Anh → Việt), cắt đoạn theo khoảng lặng, tóm tắt qua Gemini (có gói miễn phí).

**Bước 5 – Kiểm tra thực tế.** Phát giọng đọc qua loa → thu loopback → nhận đúng → dịch đúng. `deep-translator` bị Google chặn → gọi thẳng endpoint `translate.googleapis.com`. Đóng gói PyInstaller thành công (339 MB).

**Bước 6 – Chế độ học Zoom.** Ô "chỉ nghe, tắt mic" và cửa sổ phụ đề nổi.

## 2026-10-20/21 – Chuyển sang một codebase Flutter

**Vì sao:** hai ngôn ngữ nghĩa là sửa mỗi thứ hai lần, và bản Android đã lạc hậu so với bản Windows. Flutter chạy cả Windows và Android; giao diện, cắt đoạn, dịch, lưu file, tóm tắt dùng chung. Chỉ phần thu âm hệ thống là viết riêng theo hệ điều hành (giới hạn của hệ điều hành, không phải của Flutter).

**Công nghệ chọn**
- Nhận diện giọng nói: `sherpa_onnx` (Whisper chạy trên máy, có bản Windows và Android, chạy ở isolate nền).
- Thu mic: gói `record`.
- Thu loa Windows: **mã C++ tự viết** `windows/runner/win_audio.cpp` (WASAPI loopback). Ban đầu thử `audio_io` nhưng nó báo `SYSTEM_AUDIO_UNSUPPORTED` trên Windows 11 của người dùng (do kiểu thu "loại trừ tiến trình") → bỏ.
- Cửa sổ phụ đề nổi: `window_manager` (luôn trên cùng, bán trong suốt).

**Môi trường:** cài Flutter 3.47 vào `D:\dev\flutter`, Visual Studio Build Tools 2022 (C++), bật Developer Mode (Flutter cần symlink).

**Kiểm tra:** bộ cắt đoạn có unit test (2 bài đạt); link và tên file mô hình Whisper đã kiểm chứng; người dùng chạy thử thực tế và xác nhận hoạt động.

## 2026-10-21 – Phản hồi thử nghiệm: chậm, kém chính xác với giọng Ấn, giao diện

Phản hồi: bản dịch hơi chậm; giọng Anh-Ấn khó nhận; giao diện cần đẹp và thực tế hơn; cần gọn file.

**Tốc độ**
- Hiện chữ gốc **ngay khi nhận diện xong**, bản dịch điền vào sau (trước đây phải chờ cả hai). Dịch chạy song song, không chặn câu kế tiếp.
- Khoảng lặng kết thúc câu 1,0 → 0,8 giây; câu tối đa 12 → 10 giây.
- Nhận diện dùng nhiều luồng CPU hơn (nửa số nhân, tối đa 8).
- Hiển thị "Nhận diện ~X giây/câu" để người dùng tự chọn mô hình phù hợp máy.

**Độ chính xác**
- Mô hình tiếng Anh tách riêng khỏi tiếng Việt. Dùng bản `.en` (chuyên tiếng Anh) tốt hơn bản đa ngôn ngữ cùng cỡ. Chọn trong Cài đặt: `base.en` (nhanh), `small.en` (mặc định), `distil-large-v3.5` (chính xác nhất, hợp giọng Ấn Độ nhưng chậm hơn).
- Micro vẫn dùng mô hình đa ngôn ngữ `small` cho tiếng Việt.
- Prompt tóm tắt báo cho AI rằng bản ghi có thể sai từ do giọng Anh-Ấn, hãy suy luận theo ngữ cảnh.
- **Chưa đo:** `distil-large-v3.5` có thật sự tốt hơn và đủ nhanh trên máy này hay không; cần người dùng thử.

**Giao diện làm lại**
- Thanh điều hướng bên trái (3 mục: Trực tiếp / Bản ghi / Cài đặt); màn hình hẹp tự chuyển thanh dưới.
- Bong bóng chat: Đối tác bên trái, Tôi bên phải; chữ tiếng Việt to, bản gốc nhỏ bên dưới; chỉnh cỡ chữ, ẩn/hiện bản gốc, nút cuộn xuống cuối.
- Tab **Bản ghi**: danh sách các lần ghi, xem lại, tóm tắt AI (lưu cạnh file nên không gọi lại), sao chép, mở thư mục, xoá.
- Chế độ sáng/tối theo hệ thống.

**Dọn dẹp:** xoá bản Python, bản Android cũ (`mobile/`), file build (`dist/`, `build/`, `.spec`); mã Python được nén vào `_python_version_archive.zip`. Bản app nhỏ từ 339 MB xuống 50 MB (mô hình tải riêng).

**Đã kiểm tra:** phân tích tĩnh sạch, unit test đạt, build Windows release thành công, app mở và chạy ổn định.
**Chưa kiểm tra:** giao diện mới và mô hình `distil-large-v3.5` với giọng thật; chạy lâu 1–2 giờ.

**Việc còn tồn đọng**
- Android: cần viết dịch vụ Kotlin thu mic + âm thanh hệ thống, và kiểm tra nhận diện trên điện thoại (xem `PHAT_TRIEN.md`).
- Thư mục `mobile/` còn sót `.widget_preview` bị khoá bởi VS Code → xoá tay sau khi đóng VS Code.
- Chưa tách được nhiều người nước ngoài trong cùng một luồng loa.

## 2026-10-21 – Lỗi "dịch sai hết" khi phát YouTube

**Điều tra.** Đọc bản ghi đã lưu: toàn bộ là dòng "Tôi" với chữ Việt vô nghĩa (ví dụ "Có tên tìm tất cả t"), không có dòng "Đối tác" nào.
- Nguyên nhân chính: ở chế độ Họp không đeo tai nghe, **micro thu lại tiếng YouTube từ loa**, rồi bị ép nhận diện là tiếng Việt → ra chữ rác.
- Bản ghi đó thuộc phiên chạy trước khi sửa lỗi thu loa, lúc đó nguồn loa lỗi nên chỉ còn micro.
- Đã xác nhận từng khâu của nguồn loa hoạt động đúng: bộ thu C++ (đã biên dịch riêng và chạy thử: thu mạnh khi phát giọng đọc), Whisper `small.en` nhận đúng câu mẫu (1,7 giây), dịch đúng.

**Sửa.** Bộ lọc tiếng vọng: khi không đeo tai nghe, đoạn micro trùng thời điểm loa đang phát bị bỏ. Cài đặt có công tắc "Tôi đang đeo tai nghe" để tắt bộ lọc. Chế độ Họp hiện cảnh báo khi chưa bật. Thêm unit test.
**Hạn chế:** không đeo tai nghe thì không nói chen ngang được (tiếng bạn bị bỏ khi loa đang phát).

**Công cụ kiểm tra:** `lt_app/tool/stt_check.dart` nhận diện một file wav bằng mô hình đã tải, không cần giao diện. Ghi chú: Windows có `onnxruntime.dll` cũ trong System32 nên script phải nạp bản đúng bằng đường dẫn đầy đủ (app thì không bị vì dll nằm cạnh exe).

---

## Mẫu cho các lần sau

```
## YYYY-MM-DD
### Đã làm
### Quyết định & lý do
### Sự cố & cách xử lý
### Việc tiếp theo
```
