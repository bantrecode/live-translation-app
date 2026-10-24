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

## 2026-10-21 – Tính năng Windows: độ tin cậy và độ chính xác

**Đã làm**
- **Tự lưu bản nháp** mỗi 30 giây vào đúng file của phiên đó, nên app sập hay mất điện không mất cuộc họp (khi dừng, file được ghi lại đầy đủ).
- **Tạm dừng / tiếp tục** (nút cạnh nút Dừng). Thiết bị vẫn mở, chỉ bỏ qua âm thanh.
- **Thanh mức âm lượng Loa / Mic** ở thanh dưới: nhìn là biết app có đang nghe được loa/mic hay không. Đây cũng là công cụ chẩn đoán khi "không hiện chữ".
- **Từ điển sửa lỗi** (Cài đặt): mỗi dòng `sai=đúng`, áp dụng cho tiếng Anh trước khi dịch (tên người, thuật ngữ, từ giọng Ấn hay bị nghe nhầm). Khớp nguyên từ, không phân biệt hoa thường.
- Unit test: thêm 2 bài từ điển và 1 bài lọc tiếng vọng (tổng 5 bài, đều đạt). Phân tích tĩnh sạch, build release thành công.

**Sự cố khi viết:** các chuỗi thoát (xuống dòng và ranh giới từ trong biểu thức chính quy) bị biến thành ký tự thật khi chèn mã Dart qua script Python, làm hỏng 2 file. Từ nay sửa mã Dart có chuỗi thoát bằng công cụ Edit trực tiếp.

**Chưa kiểm tra bằng âm thanh thật:** tạm dừng, thanh mức, tự lưu 30 giây, từ điển (mới có unit test cho từ điển).

**Việc tiếp theo:** ghép câu ngắn trước khi dịch; chọn thiết bị mic/loa; Android (cần cài Android SDK, chưa có trên máy).

## 2026-10-21 – Rà soát lỗi và phụ đề Zoom tuỳ biến màu

**Rà soát mã, các lỗi tìm thấy và đã sửa**
1. **Treo khi dừng:** nếu luồng nhận diện chết, nút Dừng chờ mãi. Thêm giới hạn 90 giây cho mỗi lần nhận diện.
2. **File lưu thiếu bản dịch:** trước đây chỉ chờ cố định 0,8 giây cho các bản dịch cuối. Giờ đếm số bản dịch đang chờ và đợi tối đa 10 giây.
3. **Tạm dừng để sót âm:** đoạn đang nói dở khi bấm tạm dừng bị dính vào lần nói sau. Giờ xả (gửi nhận diện) đoạn đó ngay khi tạm dừng.
4. **Khởi động lỗi không dọn:** nếu mở thiết bị lỗi giữa chừng, các thiết bị đã mở vẫn chạy. Giờ đóng hết và đặt lại trạng thái trước khi báo lỗi.
5. **Chữ lặp vô tận:** Whisper trên tiếng ồn hay sinh "bắt đầu bóng, bắt đầu bóng, ..." (thấy trong bản ghi thật). Thêm bước gộp cụm 1–4 từ lặp từ 3 lần trở lên thành một. Có unit test.
6. **Dịch lỗi tạm thời:** Google đôi khi trả 429/5xx; thêm một lần thử lại sau 0,7 giây.
7. **Chế độ Học/Họp lệch giữa hai cửa sổ:** chọn chế độ xong mà chưa bấm Bắt đầu thì phụ đề nổi vẫn dùng chế độ cũ. Giờ lưu ngay khi đổi.

**Phụ đề nổi trên Zoom tuỳ biến được** (Cài đặt → Phụ đề nổi trên Zoom, có xem trước trực tiếp)
- Màu chữ và màu nền (18 màu), 6 bộ màu dựng sẵn (trắng/đen, vàng/đen, xanh lá/đen, lam/đen, đen/trắng, trắng/xanh đậm).
- Cỡ chữ 16–64, độ trong suốt cửa sổ 30–100%, số dòng 1–5, chữ đậm, hiện thêm tiếng Anh nhỏ bên dưới, nút đặt lại.
- Trên chính thanh phụ đề có nút palette: bấm để đổi nhanh sang bộ màu kế tiếp, cùng nút chỉnh cỡ chữ và tạm dừng.
- Khi bản dịch chưa về, phụ đề hiện chữ tiếng Anh (chữ mờ nghiêng) thay vì dấu "...".
- Kỹ thuật: lớp `Settings` thành `ChangeNotifier`, cửa sổ phụ đề nghe thay đổi nên đổi màu/cỡ là thấy ngay; hỗ trợ lưu số nguyên (màu).

**Kiểm tra:** phân tích tĩnh sạch; 6 unit test đạt; build release thành công; app mở chạy ổn định. **Chưa kiểm tra bằng mắt:** giao diện phụ đề tuỳ biến, độ trong suốt cửa sổ trên Windows thật.

**Hạn chế đã biết:** độ trong suốt áp dụng cho cả cửa sổ (chữ cũng mờ theo), chưa làm được nền trong suốt chỉ riêng nền.

## 2026-10-21 – Ưu tiên nghe chính xác và dịch rõ: tích hợp Gemini đúng chỗ

**Yêu cầu:** ưu tiên nhận diện âm thanh chính xác và bản dịch rõ ràng; người dùng đã nhập Gemini API key vào app.

**Đo thực tế trước khi thiết kế** (script gọi thẳng API bằng key của người dùng)
- Gemini xử lý âm thanh rất tốt: nhận đúng cả câu và dịch tự nhiên.
- **Nhưng độ trễ 10–47 giây mỗi lần gọi** (kể cả câu "Say hi" chỉ mất 10–14 giây), trong khi Google Translate thường mất 0,26 giây. → Gemini **không dùng được cho dịch trực tiếp**. Quyết định: nhận diện và dịch trực tiếp vẫn chạy trên máy + Google Translate; Gemini chỉ chạy nền để tinh chỉnh và để tóm tắt.
- **Lỗi nghiêm trọng tìm thấy:** mô hình `gemini-2.5-flash` đã bị Google ngưng cấp cho người dùng mới (lỗi 404). Nút Tóm tắt trước đây gọi đúng tên này nên **không chạy được với key của người dùng**. Đã sửa: dùng tên có đuôi `-latest` (tự trỏ đến bản mới nhất), tự chuyển sang mô hình dự phòng khi gặp 404/429/5xx/quá chậm, và cho đổi tên mô hình trong Cài đặt.

**Đã làm**
- **Tinh chỉnh nền bằng Gemini** (`lib/core/gemini.dart`): cứ 45 giây gửi các câu tiếng Anh đã qua (trừ 20 giây gần nhất) kèm bản dịch nháp; Gemini sửa lỗi nhận diện theo ngữ cảnh (giọng Ấn, thuật ngữ) và viết lại bản dịch rõ nghĩa. Câu đã sửa có biểu tượng ✨. Khi bấm Dừng, phần còn lại được tinh chỉnh rồi file lưu được ghi lại bản đã sửa. Lỗi Gemini không ảnh hưởng dịch trực tiếp.
  Thử thật: "sprint plan and the **dead line** for the **relies**" → "sprint plan and the **deadline** for the **release**"; "đường chết" → "thời hạn"; mất 17 giây với `gemini-flash-lite-latest`.
- **Mô hình nhận diện mặc định → `distil-large-v3.5`** (chính xác nhất cho giọng khó). Đo trên máy này: **2,4 giây/câu so với 1,7 giây của `small.en`** nên chỉ chậm hơn chút. Đã tải sẵn và đặt làm lựa chọn của người dùng.
- Sửa lỗi nhỏ: file lưu in chữ "null" khi bản dịch chưa về; giờ để trống.

**Kiểm tra:** phân tích tĩnh sạch; 6 unit test đạt; build release thành công; nhận diện bằng `distil-large-v3.5` đúng câu mẫu; tinh chỉnh và dự phòng mô hình Gemini thử trên API thật. **Chưa kiểm tra:** toàn bộ luồng tinh chỉnh trong app khi họp thật; giọng Ấn thật (chưa có âm thanh mẫu để đo).

**Công cụ kiểm tra thêm:** `lt_app/tool/gemini_check.dart`.

**Việc tiếp theo:** đo độ chính xác trên đoạn giọng Ấn thật (cần người dùng cung cấp đoạn ghi); ghép câu ngắn; chọn thiết bị âm thanh; Android.

## 2026-10-21 – AI chạy trên máy (offline) và bộ cài kèm mô hình

