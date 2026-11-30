# Nhật ký phát triển – Live Translation

Tài liệu ghi lại toàn bộ lộ trình kiến trúc, các quyết định kỹ thuật cốt lõi và quá trình tối ưu hóa ứng dụng Live Translation (Windows & Android).

---

## Mốc 1 (2026-10-20): Khởi tạo & Chuyển đổi toàn diện sang Flutter

1. **Nguyên mẫu Python ban đầu (Đã thay thế):**
   - Xây dựng bản thử nghiệm bằng Python / PyQt6: WASAPI loopback qua `PyAudioWPatch`, `faster-whisper`, Google Translate và Claude. Đóng gói PyInstaller (~339 MB).
   - *Hạn chế:* Tốc độ phản hồi chưa tối ưu, giao diện khó tùy biến và không thể chia sẻ mã nguồn với phiên bản di động.
2. **Hợp nhất mã nguồn trên nền tảng Flutter:**
   - Chuyển toàn bộ dự án sang Flutter đa nền tảng để dùng chung hơn 90% mã nguồn logic (`lib/core/` và `lib/ui/`).
   - **Engine STT:** Tích hợp `sherpa_onnx` (Whisper offline biên dịch native C++, chạy trong Isolate nền độc lập để không nghẽn UI).
   - **Thu âm Loa Windows:** Viết module C++ Native (`windows/runner/win_audio.cpp`) trích xuất WASAPI loopback 16 kHz mono PCM16.
   - **Thu âm Microphone:** Sử dụng package `record`.
   - **Cửa sổ nổi:** Tích hợp `window_manager` tạo thanh phụ đề mini luôn trên cùng (*Always-On-Top*).
   - Kích thước bản build Windows giảm từ 339 MB xuống còn ~50 MB (mô hình AI tải theo nhu cầu).

---

## Mốc 2 (2026-10-21): Tối ưu hóa lõi Live Translation trên Windows

1. **Kiến trúc phản hồi tức thì & Chống lỗi:**
   - Hiển thị văn bản gốc tiếng Anh ngay khi Whisper nhận diện xong; luồng Google Translate chạy song song và điền bản dịch sau (không chặn câu kế tiếp).
   - **Tự động lưu bản nháp:** Lưu định kỳ mỗi 30 giây vào file `meeting_*.txt`, chống mất dữ liệu khi máy tính mất điện hoặc tắt đột ngột.
   - **Bộ lọc chống tiếng vọng (Acoustic Echo Cancellation):** Khi người dùng không đeo tai nghe, app tự động loại bỏ các đoạn micro trùng thời điểm loa ngoài đang phát, chống tình trạng micro thu lại tiếng YouTube/Zoom rồi dịch nhầm.
   - **Thanh đo âm lượng Decibel:** Hiển thị mức tín hiệu Loa/Mic theo thời gian thực; tích hợp công cụ "Kiểm tra micro" trong Cài đặt.
2. **Bổ sung chế độ "Gặp mặt" (Face-to-Face):**
   - Đặt laptop giữa hai người: Tự động phân tích tiếng Anh (dịch sang Việt) và tiếng Việt (dịch sang Anh).
   - VAD thích nghi môi trường (`Adaptive Threshold`): Tự động đo độ ồn phòng để nâng ngưỡng lọc gió quạt, đồng thời tự khuếch đại tiếng nói nhỏ ở xa.
3. **Cửa sổ phụ đề nổi (Mini Subtitle) đè lên Zoom:**
   - Thanh phụ đề trong suốt tùy biến: 18 màu sắc, cỡ chữ 16–64px, điều chỉnh độ mờ, tự nhớ vị trí trên màn hình đa monitor.
4. **Kiến trúc "Trực tuyến ưu tiên – Offline dự phòng":**
   - Dịch trực tuyến qua Google Translate (nhanh ~0,2s); tự động dự phòng sang mô hình **EnViT5** (CTranslate2 int8) chạy offline trên máy tính khi mất mạng.
   - Tóm tắt & tinh chỉnh thông minh qua **Gemini API** (tự động cập nhật danh sách model từ Google, tự chọn model nhanh và miễn phí `gemini-flash-lite-latest`); dự phòng offline bằng LLM **Qwen2.5-3B** (GGUF qua `llama-server.exe`).
   - Tích hợp phát hiện mạng thông minh (`network_status.dart`): Kiểm tra kết nối internet thực tế định kỳ, tự động chuyển đổi luồng online/offline tức thì mà không bị timeout.

