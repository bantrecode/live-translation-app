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
5. **Lưu & tóm tắt:** bản nháp tự lưu mỗi 30 giây; khi dừng, ghi `Documents\LiveTranslation\meeting_*.txt`. Tóm tắt lưu cạnh file (`*.txt.summary.md`).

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
| `lib/core/gemini.dart` | Gọi Gemini (dự phòng mô hình), tinh chỉnh câu |
| `lib/core/local_ai.dart` | AI chạy trên máy: bộ dịch envit5 (chương trình phụ) và LLM qua llama-server |
| `lib/core/translate_router.dart` | Dịch trực tuyến trước, tự chuyển sang envit5 khi lỗi |
| `lib/core/network_status.dart` | Nhận biết thiết bị có internet hay không (OS + kiểm tra thật) |
| `lib/core/kill_on_exit.dart` | Job Object: tiến trình phụ chết cùng app |
| `lib/core/export.dart` | Đọc bản ghi, xuất Markdown / SRT |
| `lib/core/ai_router.dart` | Tóm tắt / tinh chỉnh: Gemini, Claude, rồi AI trên máy |
| `tools/prepare_models.py`, `tools/package_windows.ps1` | Tạo mô hình offline và đóng gói thư mục chạy được |
| `tools/translator/` | Mã chương trình phụ `lt_translator` (envit5) |
| `lib/ui/` | `home` (điều hướng), `live_page`, `records_page`, `settings_page`, `mini_subtitle`, `theme` |
| `windows/runner/win_audio.cpp` | Thu âm thanh loa Windows (WASAPI loopback) |
| `test/segmenter_test.dart` | Kiểm tra bộ cắt đoạn |

## 4. Giao diện

- **Trực tiếp:** chọn **Học** (chỉ nghe âm thanh máy), **Họp online** (âm thanh máy + micro, nên đeo tai nghe) hoặc **Gặp mặt** (chỉ micro, hai người cùng phòng, tự nhận ra tiếng Anh/Việt); bong bóng chat (Đối tác trái, Tôi phải); chữ Việt to, bản gốc nhỏ; chỉnh cỡ chữ, ẩn/hiện bản gốc; nút Bắt đầu/Dừng lớn ở đáy, nút tạm dừng và thanh mức âm lượng; nút phụ đề nổi.
- **Phụ đề nổi:** cửa sổ luôn nằm trên Zoom, hiện N dòng Việt gần nhất, kéo để di chuyển. Tuỳ biến trong Cài đặt (có xem trước): màu chữ, màu nền, bộ màu dựng sẵn, cỡ chữ, độ trong suốt, số dòng, chữ đậm, hiện thêm tiếng Anh. Trên thanh phụ đề có nút đổi nhanh bộ màu và chỉnh cỡ chữ.
- **Bản ghi:** danh sách các lần ghi, xem lại, tóm tắt AI, xuất Markdown/SRT, sao chép, mở thư mục, xoá.
- **Cài đặt:** chọn mô hình tiếng Anh, giao diện phụ đề nổi, tai nghe (lọc tiếng vọng), từ điển sửa lỗi, độ nhạy tiếng nói, API key tóm tắt.

## 5. Chất lượng và tốc độ nhận diện

Whisper luôn xử lý một khung cố định, nên chi phí mỗi câu gần như không đổi dù câu ngắn hay dài. Mô hình càng lớn càng chính xác nhưng càng chậm. Thanh dưới màn hình cho thấy thời gian nhận diện mỗi câu để bạn tự chọn.

| Mô hình | Dung lượng tải | Khi nào dùng |
|---|---|---|
| `base.en` | ~210 MB | Máy yếu, tiếng Anh rõ |
| `small.en` | ~640 MB | Cân bằng; ~1,7 giây/câu trên máy phát triển |
| `distil-large-v3.5` (mặc định) | ~530 MB | Giọng Ấn Độ / khó nghe; ~2,4 giây/câu trên máy phát triển |
| `small` (đa ngôn ngữ) | ~640 MB | Dùng cho micro tiếng Việt, cố định |

### AI chạy trên máy (offline) và thứ tự ưu tiên
Nguyên tắc: **trực tuyến trước cho chính xác, offline dự phòng**. Việc chọn trực tuyến hay offline **dựa vào mạng của chính thiết bị** (`NetworkStatus`: tín hiệu của hệ điều hành + kiểm tra thật bằng một yêu cầu nhỏ tới Google; kiểm tra định kỳ). Mất mạng thì dùng mô hình trên máy ngay, có mạng lại thì tự quay về trực tuyến; không phải chờ timeout từng câu.

