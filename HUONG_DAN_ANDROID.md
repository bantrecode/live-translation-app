# Kế hoạch phát triển phiên bản Android – Live Translation

## 1. Mục tiêu phiên bản Android
Đưa ứng dụng Live Translation lên các thiết bị di động Android (điện thoại, máy tính bảng) với trải nghiệm:
- Thu âm trực tiếp qua Microphone của điện thoại (chế độ **Gặp mặt** song ngữ Anh - Việt và chế độ **Học / Nghe giảng**).
- Tự động nhận diện Whisper đa ngôn ngữ trên thiết bị (offline) hoặc tối ưu qua mô hình nhẹ.
- Dịch hai chiều tốc độ cao: Trực tuyến qua Google Translate khi có mạng, dự phòng ngoại tuyến qua Google ML Kit Translate.
- Tự động tóm tắt thông minh qua Gemini / Claude / Custom LLM API.
- Bố cục giao diện co giãn tối ưu cho màn hình dọc di động (Bottom Navigation Bar).

---

## 2. Kiến trúc & Công nghệ trên Android
- **Framework:** Flutter đa nền tảng (chia sẻ 90%+ mã nguồn `lib/core` và `lib/ui`).
- **Thu âm:** Sử dụng package `record` (`AudioEncoder.pcm16bits`, sample rate 16000 Hz, mono 1 channel).
- **Engine nhận diện giọng nói (STT):** `sherpa_onnx` (hỗ trợ native Android NDK `arm64-v8a` / `armeabi-v7a`).
- **Dịch ngoại tuyến (Offline Translation):** Tích hợp Google ML Kit Translation (`google_mlkit_translation`, mô hình ~30MB/ngôn ngữ tải theo nhu cầu).
- **Chạy nền:** Cấu hình `FOREGROUND_SERVICE` và `FOREGROUND_SERVICE_MICROPHONE` đảm bảo phiên dịch không bị hệ điều hành ngắt khi tắt màn hình hoặc chuyển ứng dụng.

---

## 3. Các bước triển khai chi tiết
1. **Quyền hệ thống & Cấu hình Android:**
   - Cập nhật [AndroidManifest.xml](file:///d:/live%20translation%20app/lt_app/android/app/src/main/AndroidManifest.xml) với các quyền `RECORD_AUDIO`, `INTERNET`, `ACCESS_NETWORK_STATE`, `FOREGROUND_SERVICE`.
   - Cài đặt App Name: "Live Translation", minSdk: 23 (Android 6.0+), targetSdk: 34 (Android 14).
2. **Đồng bộ nhận diện thương hiệu:**
   - Hoàn tất bộ icon launcher chất lượng cao từ mdpi (48px) đến xxxhdpi (192px) đồng nhất với bản Desktop.
3. **Cô lập mã nguồn đa nền tảng:**
   - Đảm bảo các API độc quyền của Windows (`window_manager`, WASAPI loopback C++, Screen OCR) tự động bỏ qua an toàn khi chạy trên Android runtime.
4. **Build & Phân phối APK:**
   - Lệnh biên dịch chuẩn: `flutter build apk --release --split-per-abi` tạo ra các file APK gọn nhẹ cho từng kiến trúc chip (`app-arm64-v8a-release.apk`).