---

## Mốc 3 (2026-10-23 – 2026-10-24): Nâng cấp chuyên sâu nền tảng Desktop

1. **OCR Phân vùng màn hình (Screen OCR Native WinRT):**
   - Module C++ WinRT (`win_ocr.cpp`) gọi trực tiếp API `Windows.Media.Ocr` của Windows 10/11: Tốc độ quét ~15–25ms, không cần internet.
   - Khung overlay trong suốt đè lên khung chat Teams/Zoom; thuật toán chống trùng lặp tuyệt đối (*Zero Duplication*) và phục hồi dấu tiếng Việt (*Diacritics Restorer*).
2. **Cách ly Isolate STT & Chế độ "Dịch siêu tốc":**
   - Kênh Loa và Kênh Mic sở hữu 2 Isolate nền riêng biệt, chạy độc lập 2 recognizer với model chuyên biệt (`en` cho Loa, `multilingual` cho Mic).
   - Chế độ Dịch siêu tốc: Cắt đoạn sau 450ms im lặng, chu kỳ trích xuất 40ms, đẩy số luồng CPU lên 4–8 threads. Độ trễ nhận diện giảm xuống dưới 0.8 giây.
   - **Ghép câu thông minh (Sentence Stitching):** Nhận diện người nói tạm dừng lấy hơi giữa câu qua liên từ và dấu câu dở dang để ghép thành câu hoàn chỉnh trước khi dịch, giúp câu văn tự nhiên và chuẩn ngữ pháp.
3. **Hỗ trợ nguồn AI ngoài & Kiểm tra tải RAM:**
   - Đo tải thực tế: Cấu hình chuẩn (`base.en` + `envit5` + `Qwen-1.5B/3B`) chỉ chiếm ~2.5 GB RAM, an toàn tuyệt đối cho máy 8GB RAM khi chạy cùng Zoom.
   - Hỗ trợ kết nối nguồn AI cục bộ bên ngoài qua giao thức OpenAI-compatible (**Ollama**, **LM Studio**).
4. **Quản lý bản ghi & Tóm tắt AI nâng cao:**
   - Xuất file đa định dạng: **DOCX (Microsoft Word)** định dạng bảng song ngữ phân màu, Markdown (.md), Phụ đề SRT, TXT.
   - Hỗ trợ đổi tên bản ghi (đồng bộ đổi tên toàn bộ file đính kèm); menu thao tác file nhanh.
   - Nâng cấp prompt tóm tắt AI chuyên nghiệp: Tự động thích ứng cấu trúc theo thể loại (Họp dự án / Bài giảng / Thảo luận kỹ thuật), bảo toàn 100% dữ kiện, số liệu và bảng Action Items.

---

## Mốc 4 (2026-10-24): Đóng gói Release Windows & Khởi tạo phiên bản Android

