# Tài liệu phát triển – Live Translation

Nhật ký thay đổi nằm ở `NHAT_KY.md`. Hướng dẫn cài đặt ở `HUONG_DAN_CAI_DAT.md`. (Cùng thư mục `docs/`.)

## 1. Mục tiêu

Ứng dụng cá nhân, miễn phí, chạy trên laptop Windows (và sau đó Android):
- Nghe âm thanh Zoom/Teams/video (tiếng Anh) và hiện **bản dịch tiếng Việt** gần như tức thì.
- Chế độ họp: khi bạn nói tiếng Việt qua micro thì hiện **bản dịch tiếng Anh**.
- Phân biệt **Tôi** và **Đối tác**. Lưu bản ghi `.txt`, tóm tắt bằng AI.
- Chạy được với giọng Anh-Ấn Độ và các giọng khó nghe.

## 2. Luồng xử lý

```
Loa (WASAPI loopback, C++) -> Streaming zipformer -> chữ nháp + dịch NGAY khi đang nói ("ĐANG NÓI")
                           -> Segmenter -> Whisper EN -> thay bằng câu chính thức -> Dịch EN->VI
Mic (gói record)           -> Segmenter -> Whisper VI -> hiện chữ gốc -> Dịch VI->EN -> điền bản dịch
                                                                      -> Dừng: lưu .txt -> tóm tắt (Gemini/Claude)
```

1. **Thu âm:** hai luồng riêng, 16 kHz mono PCM16. Loa do mã C++ trong runner thu, Dart đọc bằng cách hỏi liên tục (100 ms).
2. **Cắt đoạn (`segmenter.dart`):** theo năng lượng RMS. Bắt đầu khi vượt ngưỡng (Cài đặt → độ nhạy), kết thúc sau 0,8 giây im lặng hoặc 10 giây, bỏ đoạn dưới 0,4 giây, giữ 0,3 giây đầu câu. Loopback không gửi dữ liệu khi im lặng nên có thêm bộ đếm giờ.
3. **Nhận diện (`stt_worker.dart`):** Whisper qua sherpa-onnx, chạy ở isolate riêng mỗi mô hình để giao diện không đứng. Mỗi nguồn ép đúng ngôn ngữ (loa `en`, mic `vi`).
4. **Hiển thị liền, dịch sau (`engine.dart`):** chữ gốc hiện ngay khi nhận diện xong; Google Translate (gtx, miễn phí) chạy song song rồi điền vào dòng. Câu được chèn theo thời gian nên đúng thứ tự dù hai nguồn xong lệch nhau.
5. **Lưu & tóm tắt:** bản nháp tự lưu mỗi 30 giây; khi dừng, ghi `Documents\LiveTranslation\meeting_*.txt`. Tóm tắt lưu cạnh file (`*.txt.summary.md`).

## 3. Cấu trúc thư mục

```
live translation app/
├── docs/            Tài liệu (PHAT_TRIEN, NHAT_KY, HUONG_DAN_*)
├── lt_app/          Mã nguồn Flutter
├── tools/           Script đóng gói, tạo mô hình offline
├── offline_models/  Mô hình AI offline (không đưa lên git)
└── dist/            Bộ cài, APK, bản portable (kết quả build)
```

Mã nguồn trong `lt_app/lib/` được chia theo nhóm; mỗi thư mục chỉ chứa những thứ cùng một việc:

| Thư mục | File | Vai trò |
|---|---|---|
| `core/audio/` | `audio_capture`, `segmenter` | Thu mic và loa (kênh `lt/winaudio`), cắt đoạn theo khoảng lặng |
| `core/stt/` | `stt_worker` (Whisper + zipformer Việt), `draft_worker`, `lang_id_worker`, `model_manager` | Whisper (chính xác) + bộ nhận diện streaming (nháp tức thì), tải/tìm mô hình |
| `core/translate/` | `google_translate`, `translate_router`, `mobile_translator` | Dịch: Google (giữ kết nối + cache), tự chuyển offline (envit5 / ML Kit) |
| `core/ai/` | `gemini`, `ai_router`, `local_ai` | Tinh chỉnh, tóm tắt (Gemini, Claude, AI trên máy), envit5, llama-server |
| `core/speaker/` | `speaker_tracker` | Vector giọng nói + gom nhóm người nói |
| `core/ocr/` | `screen_ocr` | OCR ô chat Teams/Zoom |
| `core/data/` | `services` (Settings, từ điển, bản ghi), `export` | Cài đặt, định dạng TXT, xuất MD/SRT/DOCX |
| `core/engine/` | `engine` | Điều phối toàn bộ luồng, trạng thái cho giao diện |
| `core/system/` | `path_helper`, `network_status`, `kill_on_exit` | Đường dẫn mô hình, tình trạng mạng, Job Object |
| `core/config/` | `config` | Nguồn âm thanh, hằng số |
| `ui/shell/` | `home` | Khung ứng dụng: thanh bên, điều hướng, chế độ phụ đề nổi/OCR |
| `ui/pages/` | `live_page`, `records_page`, `settings_page` | Các trang chính |
| `ui/overlay/` | `mini_subtitle`, `ocr_overlay` | Cửa sổ nổi |
| `ui/widgets/` | `common` | Thành phần dùng chung (chip trạng thái, bộ chọn chế độ, thanh âm lượng) |
| `ui/theme/` | `theme`, `subtitle_style` | Màu, kiểu chữ, theme sáng/tối |
| `windows/runner/` | `win_audio.cpp`, `win_ocr.cpp` | Thu loa WASAPI loopback, OCR Windows |

## 4. Giao diện

- **Giao diện v1.1:** theme tối/sáng (nút ở thanh bên), thanh bên có logo, bong bóng chat có vạch màu, khối "ĐANG NÓI" hiện chữ nháp, bảng điều khiển nổi ở đáy với nút micro tròn, sóng âm Loa/Mic, đồng hồ, chip Trực tuyến / Siêu tốc / độ trễ.
- **Trực tiếp:** chọn **Học** (chỉ nghe âm thanh máy), **Họp online** (âm thanh máy + micro, nên đeo tai nghe) hoặc **Gặp mặt** (chỉ micro, hai người cùng phòng, tự nhận ra tiếng Anh/Việt); bong bóng chat (Đối tác trái, Tôi phải); chữ Việt to, bản gốc nhỏ; chỉnh cỡ chữ, ẩn/hiện bản gốc; nút Bắt đầu/Dừng lớn ở đáy, nút tạm dừng và thanh mức âm lượng; nút phụ đề nổi.
- **Phụ đề nổi:** cửa sổ luôn nằm trên Zoom, hiện N dòng Việt gần nhất, kéo để di chuyển. Tuỳ biến trong Cài đặt (có xem trước): màu chữ, màu nền, bộ màu dựng sẵn, cỡ chữ, độ trong suốt, số dòng, chữ đậm, hiện thêm tiếng Anh. Trên thanh phụ đề có nút đổi nhanh bộ màu và chỉnh cỡ chữ.
- **Bản ghi:** danh sách các lần ghi, xem lại, tóm tắt AI, xuất Markdown/SRT, sao chép, mở thư mục, xoá.
- **Cài đặt:** chọn mô hình tiếng Anh, giao diện phụ đề nổi, tai nghe (lọc tiếng vọng), từ điển sửa lỗi, độ nhạy tiếng nói, API key tóm tắt.

## 5d. Thư mục bản ghi và biên bản chi tiết (v1.4)

- **Thư mục bản ghi:** tab Bản ghi có nút **Thư mục mới**; mỗi thư mục là một thư mục con thật của `Documents\LiveTranslation\` (ví dụ `Netgear`). Menu ⋮ của bản ghi → **Chuyển vào thư mục…** chuyển cả file `.txt`, `.summary.md`, `.docx`, `.md`, `.srt` đi cùng nhau. Thư mục đổi tên được; xoá thư mục thì các bản ghi được đưa ra danh sách chung chứ không bị xoá.
- **Biên bản chi tiết** (mặc định; chip "Ngắn gọn" để dùng kiểu cũ): `summaryPromptDetailed` yêu cầu đi từ đầu đến cuối, không giới hạn độ dài, mỗi ý một dòng kèm mốc thời gian và người nói, giữ nguyên số liệu/tên/bước thao tác, có bảng thuật ngữ, bảng số liệu, quyết định, action items, câu hỏi mở và ghi chú các đoạn nhận diện nghi sai.
- **Bản ghi dài:** trên 28.000 ký tự thì chia khối ~16.000 ký tự, mỗi khối viết thành ghi chú chi tiết rồi mới gộp thành biên bản (`summarizeWith` trong `ai_router.dart`), nên cuộc họp nhiều giờ không bị nén thành vài đoạn. Gemini/Claude được nâng giới hạn đầu ra (32.000 / 16.000 token) và thời gian chờ.
- **Hiển thị:** tóm tắt được vẽ bằng Markdown thật (tiêu đề, **đậm**, danh sách, bảng) thay vì chữ `#`, `**` thô (`ui/widgets/markdown_view.dart`).
- Lưu ý: AI chạy trên máy (Qwen nhỏ) vẫn dùng prompt cũ vì mô hình nhỏ không giữ nổi biên bản dài.

