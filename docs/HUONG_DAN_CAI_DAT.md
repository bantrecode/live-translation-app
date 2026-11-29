# Hướng dẫn cài đặt – Live Translation (Windows)

## Yêu cầu máy

| | Tối thiểu | Khuyến nghị |
|---|---|---|
| Hệ điều hành | Windows 10 64-bit | Windows 11 |
| RAM | 8 GB | 16 GB |
| Ổ đĩa trống | 2 GB | 4 GB |
| Mạng | Cần, để dịch và tải mô hình lần đầu | |
| Tai nghe | Nên có | |

Không cần card đồ hoạ. Nhận diện chạy bằng CPU.

---

## Bản cài đầy đủ (kèm mô hình, chạy được khi không có mạng)

Thư mục `dist\LiveTranslation` (khoảng 4,6 GB) gồm app và thư mục `models` bên cạnh `live_translation.exe`:
`envit5` + `translator` (dịch offline), `llama` + `llm` (AI tóm tắt trên máy), `whisper-*` (nhận diện giọng nói).
Chép **nguyên thư mục** sang máy cần dùng rồi chạy `live_translation.exe`, không cần cài gì, không cần tải thêm.

- App **ưu tiên trực tuyến** (Google dịch, Gemini) cho chính xác. Mất mạng hoặc Gemini hết lượt thì tự chuyển sang mô hình trên máy.
- **Cài đặt, mục AI chạy trên máy (offline)** cho biết mô hình nào đã sẵn sàng và có công tắc **Chế độ offline** (chỉ dùng mô hình trên máy, không gửi văn bản đi đâu).
- Tạo lại bản này: `python tools/prepare_models.py` rồi `./tools/package_windows.ps1` (xem `PHAT_TRIEN.md`).

## Cách 1 – Chỉ dùng app (không cần cài gì khác)

1. Chép **nguyên thư mục** `lt_app\build\windows\x64\runner\Release` sang máy cần dùng (khoảng 50 MB). Đổi tên thư mục tuỳ ý, ví dụ `LiveTranslation`. Không chép riêng file exe vì nó cần các file DLL và thư mục `data` bên cạnh.
2. Bấm đúp `live_translation.exe`.
3. Nếu Windows SmartScreen báo "không nhận ra ứng dụng": **More info → Run anyway** (vì app chưa được ký số).
4. Vào tab **Trực tiếp**, bấm **Bắt đầu**. Lần đầu app tải mô hình nhận diện (`small.en` ~640 MB), thanh trạng thái hiện phần trăm. Các lần sau mở trong vài giây.
5. Không cần file cấu hình nào. Mọi thiết lập nằm trong tab **Cài đặt**.

Mô hình đã tải nằm ở `C:\Users\<tên bạn>\AppData\Roaming\com.example\live_translation\models`. Bản ghi nằm ở `Documents\LiveTranslation`.

---

## Cấp quyền micro (chỉ cần cho chế độ Họp)

**Settings → Privacy & security → Microphone**, bật *Microphone access* và *Let desktop apps access your microphone*.
Chế độ Học chỉ nghe âm thanh hệ thống nên không cần micro.

---

## Chọn mô hình cho giọng khó nghe

Tab **Cài đặt → Nhận diện tiếng Anh**:
- **Nhanh** (`base.en`): máy yếu, tiếng Anh rõ.
- **Cân bằng** (`small.en`).
- **Chính xác nhất** (`distil-large-v3.5`, mặc định): giọng Ấn Độ hoặc khó nghe. Chậm hơn một chút.

Sau khi đổi, mô hình mới được tải ở lần bấm Bắt đầu kế tiếp. Thanh dưới màn hình hiển thị "Nhận diện ~X giây/câu": nếu số này vượt khoảng 4 giây thì bản dịch sẽ bị trễ, hãy chọn mô hình nhẹ hơn.

## Tóm tắt bằng AI (tuỳ chọn)

Thứ tự: Gemini, Claude, rồi AI chạy trên máy (nếu có). Mỗi bản tóm tắt ghi rõ do AI nào tạo. AI trên máy chậm hơn và kém chính xác hơn Gemini, chỉ là dự phòng.

Cần một API key trong **Cài đặt**. Gemini có gói miễn phí. Key này dùng để tóm tắt và để tự tinh chỉnh bản dịch ở nền (sửa lỗi nhận diện giọng khó, viết bản dịch rõ nghĩa hơn; câu đã sửa có biểu tượng ✨). Gemini chậm (10–30 giây) nên không dùng cho dịch trực tiếp. Lấy key:
1. Vào https://aistudio.google.com/apikey, đăng nhập Google, bấm **Create API key**.
2. Dán key vào ô **Gemini API key**.
3. Ở tab **Bản ghi**, chọn một bản ghi và bấm **Tóm tắt bằng AI**.

---

## Ba chế độ

