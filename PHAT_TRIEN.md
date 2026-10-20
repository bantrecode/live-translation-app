# Tài liệu phát triển – Live Translation

Nhật ký thay đổi nằm ở `NHAT_KY.md`. Hướng dẫn cài đặt ở `HUONG_DAN_CAI_DAT.md`.

## 1. Mục tiêu

Ứng dụng cá nhân, miễn phí, chạy trên laptop Windows (và sau đó Android):
- Nghe âm thanh Zoom/Teams/video (tiếng Anh) và hiện **bản dịch tiếng Việt** gần như tức thì.
- Chế độ họp: khi bạn nói tiếng Việt qua micro thì hiện **bản dịch tiếng Anh**.
- Phân biệt **Tôi** và **Đối tác**. Lưu bản ghi `.txt`, tóm tắt bằng AI.
- Chạy được với giọng Anh-Ấn Độ và các giọng khó nghe.

## 2. Luồng xử lý

```
Loa (WASAPI loopback, C++) -> Segmenter -> Whisper EN -> hiện chữ gốc -> Dịch EN->VI -> điền bản dịch
Mic (gói record)           -> Segmenter -> Whisper VI -> hiện chữ gốc -> Dịch VI->EN -> điền bản dịch
                                                                      -> Dừng: lưu .txt -> tóm tắt (Gemini/Claude)
```

1. **Thu âm:** hai luồng riêng, 16 kHz mono PCM16. Loa do mã C++ trong runner thu, Dart đọc bằng cách hỏi liên tục (100 ms).
2. **Cắt đoạn (`segmenter.dart`):** theo năng lượng RMS. Bắt đầu khi vượt ngưỡng (Cài đặt → độ nhạy), kết thúc sau 0,8 giây im lặng hoặc 10 giây, bỏ đoạn dưới 0,4 giây, giữ 0,3 giây đầu câu. Loopback không gửi dữ liệu khi im lặng nên có thêm bộ đếm giờ.
3. **Nhận diện (`stt_worker.dart`):** Whisper qua sherpa-onnx, chạy ở isolate riêng mỗi mô hình để giao diện không đứng. Mỗi nguồn ép đúng ngôn ngữ (loa `en`, mic `vi`).
4. **Hiển thị liền, dịch sau (`engine.dart`):** chữ gốc hiện ngay khi nhận diện xong; Google Translate (gtx, miễn phí) chạy song song rồi điền vào dòng. Câu được chèn theo thời gian nên đúng thứ tự dù hai nguồn xong lệch nhau.
5. **Lưu & tóm tắt:** khi dừng, ghi `Documents\LiveTranslation\meeting_*.txt`. Tóm tắt lưu cạnh file (`*.txt.summary.md`).

## 3. Cấu trúc mã (`lt_app/`)

| Đường dẫn | Vai trò |
|---|---|
| `lib/main.dart` | Khởi động, cửa sổ, theme |
| `lib/core/config.dart` | Nguồn âm thanh (sys/mic → ngôn ngữ), các hằng số cắt đoạn |
| `lib/core/audio_capture.dart` | Thu mic (`record`) và loa (kênh `lt/winaudio`) |
| `lib/core/segmenter.dart` | Cắt đoạn theo khoảng lặng (có unit test) |
| `lib/core/stt_worker.dart` | Whisper chạy ở isolate nền |
| `lib/core/model_manager.dart` | Tải và giải nén mô hình lần đầu |
| `lib/core/engine.dart` | Điều phối toàn bộ luồng, trạng thái cho giao diện |
| `lib/core/services.dart` | Dịch, cài đặt, tóm tắt, định dạng TXT |
| `lib/ui/` | `home` (điều hướng), `live_page`, `records_page`, `settings_page`, `mini_subtitle`, `theme` |
| `windows/runner/win_audio.cpp` | Thu âm thanh loa Windows (WASAPI loopback) |
| `test/segmenter_test.dart` | Kiểm tra bộ cắt đoạn |

## 4. Giao diện