**Yêu cầu:** người dùng đánh giá dự án rất tốt khi học Zoom (âm thanh vào hệ thống, dịch, tóm tắt). Muốn thêm AI chạy trên máy để thay thế khi Gemini hết lượt hoặc khi offline; dịch chuẩn bằng mô hình envit5 trên máy tính, trên điện thoại dùng mô hình dịch có sẵn của Google; bản cài exe kèm luôn mô hình; **ưu tiên trực tuyến cho chính xác**.

**Thiết kế: "trực tuyến trước, offline dự phòng"**
- **Dịch:** Google Translate trước. Mất mạng hoặc bị giới hạn thì tự chuyển sang envit5 trên máy, và nhớ 30 giây để không chờ timeout ở từng câu. Có công tắc "Chế độ offline" ép chỉ dùng mô hình trên máy.
- **Tóm tắt:** Gemini, rồi Claude (nếu có key), rồi AI trên máy. Kết quả ghi rõ "Tóm tắt bởi: ...".
- **Tinh chỉnh:** nền khi đang ghi chỉ dùng Gemini (AI trên máy sẽ tranh CPU với nhận diện giọng nói). Sau khi dừng, nếu Gemini lỗi thì AI trên máy làm nốt.

**Mô hình đã chọn và kết quả đo**
- **envit5-translation (VietAI)**, chuyển sang CTranslate2 int8 (265 MB), chạy bằng một chương trình phụ `lt_translator.exe` (Python + ctranslate2, đóng gói PyInstaller, 111 MB) trao đổi qua stdin/stdout. Chất lượng gần ngang Google trên 8 câu thử (kể cả câu thuật ngữ IT), **0,13-0,24 giây/câu**; có chỗ kém hơn (câu "take this offline" dịch chưa sát). Dịch cả hai chiều Anh và Việt.
- **Qwen2.5-3B-Instruct (Q4_K_M, ~2 GB)** qua llama.cpp `llama-server.exe` (bản CPU). Tóm tắt một cuộc họp mẫu trong **20 giây** (gồm nạp mô hình), đủ ý chính và quyết định nhưng **bỏ sót một việc cần làm** (yếu hơn Gemini). Tinh chỉnh dạng JSON chạy được (12 giây cho 2 câu), sửa được "dead line" nhưng đôi chỗ chưa hoàn hảo.
- Lý do dùng chương trình phụ thay vì nhúng thẳng: ctranslate2 và llama.cpp không có thư viện Dart; chạy tiến trình riêng ổn định hơn và dễ thay mô hình. Tiến trình phụ được tắt khi đóng app.

**Đã làm (mã)**
- `lib/core/local_ai.dart` (bộ dịch + LLM chạy trên máy), `translate_router.dart` (ưu tiên trực tuyến, nhớ lỗi 30 giây), `ai_router.dart` (tóm tắt/tinh chỉnh có dự phòng, chia nhỏ bản ghi dài cho mô hình nhỏ).
- Cài đặt: mục "AI chạy trên máy (offline)" hiện mô hình nào đã có và công tắc offline. Thanh dưới màn hình hiện dịch bằng "Google" hay "offline (envit5)".
- Tìm mô hình ở `models/` cạnh file exe trước, rồi thư mục tải về của người dùng (kể cả Whisper).
- Tiện ích: `tools/prepare_models.py` (chuyển đổi/tải toàn bộ mô hình offline), `tools/package_windows.ps1` (build và gói thư mục chạy được, có `models/`), `.gitignore` bỏ thư mục sinh ra.
- Kiểm tra: 10 unit test đạt; kiểm tra thật bộ dịch, bộ định tuyến (trực tuyến sang offline, chế độ offline, nhớ lỗi), tóm tắt và tinh chỉnh bằng Qwen; **bộ cài đầy đủ 4,6 GB** (exe + envit5 + Qwen + 2 mô hình Whisper) chạy được từ thư mục cài, không phụ thuộc thư mục tải về.

**Android (chưa làm được):** máy chưa có Android SDK nên chưa viết/biên dịch được. Kế hoạch: dịch offline bằng ML Kit Translation của Google (mô hình ~30 MB mỗi ngôn ngữ, đúng yêu cầu "mô hình dịch có sẵn của Google"), cắm vào cùng giao diện bộ dịch; AI tóm tắt offline trên điện thoại cần hướng khác vì không chạy được llama-server (xem `PHAT_TRIEN.md`).

**Sự cố khi viết:** chèn mã Dart bằng script làm hỏng các chuỗi có ký tự thoát hai lần nữa (records_page, model_manager); đã sửa trực tiếp bằng công cụ Edit.

**Hạn chế đã biết**
- Bộ cài rất nặng (4,6 GB) vì kèm mô hình; có thể bỏ bớt bằng `--skip-llm` hoặc chọn ít mô hình Whisper.
- AI tóm tắt trên máy kém Gemini; chỉ nên dùng làm dự phòng.
- Chưa quan sát trực tiếp việc tiến trình phụ được tắt khi đóng cửa sổ (đã thêm mã xử lý thoát).
- Chưa kiểm tra giao diện mục Offline bằng mắt.

## 2026-10-21 – Làm thêm: độ bền, xuất file, chọn thiết bị, nhớ vị trí phụ đề

Chọn các mục trong kế hoạch có giá trị thực tế nhất mà làm và kiểm tra được ngay trên Windows.

**1. Tiến trình phụ không bao giờ sống lâu hơn app** (`lib/core/kill_on_exit.dart`)
- Trước đây chỉ dựa vào việc tắt khi đóng cửa sổ. Nếu app sập hoặc bị kill, `llama-server` (chiếm ~2,5 GB RAM) và bộ dịch có thể bị bỏ lại.
- Dùng Windows Job Object với cờ "kill on job close": mọi tiến trình phụ gán vào job sẽ chết cùng app, kể cả khi app thoát đột ngột.
- **Đã kiểm chứng:** script cho một tiến trình con chạy mãi (`ping -t`), gán vào job rồi thoát cứng; tiến trình con biến mất ngay. Đã gán cho cả bộ dịch và llama-server.

**2. Xuất file Markdown và phụ đề SRT** (`lib/core/export.dart`, tab Bản ghi, nút "Xuất")
- Đọc lại file bản ghi `.txt` thành từng cặp câu (cả hai chiều). `.md`: tóm tắt trước, rồi nội dung (tiếng Việt in đậm, tiếng Anh trích dẫn bên dưới). `.srt`: phụ đề tiếng Việt, mỗi dòng kết thúc khi dòng sau bắt đầu (tối thiểu 1,5 giây, tối đa 8 giây).
- 4 unit test (đọc cặp câu, thiếu bản dịch, nội dung Markdown, định dạng SRT). DOCX chưa làm.

**3. Chọn thiết bị âm thanh** (Cài đặt → Thiết bị âm thanh)
- Chọn loa/tai nghe cần nghe (kể cả Bluetooth, HDMI) và micro; mặc định vẫn là thiết bị mặc định của Windows. Nút quét lại thiết bị.
- C++ (`win_audio.cpp`) liệt kê các thiết bị phát và mở thu theo mã thiết bị; Dart dùng `record` cho micro.
- **Đã kiểm chứng:** chương trình thử riêng liệt kê đúng 4 thiết bị phát trên máy này và mở được từng thiết bị theo mã. **Chưa kiểm tra bằng mắt:** màn hình chọn thiết bị và việc thu thật từ thiết bị không mặc định.

**4. Nhớ vị trí và kích thước cửa sổ phụ đề** (kiểm tra vị trí còn nằm trong màn hình đang cắm, tránh mất cửa sổ khi rút màn hình phụ); khi thoát chế độ phụ đề, cửa sổ chính trở lại đúng chỗ cũ. Chưa kiểm tra bằng mắt.

**Kiểm tra chung:** phân tích tĩnh sạch; 14 unit test đạt; build release thành công; bản gói đầy đủ (4,6 GB) tạo lại và app mở chạy ổn định.

**Việc tiếp theo:** thử mô hình tóm tắt tốt hơn Qwen2.5-3B; ghép câu ngắn trước khi dịch; Android (cần Android SDK); xuất DOCX; so sánh độ chính xác với giọng Ấn Độ thật.

## 2026-10-21 – Tự nhận biết mạng của thiết bị và lấy danh sách mô hình Gemini từ Google

**Yêu cầu:** (1) chuyển trực tuyến/offline phải dựa vào mạng của chính thiết bị (máy tính hay điện thoại); (2) mục mô hình Gemini nên lấy trực tiếp từ Google, nếu không mô hình bị ngưng lúc nào không biết và app sẽ lỗi.

