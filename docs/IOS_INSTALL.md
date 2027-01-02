# iPhone（iOS）免费自签安装与使用指南

无需购买付费苹果开发者账号（\$99/年），只要有一台 Mac 和普通免费 Apple ID，即可将 JMusic 安装到自己的 iPhone 上使用。

---

## 一、前置检查

1. 确认本机已安装 Rust iOS 编译目标（已安装可跳过）：
   ```bash
   rustup target add aarch64-apple-ios aarch64-apple-ios-sim
   ```
2. 首次安装前同步 CocoaPods 依赖：
   ```bash
   flutter pub get
   cd ios && pod install && cd ..
   ```
   > 若首次执行 `flutter run` / `flutter build ios` 下载 iOS 引擎产物时遇到 `storage.googleapis.com` 连接失败，可先开启代理或在终端配置镜像环境变量后重试：
   > ```bash
   > export FLUTTER_STORAGE_BASE_URL=https://storage.flutter-io.cn
   > export PUB_HOSTED_URL=https://pub.flutter-io.cn
   > ```

---

## 二、使用免费 Apple ID 通过 Xcode 安装到 iPhone

1. 在 Mac 上打开 **Xcode** → `Settings` → `Accounts`，登录你自己的普通免费 Apple ID。
2. 用 Xcode 打开 [ios/Runner.xcworkspace](../ios/Runner.xcworkspace)（注意打开 `.xcworkspace` 而不是 `.xcodeproj`）。
3. 在左侧项目树选中 `Runner` → `TARGETS` → `Runner` → `Signing & Capabilities`：
   - 勾选 **Automatically manage signing**；
   - **Team** 选择你的 `Personal Team`；
   - **Bundle Identifier** 改为全球唯一的标识（例如 `com.yourname.jmusic`）。
4. 在 iPhone 上开启开发者模式与信任：
   - 用数据线将 iPhone 连接 Mac，并在手机上点击「信任此电脑」；
   - iPhone 前往「设置 → 隐私与安全性 → 开发者模式」并开启（按提示重启一次）。
5. 在项目根目录执行（或在 Xcode 左上角选择你的 iPhone 后点击运行按钮）：
   ```bash
   flutter run --release
   ```
6. 首次打开 App 若提示「不受信任的开发者」，前往 iPhone「设置 → 通用 → VPN 与设备管理」信任自己的 Apple ID 证书即可。

> **免费个人签名的官方限制**：
> - 签名有效期为 **7 天**，到期后重新连 Mac 运行一次即可续签（曲库和听歌数据不会丢失）；
> - 同一台 iPhone 最多同时安装 3 个免费自签应用；
> - 若不想每周插线，也可配合 **SideStore** 在手机上通过 Wi-Fi 自动续签。

### 导出未签名 `.ipa` 安装包（用于 SideStore / AltStore / TrollStore）

- **方式 A（直接下载 GitHub Release）**：推送日期标签（如 `20270102`）或在 GitHub Actions 手动运行 `多端自动构建与发布 Release` 工作流，直接下载产物 `JMusic-*-ios-unsigned.ipa`。
- **方式 B（Mac 本地一键打包）**：
  ```bash
  ./scripts/build_ios_ipa.sh
  ```
  产物将输出到 `build/ios/ipa/JMusic-<日期>-ios-unsigned.ipa`。

---

## 三、在 iPhone 上导入与播放音乐

项目已开启 `UIFileSharingEnabled`（文件共享）与 `UIBackgroundModes: audio`（锁屏/后台播放）、`AVAudioSession(.playback)`（静音键正常出声、拔耳机自动暂停、来电中断自动恢复）。导入音乐有三种方式：

1. **App 内多选导入**：点击首页右上角文件夹按钮 → 选择「从『文件』App 选择音频导入」，支持多选 MP3 / FLAC / WAV / M4A / OGG，自动复制到 JMusic 沙盒目录并入库。
2. **文件 App / Mac 访达拖入**：
   - 在 iPhone 系统「文件」App 中进入「我的 iPhone → JMusic」，粘贴任意音频或专辑文件夹；
   - 或连上 Mac 在访达的 iPhone「文件」标签页直接拖入 JMusic；
   - 然后在 JMusic 内点击右上角文件夹按钮 →「扫描『我的 iPhone → JMusic』文件夹」即可入库。
3. **WebDAV 云端播放**：直接在应用内添加坚果云 / Nextcloud / 局域网 NAS 的 WebDAV 源（已配置局域网权限与本地 HTTP 放行），无需占用手机本地空间。