- **Trực tiếp:** chọn Học (chỉ nghe) hoặc Họp (nghe + nói); bong bóng chat (Đối tác trái, Tôi phải); chữ Việt to, bản gốc nhỏ; chỉnh cỡ chữ, ẩn/hiện bản gốc; nút Bắt đầu/Dừng lớn ở đáy; nút phụ đề nổi.
- **Phụ đề nổi:** cửa sổ đen luôn nằm trên Zoom, hiện 3 dòng Việt gần nhất, kéo để di chuyển, chỉnh cỡ chữ.
- **Bản ghi:** danh sách các lần ghi, xem lại, tóm tắt AI, sao chép, mở thư mục, xoá.
- **Cài đặt:** chọn mô hình tiếng Anh, độ nhạy tiếng nói, API key tóm tắt.

## 5. Chất lượng và tốc độ nhận diện

Whisper luôn xử lý một khung cố định, nên chi phí mỗi câu gần như không đổi dù câu ngắn hay dài. Mô hình càng lớn càng chính xác nhưng càng chậm. Thanh dưới màn hình cho thấy thời gian nhận diện mỗi câu để bạn tự chọn.

| Mô hình | Dung lượng tải | Khi nào dùng |
|---|---|---|
| `base.en` | ~210 MB | Máy yếu, tiếng Anh rõ |
| `small.en` (mặc định) | ~640 MB | Đa số trường hợp |
| `distil-large-v3.5` | ~530 MB | Giọng Ấn Độ / khó nghe; cần máy mạnh |
| `small` (đa ngôn ngữ) | ~640 MB | Dùng cho micro tiếng Việt, cố định |

Nếu giọng vẫn khó, các hướng tiếp theo: từ điển thuật ngữ/tên riêng, ghép câu ngắn thành câu dài trước khi dịch, dùng GPU, dịch bằng Gemini có ngữ cảnh thay Google Translate.

## 6. Kế hoạch phát triển tiếp

### Android (ưu tiên kế)
- [ ] Dịch vụ Kotlin thu mic + `AudioPlaybackCapture` (Android 10+), tách thành hai nguồn `mic` và `sys` giống Windows.
- [ ] Kiểm tra `sherpa_onnx` và `record` trên điện thoại thật; dùng mô hình nhỏ (`base.en`).
- [ ] Bố cục một cột, thanh điều hướng dưới (đã có sẵn khi màn hình hẹp).
- [ ] Giới hạn đã biết: Android thường chặn thu cuộc gọi thoại Zoom/Teams → cần bật loa ngoài.

### Windows
- [ ] Tạm dừng / tiếp tục; tự lưu bản nháp mỗi 30 giây để không mất khi app sập.
- [ ] Từ điển thuật ngữ / tên riêng.
- [ ] Ghép các đoạn ngắn thành câu trước khi dịch.
- [ ] Chọn thiết bị mic / loa thủ công; thanh mức âm lượng.
- [ ] Xuất DOCX / Markdown / SRT.
- [ ] Tách nhiều người nói trong luồng loa (nặng, để sau).
- [ ] Đóng gói bộ cài (installer) và ký số.

## 7. Giới hạn đã biết

| Vấn đề | Cách xử lý |
|---|---|
| Không đeo tai nghe: mic thu lại tiếng loa nên bị ghi trùng thành "Tôi" | Đeo tai nghe; về sau có thể trừ tiếng vọng |
| Nhiều người nước ngoài gộp thành một "Đối tác" | Để sau |
| Độ trễ = thời gian người nói dứt câu + thời gian nhận diện | Chọn mô hình nhẹ hơn; xem thanh trạng thái |
| Google Translate không chính thức, có thể bị giới hạn nếu dùng rất nhiều | Chuyển sang dịch bằng Gemini khi cần |
| Văn bản (không phải âm thanh) được gửi tới Google khi dịch, và tới Gemini/Claude khi tóm tắt | Cân nhắc với nội dung nhạy cảm |
| Cần Windows 10/11 64-bit; mô hình tải lần đầu cần mạng | |