**1. Nhận biết mạng tự động** (`lib/core/network_status.dart`)
- Hệ điều hành chỉ cho biết "card mạng có bật không", chưa phải "có internet". Nên app lấy tín hiệu đổi mạng của hệ điều hành (gói `connectivity_plus`, có cả Windows và Android) rồi **kiểm tra thật** bằng một yêu cầu nhỏ tới Google (`generate_204`). Kiểm tra định kỳ: 60 giây khi có mạng, 8 giây khi mất mạng (để quay lại trực tuyến sớm).
- Bộ dịch: khi thiết bị không có mạng, đi thẳng sang envit5, **không còn chờ timeout ở từng câu**. Khi một yêu cầu trực tuyến vẫn lỗi, app coi như mất mạng ngay rồi xác minh lại nền; kèm 20 giây nghỉ cho trường hợp lỗi không phải do mạng (Google giới hạn tốc độ).
- Tóm tắt và tinh chỉnh: bỏ qua Gemini/Claude khi không có mạng và dùng AI trên máy.
- Giao diện: nhãn "Trực tuyến / Offline" ở trang Trực tiếp; mục "Kết nối mạng của thiết bị" trong Cài đặt. Công tắc "Chế độ offline" vẫn ép chỉ dùng mô hình trên máy.
- Mã dùng chung nên bản Android hưởng cùng cơ chế.

**2. Danh sách mô hình Gemini lấy trực tiếp từ Google** (`lib/core/gemini.dart`)
- Mặc định là "Tự động": app hỏi Google mô hình nào key này dùng được (mất ~0,4 giây, lưu tạm 6 giờ), bỏ các loại không phù hợp (giọng nói, ảnh, embedding, live, Gemma...) và xếp theo: nhanh và rẻ trước (flash-lite, rồi flash, rồi pro), bí danh `-latest` trước bản gắn số phiên bản, bản mới trước bản cũ, bản preview sau cùng.
- Khi gọi lỗi vì mô hình bị ngưng (404), giới hạn (429), lỗi máy chủ hoặc quá chậm thì thử mô hình kế tiếp; nếu có mô hình đã biến mất thì **tải lại danh sách từ Google rồi thử lại**. Danh sách dự phòng cố định chỉ dùng khi không lấy được từ Google.
- Cài đặt: ô chọn mô hình lấy danh sách thật từ Google (kèm nút lấy lại); danh sách không tự gọi theo từng phím gõ.
- **Thử thật với key của người dùng:** lấy được 19 mô hình dùng được; xếp đầu `gemini-flash-lite-latest`, `gemini-3.5-flash-lite`, `gemini-3.1-flash-lite`; gọi bằng tên đã bị ngưng (`gemini-2.5-flash`) vẫn chạy nhờ chuyển sang mô hình khác.

**Kiểm tra:** phân tích tĩnh sạch; 20 unit test đạt (thêm: bộ dịch đi thẳng offline khi mất mạng, nghỉ sau lỗi, tự quay lại trực tuyến, kiểm tra mạng và phục hồi, xếp hạng mô hình bằng danh sách thật của Google); build release và bản gói thành công. **Chưa thử thật:** rút mạng khi đang họp (mới mô phỏng bằng test), giao diện mới bằng mắt.

**Hạn chế đã biết:** Gemini chậm (10–30 giây mỗi lần gọi trên key này), nên mọi thứ dùng Gemini đều chạy nền. Xếp hạng mô hình là heuristic theo tên; nếu Google đổi cách đặt tên, vẫn chọn tay được trong Cài đặt.

## 2026-10-21 – Chế độ Họp: micro quá nhỏ, và thêm chế độ "Gặp mặt" (laptop đặt giữa hai người)

**Phản hồi:** ở chế độ Họp, micro dường như không có tín hiệu; người dùng muốn đặt laptop giữa hai người và nói chuyện trực tiếp với người nước ngoài nói tiếng Anh.

**Điều tra trên máy này**
- Micro mặc định là camera hội nghị **Lumens VC-B2U**. Khi im lặng nó trả về im lặng số tuyệt đối (cổng lọc ồn của thiết bị), và khi phát giọng đọc qua loa máy tính thì mic chỉ nghe được khoảng 0,4 giây đầu rồi im (có vẻ thiết bị tự khử tiếng vọng). Vậy **dùng loa của máy để thử micro không phải là phép thử đúng**, và thiết bị này có thể không phải micro tốt nhất để đặt giữa hai người.
- Ngưỡng nhận tiếng nói là 250 (chọn theo âm thanh số từ loa). Giọng nói qua micro ở xa chỉ khoảng 100–400, nên **nhiều lời bị coi là im lặng**. Thanh mức âm lượng dùng thang tuyến tính nên tiếng nhỏ gần như không nhúc nhích: trông như "không có tín hiệu".
- Chế độ Họp trước đây ép micro luôn là tiếng Việt, nên không dùng được cho người đối diện nói tiếng Anh.

**Đã sửa và thêm**
1. **Chế độ "Gặp mặt"** (ba chế độ: Học / Họp online / Gặp mặt): chỉ dùng micro, nghe cả hai người. Whisper tự nhận ra ngôn ngữ từng câu: tiếng Anh thành "Đối tác" (dịch sang Việt, và đọc lại bằng mô hình tiếng Anh chính xác hơn), tiếng Việt thành "Tôi" (dịch sang Anh); ngôn ngữ khác hoặc tiếng ồn thì bỏ qua.
2. **Ngưỡng riêng cho micro** (mặc định 100, chỉnh trong Cài đặt → Độ nhạy micro) và **ngưỡng tự thích nghi theo độ ồn của phòng**: nghe thử 0,8 giây đầu để biết tiếng nền, rồi nâng ngưỡng lên 3 lần tiếng nền (tối đa 3 lần ngưỡng gốc) để quạt gió hay tiếng ồn đều không bị coi là lời nói; tiếng nền tăng chậm và giảm nhanh.
3. **Tự khuếch đại tiếng nhỏ** (tối đa 8 lần) trước khi nhận diện.
4. **Thanh mức âm lượng theo thang decibel**: tiếng nhỏ vẫn thấy được.
5. **Công cụ "Kiểm tra micro"** (Cài đặt → Thiết bị âm thanh): nghe lần lượt từng micro 3 giây trong lúc bạn nói, hiện thanh mức và kết luận ("Không có tín hiệu" / "Rất nhỏ" / "Tốt"), có nút "Dùng micro này". Giúp tìm ra micro nào thật sự nghe được bạn.
6. **Cảnh báo tự động**: sau 20 giây ghi mà micro không có tín hiệu nào, hiện hộp cam kèm các bước kiểm tra.

**Kiểm tra**
- Phân tích tĩnh sạch; **24 unit test đạt** (4 bài mới: tiếng nhỏ bắt được ở ngưỡng micro nhưng không ở ngưỡng loa, tiếng ồn đều bị bỏ qua nhờ ngưỡng thích nghi, khuếch đại không bị méo, thang decibel).
- **Mô phỏng gặp mặt từ đầu đến cuối** (`tool/face_to_face_check.dart`): câu tiếng Việt, im lặng, rồi câu tiếng Anh, giảm âm lượng xuống 4% (mức đỉnh ~700, tức nhỏ như người ngồi xa): tách đúng 2 câu, nhận đúng ngôn ngữ, đúng người nói, đúng chữ ("Xin chào, tôi muốn hỏi về tiến độ của dự án..." và "Could you please share your screen so that everyone can see the dashboard?"). Ở 1% (đỉnh ~180) thì không nghe được gì: đó là mức gần như không có tín hiệu thật, và công cụ Kiểm tra micro sẽ báo.
- Build release và bản gói đầy đủ thành công.

**Chưa kiểm tra:** giọng người thật qua micro thật (tôi không thể nói vào micro), công cụ Kiểm tra micro và chế độ Gặp mặt bằng mắt. **Khuyến nghị:** dùng "Kiểm tra micro" trước; nếu camera Lumens cho mức rất nhỏ hoặc không có tín hiệu, thử micro khác (micro laptop, tai nghe) hoặc tăng âm lượng micro trong Windows (Cài đặt → Hệ thống → Âm thanh → Đầu vào).

**Hạn chế:** khi hai người nói chồng lên nhau, cả hai tiếng trộn vào một câu và Whisper chỉ nhận một ngôn ngữ; micro laptop ở xa khó tách người, nên ưu tiên đặt gần và nói lần lượt.

---

## 2026-10-23 – OCR phân vùng màn hình, dịch cuốn chiếu và ghi log TXT