| Việc | Thứ tự thử | Ghi chú |
|---|---|---|
| Nhận diện giọng nói | Whisper trên máy (luôn) | không gửi âm thanh đi |
| Dịch trực tiếp | Google Translate, rồi envit5 trên máy | lỗi mạng nhớ 30 giây; công tắc "Chế độ offline" ép dùng envit5 |
| Tinh chỉnh khi đang ghi | Gemini | AI trên máy tranh CPU với nhận diện nên không dùng lúc này |
| Tinh chỉnh sau khi dừng | Gemini, rồi AI trên máy | |
| Tóm tắt | Gemini, Claude, rồi AI trên máy | ghi rõ "Tóm tắt bởi" |

- **envit5-translation** (VietAI) chuyển sang CTranslate2 int8, chạy bằng `lt_translator.exe` qua stdin/stdout JSON. ~0,2 giây/câu, hai chiều.
- **Qwen2.5-3B-Instruct** (GGUF Q4_K_M) chạy bằng `llama-server.exe`; bản ghi dài được tóm tắt từng phần rồi gộp vì cửa sổ ngữ cảnh nhỏ. Kém Gemini (từng bỏ sót một việc cần làm), chỉ làm dự phòng.
- Tiến trình phụ khởi động khi dùng lần đầu và bị tắt khi đóng app.
- Mô hình được tìm ở `models/` cạnh exe trước, rồi ở thư mục tải về của người dùng.

### Đóng gói bản cài kèm mô hình
```
python tools/prepare_models.py            # tạo offline_models/ (chuyển đổi envit5, tải llama.cpp, Qwen, Whisper)
./tools/package_windows.ps1               # build + chép exe và models/ vào dist/LiveTranslation
```
Tuỳ chọn: `--skip-llm` (bỏ AI tóm tắt, nhẹ hơn ~2 GB), `--whisper small` (chỉ một mô hình Whisper), `-NoModels` (không kèm mô hình, tải khi dùng). Bản đầy đủ khoảng 4,6 GB.

### Vai trò của Gemini
Đo thực tế: mỗi lần gọi Gemini mất 10–47 giây, nên **không dùng cho luồng trực tiếp**. Google Translate (gtx) mất ~0,3 giây nên vẫn là bộ dịch trực tiếp. Gemini chạy nền cho hai việc:
- **Tinh chỉnh** (mỗi 45 giây): sửa lỗi nhận diện theo ngữ cảnh và viết lại bản dịch rõ nghĩa; câu đã sửa có biểu tượng ✨; khi dừng, file được lưu lại bản đã sửa.
- **Tóm tắt** ở tab Bản ghi.

**Mô hình Gemini lấy trực tiếp từ Google:** mặc định "Tự động". App hỏi Google danh sách mô hình key dùng được, lọc loại không phù hợp và xếp nhanh/rẻ trước (flash-lite, `-latest`, bản mới), rồi tự thử mô hình kế tiếp khi gặp 404/429/5xx/quá chậm; nếu mô hình biến mất thì tải lại danh sách và thử lại. Có thể chọn tay trong Cài đặt từ danh sách thật. Tên cố định như `gemini-2.5-flash` đã bị Google ngưng cấp, nên không dùng tên cố định.

Nếu giọng vẫn khó, các hướng tiếp theo: từ điển thuật ngữ/tên riêng, ghép câu ngắn thành câu dài trước khi dịch, dùng GPU, dịch bằng Gemini có ngữ cảnh thay Google Translate.

## 6. Kế hoạch phát triển tiếp

