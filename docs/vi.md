# BoltScope

[English](../README.md) · [Tiếng Việt](../docs/vi.md) · [简体中文](../docs/zh-Hans.md) · [日本語](../docs/ja.md)

Theo dõi CPU, bộ nhớ và hoạt động ổ đĩa từ thanh menu. Mở bảng điều khiển để xem một ứng dụng cùng các tiến trình phụ đang dùng bao nhiêu tài nguyên.

**[Các bản phát hành trên GitHub](https://github.com/vudx6597/MacMonitor/releases/latest)** · macOS 14+ · Apple silicon & Intel · Liquid Glass (macOS 26+)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="vi-dark.png">
  <img src="vi.png" width="100%" alt="Bảng điều khiển BoltScope với tiến trình minh họa">
</picture>

*Bảng điều khiển BoltScope với tiến trình minh họa*

Xem [đề xuất tối ưu lõi BoltScope cho Mac 8 GB](DE-XUAT-CAI-TIEN.md) để biết số đo CPU, RAM và các tiêu chí kiểm thử dự kiến.

## Cài đặt và sử dụng

1. Mở DMG hoặc giải nén ZIP rồi kéo BoltScope.app vào Applications. Ứng dụng được ký ad hoc và chưa được Apple công chứng. Nếu macOS chặn, bạn có thể tự build theo hướng dẫn bên dưới. Bản cũ có tên `MacMonitor.app`.
2. Chọn **Dạng cây** để xem tổng tài nguyên của từng nhóm. Dòng cha đã bao gồm các tiến trình con nên không cần cộng lại.
3. Chọn một tiến trình để xem chữ ký, hoạt động mạng và mục tự khởi động. Đọc lý do cảnh báo trước khi dừng tiến trình. Chỉ dựa vào cảnh báo thì chưa thể kết luận đó là mã độc.
4. Xuất dữ liệu ra CSV hoặc JSON. Kiểm tra đường dẫn và tên tiến trình trước khi chia sẻ.

## Build từ mã nguồn

```sh
git clone https://github.com/vudx6597/MacMonitor.git
cd MacMonitor
./test.sh
./build.sh
open BoltScope.app
```

Dùng Xcode 26 trở lên với SDK macOS 26. Để tạo DMG và ZIP cho cả hai kiến trúc kèm mã SHA-256 từ commit hiện tại, hãy commit các thay đổi rồi chạy `./Tools/package.sh`

`.build/releases/2.0/` · `BoltScope-2.0-universal.dmg` · `BoltScope-2.0-universal.zip` · `SHA256SUMS.txt`

## Giấy phép

BoltScope là phần mềm tự do theo [Giấy phép Công cộng GNU phiên bản 3.0](../LICENSE). Bạn được dùng, tìm hiểu, sửa đổi và chia sẻ. Nếu phát hành bản đã sửa đổi, bạn phải công bố mã nguồn theo cùng giấy phép.

Các nhóm dọn ổ đĩa được phỏng theo [Mole](https://github.com/tw93/mole) của tw93, cũng theo giấy phép GPL-3.0.
