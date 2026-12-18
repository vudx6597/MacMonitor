# BoltScope

[English](../README.md) · [Tiếng Việt](../docs/vi.md) · [简体中文](../docs/zh-Hans.md) · [日本語](../docs/ja.md)

Theo dõi CPU, bộ nhớ và hoạt động ổ đĩa từ thanh menu. Mở bảng điều khiển để xem một ứng dụng cùng các tiến trình phụ đang dùng bao nhiêu tài nguyên.

**[Các bản phát hành trên GitHub](https://github.com/vudx6597/MacMonitor/releases/latest)** · macOS 14+ · Apple silicon & Intel · Liquid Glass (macOS 26+)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="vi-dark.png">
  <img src="vi.png" width="100%" alt="Bảng điều khiển BoltScope với tiến trình minh họa">
</picture>

*Bảng điều khiển BoltScope với tiến trình minh họa*

## Có gì bên trong

- **Tiến trình:** dạng danh sách hoặc dạng cây, có CPU, bộ nhớ, ổ đĩa và mạng theo từng tiến trình và từng nhóm. Cảnh báo tệp chạy chưa ký hoặc tải từ mạng, mục tự khởi động và cổng mở ra mạng. Có thể bật cảnh báo theo ứng dụng để cộng ứng dụng với các tiến trình phụ.
- **Thanh menu:** CPU, bộ nhớ và ổ đĩa theo thời gian thực, nút dọn RAM và lối tắt tới mọi công cụ.
- **Dọn dẹp:** cache, nhật ký, cache trình duyệt và ứng dụng, cache công cụ lập trình, file sót lại của ứng dụng đã gỡ, mục lớn và Thùng rác. Mỗi nhóm là một thẻ, mở ra để chọn từng mục.
- **Dự án:** thư mục build như `node_modules`, `.build` và `DerivedData` trong các thư mục bạn chọn.
- **Gỡ ứng dụng:** gỡ ứng dụng cùng file sót lại. Dữ liệu trong Application Support và Containers chỉ bị gỡ khi bạn chọn.
- **Tối ưu:** làm mới Quick Look, DNS, Launch Services và các bộ nhớ đệm khác của macOS, có kết quả riêng cho từng tác vụ.
- **Phân tích:** xem thư mục nào chiếm nhiều dung lượng nhất và chuyển mục bạn chọn vào Thùng rác.
- **Bộ nhớ:** thoát các ứng dụng bạn chọn và xoá bộ nhớ đệm ổ đĩa trong RAM.

## Trước khi dọn

- Từng tệp được kiểm tra lại ngay trước khi xoá: đúng tệp đã quét, đúng thư mục, và không có ứng dụng nào đang dùng. Tệp đã thay đổi từ lúc quét sẽ được bỏ qua và ghi rõ lý do.
- Mục lớn (bản sao lưu, Xcode Archives, Simulator, dữ liệu model và công cụ) không bao giờ được chọn sẵn.
- File sót lại của ứng dụng đã gỡ và tệp cài đặt hỏng được chuyển vào Thùng rác để có thể khôi phục.
- Màn hình kết quả ghi riêng dung lượng đã xoá, dung lượng đã chuyển vào Thùng rác và thay đổi dung lượng trống.
- Tác vụ cần quyền quản trị sẽ hỏi mật khẩu qua macOS. Trong công cụ Bộ nhớ, bạn có thể thêm một quy tắc chỉ cho tài khoản của mình chạy `/usr/sbin/purge` không cần mật khẩu (`/etc/sudoers.d/macmonitor-purge`) và gỡ quy tắc đó bất cứ lúc nào.

## Mức dùng tài nguyên

Đo trên MacBook Pro M1, RAM 8 GB: khoảng 0,7 % một lõi khi mở bảng điều khiển, khoảng 0,6 % khi ẩn, khoảng 40 MiB bộ nhớ và 3 MB trên ổ đĩa. BoltScope lấy mẫu mỗi 5 giây khi cửa sổ đang hiển thị và mỗi 15 giây khi không. Ứng dụng đọc tiến trình và cổng mạng trực tiếp từ macOS thay vì chạy `ps` và `lsof` mỗi lần.

```sh
swift Tools/bench.swift cpu "$PWD/BoltScope.app" --runs 3 --minutes 5   # CPU, bộ nhớ, số lần đánh thức
swift Tools/bench.swift soak "$PWD/BoltScope.app" --hours 8 --out soak.csv
swift run -c release Bench cancel --files 300000                        # độ trễ khi huỷ quét
```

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

`.build/releases/2.1.1/` · `BoltScope-2.1.1-universal.dmg` · `BoltScope-2.1.1-universal.zip` · `SHA256SUMS.txt`

## Giấy phép

BoltScope là phần mềm tự do theo [Giấy phép Công cộng GNU phiên bản 3.0](../LICENSE). Bạn được dùng, tìm hiểu, sửa đổi và chia sẻ. Nếu phát hành bản đã sửa đổi, bạn phải công bố mã nguồn theo cùng giấy phép.

Các nhóm dọn ổ đĩa được phỏng theo [Mole](https://github.com/tw93/mole) của tw93, cũng theo giấy phép GPL-3.0.
