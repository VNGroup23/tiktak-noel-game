# Hứng quà Noel · Tiktak Co-working Space

Mini-game Giáng sinh 2026 cho tiệc happy hour tại các cơ sở Tiktak. Khách quét mã QR, lái xe trượt tuyết T!KTAK trong 45 giây để hứng logo Tiktak, ngôi sao và hộp quà, né cục than. Mọi người chơi cùng lúc. Bảng xếp hạng chung của cơ sở cập nhật trực tiếp trên điện thoại từng người và trên màn hình chiếu. Hết giờ, BTC đọc tên Top 3 lên nhận quà và đối chiếu với màn hình điện thoại của người thắng.

| Trang | Link |
|---|---|
| Game (khách mở bằng mã QR) | https://vngroup23.github.io/tiktak-noel-game/?cs=TT3&k=MÃ |
| Trang BTC (có mật khẩu) | https://vngroup23.github.io/tiktak-noel-game/admin.html |

## Chạy một buổi tiệc

1. Mở trang BTC, đăng nhập, chọn cơ sở. Tải ảnh QR để in, hoặc bấm **Màn hình chiếu** để chiếu lên TV phần giới thiệu game và mã QR to (không hiện bảng xếp hạng lúc đang chơi).
2. Trước giờ tiệc, nếu cần chơi thử thì bật **Chế độ thử** (một người được chơi nhiều lần). Thử xong bấm **Đợt chơi mới** để bảng về 0 rồi tắt chế độ thử.
3. Đến giờ, bấm **Mở game**. Khách quét QR, nhập tên và số điện thoại rồi chơi. Mỗi số điện thoại và mỗi điện thoại chỉ được chơi 1 lượt.
4. Hết giờ, bấm **Kết thúc game** (bấm 2 lần). Ai đang chơi dở vẫn được tính điểm nếu xong trong 2 phút. Điện thoại của mọi người chuyển sang **Kết quả chung cuộc**, màn hình chiếu hiện bục Top 3.
5. Đọc tên Top 3. Người thắng đưa điện thoại: màn hình hiện tên, 6 số điện thoại, vị trí và chữ "Bạn thuộc Top 3". Trang BTC có số điện thoại đầy đủ và nút tải Excel.

Bằng điểm thì ai chơi xong trước xếp trên, nên Top 3 không bao giờ hoà.

## Cơ chế game

| Vật phẩm | Hiệu ứng |
|---|---|
| Logo Tiktak | +50 điểm |
| Ngôi sao | +30 điểm |
| Hộp quà | +10 điểm |
| Đồng hồ | +5 giây |
| Cục than | −20 điểm, mất combo |

Hứng liên tiếp 5 món thì điểm nhân 2, liên tiếp 10 món thì nhân 3. Để rơi logo, quà, ngôi sao hoặc dính than là mất combo. Game không có phần bốc quà: quà cho Top 3 do từng cơ sở chuẩn bị.

## Cấu trúc

- `index.html`: game (một file, không cần build)
- `admin.html`: trang BTC: mở và kết thúc game, mã QR từng cơ sở, màn hình chiếu, bảng kết quả, cho một khách chơi lại, xuất CSV
- `qr.js`: thư viện tạo mã QR (qrcode-generator, MIT)
- `supabase/schema.sql`: bảng nằm trong schema `hqn`, không lộ ra API. Trang web chỉ gọi được các hàm `public.hqn_*`. Máy chủ kiểm tra mã QR, giới hạn 1 lượt, thời gian chơi và điểm hợp lệ.

Supabase: project riêng `tiktak-noel` (ref `nbzrilbzhwvfkysmsjqb`, Singapore, gói Free) trong tổ chức "VNGroup Minigame", đăng nhập supabase.com bằng "Continue with GitHub" bằng tài khoản GitHub `phamthuylinh2782000-jpg` (tài khoản này cũng là quản trị repo). Project miễn phí tự tạm dừng nếu 7 ngày không có truy cập, nên `.github/workflows/keep-alive.yml` gọi vào game mỗi ngày lúc 8 giờ sáng.

Cài lần đầu hoặc cập nhật hàm: mở SQL Editor của project, dán `supabase/schema.sql` rồi bấm Run (chạy lại vẫn an toàn). Mật khẩu BTC chỉ lưu bản băm: `update hqn.config set admin_key_hash = extensions.crypt('<mật khẩu>', extensions.gen_salt('bf')) where id = 1;`

## Lệnh

```sh
npm install
npm run dev                                   # chạy thử trên máy với Postgres thật (PGlite) trong bộ nhớ, mật khẩu BTC: test
npm run live                                  # chơi thử 1 lượt trên Supabase thật qua API (cơ sở TT3, ~45 giây), rồi xoá lượt đó
```

`npm run dev` mở http://127.0.0.1:5190/?cs=TT3&k=TEST01 (game) và http://127.0.0.1:5190/admin.html (BTC).

`.env.local` (không commit) chứa `HQN_ADMIN_KEY` (mật khẩu trang BTC).

## Đưa lên mạng

GitHub Pages phục vụ thẳng từ nhánh `main` (không có bước build). Mỗi lần `git push` thì khoảng 1 phút sau trang được cập nhật.