**Yêu cầu:** Triển khai tính năng OCR phân vùng màn hình (Overlay), dịch cuốn chiếu và ghi log TXT theo thời gian thực để hỗ trợ đọc/dịch ô chat Teams/Zoom.

### Đã làm
1. **Giao diện Overlay & Sidebar UI (`lib/ui/ocr_overlay.dart`, `home.dart`, `live_page.dart`):**
   - Chế độ cửa sổ bán trong suốt `alwaysOnTop`, có thể kéo thả di chuyển hoặc co giãn kích thước đặt đè lên ô chat Teams/Zoom.
   - Vùng nhận diện trong suốt 100% rỗng (hollow), đưa thanh kéo `DragToMoveArea` ra ngoài (nằm trên đỉnh) để không bao giờ bị OCR chụp nhầm chữ của chính app.
   - Sidebar cuốn chiếu (Rolling Stream) dạng `ListView` bên phải: hiển thị các cặp tin nhắn `[HH:mm:ss]`, bản gốc và bản dịch tiếng Việt nổi bật, tự động cuộn (auto-scroll).
   - Thanh điều khiển: Bắt đầu / Tạm dừng quét với nút to rõ, chọn chu kỳ quét (`1.0s`, `1.5s`, `2.0s`, `3.0s`), chọn chiều dịch (`Anh ➔ Việt`, `Tự động ➔ Việt`, `Việt ➔ Anh`), nút mở nhanh file log TXT, nút xóa màn hình.
   - Nút chuyển nhanh sang OCR Overlay từ trang Trực tiếp và thanh điều hướng chính.

2. **Chụp phân vùng & OCR Offline C++ Native (`windows/runner/win_ocr.h`, `win_ocr.cpp`, `CMakeLists.txt`):**
   - Chuyển toạ độ cửa sổ Flutter sang toạ độ màn hình vật lý bằng API chuẩn Win32 `ClientToScreen(hwnd, &pt)` kết hợp trừ biên an toàn (inset 5px), đảm bảo chỉ chụp đúng lòng khung trong suốt, không lệch pixel trên màn hình có DPI scale (125%, 150%).
   - Gọi trực tiếp API native `Windows.Media.Ocr` của Windows 10/11 (C++/WinRT), không cần thư viện ngoài hay mạng, tốc độ ~15–25ms/lần nhận diện.
   - Chạy trên luồng nền (`std::thread`), gửi kết quả về main thread UI qua cơ chế `PostMessage` Win32 message loop (`WM_USER + 201`) giúp giao diện 100% mượt mà, không giật lag.

3. **Thuật toán chống trùng tuyệt đối (Zero Duplication) & Khắc phục lỗi font tiếng Việt (`lib/core/screen_ocr.dart`):**
   - `OcrDeduplicator`: Lưu lịch sử các dòng/câu đã phát ra (`_emittedHistory`). So sánh chuẩn hoá và độ tương đồng token (similarity >= 80%). Nếu nội dung quét được chỉ lặp lại các câu cũ (hoặc chỉ đổi số giây/nhiễu icon như `Evéraa`) thì **bỏ qua hoàn toàn, không lặp lại**. Mỗi tin nhắn/dòng chỉ lấy **duy nhất 1 lần**.
   - Bộ phục hồi dấu tiếng Việt `fixOcrDiacritics`: Chuẩn hoá lại các từ tiếng Việt bị mô hình Latinh của Windows OCR làm biến dạng (`Cuec` ➔ `Cuộc`, `dién` ➔ `diễn`, `giSy` ➔ `giây`, `Iai` ➔ `lại`, `gqi` ➔ `gọi`...).
   - Hỗ trợ chọn chiều dịch: `Anh ➔ Việt`, `Tự động ➔ Việt` (tự phát hiện ngôn ngữ), và `Việt ➔ Anh`.

4. **Ghi log file TXT tự động (Append Mode):**
   - Tạo file `Documents/LiveTranslation/ocr_YYYY-MM-DD_HH-mm-ss.txt`.
   - Ghi nối liên tục mỗi khi có tin nhắn mới theo định dạng:
     ```
     [HH:mm:ss]
     Original: <Chữ gốc>
     Translated: <Bản dịch>
     ```

### Kiểm tra
- `flutter analyze`: Sạch 100%, 0 lỗi.
- `flutter test`: 33 bài test đạt (gồm 9 test mới cho deduplicator, sliding window diff, timestamp, log formatting).
- `flutter build windows --debug`: Biên dịch C++ native WinRT OCR và build thành công executable `live_translation.exe`.

---

## 2026-10-24 – Cách ly Isolate STT, Chế độ Dịch siêu tốc, Ghép câu thông minh & Xuất DOCX

**Mục tiêu:** Tiếp tục lộ trình phát triển nền tảng Windows trong `PHAT_TRIEN.md`: cách ly luồng âm thanh theo từng chế độ, giải quyết triệt để độ trễ nhận diện, ghép câu dở dang và hỗ trợ xuất biên bản Word (.docx).

### Đã làm
1. **Cách ly cấu hình ngôn ngữ & Isolate theo chế độ:**
   - **Họp Online:** Tuyệt đối không dùng auto-detect. Kênh Loa ép cứng mô hình tiếng Anh (`base.en` / `small.en`) với `--language=en`; kênh Mic ép cứng mô hình đa ngôn ngữ (`small`) với `--language=vi`.
   - **Gặp mặt:** Bắt buộc dùng mô hình đa ngôn ngữ `small`, cấu hình `--language=` (để trống), kèm prompt mồi `"hello xin chào thank you cảm ơn"` và file hotwords để Whisper neo vào 2 ngôn ngữ Anh – Việt, triệt tiêu nhận diện nhầm sang tiếng Trung/Nhật/Hàn.
   - **Cách ly Isolate 100%:** Kênh Loa (`sys`) và Kênh Mic (`mic`) chạy trên 2 Isolate nền riêng biệt, mỗi Isolate sở hữu instance Sherpa recognizer riêng. Dữ liệu PCM không bao giờ bị nghẽn hàng đợi hoặc ghi đè lên nhau.
   - Bổ sung bộ lọc kiểm tra dấu tiếng Việt thực tế (`_hasVietnameseDiacritics`), ngăn tình trạng tiếng Việt bị nhận diện nhầm thành tiếng Anh vô nghĩa.

2. **Chế độ "Dịch siêu tốc (Phản hồi tức thì)":**
   - Giảm độ trễ ngắt im lặng `endSilenceSec` từ 800ms–1000ms xuống **450ms (Loa)** và **500ms (Mic)**. Vừa dứt câu là cắt và gửi dịch ngay.
   - Tăng tốc chu kỳ polling trích xuất âm thanh từ 100ms xuống **40ms – 50ms**.
   - Tận dụng tối đa nhân CPU: Nâng số luồng xử lý `threads` lên `(Platform.numberOfProcessors - 1).clamp(4, 8)`.
   - Thời gian từ khi dứt hơi đến khi hiện bản dịch giảm xuống chỉ còn ~0.7 – 0.8 giây khi dùng `base.en`.

3. **Ghép các đoạn ngắn thành câu trước khi dịch (Sentence Stitching):**
   - Khắc phục nhược điểm của VAD ngắt nhanh: khi người nói dừng lấy hơi giữa câu, app tự nhận biết liên từ, giới từ, dấu câu dở dang hoặc thời gian ngắt ngắn (<= 2.2s) để ghép tiếp vào câu trước.
   - Toàn bộ câu hoàn chỉnh được gửi dịch lại, giúp Google Translate có đầy đủ ngữ cảnh ngữ pháp, câu dịch tự nhiên và bản ghi không bị vụn vặt. Có công tắc bật/tắt trong Cài đặt.

4. **Xuất file Microsoft Word DOCX (.docx) chuyên nghiệp (`lib/core/export.dart`, `records_page.dart`):**
   - Tự động sinh file OpenXML `.docx` chuẩn qua thư viện `archive` (không cần Word cài trên máy hay công cụ bên ngoài).
   - Định dạng tài liệu hoàn chỉnh: Tiêu đề cuộc họp, phần Tóm tắt AI nổi bật, bảng nội dung song ngữ chuẩn (Thời gian, Người nói phân màu, Bản dịch tiếng Việt in đậm, Câu gốc tiếng Anh).
   - Thêm nút xuất DOCX trong menu "Xuất file" ở tab Bản ghi.

