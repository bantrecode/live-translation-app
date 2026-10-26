# Hướng dẫn nhanh phiên bản Android – Live Translation

## 1. Cài đặt trên điện thoại Android
1. Tải gói cài đặt [LiveTranslation_v1.0.0_arm64-v8a.apk](file:///d:/live%20translation%20app/dist/LiveTranslation_v1.0.0_arm64-v8a.apk) (dung lượng gọn nhẹ ~60 MB, tối ưu cho 99% điện thoại Android hiện nay).
2. Mở file APK trên điện thoại để cài đặt và chọn **Cho phép cài đặt từ nguồn này**.
3. Cấp quyền **Microphone** khi khởi động ứng dụng lần đầu.

---

## 2. Các chế độ hoạt động chính
- **Gặp mặt 2 chiều (Mặc định & Khuyên dùng):** Đặt điện thoại giữa hai người (cách 0,5–1 m). App sử dụng Micro để thu âm hội thoại, tự động phân tích:
  - Người nước ngoài nói tiếng Anh → Dịch phụ đề sang tiếng Việt.
  - Bạn nói tiếng Việt → Dịch phụ đề sang tiếng Anh.
- **Nghe giảng (Micro):** Thu âm bài giảng/người nói tiếng Anh trực tiếp trong hội trường, lớp học qua Micro điện thoại để dịch sang tiếng Việt.

> [!NOTE]
> Android bảo mật không cho phép app bên thứ ba nghe lén âm thanh phát ra từ app khác (YouTube, Zoom...). Do đó, trên điện thoại app sử dụng Microphone để thu giọng nói thực tế.
> Để xem hướng dẫn toàn diện và bảng so sánh chi tiết giữa Windows & Android, vui lòng đọc [HUONG_DAN_SU_DUNG.md](file:///d:/live%20translation%20app/HUONG_DAN_SU_DUNG.md).

---

## 3. Cấu hình khuyến nghị trong Cài đặt
- **Mô hình Whisper:** Chọn mô hình **`base`** (~140 MB) để nhận diện 2 chiều siêu tốc, tiết kiệm pin và bộ nhớ.
- **Khuếch đại Micro (Software Gain):** Đặt mức **`2.0x`** để tăng âm lượng thu rõ khi người nói ở khoảng cách 1–2 mét.
- **Tóm tắt AI:** Nhập Gemini API key miễn phí tại tab Cài đặt để sử dụng tính năng tóm tắt nội dung buổi trò chuyện.