## 5a. Tốc độ (v1.1)

Nguyên nhân chậm trước đây: Whisper chỉ chạy **sau khi** người nói dứt câu và tốn cố định ~2 giây (mô hình lớn), rồi mới tới bước dịch (mỗi câu mở lại kết nối HTTPS).

| Cải tiến | Hiệu quả |
|---|---|
| **Bản nháp streaming** (`draft_worker.dart`, zipformer 20M, ~35 lần nhanh hơn thời gian thực) | Chữ Anh hiện sau ~0,1–0,2 giây, ngay lúc đang nói |
| **Dịch trực tiếp bản nháp** (mỗi ~0,4 giây, một yêu cầu một lúc) | Tiếng Việt hiện và cập nhật trong khi người kia còn nói |
| **Chế độ Siêu tốc** (chip trên trang Trực tiếp) | Dùng luôn chữ streaming làm kết quả, bỏ Whisper: câu xong là có bản dịch, đỡ ~2 giây và đỡ CPU |
| **Chế độ Cân bằng** (mặc định) | Chữ hiện ngay, Whisper sửa lại cho chính xác khi xong câu |
| Giữ kết nối HTTPS + cache dịch + gộp yêu cầu trùng (`google_translate.dart`) | Bỏ ~150–400 ms bắt tay TLS mỗi câu; câu lặp / bản nháp trùng bản chính thức dịch tức thì |
| Router: mất mạng hoặc vừa lỗi thì đi thẳng offline trong 20 giây | Không còn chờ timeout từng câu khi mất mạng |
| Chia nhân CPU giữa các bộ nhận diện (thay vì mỗi bộ chiếm gần hết) | Họp online (loa + mic) không còn tranh nhau |

Mô hình streaming nằm ở `models/streaming-zipformer-en/` (tạo bằng `tools/prepare_models.py`; nếu thiếu, app tự tải ~120 MB lần đầu; tải thất bại thì app chạy như cũ, không có bản nháp). Chỉ áp dụng cho tiếng Anh của luồng loa. Kiểm tra nhanh: `dart run tool/draft_check.dart <thư mục mô hình> <file.wav>`.

## 5c. Mọi chế độ dưới ~1 giây (v1.3)

Đo trên file mẫu bằng chính các lớp của app (`tool/pipeline_check.dart`, `tool/vi_check.dart`):

| Việc | Trước | Sau |
|---|---|---|
| Nhận diện tiếng Việt (micro) | Whisper small, 1,2–1,7 giây/câu | **Zipformer tiếng Việt int8** (`vi-zipformer`, 60 MB), **~40–60 ms**/câu, kết quả đúng hơn ("khống chế" đúng, Whisper bỏ sót chữ) |
| Tiếng Anh (loa) | Whisper ~2,4 giây, sau khi dứt câu | Streaming: chữ + dịch hiện **trong lúc đang nói**; Siêu tốc là mặc định (dùng chữ streaming làm kết quả) |
| Gặp mặt (tự nhận Anh/Việt) | Whisper small tự đoán, ~1,5–2 giây | Chạy **song song** zipformer Việt + zipformer Anh + nhận diện ngôn ngữ (Whisper tiny): ~0,15–0,4 giây/câu |
| Ngắt câu | 0,65 giây im lặng (micro) | 0,5 giây |
| Dịch chậm | Chờ Google tới timeout | Sau 0,9 giây chưa có kết quả thì chạy thêm envit5 trên máy, cái nào xong trước thì dùng |

