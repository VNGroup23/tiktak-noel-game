# Hứng quà Noel · Tiktak Co-working Space

Bản demo mini-game Giáng sinh 2026 cho chuỗi Tiktak Co-working Space. Khách lái xe trượt tuyết T!KTAK trong 45 giây, hứng logo Tiktak, ngôi sao, hộp quà và né cục than. Chơi xong thấy ngay mình đứng thứ mấy tại cơ sở và trong toàn chuỗi.

> **Mỗi khách chỉ chơi 1 lượt.** Để nội bộ thử game không giới hạn, thêm `?test=1` vào link.

## Chạy thử

Không cần build: mở trực tiếp `index.html` trên trình duyệt, hoặc chạy:

```bash
python3 -m http.server 8765
# rồi mở http://127.0.0.1:8765
```

Game tối ưu cho điện thoại (dọc). Trên máy tính dùng chuột hoặc phím ← → / A D, phím P để tạm dừng. Thêm `?cs=TT3` vào link để chọn sẵn cơ sở (TT1, TT2, TT3, TT5, TT8), dùng cho mã QR đặt tại từng cơ sở.

## Cơ chế

| Vật phẩm | Hiệu ứng |
|---|---|
| Logo Tiktak | +50 điểm |
| Hộp quà | +10 điểm |
| Ngôi sao | +30 điểm |
| Đồng hồ | +5 giây |
| Cục than | −20 điểm, mất combo |

Hứng liên tiếp 5 món thì điểm nhân 2, liên tiếp 10 món thì nhân 3. Để rơi logo, quà, ngôi sao hoặc dính than là mất combo.

**Lượt chơi và xếp hạng:** mỗi khách (mỗi số điện thoại, mỗi máy) chơi 1 lượt. Bấm "Bắt đầu" là đã dùng lượt. Màn kết quả hiện vị trí của khách tại cơ sở và toàn chuỗi. Game không có phần bốc quà: quà cho người chơi do từng cơ sở thông báo riêng.

## Lưu ý về bản demo

- Dữ liệu (lượt chơi, bảng xếp hạng) chỉ lưu trên trình duyệt đang mở (localStorage). Bảng xếp hạng có tên người chơi mẫu, nên vị trí trong demo chỉ để minh hoạ.
- Trang lễ tân dùng PIN demo `2412`, có nút cho máy đang mở chơi lại 1 lượt.
- Bản chạy thật cần máy chủ để xếp hạng chung giữa mọi người chơi, chặn mỗi số điện thoại chơi quá 1 lượt và chống gian lận điểm.