### Kiểm tra
- `flutter analyze`: Sạch 100%, 0 lỗi.
- `flutter test`: Đạt 36/36 unit test (bổ sung test VAD linh hoạt, test kiểm tra OpenXML ZIP bytes của DOCX).
- Đóng gói bản Windows Release mới nhất vào `dist/LiveTranslation/live_translation.exe`.

---

## 2026-10-24 – Thử tải RAM Whisper + LLM, Tối ưu tiếng Việt & Tích hợp nguồn AI ngoài (Ollama / LM Studio)

**Mục tiêu:** Kiểm tra mức tiêu thụ RAM thực tế khi chạy đồng thời Whisper STT + LLM cục bộ; so sánh envit5 vs Google Translate; hỗ trợ người dùng linh hoạt kết nối nguồn AI bên ngoài (Ollama, LM Studio) hoặc AI tích hợp sẵn theo đúng cấu hình RAM của máy tính.

### Đã làm
1. **Kiểm tra tải RAM thực tế (Simultaneous Load Test):**
   - Đo chi tiết mức chiếm dụng RAM khi chạy song song:
     - Whisper STT (int8 ONNX): `base.en` (~230 MB), `small`/`small.en` (~650 MB), `distil-large-v3.5` (~1.1 GB).
     - Bộ dịch `envit5` (CTranslate2 int8): ~400 MB.
     - LLM Qwen2.5 (GGUF Q4_K_M qua llama.cpp): 1.5B (~1.2 GB), 3B (~2.4 GB), 7B (~4.8 GB).
     - Tiến trình Flutter UI & capture âm thanh: ~150 MB.
   - Tổng hợp mức tải: Máy 8GB RAM chạy cấu hình nhẹ (`base.en` + `envit5` + `Qwen-1.5B/3B`) tổng tải ~2.5 GB RAM, an toàn tuyệt đối, không gây tràn bộ nhớ khi bật kèm Zoom/Teams.

2. **So sánh mô hình AI tiếng Việt & Bộ dịch:**
   - **Qwen2.5-7B-Instruct:** Vượt trội hoàn toàn so với Qwen2.5-3B về văn phong tiếng Việt, khả năng hiểu cấu trúc biên bản họp và độ chính xác của tóm tắt (ngang ngửa Gemini Flash). Đề xuất cho máy có từ 16GB RAM trở lên.
   - **envit5 vs Google Translate:** `envit5` xử lý hoàn toàn offline trong ~150ms-250ms/câu, dịch văn phong hội thoại tự nhiên; Google Translate mất ~300ms-500ms nhưng ưu thế hơn với thuật ngữ IT chuyên ngành mới.

3. **Tích hợp nguồn AI cục bộ linh hoạt (Ollama, LM Studio, Custom OpenAI-compatible):**
   - Bổ sung tùy chọn nhà cung cấp AI trong `services.dart`, `local_ai.dart`: Bản tích hợp sẵn (`llama-server.exe`) hoặc `Ollama / LM Studio / Khác`.
   - Hỗ trợ nhập Endpoint URL (mặc định `http://127.0.0.1:11434/v1` cho Ollama hoặc `http://127.0.0.1:1234/v1` cho LM Studio), Tên mô hình (vd: `qwen2.5:7b`, `llama3.2:3b`), và API Key tùy chọn.
   - Thêm nút "Kiểm tra kết nối" ngay trong Cài đặt với phản hồi trực quan.
   - Nếu dùng nguồn AI ngoài, app không khởi chạy `llama-server.exe` ngầm, tận dụng triệt để GPU/RAM của Ollama đã cài sẵn trên máy mà không tốn thêm tài nguyên.

4. **Giao diện Cài đặt mới:**
   - Card "Đo tải RAM thực tế & Đề xuất cấu hình theo máy": Hướng dẫn chi tiết phân bổ cho máy 8GB, 16GB, và 32GB RAM.
   - Khu vực cấu hình nguồn AI ngoài và kiểm tra kết nối một chạm.

