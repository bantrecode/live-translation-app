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
- **Cân bằng** (`small.en`): mặc định.
- **Chính xác nhất** (`distil-large-v3.5`): giọng Ấn Độ hoặc khó nghe. Chậm hơn, cần máy mạnh.

Sau khi đổi, mô hình mới được tải ở lần bấm Bắt đầu kế tiếp. Thanh dưới màn hình hiển thị "Nhận diện ~X giây/câu": nếu số này vượt khoảng 4 giây thì bản dịch sẽ bị trễ, hãy chọn mô hình nhẹ hơn.

## Tóm tắt bằng AI (tuỳ chọn)

Cần một API key trong **Cài đặt**. Gemini có gói miễn phí:
1. Vào https://aistudio.google.com/apikey, đăng nhập Google, bấm **Create API key**.
2. Dán key vào ô **Gemini API key**.
3. Ở tab **Bản ghi**, chọn một bản ghi và bấm **Tóm tắt bằng AI**.

---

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