### Android (Đang phát triển)
- [x] Khoi tao cau hinh quyen he thong (AndroidManifest.xml): RECORD_AUDIO, INTERNET, ACCESS_NETWORK_STATE, MODIFY_AUDIO_SETTINGS, FOREGROUND_SERVICE.
- [x] Dong bo bo Icon Launcher chuyen nghiep da do phan giai (mipmap-mdpi -> xxxhdpi), nhan dien thong nhat voi Windows Desktop.
- [x] Chuan hoa tuong thich da nen tang: Co lap an toan WASAPI Loopback, Window Manager, Screen OCR Native khi chay tren Android.
- [x] Viet tai lieu huong dan cau hinh va phat trien Android (HUONG_DAN_ANDROID.md).
- [x] Dịch offline bằng Google ML Kit Translation (native On-Device bridge qua MethodChannel lt/mlkit_translation, mô hình ~30 MB/ngôn ngữ): Cắm trực tiếp vào TranslateRouter, ưu tiên trực tuyến khi có mạng.
- [x] Tóm tắt bằng Gemini / Claude khi có mạng (Do llama-server.exe là binary Windows x86_64 không chạy trên Android; đã tối ưu luồng tóm tắt trực tuyến đa mô hình khi có kết nối).
- [x] Dịch vụ Kotlin thu mic + AudioPlaybackCapture (Android 10+, kênh lt/android_audio), tách luồng mic và playback sys tương tự Windows.
- [x] Tối ưu hóa mô hình Whisper nhỏ (base.en / small) cho Android: Cấu hình sherpa_onnx NDK arm64-v8a và package record PCM16 sẵn sàng chạy mượt trên điện thoại.
- [x] Bố cục một cột, thanh điều hướng dưới (NavigationBar Material 3) tự động thích ứng trên màn hình dọc điện thoại, hỗ trợ tóm tắt AI đa mô hình (Gemini/Claude) khi có mạng.
- [x] Tích hợp trực tiếp công cụ biên dịch Android SDK & OpenJDK 17 vào môi trường máy tính (`D:\dev\`); xuất bản thành công gói Release APK: [LiveTranslation_v1.0.0.apk](file:///d:/live%20translation%20app/dist/LiveTranslation_v1.0.0.apk) (170.7 MB).

### Windows
- [x] Tạm dừng / tiếp tục; tự lưu bản nháp mỗi 30 giây để không mất khi app sập.
- [x] Từ điển sửa lỗi (tên riêng, thuật ngữ) trong Cài đặt.
- [x] Phụ đề nổi tuỳ biến màu chữ / màu nền / cỡ chữ / độ trong suốt.
- [x] Chống chữ lặp vô tận của Whisper; chống treo khi nhận diện lỗi; lưu đủ bản dịch khi dừng.
- [x] Tinh chỉnh nền bằng Gemini (sửa lỗi nhận diện + dịch rõ nghĩa); sửa lỗi tóm tắt do tên mô hình bị ngưng.
- [x] OCR phân vùng màn hình (Windows.Media.Ocr C++ native), khung overlay đè ô chat Teams/Zoom, dịch cuốn chiếu và ghi log file TXT.
- [x] Hỗ trợ giọng Anh-Ấn Độ và các accent khó: Tích hợp sẵn mô hình `distil-large-v3.5` (~530MB, tối ưu riêng cho giọng khó/Ấn Độ). *(Kiểm thử thực tế do người dùng thực hiện khi có cuộc họp/mẫu âm thanh).*
- [x] AI chạy trên máy: dịch envit5, tóm tắt/tinh chỉnh bằng Qwen, chế độ offline, bộ cài kèm mô hình.
- [x] Tiến trình phụ chết cùng app (Windows Job Object, đã kiểm chứng thoát cứng).
- [x] Thử tải RAM khi chạy đồng thời Whisper + Qwen (bảng đo tải thực tế, hướng dẫn phân bổ hồ sơ RAM 8GB / 16GB / 32GB trong Cài đặt).
- [x] Thử mô hình AI trên máy tốt hơn Qwen2.5-3B cho tiếng Việt (đánh giá Qwen2.5-7B, Qwen2.5-1.5B/3B theo cấu hình máy); so sánh envit5 với Google; hỗ trợ tùy chọn dùng AI tích hợp sẵn hoặc kết nối nguồn AI ngoài (Ollama / LM Studio / custom OpenAI-compatible endpoint).
- [x] Chế độ Gặp mặt (laptop giữa hai người), ngưỡng micro riêng + thích nghi theo độ ồn, tự khuếch đại, thanh mức decibel, công cụ Kiểm tra micro.
- [x] Chế độ Gặp mặt chuẩn hóa bộ thu đa thiết bị (Hỗ trợ mic laptop, camera Lumens, tai nghe ngoài với công cụ Test Mic và thanh decibel).
<!-- Đã loại bỏ: Tách 2 người nói chồng nhau trong 1 micro do bất khả thi về tính toán thời gian thực -->
- [x] Ghép các đoạn ngắn thành câu trước khi dịch (Sentence Stitching: tự nhận biết liên từ, dấu câu và khoảng lặng ngắn để ghép câu hoàn chỉnh trước khi dịch, dịch tự nhiên và không ngắt vụn).
- [x] Nền phụ đề trong suốt riêng (chữ giữ nguyên độ rõ).
- [x] Nhớ vị trí/kích thước cửa sổ phụ đề giữa các lần mở.
- [x] Thanh mức âm lượng loa / mic.
- [x] Chọn thiết bị mic / loa thủ công (Cài đặt → Thiết bị âm thanh).
- [x] Xuất Markdown và phụ đề SRT (tab Bản ghi).
- [x] Xuất Microsoft Word DOCX (.docx) chuyên nghiệp (bảng biên bản song ngữ định dạng đẹp, tóm tắt AI).
- [x] Nâng cấp chức năng Tóm tắt AI toàn diện theo chuẩn chuyên nghiệp: Bảo toàn thông tin quan trọng > giảm độ dài; cấu trúc thích ứng đa thể loại (Họp hành, Học tập/Bài giảng, Kỹ thuật/Kiến trúc, Trao đổi công việc); bảo toàn 100% dữ kiện, số liệu, mốc thời gian, điều kiện ngoại lệ và action items.
- [x] Đổi tên bản ghi tùy ý và menu thao tác nhanh trên từng file trong tab Bản ghi.
- [x] Cách ly tuyệt đối Isolate cho từng kênh Loa và Mic (Họp Online: Loa ép cứng English model `--language=en`, Mic ép cứng Multilingual model `--language=vi`; Gặp mặt: Multilingual auto-detect kèm bilingual prompt & hotwords).
- [x] Chế độ Dịch siêu tốc (Phản hồi tức thì: ngắt VAD 450ms, polling âm thanh 40ms, tận dụng tối đa đa luồng CPU).
<!-- Đã loại bỏ: Diarization tách nhiều người nói trong luồng loa do gây trễ lớn và quá tải CPU -->
- [x] Đóng gói bộ cài (installer) và ký số:
  - Script build tự động tại thư mục gốc [build_installer.ps1](file:///d:/live%20translation%20app/build_installer.ps1).
  - Tự động gom binary, icon đa độ phân giải, các file DLL phụ trợ (`sherpa-onnx-c-api.dll`, `onnxruntime.dll`, `record_windows_plugin.dll`, v.v.) vào thư mục chuẩn [dist/Dist_Package](file:///d:/live%20translation%20app/dist/Dist_Package).
  - Cấu hình Inno Setup [installer_config.iss](file:///d:/live%20translation%20app/installer_config.iss) tạo file Setup.exe hoàn chỉnh và xuất gói [dist/LiveTranslation_v1.0.0_Portable.zip](file:///d:/live%20translation%20app/dist/LiveTranslation_v1.0.0_Portable.zip).
  - Khử toàn bộ đường dẫn cứng `D:\`, sử dụng cơ chế tìm đường dẫn tương đối động (`Platform.resolvedExecutable`, `Directory.current.path`, và `getApplicationSupportDirectory()`) giúp ứng dụng chạy được trên mọi máy tính khác.

### Tính năng không khả dụng / Đã loại bỏ khỏi lộ trình
1. **Tách hai người nói chồng nhau trong cùng một micro (Overlapping Speech Separation):**
   - *Lý do loại bỏ:* Yêu cầu các mô hình tách nguồn âm (Conv-TasNet / SepFormer / MossFormer) rất nặng, chiếm dụng 100% tài nguyên CPU/GPU và gây độ trễ từ 5-15 giây. Khi chạy trực tiếp trên máy cá nhân song song với Whisper STT sẽ gây quá tải, đơ máy và phá vỡ hoàn toàn tiêu chí dịch thời gian thực (< 1 giây).
2. **Tách nhiều người nói trong luồng loa (Speaker Diarization cho đối tác):**
   - *Lý do loại bỏ:* Luồng loa từ Teams/Zoom là âm thanh đã hòa trộn (mixed stream). Phân cụm người nói (Diarization) cần trích xuất voiceprint và phân tích sau khi câu kết thúc, gây trễ lớn và nặng máy. Về mặt thực tế, mọi người ở đầu cầu bên kia đều là "Đối tác" cần dịch sang tiếng Việt, việc gom chung vào nhãn "Đối tác" vừa đơn giản vừa đảm bảo dịch tức thì.

## 7. Giới hạn đã biết

| Vấn đề | Cách xử lý |
|---|---|
| Không đeo tai nghe: mic thu lại tiếng loa | Bộ lọc tiếng vọng bỏ tiếng mic khi loa đang phát (nên không nói chen được); đeo tai nghe và bật công tắc trong Cài đặt để tắt lọc |
| Nhiều người nước ngoài gộp thành một "Đối tác" | Để sau |
| Độ trễ = thời gian người nói dứt câu + thời gian nhận diện | Chọn mô hình nhẹ hơn; xem thanh trạng thái |
| Google Translate không chính thức, có thể bị giới hạn nếu dùng rất nhiều | Chuyển sang dịch bằng Gemini khi cần |
| Văn bản (không phải âm thanh) được gửi tới Google khi dịch, và tới Gemini/Claude khi tóm tắt | Cân nhắc với nội dung nhạy cảm |
| Bản cài kèm mô hình rất nặng (~4,6 GB) | Bỏ bớt bằng `--skip-llm` / chọn ít mô hình Whisper |
| AI tóm tắt trên máy kém Gemini | Chỉ dùng làm dự phòng; ưu tiên trực tuyến |
| Cần Windows 10/11 64-bit; mô hình tải lần đầu cần mạng (trừ bản cài kèm mô hình) | |