| Chế độ | Dùng khi | Nghe gì |
|---|---|---|
| **Học** | xem bài giảng, video, nghe Zoom/Teams | chỉ âm thanh phát ra từ máy |
| **Họp online** | họp Zoom/Teams và bạn cũng nói | âm thanh máy + micro của bạn (nên đeo tai nghe) |
| **Gặp mặt** | nói chuyện trực tiếp với người nước ngoài, **đặt laptop giữa hai người** | chỉ micro, tự nhận ra tiếng Anh (người đối diện) và tiếng Việt (bạn) |

**Gặp mặt:** đặt laptop giữa hai người, cách mỗi người khoảng 0,5–1 m, nơi yên tĩnh, nói lần lượt. Bản dịch của người đối diện hiện bằng tiếng Việt, lời của bạn hiện kèm bản dịch tiếng Anh.

### Micro nhỏ hoặc không có tín hiệu
1. Vào **Cài đặt, mục Thiết bị âm thanh, bấm "Kiểm tra micro"** rồi nói liên tục: app nghe lần lượt từng micro 3 giây và cho biết micro nào có tín hiệu ("Không có tín hiệu" / "Rất nhỏ" / "Tốt"). Bấm "Dùng micro này" để chọn.
2. Nếu đều rất nhỏ: tăng âm lượng micro trong Windows (**Cài đặt, Hệ thống, Âm thanh, Đầu vào**), đưa máy lại gần người nói, hoặc đổi sang micro khác (một số camera hội nghị tự lọc tiếng và khử tiếng vọng nên thu nhỏ).
3. Cài đặt, **Độ nhạy micro**: kéo sang trái nếu bỏ sót lời nói nhỏ, sang phải nếu nhiễu nền tạo chữ vô nghĩa. App còn tự khuếch đại tiếng nhỏ và tự nâng ngưỡng theo độ ồn của phòng.
4. Lưu ý khi thử: phát giọng qua loa máy tính **không** phải phép thử đúng cho micro, vì nhiều micro tự khử tiếng loa của chính máy.

## Dùng khi học Zoom

1. Đeo tai nghe. Nếu là tai nghe Bluetooth, đặt nó làm thiết bị phát mặc định của Windows **trước khi** mở app.
2. Chọn chế độ **Học** (chỉ nghe, tắt mic).
3. Bấm **Bắt đầu**, rồi bấm biểu tượng cửa sổ nhỏ để bật **phụ đề nổi**. Kéo thanh đen xuống dưới cửa sổ Zoom.
4. Hết buổi, bấm **Dừng & lưu**. Xem lại và tóm tắt ở tab **Bản ghi**.

---

## Cách 2 – Tự build từ mã nguồn

Cần cho người muốn sửa mã.
1. Cài **Flutter SDK** (giải nén vào `D:\dev\flutter` và thêm `bin` vào PATH).
2. Cài **Visual Studio Build Tools 2022** với workload *Desktop development with C++*.
3. Bật **Developer Mode** trong Windows (Settings → For developers).
4. Chạy:
   ```
   cd lt_app
   flutter pub get
   flutter build windows --release
   ```
   Kết quả ở `build\windows\x64\runner\Release`. Chạy thử khi phát triển: `flutter run -d windows`.

---

## Xử lý sự cố

| Triệu chứng | Cách xử lý |
|---|---|
| Kẹt ở "Đang tải mô hình" | Kiểm tra mạng; thử mô hình nhỏ hơn (`base.en`) |
| Báo lỗi có mã `0x8…` khi thu âm hệ thống | Đặt lại thiết bị phát mặc định của Windows, thử lại; gửi lại dòng lỗi |
| Không có chữ nào hiện ra | Tăng âm lượng phát; kéo **độ nhạy** sang trái |
| Hiện chữ vô nghĩa khi im lặng | Kéo **độ nhạy** sang phải |
| Bản dịch trễ | Chọn mô hình nhẹ hơn; xem số "giây/câu" ở thanh dưới |
| Chế độ Họp không thu tiếng bạn | Cấp quyền micro (xem trên); tắt app khác đang chiếm mic |
| "(lỗi dịch)" | Mất mạng hoặc Google tạm giới hạn; chờ một lúc |
| Nút Tóm tắt báo thiếu key | Điền Gemini API key trong Cài đặt |
| Mở app không thấy gì | Thiếu DLL hoặc thư mục `data` cạnh exe; chép lại nguyên thư mục |

## Gỡ cài đặt

Xoá thư mục ứng dụng. Muốn lấy lại dung lượng, xoá thêm thư mục `models` (đường dẫn ở trên). Bản ghi trong `Documents\LiveTranslation` không bị xoá tự động.

## Bản Android

Chưa có. Mã dùng chung đã sẵn sàng, còn thiếu phần thu âm thanh hệ thống trên Android (xem `PHAT_TRIEN.md`, mục 6).
