# Live Translation

Dịch trực tiếp Anh ⇄ Việt cho Windows (và Android): nghe âm thanh Zoom/Teams/video hoặc micro, hiện bản dịch gần như tức thì, tách người nói, lưu bản ghi và tóm tắt bằng AI.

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
cd .. && powershell -File installer/build_installer.ps1 # đóng gói bộ cài vào dist/
python tools/prepare_models.py                          # tạo mô hình offline
```