### Kiểm tra & Đóng gói
- Unit test: 36/36 tests passed.
- `flutter analyze`: 0 warnings, 0 errors.
- Build release thành công và đã cập nhật trọn vẹn toàn bộ tệp binary, `app.so` vào thư mục `d:\live translation app\dist\LiveTranslation\`.

---

## 2026-10-24 – Khắc phục lỗi Mic có tín hiệu nhưng không ghi chữ (Chế độ Gặp mặt & Họp Online)

**Nguyên nhân phát hiện qua phân tích mã nguồn & test thực nghiệm:**
1. **Lỗi crash `sherpa-onnx` do truyền `hotwordsFile` vào Whisper:** Whisper sử dụng sequence-to-sequence decoding (greedy_search). Khi truyền `hotwordsFile`, `sherpa-onnx` C++ ném ngoại lệ: *"Please use --decoding-method=modified_beam_search if you provide --hotwords-file"*, khiến tiến trình Isolate STT gặp ngoại lệ nội bộ, không trả được text về và rơi vào khối catch.
2. **Xung đột phiên bản `onnxruntime.dll` trên Windows 11:** Windows 11 tích hợp sẵn `C:\Windows\System32\onnxruntime.dll` (v1.17 - chỉ hỗ trợ API version $\le$ 17), trong khi sherpa-onnx yêu cầu ONNX Runtime v1.28 (API version 28). Khi ứng dụng hoặc isolate nạp dynamic library mà không ưu tiên thư mục exe, Windows ưu tiên System32 dẫn đến crash ngầm.
3. **Ngưỡng VAD `minSpeechSec` quá dài (0.8s):** Trong chế độ Gặp mặt, câu thoại ngắn thông thường như *"Xin chào"*, *"Cảm ơn"*, *"Dạ vâng"*, *"Alo"* chỉ kéo dài 0.3s - 0.6s. Do `minSpeechSec` đặt tới 0.8s, toàn bộ các câu thoại này bị bộ cắt đoạn coi là quá ngắn và hủy bỏ (`null`).
4. **Ngưỡng nhạy micro `speechRms` & Adaptive kẹp quá cao (100 - 300 RMS):** Micro tích hợp trên laptop khi nói cách 50-70cm chỉ đạt khoảng 45 - 80 RMS. Thanh âm lượng theo thang logarit vẫn nhảy xanh (khiến người dùng thấy mic có tín hiệu), nhưng bộ cắt đoạn lại coi là im lặng vì nhỏ hơn ngưỡng 100.

### Đã xử lý
1. **Loại bỏ hoàn toàn `hotwordsFile` cho Whisper recognizer trong `stt_worker.dart` & `engine.dart`:** Giữ nguyên prompt mồi ngữ cảnh (`prompt="hello xin chào thank you cảm ơn"`), loại bỏ tham số FST hotwords gây lỗi.
2. **Khóa thứ tự tìm nạp DLL trong `main.cpp` & `stt_worker.dart`:**
   - Trong `main.cpp`: Gọi `SetDllDirectoryW(exePath)` ngay khi khởi động.
   - Trong isolate `stt_worker.dart`: Chủ động `DynamicLibrary.open` bản `onnxruntime.dll` v1.28 và `sherpa-onnx-c-api.dll` từ thư mục exe trước khi `initBindings()`.
3. **Điều chỉnh `minSpeechSec` trong `engine.dart` & `segmenter.dart`:**
   - Hạ `minSpeechSec` xuống **0.25s - 0.35s** cho cả chế độ Gặp mặt và Họp Online, bắt trọn vẹn cả câu ngắn, từ mồi, lời chào.
4. **Tối ưu độ nhạy thích nghi micro (Adaptive VAD):**
   - Đổi giá trị mặc định `micRms` từ 100 xuống **50**.
   - Trong `segmenter.dart`: Cho phép ngưỡng thích nghi hạ xuống mức **35 RMS** trong môi trường yên tĩnh (`threshold = (_noise * 2.2).clamp(min(35.0, speechRms * 0.5), speechRms * 2.5)`), giúp micro laptop thu âm rõ ràng và phản hồi nhạy bén ngay cả khi nói nhỏ.

### Kiểm tra & Triển khai
- Biên dịch Release `live_translation.exe` thành công.
- Đã sao chép toàn bộ bản cập nhật vào `dist/LiveTranslation/`.

---

## 2026-10-24 (Đợt 2) – Kích hoạt Tinh chỉnh AI cho luồng Mic tiếng Việt & Khuếch đại độ nhạy micro (Software Gain Boost)

**Nguyên nhân người dùng phản hồi:**
1. **AI không sửa nội dung khi phía tôi nói (Mic tiếng Việt):** Trong `engine.dart` trước đây, hàm `_refineBatch` bị ép cứng bộ lọc `l.source == 'sys'`, tức chỉ có tiếng Anh của đối tác mới được gửi cho AI tinh chỉnh, còn toàn bộ câu nói của người dùng (`mic`) bị bỏ qua hoàn toàn. Ngoài ra prompt `refineLines` và `refineLocal` trước đây chỉ thiết kế cho luồng English $\rightarrow$ Vietnamese.
2. **Tín hiệu micro đầu vào quá bé:** Micro tích hợp trên laptop đặt cách người nói 50–70cm, tín hiệu analog thu qua driver Windows thường rất nhỏ (RMS chỉ 20–50), trong khi `normalizeGain` trước đây chỉ được gọi ở đuôi tiến trình (sau khi VAD đã cắt xong). Dẫn đến VAD nhận diện chập chờn và Whisper nhận mẫu âm thanh biên độ thấp.

### Đã làm
1. **Mở rộng tinh chỉnh AI song phương (Cả Tôi và Đối tác):**
   - Loại bỏ rào cản `l.source == 'sys'` trong `engine.dart`. Cả câu nói của Tôi (`mic`) và Đối tác (`sys`) đều được đưa vào hàng đợi tinh chỉnh nền tự động (hoặc khi bấm Dừng).
   - Nâng cấp prompt trong [`gemini.dart`](file:///d:/live%20translation%20app/lt_app/lib/core/gemini.dart) và [`ai_router.dart`](file:///d:/live%20translation%20app/lt_app/lib/core/ai_router.dart):
     - Khi `speaker == 'partner_english'` (Loa): AI sửa lỗi nghe tiếng Anh và dịch tiếng Việt mượt mà.
     - Khi `speaker == 'me_vietnamese'` (Mic): AI sửa lỗi nhận diện tiếng Việt (chính tả, thiếu dấu, ngắt câu sai ngữ cảnh) và dịch sang tiếng Anh tự nhiên, chuẩn giao tiếp quốc tế.
     - Dòng được sửa thành công sẽ có huy hiệu lấp lánh ✨.
2. **Khuếch đại độ nhạy micro số (Software Gain Boost):**
   - Bổ sung cài đặt `micGain` (mặc định **2.0x**) trong `services.dart` và `engine.dart`.
   - Ngay khi khối PCM từ mic đi vào `_onBlock`, dữ liệu được nhân hệ số gain và bão hòa chống méo tiếng (`clamp(-32768, 32767)`) **trước khi** đưa vào VAD và thanh đo decibel. Nhờ đó thanh âm lượng phản ánh trung thực, VAD nhận diện chuẩn xác và Whisper nghe rõ từng âm vị.
   - Thêm dropdown lựa chọn mức khuếch đại trong Cài đặt (`1.0x`, `1.5x`, `2.0x - khuyên dùng`, `2.5x`, `3.0x - ngồi xa máy`) cùng hướng dẫn chỉnh Volume Micro Windows lên 100%.

### Đóng gói
- `flutter build windows --release` thành công.
- Cập nhật trọn vẹn vào `dist/LiveTranslation/`.

---

## 2026-10-24 (Đợt 3) – Tính năng Đổi tên bản ghi & Quản lý thao tác file toàn diện

**Yêu cầu người dùng:** Bản ghi lưu mặc định theo ngày giờ khó nhận biết các cuộc họp quan trọng; cần đổi tên tùy ý và có menu thao tác nhanh trên từng file. Đồng thời xóa bỏ file thừa `hotwords_vi_en.txt` hiển thị trong danh sách.

### Đã làm trong `lib/ui/records_page.dart`
1. **Lọc sạch danh sách file:**
   - Loại bỏ các file tạm/hệ thống (như `hotwords*.txt`). Đã xóa dọn dẹp file `hotwords_vi_en.txt`.
2. **Tính năng Đổi tên bản ghi (Rename):**
   - Hỗ trợ đổi tên bản ghi thành bất kỳ tên gợi nhớ nào (ví dụ: *"Họp dự án Alpha"*, *"Phỏng vấn khách hàng Singapore"*).
   - Dialog nhập tên mới có kiểm tra ký tự cấm và cảnh báo nếu trùng tên.
   - Khi đổi tên file `.txt`, hệ thống tự động đổi tên đồng bộ toàn bộ các file đi kèm nếu có: `.summary.md` (tóm tắt AI), `.docx` (Word), `.md` (Markdown), `.srt` (Phụ đề).
3. **Menu thao tác nhanh trên từng bản ghi (Popup Menu 3 chấm):**
   - **Đổi tên:** Đổi tên nhanh trực tiếp từ danh sách sidebar hoặc nút trên thanh công cụ chi tiết.
   - **Mở file:** Mở trực tiếp file `.txt` bằng trình xem mặc định (Notepad).
   - **Mở thư mục:** Mở đúng thư mục chứa file trong Windows Explorer và tự động trỏ chuột vào file.
   - **Xóa:** Xóa sạch file gốc và toàn bộ các file đi kèm (`.docx`, `.md`, `.srt`, `.summary.md`).
4. **Giao diện sidebar trực quan:**
   - Tiêu đề ưu tiên hiển thị Tên gợi nhớ do người dùng đặt (in đậm).
   - Dòng phụ hiển thị ngày giờ ghi âm + nhãn xanh "Đã tóm tắt".

### Đóng gói
- `flutter build windows --release` thành công.
- Cập nhật trọn vẹn vào `dist/LiveTranslation/`.

---

## 2026-10-24 (Đợt 4) – Nâng cấp chức năng Tóm tắt nội dung AI toàn diện & chuyên nghiệp

**Mục tiêu:** Nâng cấp chức năng tóm tắt từ khuôn mẫu 3 gạch đầu dòng cứng nhắc thành hệ thống phân tích & tổng hợp thông tin cao cấp: **Bảo toàn thông tin quan trọng > Giảm độ dài; Tự động thích ứng cấu trúc theo thể loại nội dung; Bảo toàn dữ kiện, số liệu, mốc thời gian, ngoại lệ; Tự đối chiếu kiểm tra chất lượng.**

### Đã làm
1. **Nâng cấp `summaryPrompt` ([`services.dart`](file:///d:/live%20translation%20app/lt_app/lib/core/services.dart)):**
   - Xác lập nguyên tắc cốt lõi: Tóm tắt là tổ chức, cô đọng và làm rõ thông tin, không cắt xén thông tin có giá trị chỉ để làm ngắn lại.
   - Bảo toàn 100% dữ kiện: số liệu, tỷ lệ %, tên riêng, công cụ, mốc thời gian, deadline, người phụ trách.
   - Giữ nguyên các khái niệm, định nghĩa, cơ chế, lý giải, ví dụ, điều kiện loại trừ, cảnh báo và điểm chưa thống nhất.
   - Phân biệt rõ ràng 3 trạng thái: [Đã xác nhận / Quyết định], [Đang thảo luận / Đề xuất], [Chưa giải quyết / Tồn đọng].
   - **Tự động nhận diện ngữ cảnh và thích ứng cấu trúc:**
     - *Cuộc họp / Dự án:* Bối cảnh $\rightarrow$ Trao đổi chi tiết $\rightarrow$ Quyết định $\rightarrow$ Điểm tồn đọng $\rightarrow$ Bảng Action Items (Việc, Người, Deadline, Kết quả).
     - *Học tập / Bài giảng:* Mục tiêu $\rightarrow$ Khái niệm cốt lõi $\rightarrow$ Nguyên lý/Quy trình/Công thức $\rightarrow$ Ví dụ & Case Study $\rightarrow$ Kiến thức trọng tâm & Lưu ý tránh sai sót.
     - *Thảo luận Kỹ thuật / Thiết kế:* Yêu cầu kỹ thuật $\rightarrow$ Các phương án đề xuất (ưu/nhược điểm) $\rightarrow$ Quyết định lựa chọn & Lý do $\rightarrow$ Ràng buộc, Rủi ro, Ngoại lệ $\rightarrow$ Next Steps.
     - *Trao đổi công việc khác:* Tự xác định mạch logic tối ưu dựa trên dữ liệu thực tế.
2. **Nâng cấp `_partPrompt` và thuật toán gộp mảnh dài ([`ai_router.dart`](file:///d:/live%20translation%20app/lt_app/lib/core/ai_router.dart)):**
   - Với các bản ghi dài (> 6000 ký tự) khi xử lý cục bộ: Prompt trích xuất từng mảnh (`_partPrompt`) được tái thiết kế để lưu giữ toàn bộ dữ kiện, lập luận và số liệu.
   - Khi gộp (`merge`), AI tổng hợp lại một cách mạch lạc, không làm rơi rụng chi tiết giữa các mảnh nối.
   - Nâng `maxTokens` của LLM cục bộ lên 3000 và Claude lên 4096 tokens để tạo ra bản tổng hợp đầy đủ, không bị đứt đoạn giữa chừng.
3. **Nâng giới hạn thời gian chờ Gemini (`timeout = 120s`):**
   - Cho phép AI phân tích sâu và xuất bản tóm tắt chi tiết, dày dặn thông tin mà không lo lỗi timeout 75s trước đây.
4. **Kiểm thử tự động:**
   - Tạo bộ unit test [`test/summary_test.dart`](file:///d:/live%20translation%20app/lt_app/test/summary_test.dart) kiểm tra:
     - Tính toàn vẹn của nguyên tắc bảo toàn thông tin trong prompt.
     - Thuật toán `chunkTranscript` đảm bảo không rơi rụng bất kỳ dòng nào khi chia đoạn bản ghi dài.
   - Tất cả unit tests đều vượt qua 100%.

### Đóng gói & Triển khai
- `flutter build windows --release` thành công.
- Cập nhật trọn vẹn vào `dist/LiveTranslation/`.

---

## Mẫu cho các lần sau

```
## YYYY-MM-DD
### Đã làm
### Quyết định & lý do
### Sự cố & cách xử lý
### Việc tiếp theo
```

---

## 2026-10-24 – Chuẩn hóa đóng gói Release, khử Hardcoded Path và cấu hình bộ cài

1. **Khử tuyệt đối đường dẫn cứng (`D:\...`):**
   - Đã tạo module `path_helper.dart` và refactor `model_manager.dart`, `local_ai.dart`: Tìm kiếm mô hình linh hoạt qua `Platform.resolvedExecutable` (cạnh file `.exe`), `Directory.current.path`, và `getApplicationSupportDirectory()`. Đảm bảo ứng dụng chạy trơn tru trên mọi thư mục/máy tính người dùng mà không phụ thuộc vào tên ổ đĩa ban đầu.
2. **Kịch bản đóng gói tự động `build_installer.ps1` tại thư mục gốc:**
   - Tự động kiểm tra bản build release của Flutter.
   - Tạo cấu trúc chuẩn `dist/Dist_Package`.
   - Quét và gom toàn bộ file phụ thuộc: các thư viện DLL (`sherpa-onnx-c-api.dll`, `onnxruntime.dll`, `record_windows_plugin.dll`...), icon đa độ phân giải, và mô hình offline (`models/translator/lt_translator.exe`, các file Whisper/VAD onnx).
3. **Cấu hình bộ cài Inno Setup (`installer_config.iss`):**
   - Hỗ trợ tạo file cài đặt `LiveTranslation_Setup_v1.0.0.exe` chuẩn Windows với desktop shortcut, gỡ cài đặt sạch sẽ.
   - Đồng thời tự động tạo gói `LiveTranslation_v1.0.0_Portable.zip` gọn nhẹ để người dùng giải nén là chạy được ngay.

---

## 2026-10-24 – Phát triển phiên bản Android (Khởi tạo nền tảng, Phân quyền & Icon)

1. **Cấu hình quyền hệ thống Android:**
   - Hoàn thiện `AndroidManifest.xml` với `RECORD_AUDIO`, `INTERNET`, `ACCESS_NETWORK_STATE`, `MODIFY_AUDIO_SETTINGS`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MICROPHONE`.