- Nhận diện ngôn ngữ: Whisper tiny nhận đúng tiếng Anh nhưng hay gọi tiếng Việt là `zh`/`th`, nên app chỉ hỏi "có phải tiếng Anh không"; thêm kiểm tra dấu tiếng Việt để sửa các trường hợp nhầm.
- Khởi động có "chạy thử" từng mô hình để câu đầu tiên không chậm hơn các câu sau.
- Thiếu mô hình nào thì app tự tải lần đầu (Việt 60 MB, tiny ~40 MB, streaming 120–310 MB, người nói 26 MB); tải lỗi thì quay về đường Whisper cũ. Công tắc `fastVietnamese` (mặc định bật).
- Độ trễ cảm nhận = thời gian ngắt câu (0,45–0,5 giây) + nhận diện (≤ 0,4 giây) + dịch (~0,3 giây qua Google). Bản nháp trên loa hiện sớm hơn nhiều vì dịch ngay khi đang nói.
- Giới hạn: tiếng Việt chỉ có bản dịch cuối câu (không có chữ nháp trong lúc nói); Android vẫn dùng đường Whisper/ML Kit cũ.

## 5b. Nhiều người nói (v1.2)

Trò chuyện 3–4 người: mỗi câu được lấy một **vector giọng nói** (mô hình WeSpeaker ResNet34, 26 MB, ~100 ms/câu, chạy ở isolate riêng song song với nhận diện), rồi gom nhóm trực tuyến (`core/speaker/speaker_tracker.dart`): giống một người đã biết (cosine ≥ 0,55) thì cùng người, không thì thêm người mới (tối đa 6). Không cần đăng ký giọng trước.

- Khi nghe thấy từ 2 giọng trở lên, nhãn **Người 1, Người 2…** hiện trên bong bóng (mỗi người một màu) và **được lưu vào file .txt / Markdown / SRT / DOCX**. Một người nói duy nhất thì giữ nhãn cũ ("Đối tác"/"Tôi").
- Bấm vào tên trong bong bóng để đặt tên thật; tên được áp dụng cho cả câu cũ và bản lưu.
- Câu quá ngắn (< 1 giây, "okay", "yes") không tạo người mới và không làm lệch giọng đã học.
- Áp dụng cho luồng loa (Học, Họp online) và micro chung (Gặp mặt). Chip **Tách người nói** bật/tắt.
- Đo thực tế: cùng một giọng ~0,85, hai giọng khác nhau ~0,45.
- Giới hạn: hai người nói chồng lên nhau trong cùng một câu vẫn bị tính là một người; giọng rất giống nhau hoặc môi trường ồn có thể nhầm. Đây là gom nhóm theo giọng, không phải định danh.

