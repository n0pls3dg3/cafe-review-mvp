# MVP phân tích review quán cà phê

Bản test chạy trên Windows PowerShell 5.1 và gọi Groq để dự đoán số sao từ lời bình, tách từng góp ý và đề xuất bộ phận xử lý.

## Chuẩn bị

- Để `test-groq.ps1` và `system-prompt-review.txt` trong cùng thư mục.
- Tạo hoặc lấy API key của bạn tại [Groq Console](https://console.groq.com/keys).
- Mở Windows PowerShell và chuyển vào thư mục chứa hai file. Nếu đang dùng thư mục của bản MVP này, chạy:

```powershell
Set-Location -LiteralPath "C:\Users\kangbao\Documents\Codex\2026-11-05\t-ta\outputs"
```

## Thêm API key

Chạy lệnh sau một lần:

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\test-groq.ps1" -SaveApiKey
```

Khi được hỏi, dán key thật từ Groq rồi nhấn Enter. Chỉ dán chuỗi key, không thêm `Bearer` hoặc dấu ngoặc. PowerShell ẩn ký tự khi nhập. Script lưu key đã mã hóa cho tài khoản Windows hiện tại ở `%LOCALAPPDATA%\CafeReviewMvp\groq-key.dpapi`. Khi đổi key, chạy lại lệnh trên. Nếu đã đặt biến môi trường `GROQ_API_KEY`, script ưu tiên biến đó.

## Chạy phân tích

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File ".\test-groq.ps1"
```

1. Dán lời bình rồi nhấn Enter. Để dùng mẫu, nhấn Enter ngay. Nhập `/trong` để thử review không có lời bình.
2. Script tự lấy key đã lưu. Kết quả JSON hiện ngay trong PowerShell.
3. Với mẫu “Cà phê ngon nhưng chờ 30 phút, toilet bẩn”, kiểm tra có hai góp ý cho **Vận hành** và **Vệ sinh**. `predicted_stars` là số sao AI dự đoán. `needs_review: true` báo quản lý cần xem lại.

Nếu gặp **401**, kiểm tra key Groq rồi lưu lại. Nếu gặp **429**, chờ khoảng một phút rồi thử lại.

## Sửa prompt hoặc bàn giao cho bạn làm web

Sửa quy tắc phân tích trong `system-prompt-review.txt`. Script đọc lại file mỗi lần chạy. Đầu ra có `predicted_stars`, `needs_review` và `issues`. Mỗi góp ý có `quote`, `department` và `action`.

Khi tích hợp vào web, dùng file prompt ở backend và đặt key trong biến môi trường `GROQ_API_KEY` của backend. Khi gửi bản test cho người khác, gửi script, prompt và README. Người nhận dùng key của họ.