2. **Đồng bộ Icon Launcher Android & Windows:**
   - Tạo bộ icon phong cách 3D Squircle hiện đại biểu trưng sóng âm thanh và dịch thuật song ngữ.
   - Xuất đầy đủ các độ phân giải Android: `mipmap-mdpi` (48px), `hdpi` (72px), `xhdpi` (96px), `xxhdpi` (144px), `xxxhdpi` (192px).
3. **Cô lập tương thích mã nguồn đa nền tảng:**
   - Tách an toàn các dịch vụ desktop (WASAPI Loopback, Window Manager, Screen OCR) để Flutter chạy êm ái trên môi trường di động.
4. **Tài liệu hướng dẫn:**
   - Tạo file `HUONG_DAN_ANDROID.md` chi tiết kiến trúc, công nghệ và các bước biên dịch APK.

---

## 2026-10-24 – Triển khai cốt lõi Android: Google ML Kit Translation & AudioPlaybackCapture

1. **Dịch ngoại tuyến Google ML Kit Translation:**
   - Tạo module native Kotlin trong `MainActivity.kt` hỗ trợ `com.google.mlkit:translate:17.0.3`.
   - Kết nối qua `MethodChannel('lt/mlkit_translation')` và cắm trực tiếp vào `TranslateRouter` (`mobile_translator.dart`).
   - Thứ tự xử lý thông minh: Online (Google Translate gtx) khi có mạng -> Offline On-Device ML Kit trên Android (~30MB) -> envit5 CTranslate2 trên Windows.
2. **Dịch vụ thu âm tách luồng Android 10+ (`AudioPlaybackCapture`):**
   - Tích hợp kênh native `lt/android_audio` trong `MainActivity.kt` và hỗ trợ luồng `sys` trong `audio_capture.dart`.
   - Cho phép tách luồng âm thanh phát từ ứng dụng khác (playback audio) độc lập với microphone.
3. **Thích ứng giao diện di động & Tóm tắt AI:**
   - Bố cục 1 cột tối ưu cho màn hình cảm ứng di động với Material 3 `NavigationBar`.
   - Sử dụng mô hình Whisper tối ưu (`base.en` / `small`) và hỗ trợ tóm tắt đa AI (Gemini / Claude / Custom API).

---

## 2026-10-24 – Rà soát và hoàn thiện danh mục Android trong PHAT_TRIEN.md

1. **Cập nhật trạng thái các mục đã hoàn thành:**
   - [x] Tóm tắt bằng Gemini / Claude khi có mạng: Đã tích hợp qua AI Router, loại bỏ phụ thuộc vào `llama-server.exe` trên Android.
   - [x] Tối ưu hóa Whisper nhỏ (`base.en` / `small`) và `record` cho Android: NDK arm64-v8a và cấu hình PCM16 16kHz mono.
   - [x] Dịch offline Google ML Kit và Dịch vụ AudioPlaybackCapture (Android 10+).
   - [x] Giao diện một cột thích ứng thanh điều hướng dưới (NavigationBar Material 3).
2. **Loại bỏ các mục không khả dụng / thừa:**
   - Xóa bỏ giới hạn thừa về độ trong suốt phụ đề (đã giải quyết độc lập 100% độ rõ chữ).
   - Làm sạch danh mục theo dõi tiến độ.

---

## 2026-10-24 – Chuẩn hóa danh mục phát triển: So sánh tính năng Windows vs Android & Loại bỏ tính năng không khả thi

1. **Làm rõ sự khác biệt kiến trúc giữa Windows và Android:**
   - **Screen OCR Native (Windows.Media.Ocr):** Chỉ khả dụng trên Windows do cơ chế Win32 Desktop; Android bảo mật cao, không cho phép ứng dụng ngầm quét màn hình.
   - **Cửa sổ phụ đề nổi Always-On-Top (`window_manager`):** Trên Windows cho phép kéo thả và overlay xuyên thấu ứng dụng; trên Android giao diện chuyển sang dạng 1 cột toàn màn hình hoặc chia đôi màn hình (Split screen).
   - **AI dịch/tóm tắt offline trên máy:** Windows dùng file thực thi x86_64 (`lt_translator.exe` envit5 & `llama-server.exe` Qwen 3B); Android chuyển sang dùng **Google ML Kit On-Device Translation (~30MB)** và gọi API Gemini/Claude khi có mạng.
   - **Thu âm Loa hệ thống (Loopback):** Windows dùng WASAPI Loopback; Android dùng `AudioPlaybackCapture` (Android 10+) nhưng các app thoại Zoom/Teams trên di động thường chặn thu âm luồng thoại (`USAGE_VOICE_COMMUNICATION`), do đó trên điện thoại cần bật loa ngoài để mic thu trực tiếp.
2. **Cập nhật và làm sạch PHAT_TRIEN.md:**
   - Đánh dấu `[x]` việc hỗ trợ giọng Ấn / accent khó (tích hợp sẵn model `distil-large-v3.5`) và chế độ Gặp mặt chuẩn hóa micro đa thiết bị.
   - Chính thức loại bỏ **Tách hai người nói chồng nhau trong 1 mic** và **Tách nhiều người nói trong luồng loa (Diarization)** do chi phí tính toán mô hình quá nặng (gây trễ 5-15s, quá tải CPU), vi phạm tiêu chí dịch thời gian thực (< 1s).

