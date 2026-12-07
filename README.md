# Live Translation

Dịch trực tiếp Anh ⇄ Việt cho Windows và Android: nghe âm thanh Zoom/Teams/video hoặc micro, hiện bản dịch gần như tức thì, tách người nói (Người 1, 2, 3…), lưu bản ghi theo thư mục và tạo biên bản chi tiết bằng AI.

## Tải về

**[➡ Trang tải bản mới nhất (Releases)](../../releases/latest)**

| Thiết bị | File | Ghi chú |
|---|---|---|
| Windows 10/11 (khuyên dùng) | [**Tải LiveTranslation_Setup_v1.5.0_Lite.exe**](https://github.com/bantrecode/live-translation-app/releases/latest/download/LiveTranslation_Setup_v1.5.0_Lite.exe) (**16 MB**) | Bản gọn, tải rất nhanh. Dịch bằng Google khi có mạng |
| Windows, dùng được khi không có mạng | [Tải LiveTranslation_Setup_v1.5.0.exe](https://github.com/bantrecode/live-translation-app/releases/latest/download/LiveTranslation_Setup_v1.5.0.exe) (294 MB) | Bản đầy đủ, kèm bộ dịch offline |
| Windows (không cần cài) | [Tải LiveTranslation_v1.5.0_Lite_Portable.zip](https://github.com/bantrecode/live-translation-app/releases/latest/download/LiveTranslation_v1.5.0_Lite_Portable.zip) (21 MB) | Giải nén rồi mở `live_translation.exe` |
| Android (điện thoại đời mới) | [Tải LiveTranslation_v1.5.0_arm64-v8a.apk](https://github.com/bantrecode/live-translation-app/releases/latest/download/LiveTranslation_v1.5.0_arm64-v8a.apk) (61 MB) | Đa số máy từ 2017 trở lại |
| Android (máy cũ) | [Tải LiveTranslation_v1.5.0_armeabi-v7a.apk](https://github.com/bantrecode/live-translation-app/releases/latest/download/LiveTranslation_v1.5.0_armeabi-v7a.apk) (47 MB) | |

Lần chạy đầu cần có mạng để app tải các mô hình nhận diện còn thiếu (vài chục đến vài trăm MB, chỉ một lần).

**Tải chậm?** Hãy dùng bản Lite (16 MB). Bản đầy đủ 294 MB chỉ cần khi bạn muốn dịch offline hoàn toàn. Bản Lite có nút **Cài đặt → AI chạy trên máy → Tải bộ dịch offline** (~280 MB, một lần) để dịch không cần mạng; hoặc tải thẳng [LiveTranslation_Translator_Pack.zip](https://github.com/bantrecode/live-translation-app/releases/latest/download/LiveTranslation_Translator_Pack.zip) và giải nén vào thư mục `models/`.

**Windows báo "không xác định nhà phát hành"?** Bộ cài được ký bằng chứng chỉ tự tạo. Bấm *More info → Run anyway*, hoặc cài trước file `LiveTranslation_Certificate.cer` (có trong Releases).

**Android:** mở file `.apk` trên điện thoại, cho phép "cài từ nguồn không xác định" khi được hỏi. Android không cho thu âm thanh nội bộ của app khác, nên chủ yếu dùng micro.

## Tính năng chính
- Hiện chữ và bản dịch ngay khi đang nói; mọi chế độ nhắm tới dưới ~1 giây.
- Ba chế độ: Học (âm thanh máy), Họp online (máy + micro), Gặp mặt (một micro, tự nhận Anh/Việt).
- Tách 2–4 người nói bằng giọng, đổi tên được, lưu vào bản ghi.
- Bản ghi gom theo thư mục (ví dụ theo khách hàng), xuất Markdown / SRT / Word.
- Biên bản AI chi tiết (Gemini / Claude / AI trên máy), chạy offline được.
- Tự học: từ vựng chuyên ngành, bài học chi tiết, thẻ ôn tập (xuất Anki), trắc nghiệm, tóm tắt 1 trang; từ điển riêng và tóm tắt cho cả thư mục.
- Chọn thư mục ngay khi ghi, tìm kiếm trong mọi bản ghi, sao lưu/khôi phục.
- Đọc cấu hình máy và đề xuất mô hình phù hợp; cập nhật bản mới ngay trong app; tab Hướng dẫn có sẵn.

---

## Cấu trúc thư mục

```
live translation app/
├── lt_app/            Mã nguồn ứng dụng Flutter (lib/, test/, tool/, windows/, android/)
├── installer/         Đóng gói bộ cài Windows (build_installer.ps1, installer_config.iss, Installer.cs)
├── tools/             Công cụ phát triển
│   ├── prepare_models.py     tạo/tải mô hình offline vào offline_models/
│   ├── package_windows.ps1   build + chép exe và mô hình vào dist/LiveTranslation
│   ├── translator/           mã chương trình phụ dịch offline (envit5)
│   └── android/              script APK và máy ảo Android
├── docs/              Tài liệu: PHAT_TRIEN.md (kiến trúc), NHAT_KY.md, HUONG_DAN_*.md
├── offline_models/    Mô hình AI offline (không đưa lên git)
└── dist/              Kết quả build: bộ cài, zip portable, APK (không đưa lên git)
    └── archive/       Các bản cũ
```

Trong `lt_app/lib/`: `core/` (audio, stt, translate, ai, ocr, data, engine, system, config, speaker) và `ui/` (shell, pages, overlay, widgets, theme). Chi tiết ở `docs/PHAT_TRIEN.md`.

## Lệnh thường dùng

```
cd lt_app
flutter run -d windows                                  # chạy thử
flutter test                                            # chạy test
flutter build windows --release --no-tree-shake-icons   # build bản Windows
cd .. && powershell -File installer/build_installer.ps1 # đóng gói bộ cài Windows vào dist/
powershell -File tools/android/build_apk.ps1            # build APK Android vào dist/
python tools/prepare_models.py                          # tạo mô hình offline
```