1. **Đóng gói chuyên nghiệp trên Windows:**
   - Khử tuyệt đối hardcoded path; tự động quét tìm mô hình qua `path_helper.dart`.
   - Viết kịch bản `build_installer.ps1` tạo bộ cài **Inno Setup** ([LiveTranslation_Setup_v1.0.0.exe](file:///d:/live%20translation%20app/dist/LiveTranslation_Setup_v1.0.0.exe) ~20.5 MB) và gói **Portable ZIP** ([LiveTranslation_v1.0.0_Portable.zip](file:///d:/live%20translation%20app/dist/LiveTranslation_v1.0.0_Portable.zip) ~20.3 MB).
2. **Khởi tạo nền tảng Android:**
   - Thiết lập môi trường Android SDK 34 và OpenJDK 17 tại `D:\dev\`.
   - Cấu hình phân quyền `RECORD_AUDIO`, `FOREGROUND_SERVICE` trong `AndroidManifest.xml`.
   - Thiết kế bộ icon launcher đa độ phân giải (mdpi đến xxxhdpi).
3. **Khắc phục lỗi tương thích & Tối ưu hóa UI Di động:**
   - Khắc phục lỗi crash khởi chạy trên Android: Tách biệt `compileSdk = 36` và `targetSdk = 34` (chuẩn Android 14); cách ly phân vùng tìm kiếm chỉ trong thư mục an toàn của ứng dụng (`getApplicationSupportDirectory`); lazy-load các thư viện Windows DLL.
   - Ẩn toàn bộ tính năng độc quyền Windows trên di động (OCR màn hình, Phụ đề nổi PiP, AI offline EnViT5/Llama).
   - Responsive giao diện di động chống tràn viền màn hình dọc (<420px).

---

## Mốc 5 (2026-10-26): Khắc phục lỗi âm thanh, tối ưu dịch thuật & Hoàn thiện toàn diện cho Android

1. **Khắc phục triệt để lỗi không thu được âm thanh trên điện thoại:**
   - **Sửa lỗi chế độ mặc định:** Trước đây app mặc định chọn "Học" (`wanted = {'sys'}`), chỉ nghe loa hệ thống máy tính nên micro điện thoại bị tắt hoàn toàn. Đã chuyển mặc định trên điện thoại sang **"Gặp mặt 2 chiều"** (`wanted = {'mic'}`).
   - **Thay thế lệnh `tar` bằng thư viện thuần Dart (`archive`):** Code cũ gọi `Process.run('tar')` vốn không tồn tại trên Android. Đã tích hợp `BZip2Decoder` và `TarDecoder` chạy độc lập trong `Isolate.run` nền, giải nén mô hình trơn tru 100% trên điện thoại mà không làm đơ giao diện.
2. **Ưu tiên tuyệt đối Google Translate Trực tuyến & Khắc phục lỗi hiển thị 2 dòng tiếng Anh:**
   - **Ưu tiên 100% dịch Online khi có mạng:** Loại bỏ bộ đếm thời gian phạt ngắt kết nối (`_coolUntil`). Mỗi câu đều gọi thẳng Google Translate đám mây (`translate.googleapis.com`) với User-Agent chuẩn và timeout 6s kèm retry tức thì; văn phong dịch chuẩn xác, tự nhiên theo ngữ cảnh.
   - **Mô hình Offline chỉ đóng vai trò dự phòng khi mất mạng:** Google ML Kit (Android) và EnViT5 (Windows) chỉ kích hoạt khi thực tế ngắt WiFi/4G.
   - **Sửa lỗi 2 dòng tiếng Anh trong "Nghe giảng (Micro)":** Cố định luồng dịch trong chế độ nghe giảng sang `en -> vi` và hiển thị tiếng Việt làm dòng chính (chữ to đậm), tiếng Anh làm dòng phụ (chữ nhỏ mờ).
3. **Tối ưu nhận diện tiếng Việt (Whisper STT) & Giao diện gọn gàng:**
   - **Nâng cấp độ chuẩn tiếng Việt:** Tích hợp prompt mồi ngữ cảnh đầy đủ thanh dấu tiếng Việt cho Whisper; kéo dài thời gian phát hiện dừng nghỉ VAD lên 0.65s–0.85s theo nhịp thở tự nhiên. Bổ sung tùy chọn mô hình `whisper-small` (~460MB) cho người dùng cần độ chính xác ngữ âm tối đa.
   - **Nút thu nhỏ/đóng thông báo (`✕`):** Thêm nút `✕` trên banner thông báo để giải phóng không gian màn hình điện thoại, tự động ghi nhớ trạng thái tắt. Người dùng có thể bấm biểu tượng `(i)` trên thanh tiêu đề để mở lại bất kỳ lúc nào.
   - **Thanh tiến trình trực quan:** Thêm thanh phần trăm (`LinearProgressIndicator`), bộ đếm dung lượng (`XX / YY MB`) và trạng thái giải nén rõ ràng khi tải mô hình.
4. **Xuất bản bộ cài đặt Release APK mới nhất:**
   - [LiveTranslation_v1.0.0_arm64-v8a.apk](file:///d:/live%20translation%20app/dist/LiveTranslation_v1.0.0_arm64-v8a.apk) (**60.7 MB** – Khuyên dùng cho hầu hết điện thoại hiện nay).
   - [LiveTranslation_v1.0.0.apk](file:///d:/live%20translation%20app/dist/LiveTranslation_v1.0.0.apk) (**170.5 MB** – Bản Universal đa kiến trúc).
   - [LiveTranslation_v1.0.0_armeabi-v7a.apk](file:///d:/live%20translation%20app/dist/LiveTranslation_v1.0.0_armeabi-v7a.apk) (**45.9 MB** – Bản máy cũ 32-bit).


---

## Mốc 6 (2026-10-27): Khắc phục lỗi phông chữ tiếng Việt (Mojibake C++), hoàn thiện khung OCR độc lập & chống lặp chữ

1. **Khắc phục triệt để lỗi vỡ phông tiếng Việt (Mojibake) trên khung quét OCR Native Windows:**
   - **Nguyên nhân:** File `win_ocr.cpp` trước đây được MSVC biên dịch bằng bảng mã ANSI mặc định (CP1252), khiến các chuỗi wide string Unicode tiếng Việt và emoji trong `DrawTextW` bị giải mã sai thành các ký tự rác (`ðŸŽ¯ VÃ˜"NG QUÃ‰T OCR...`).
   - **Khắc phục:** Bổ sung cờ biên dịch `/utf-8` trong `windows/runner/CMakeLists.txt` và `windows/CMakeLists.txt`. Toàn bộ chuỗi giao diện C++ được xử lý chuẩn xác 100% bằng UTF-8 / UTF-16, hiển thị tiếng Việt có dấu sắc nét, mượt mà trên Windows.
   - **Nút điều khiển trực tiếp trên thanh tiêu đề:** Thêm nút bấm `[ ▶ BẮT ĐẦU ]` / `[ ⏸ DỪNG LẠI ]` và nút `[ ✕ ]` ngay trên thanh tiêu đề khung native. Viền đổi màu thông minh: Màu vàng hổ phách khi tạm dừng, màu xanh neon rực rỡ khi đang quét.

2. **Cơ chế chống tự quét đè lên ứng dụng & loại bỏ vòng lặp phản hồi (Feedback Loop):**
   - **Nguyên nhân lỗi chữ méo mó:** Do Windows chỉ cài sẵn OCR tiếng Anh (`en-US`), khi khung quét vô tình đè lên chính tấm Card hướng dẫn tiếng Việt của Live Translation và tự động quét ngầm, engine tiếng Anh ép các từ tiếng Việt thành ký tự Latin méo mó (`Bắt dâu dich Deo tai nghe dé micro không thu Éi tiéng loa...`). Đoạn chữ này đẩy vào danh sách phụ đề lại tiếp tục bị quét lại ở chu kỳ tiếp theo, gây tràn màn hình.
   - **Khắc phục:** 
     - Khung OCR mở lên luôn ở trạng thái **TẠM DỪNG (PAUSED)** để người dùng kéo thả căn chỉnh vừa vặn vào khung chat Zoom / Teams / YouTube trước khi bấm bắt đầu.
     - Tích hợp kiểm tra va chạm cửa sổ (`IntersectRect` & bộ lọc từ khóa UI nội bộ): Nếu khung quét đang đè lên cửa sổ chính Live Translation, hệ thống tự động từ chối quét và hiển thị hướng dẫn người dùng kéo khung sang ứng dụng ngoài, ngăn chặn 100% việc tự quét chính mình.

3. **Phân biệt rõ ràng luồng tin OCR trên giao diện chính:**
   - Sửa lỗi gán nhãn cứng `Bài giảng 00:00`: Tách riêng nguồn tin OCR thành badge **`[ Văn bản màn hình (OCR) ]`** với màu Teal và icon `Icons.crop_free`, hoàn toàn tách biệt với âm thanh bài giảng loa máy tính và microphone người nói.
   - Dòng chính hiển thị bản dịch tiếng Việt to rõ, dòng phụ hiển thị nguyên văn tiếng Anh, hỗ trợ người dùng theo dõi song song cả âm thanh cuộc gọi lẫn văn bản chat trên màn hình.

---

## Mốc v1.1 (2026-11-29): Dịch nhanh, giao diện mới, sắp xếp lại thư mục

1. **Tốc độ:** bản nháp streaming (chữ + dịch hiện ngay khi đang nói), chế độ Siêu tốc, giữ kết nối + cache cho Google Translate, router bỏ qua online khi mất mạng, chia nhân CPU giữa các bộ nhận diện. Chi tiết: `PHAT_TRIEN.md` mục 5a.
2. **Giao diện:** theme tối/sáng mới (màu thương hiệu indigo–cyan), thanh bên, bong bóng chat, khối "ĐANG NÓI", bảng điều khiển nổi và nút micro tròn.
3. **Tổ chức:** `lib/` chia thành `core/{audio,stt,translate,ai,ocr,data,engine,system,config}` và `ui/{shell,pages,overlay,widgets,theme}`; tài liệu gom vào `docs/`.
4. **Sửa lỗi:** 3 bài test router (bỏ qua online khi mất mạng / thời gian chờ) vốn đã lỗi nay đã chạy đúng.

## Mốc v1.2 (2026-11-29): Tách người nói, bản nháp chính xác hơn

1. **Tách 3–4 người nói** bằng vector giọng (không cần đăng ký), nhãn lưu vào bản ghi, đổi tên được. Trước đây mục này bị loại vì nghĩ phải tách nguồn âm nặng; cách gom nhóm theo vector chỉ tốn ~100 ms/câu.
2. **Mô hình streaming lớn** cho bản nháp (chính xác hơn rõ rệt, vẫn nhanh).
3. Thêm `tool/speaker_check.dart`, `tool/draft_check.dart`, `tool/net_check.dart` và test `speaker_tracker_test`.

## Mốc v1.3 (2026-11-29): Mọi chế độ dưới ~1 giây

1. Tiếng Việt chuyển từ Whisper small (1,2–1,7 giây) sang zipformer tiếng Việt (~50 ms), nhanh gấp ~25 lần và đúng hơn trên file mẫu.
2. Chế độ Gặp mặt: chạy song song nhận diện Việt, Anh và nhận diện ngôn ngữ thay cho Whisper tự đoán.
3. Siêu tốc thành mặc định; ngắt câu 0,5 giây; dịch có "chạy dự phòng" envit5 khi Google chậm hơn 0,9 giây.
4. Thêm `tool/pipeline_check.dart`, `tool/vi_check.dart`, `tool/lid_check.dart`.

## Mốc v1.4 (2026-11-29): Thư mục bản ghi, biên bản chi tiết

1. Thư mục con để gom bản ghi theo khách hàng/dự án (tạo, đổi tên, xoá, chuyển bản ghi vào/ra).
2. Prompt "Biên bản chi tiết" đầy đủ nhất, chia khối cho bản ghi dài, nâng giới hạn đầu ra của Gemini/Claude.
3. Tóm tắt hiển thị bằng Markdown (bảng, tiêu đề, danh sách).

## Mốc v1.5 (2026-11-30): Cập nhật trong app, tự học, thư viện bản ghi

1. **Cập nhật ứng dụng:** thẻ trong Cài đặt kiểm tra GitHub Releases, tải và chạy bộ cài (Windows) hoặc mở link APK (Android); tự kiểm tra khi mở app; xác minh SHA-256 nếu có file `.sha256`. Có server giả (`tool/fake_release_server.dart`) và bộ test để thử không cần phát hành thật.
2. **Cấu hình máy:** đọc RAM, CPU, GPU, ổ đĩa thật và đề xuất mô hình, nút áp dụng, nút sao chép thông tin gỡ lỗi. Bỏ các đường dẫn cứng ổ D:; nút "Quét lại mô hình" dùng được trên mọi máy.
3. **Thư mục khi ghi:** chọn thư mục ngay trên màn hình Trực tiếp; bản ghi tự vào đúng thư mục. Từ điển riêng theo thư mục.
4. **Thư viện bản ghi:** tìm kiếm toàn văn không dấu, sao lưu/khôi phục zip, tóm tắt cả thư mục. Sửa lỗi: tóm tắt và file đi kèm không đi theo bản ghi khi chuyển, đổi tên, xoá.
5. **Tự học:** 5 loại tài liệu từ bản ghi (từ vựng, bài học, thẻ ôn có xuất Anki, trắc nghiệm, tóm tắt 1 trang).
6. **Hướng dẫn trong app:** tab Hướng dẫn với bắt đầu nhanh, từng tính năng và cách xử lý sự cố.