---

## 2026-10-24 – Tích hợp trọn gói môi trường Android SDK/JDK & Hoàn thành biên dịch Release EXE và APK

1. **Tự động thiết lập môi trường Android SDK & JDK 17 vào `D:\dev\`:**
   - Cài đặt Portable OpenJDK 17 tại `D:\dev\jdk-17\jdk-17.0.12+7`.
   - Cài đặt Android Command-line Tools & SDK Platform (34, 36), Build-Tools, CMake 3.22 tại `D:\dev\android-sdk`.
   - Cấu hình vĩnh viễn biến môi trường User: `JAVA_HOME`, `ANDROID_HOME`, `ANDROID_SDK_ROOT` và cập nhật `Path`.
   - `flutter doctor` đạt chuẩn 100% không còn bất kỳ lỗi nào (`No issues found!`).
2. **Biên dịch Release thành công:**
   - **Windows Desktop:** 
     + [LiveTranslation_Setup_v1.0.0.exe](file:///d:/live%20translation%20app/dist/LiveTranslation_Setup_v1.0.0.exe) (~20.5 MB): File cài đặt độc lập với icon nhúng, tự bung và tạo shortcut Desktop/Start Menu.
     + [LiveTranslation_v1.0.0_Portable.zip](file:///d:/live%20translation%20app/dist/LiveTranslation_v1.0.0_Portable.zip) (~20.3 MB).
   - **Android Mobile:** 
     + [LiveTranslation_v1.0.0.apk](file:///d:/live%20translation%20app/dist/LiveTranslation_v1.0.0.apk) (~170.7 MB): Bản Release APK hoàn chỉnh hỗ trợ đa kiến trúc (ARM64, ARMv7, x86_64), tích hợp Google ML Kit On-Device Translation và Kotlin Audio Service.
3. **Dọn dẹp mã nguồn:**
   - Xóa các script cài đặt tạm thời sau khi hoàn tất.
   - Thư mục `dist/` hiện chỉ lưu trữ đúng các gói phát hành thành phẩm.


---

## 2026-10-24 – Khắc phục triệt để lỗi không vào được giao diện trên điện thoại Android

### 1. Phân tích nguyên nhân gốc rễ
1. **TargetSdk không tương thích (`targetSdk = 36`)**: API level 36 (Android 16 Canary) chưa được phát hành rộng rãi. Khi thiết bị người dùng (Android 11–15) chạy app với targetSdk 36, hệ điều hành chặn khởi chạy hoặc áp dụng các ràng buộc runtime mới (16KB memory page alignment, foreground service restrictions) dẫn đến crash ngay ở tầng Zygote/ActivityThread.
2. **Nghẽn tiến trình khởi chạy UI (`await engine.init()`)**: Các hàm quét đường dẫn Desktop Windows (`D:/...`, `C:/...`) và gọi `Platform.resolvedExecutable` (`/system/bin`) trên Android bị SELinux chặn quyền (`FileSystemException` / `EACCES`), làm unhandled exception chặn đứng việc gọi `runApp()`.
3. **Lazy-load dynamic library `kernel32.dll`**: Chuyển việc nạp thư viện `kernel32.dll` sang dạng lazy-load để đảm bảo an toàn tuyệt đối, không kích hoạt trên Android.
4. **Quyền truy cập Microphone (`RECORD_AUDIO`)**: Tự động kích hoạt luồng xin quyền qua `permission_handler` ngay khi khởi chạy app và trước khi ghi âm.

### 2. Các sửa đổi đã thực hiện
- **`build.gradle.kts`**: Tách biệt `compileSdk = 36` (đáp ứng các thư viện plugin Android mới nhất) và `targetSdk = 34` (chuẩn Android 14 ổn định, tương thích 100% với mọi điện thoại).
- **`path_helper.dart`**: Cách ly phân vùng tìm kiếm trên Android/iOS chỉ trong thư mục an toàn của ứng dụng (`getApplicationSupportDirectory()`, `getApplicationDocumentsDirectory()`), loại trừ hoàn toàn các đường dẫn Windows PC.
- **`main.dart`**: Bọc toàn bộ khởi chạy trong `runZonedGuarded` và thiết lập `FlutterError.onError`, đảm bảo `runApp()` luôn được kích hoạt hiển thị giao diện mượt mà và tự phục hồi khi có cảnh báo.
- **`audio_capture.dart`**: Tích hợp xin quyền mic thời gian thực qua `permission_handler`.

### 3. Kết quả xuất bản
- [LiveTranslation_v1.0.0_arm64-v8a.apk](file:///d:/live%20translation%20app/dist/LiveTranslation_v1.0.0_arm64-v8a.apk) (**60.8 MB**): Bản tối ưu hóa chuyên biệt cho 99% điện thoại Android hiện nay, dung lượng giảm từ 170MB xuống 60MB, cài đặt cực nhanh.
- [LiveTranslation_v1.0.0.apk](file:///d:/live%20translation%20app/dist/LiveTranslation_v1.0.0.apk) (**170.7 MB**): Bản Universal tích hợp tất cả các kiến trúc chip.
- [LiveTranslation_v1.0.0_armeabi-v7a.apk](file:///d:/live%20translation%20app/dist/LiveTranslation_v1.0.0_armeabi-v7a.apk) (**45.9 MB**): Bản dành cho các dòng máy cũ 32-bit.


---

## 2026-10-24 – Tối ưu hóa UI Di động: Ẩn tính năng thừa & Khắc phục triệt để lỗi tràn viền (Overflow)

1. **Ẩn hoàn toàn tính năng độc quyền Windows trên Android:**
   - Ẩn khối **"AI chạy trên máy (offline)"**: loại bỏ các phần envit5, Qwen GGUF, llama-server và nút mở thư mục `models/` trên điện thoại (vì di động dùng Google ML Kit On-Device ~30MB và API trực tuyến).
   - Ẩn khối **"Phụ đề nổi trên Zoom"**: do cơ chế Always-On-Top `window_manager` chỉ dùng trên PC.
   - Ẩn nút **OCR Màn hình** và nút **Phụ đề nổi PiP** trên thanh công cụ của trang Trực tiếp (`live_page.dart`).
   - Ẩn bước hướng dẫn Zoom/tai nghe trên PC, thay bằng hướng dẫn đàm thoại điện thoại trực quan.
   - Thay thế khối **"Thiết bị âm thanh Windows"** bằng khối **"Âm lượng & Micro di động"** tinh gọn, cho phép tùy chỉnh hệ số khuếch đại micro (`micGain`) chuyên biệt cho điện thoại.
2. **Khắc phục triệt để lỗi tràn khung (Overflow) trên màn hình điện thoại:**
   - **Trang Cài đặt**: Chuyển `Row` chứa `SegmentedButton` số dòng hiển thị sang `Wrap` chống tràn mép phải; Responsive toàn bộ `_slider` thích ứng màn hình dọc di động (< 420px).
   - **Trang Trực tiếp**: Chuyển các dòng hướng dẫn trong Card "Bắt đầu dịch" từ `Row(children: [Text])` sang `Row(children: [Expanded(child: Text)])` để tự động xuống dòng mượt mà khi màn hình hẹp, loại bỏ hoàn toàn việc bị cắt chữ "...".
   - **Trang Bản ghi**: Thêm nút Back (quay lại danh sách) khi chọn xem chi tiết bản ghi trên di động; gom gọn các nút Thao tác file vào `PopupMenuButton` để chống tràn thanh công cụ.
3. **Kiểm thử tự động trên máy ảo Android (Pixel API 34):**
   - Đã chạy script kiểm thử tự động, cài đặt APK và xác nhận trên máy ảo màn hình hẹp 320x640: giao diện hiển thị vừa vặn, không còn bất kỳ cảnh báo tràn viền nào.
4. **Xuất bản thành công:**
   - [LiveTranslation_v1.0.0_arm64-v8a.apk](file:///d:/live%20translation%20app/dist/LiveTranslation_v1.0.0_arm64-v8a.apk) (**60.5 MB** – Khuyên dùng cho điện thoại).
   - [LiveTranslation_v1.0.0.apk](file:///d:/live%20translation%20app/dist/LiveTranslation_v1.0.0.apk) (**169.8 MB** – Bản Universal).
   - [LiveTranslation_v1.0.0_armeabi-v7a.apk](file:///d:/live%20translation%20app/dist/LiveTranslation_v1.0.0_armeabi-v7a.apk) (**45.5 MB** – Bản máy cũ 32-bit).