**Bản nháp chính xác hơn:** mô hình streaming lớn (zipformer2 ~70M, ~310 MB) được ưu tiên nếu có (Cài đặt `draftAccurate`, mặc định bật; tự tải lần đầu, lỗi thì dùng mô hình 20M). Đo trên file mẫu: mô hình 20M sai "AFTER EARLY NIGHTFALL" và "BROTHEL", mô hình lớn đúng; tốc độ vẫn ~20 lần nhanh hơn thời gian thực.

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
- [x] Tích hợp trực tiếp công cụ biên dịch Android SDK & OpenJDK 17 vào môi trường máy tính (`D:\dev\`); xuất bản thành công gói Release APK: `dist/LiveTranslation_v1.0.0.apk` (170.7 MB).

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
  - Script build tự động [installer/build_installer.ps1](../installer/build_installer.ps1).
  - Tự động gom binary, icon đa độ phân giải, các file DLL phụ trợ (`sherpa-onnx-c-api.dll`, `onnxruntime.dll`, `record_windows_plugin.dll`, v.v.) vào thư mục chuẩn `dist/Dist_Package`.
  - Cấu hình Inno Setup [installer/installer_config.iss](../installer/installer_config.iss) tạo file Setup.exe hoàn chỉnh và xuất gói `dist/LiveTranslation_v1.3.0_Portable.zip`.
  - Khử toàn bộ đường dẫn cứng `D:\`, sử dụng cơ chế tìm đường dẫn tương đối động (`Platform.resolvedExecutable`, `Directory.current.path`, và `getApplicationSupportDirectory()`) giúp ứng dụng chạy được trên mọi máy tính khác.

### Tính năng không khả dụng / Đã loại bỏ khỏi lộ trình
1. **Tách hai người nói chồng nhau trong cùng một micro (Overlapping Speech Separation):**
   - *Lý do loại bỏ:* Yêu cầu các mô hình tách nguồn âm (Conv-TasNet / SepFormer / MossFormer) rất nặng, chiếm dụng 100% tài nguyên CPU/GPU và gây độ trễ từ 5-15 giây. Khi chạy trực tiếp trên máy cá nhân song song với Whisper STT sẽ gây quá tải, đơ máy và phá vỡ hoàn toàn tiêu chí dịch thời gian thực (< 1 giây).
2. ~~Tách nhiều người nói trong luồng loa~~ → **đã làm lại ở v1.2** bằng vector giọng + gom nhóm (nhẹ, ~100 ms/câu), xem mục 5b. Bản cũ bị loại vì hướng phân cụm sau cả cuộc họp quá nặng và trễ.

## 7. Giới hạn đã biết

| Vấn đề | Cách xử lý |
|---|---|
| Không đeo tai nghe: mic thu lại tiếng loa | Bộ lọc tiếng vọng bỏ tiếng mic khi loa đang phát (nên không nói chen được); đeo tai nghe và bật công tắc trong Cài đặt để tắt lọc |
| Nhiều người nước ngoài | Tách bằng giọng (Người 1, 2, 3…), xem mục 5b; có thể nhầm khi giọng giống nhau hoặc ồn |
| Độ trễ = thời gian người nói dứt câu + thời gian nhận diện | Chọn mô hình nhẹ hơn; xem thanh trạng thái |
| Google Translate không chính thức, có thể bị giới hạn nếu dùng rất nhiều | Chuyển sang dịch bằng Gemini khi cần |
| Văn bản (không phải âm thanh) được gửi tới Google khi dịch, và tới Gemini/Claude khi tóm tắt | Cân nhắc với nội dung nhạy cảm |
| Bản cài kèm mô hình rất nặng (~4,6 GB) | Bỏ bớt bằng `--skip-llm` / chọn ít mô hình Whisper |
| AI tóm tắt trên máy kém Gemini | Chỉ dùng làm dự phòng; ưu tiên trực tuyến |
| Cần Windows 10/11 64-bit; mô hình tải lần đầu cần mạng (trừ bản cài kèm mô hình) | |


## Nút "Cập nhật ứng dụng" và cách test

Trong Cài đặt có thẻ **Cập nhật ứng dụng**: hỏi GitHub Releases (`bantrecode/live-translation-app`, bản `latest`), so với phiên bản trong `pubspec.yaml`.
- Windows: tải `LiveTranslation_Setup_vX.Y.Z.exe` về thư mục tạm, chạy bộ cài rồi tự đóng app.
- Android: mở link tải file `.apk` đúng CPU (arm64-v8a / armeabi-v7a) bằng trình duyệt; hệ thống Android tự cài.
- Để app thấy bản mới, khi phát hành phải tạo Release có tag `vX.Y.Z` và đính kèm file Setup/APK theo đúng tên mà `build_installer.ps1` và script APK đã tạo.

Test không cần phát hành thật:
- `cd lt_app && flutter test test/updater_test.dart`: chạy với server GitHub giả (so phiên bản, chọn file, tải đủ/đứt giữa chừng, mất mạng, nút trên giao diện).
- Thử trên app thật: `dart run tool/fake_release_server.dart --asset ..\dist\LiveTranslation_Setup_v1.6.0.exe`, rồi ở terminal khác `$env:LT_UPDATE_API='http://127.0.0.1:8787'; flutter run -d windows` và bấm *Kiểm tra cập nhật* trong Cài đặt.

Khi phát hành: đính kèm cả file `.sha256` (script build tự tạo cạnh Setup, Portable và APK). Nút Cập nhật so mã này với file vừa tải; sai mã thì huỷ, không chạy bộ cài. App cũng tự kiểm tra bản mới khi mở (tối đa 12 giờ một lần) và chỉ báo khi có bản mới.
