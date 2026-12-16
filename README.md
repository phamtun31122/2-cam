# DualCam (iOS 16+ / iPhone 14 Pro Max)

App chụp ảnh 2 camera trước & sau cùng lúc vào 1 tấm ảnh bằng `AVCaptureMultiCamSession`.

## Tính năng
- **Chụp đồng thời 2 camera** (trước + sau) vào **1 ảnh duy nhất** và tự lưu vào Thư viện Ảnh.
- **2 chế độ layout:**
  - **PiP (Kiểu Dual Capture / BeReal):** Ảnh chính toàn khung + ô nhỏ bo góc (kéo thả tự do vào 4 góc màn hình, chạm để đảo cam).
  - **50/50:** Chia đôi màn hình trên / dưới.
- Nút **Flash**, nút **Đảo cam**, nút **Lưu thêm ảnh gốc** (tùy chọn), xem lại & chia sẻ ảnh vừa chụp.

## Cách build file `.ipa` miễn phí trên Windows (GitHub Actions)
1. Tạo 1 repo mới trên GitHub và push toàn bộ thư mục `DualCam` này lên nhánh `main`.
2. Vào tab **Actions** trên GitHub -> chọn workflow **Build Unsigned IPA** (nó tự chạy khi push, hoặc bấm **Run workflow**).
3. Chờ ~2–3 phút build xong, tải file **`DualCam-ipa`** (bên trong có `DualCam.ipa`) ở mục **Artifacts**.

## Cách cài lên iPhone 14 Pro Max (Free 0đ)
- **Cách 1 (SideStore - khuyên dùng):** Cài SideStore lần đầu từ Windows, sau đó cài `DualCam.ipa` trực tiếp trên iPhone. Cứ 5–6 ngày mở SideStore trên iPhone bấm Refresh qua Wi-Fi là gia hạn tiếp, không cần PC.
- **Cách 2 (Sideloadly):** Mở Sideloadly trên Windows, cắm cáp iPhone 14 Pro Max, kéo `DualCam.ipa` vào, nhập Apple ID thường rồi bấm **Start**.
- Sau khi cài xong, trên iPhone vào **Cài đặt > Cài đặt chung > Quản lý VPN & Thiết bị** -> bấm **Tin cậy (Trust)** Apple ID của bạn là mở app dùng bình thường.
