# 🎵 JMusic

一个使用 Flutter + Rust 构建的跨平台本地音乐播放器，支持在线歌词和专辑封面获取。

## ✨ 功能特性

- 🎶 **本地音乐播放** — 支持 MP3 / FLAC / WAV / OGG 等主流格式
- 📂 **目录扫描** — 选择音乐目录自动扫描并建立歌曲库
- ☁️ **WebDAV 音乐源** — 添加 WebDAV 地址（坚果云/Nextcloud/NAS/自建 `video-server` 等）直接播放云端音乐，支持连接后浏览并手动勾选指定文件夹（含逐级子目录与面包屑导航），自动本地缓存
- 🕒 **创建时间倒序曲库** — 歌曲列表自动按音乐文件创建时间降序排列（最近创建的排在最前；不支持创建时间的系统自动回退修改时间），本地与 WebDAV 云端曲目统一排序
- 🔍 **元数据与歌词** — 自动解析音频文件源内嵌的高清专辑封面与 LRC 歌词，支持手动编辑并写入源文件
- 📝 **歌词同步与卡拉OK逐字渐变** — 实时解析与展示 LRC 歌词；检测到逐字时间戳（Enhanced LRC / YRC）时自动启用丝滑卡拉OK逐字平滑颜色渐变（基于 ShaderMask 局部染色），无逐字数据时优雅降级为整行高亮变色
- 🖼️ **专辑封面** — 本地解析与持久化缓存嵌入封面
- 🔁 **播放模式** — 顺序播放 / 单曲循环 / 随机播放
- ⏩ **变速播放（变速不变调）** — 0.5x~2.0x 播放速度调节，桌面端基于纯 Rust WSOLA 算法、Android 端基于 `PlaybackParams(pitch = 1.0)` 实现纯变速不改变声音音调，1.0x 原速零损耗直通，进度与歌词同步跟随；预设按钮 + 滑块精细控制
- 📱 **全平台响应式布局 & iOS 真机适配** — 内置多断点响应式体系（桌面宽窗 / 平板窄窗 / 手机竖屏自适应）：桌面端保留双栏空间播放页与一体化顶栏，移动端自动切换为底部导航栏、两行无重叠搜索顶栏、手机紧凑歌单行、「封面/黑胶 ↔ 沉浸逐字歌词」双页滑动播放舞台、全安全区避让与自适应弹窗；支持 iOS 后台锁屏播放（`AVAudioSession` + 拔耳机/来电中断处理）与文件共享导歌，详见 [iOS 安装指南](docs/IOS_INSTALL.md)
- 🚀 **GitHub Actions 四端自动构建与发版** — 推送日期标签（如 `20270102` / `20270102-2`）或在 Actions 手动触发，自动并行构建并发布 macOS (`.dmg`)、Windows (`.zip`)、Android (`.apk`) 与 iOS 未签名包 (`.ipa`) 至 GitHub Release（工作流配置见 [.github/workflows/release.yml](.github/workflows/release.yml)）
- 😴 **睡前定时** — 10~90 分钟定时停止，支持渐弱音量（最后 N 秒线性降低），可延时
- 🖥️ **先锋左右双栏空间播放页 & 纯享全屏歌词** — 播放页采用现代桌面端左右双栏空间构图：左侧为「3D 视差专辑封面/黑胶舞台 + 融合频谱声学控制舱」，右侧为「杂志风先锋歌曲抬头（含 Hi-Res/无损格式徽章、逐字流光标识）+ 完整滚动逐字歌词流」；歌词采用纯净无框无背景设计与清晰大字号排版，非当前行不加高斯模糊，仅随距离阶梯降低透明度呈现空间层次感，上下边缘羽化消融，悬停显示时间胶囊并点击任意行直接跳转播放；支持页内一键（或快捷键 `L`）平滑收起左侧封面进入「纯享全屏歌词模式」并浮现底部磨砂控制胶囊，支持 `A` 键切换居左/居中/居右对齐；同时内置**智能净空模式**，在双栏播放页与纯享歌词界面下鼠标静止 3 秒或移出窗口后自动平滑隐藏全部操作按钮与控制栏，鼠标移入或移动时立即恢复显示。
- 🎤 **桌面悬浮歌词**（Windows）— 透明置顶窗口实时显示当前歌词+下一行，支持拖拽定位、字号调节、鼠标穿透锁定
- 🍎 **菜单栏歌词**（macOS）— 系统状态栏实时显示当前歌词，可通过状态栏菜单完成播放/暂停、上一首、下一首、显示主窗口、关闭等操作；关闭主窗口仅隐藏，应用继续在后台运行
- 📊 **音频可视化频谱** — 实时 FFT 频谱分析（Rust 端 2048 点 realfft，Android 端 Visualizer，均处理为 64 对数分箱），柱状频谱与进度条融为一体，使用非对称 IIR 时域平滑滤波实现 60 FPS 平滑动画
- 🎨 **动态主题色** — 自动从专辑封面提取主色调，整个 UI 配色（按钮、进度条、频谱、渐变背景）跟随当前歌曲动态切换，Material You 风格
- 🎭 **3D 视差封面与低频呼吸光晕** — 专辑封面支持鼠标悬停 3D 空间透视倾斜（Parallax Tilt）与动态高光反射，播放时自动放大浮起并伴随随音频低频能量律动的彩色弥散光晕（Audio-Reactive Ambient Glow）；支持流光模糊 / 拟真黑胶旋转+粒子 / 深邃极简三种视觉风格一键切换。
- 🃏 **歌词卡片分享** — 全屏歌词页长按任意歌词行，生成精美分享卡片（封面模糊背景 + 歌词 + 歌曲信息 + 官网二维码），可导出为高清 PNG 图片
- 📡 **Web 遥控** — 局域网内手机浏览器扫码控制播放（HTTP + WebSocket，端口 9621），支持播放/暂停、切歌、音量、进度拖拽、播放列表选曲
- 🔁 **A-B 复读循环** — 选段循环播放，适合扒谱/学语言；点击设 A/B 点，进度条高亮区间，到达 B 点自动跳回 A 点，长按清除
- ✏️ **歌词编辑器（支持卡拉OK逐字打轴）** — 手动调时间轴的 LRC 编辑器；支持边播放边逐行打轴、按空格键逐字推进打轴（Tap-to-sync）、集成人耳生理反应延迟自动补偿（默认提前 150ms 记录）、支持在打轴弹窗中一键「保存并继续下一行歌词」无缝连续打轴与起播试听、整行/全局时间轴一键整体平移、单字时间微调、导入纯文本/LRC、一键复制全部带时间戳歌词到剪贴板、自动导出为兼容性极佳的 Enhanced LRC 并直接内嵌写入源音频文件
- 📊 **听歌报告** — Spotify Wrapped 风格的听歌统计报告，5 页卡片翻页展示（总览/最爱歌曲/TOP5/歌手排行/总结），支持导出高清 PNG 图片分享
- 📺 **DLNA 投放** — SSDP 自动发现局域网智能音箱/电视，UPnP 推流播放，支持播放控制、进度同步、音量调节
- 📅 **听歌打卡日历** — GitHub 贡献图风格热力图，记录每日听歌时长，显示连续打卡天数和最近 7 天详情
- 🏷️ **自定义标签** — 给歌曲打标签（"开车"、"工作"、"清晨"等），搜索框下方横向 Chips 快速多标签筛选，筛选结果自动同步播放列表
- 🔄 **音频格式转换** — 支持右键本地/云端 WebDAV 歌曲，一键转码并导出为 MP3 / FLAC / WAV 格式；配备精美的主题配色彩卡单选、下载与转码状态加载提示，转码过程在 Rust 端通过纯 Rust 依赖的独立线程在后台执行，不卡顿 UI，成功后支持在系统文件管理器中一键高亮定位。
- 🗑️ **本地文件物理删除** — 歌曲列表右键菜单支持一键从本地硬盘物理删除源文件；配备防误触的危险操作二次确认弹窗，清晰提示目标文件绝对物理路径及不可逆风险；删除操作由 Rust 底层原子执行，并自动从持久化音乐库（library.json）、当前播放队列与列表中完全剔除；若正处于播放状态则优雅切歌或停止播放，避免文件占用或状态异常。
- 💿 **专辑与艺术家视图** — 高性能的封面网格展现与歌手分组浏览。基于本地提取并持久化缓存音频嵌入封面，对大图进行降采样解码限制，零卡顿加载；歌手头像采用拼贴画及生成式哈希渐变色文字头像，完美实现 100% 离线覆盖与现代化高档美感；采用自适应网格比例与紧凑排版，彻底避免不同窗口宽度下的文字溢出。
- 💡 **播放防熄屏** — 在音乐播放状态下处于全屏播放页或全屏歌词页时，自动保持屏幕常亮不熄屏；暂停或离开对应页面后自动恢复系统默认熄屏休眠策略。
- 🖥️ **先锋杂志风响应式歌曲表格（桌面端自适应）** — 与双栏播放页统一深邃空间光影与毛玻璃视觉语言。窗口宽度 ≥ 720px 时启用宽屏桌面表格模式，标题、歌手、专辑分列排布，移除陈旧虚线下划线并采用细腻悬停提亮；序号、文件大小与时长采用等宽字体（Monospace）对齐，无损音频（FLAC/WAV/APE）配备琥珀金规格徽章，当前播放行与悬停行呈现微光毛玻璃边框与快捷操作组。
- 🪟 **沉浸式毛玻璃一体化桌面顶栏与全页面安全区适配** — 移除系统原生灰色标题栏，内容直通窗口顶部。原生红黄绿交通灯自然内嵌并完美避让；顶栏的视图分段切换器、居中搜索框、曲目计数胶囊与功能按钮均采用与播放页一致的微光毛玻璃胶囊/圆钮设计；全屏播放页、歌词编辑器、听歌统计等全部页面深度适配 macOS 交通灯安全区。
- 🧊 **悬浮声学玻璃迷你播放舱** — 列表页底部的 [`MiniPlayer`](file:///Users/jiang/Documents/coding/jmusic/lib/widgets/mini_player.dart) 采用与播放页同源的深邃磨砂玻璃卡片设计，集成流光顶部进度线、带呼吸阴影的圆角封面、HI-RES 无损琥珀金徽章、实时等宽时间刻度胶囊、上一首/下一首以及发光主色圆形播放键。


## 📸 应用截图

> 截图存放于项目根目录的 `screenshots/` 文件夹下。如需更新，替换对应文件即可。

### 主界面

|              主页 / 歌曲库              |             播放页 / 歌词              |
| :-------------------------------------: | :------------------------------------: |
| ![主页](screenshots/home.png) | ![播放页](screenshots/player.png) |

### 沉浸式与桌面歌词

|             全屏歌词              |            桌面悬浮歌词（Windows）             |
| :-------------------------------: | :--------------------------------------------: |
| ![全屏歌词](screenshots/fullscreen-lyrics.png) | ![桌面歌词](screenshots/desktop-lyrics.jpeg) |

### macOS 菜单栏歌词

<p align="center">
  <img src="screenshots/menubar-lyrics.jpeg" alt="macOS 菜单栏歌词" width="600" />
</p>

### A-B 复读 & 歌词编辑器

|             A-B 复读循环              |             歌词编辑器（打轴）              |
| :-----------------------------------: | :----------------------------------------: |
| ![A-B复读](screenshots/ab-loop.png) | ![歌词编辑器](screenshots/lyrics-editor.png) |

### iOS APP界面

|             主页 / 歌曲库              |             播放页              |            歌词页              |
| :-------------------------------: | :---------------------------------: | :---------------------------------: |
| ![报告总览](screenshots/ios-home.jpeg) | ![TOP5](screenshots/ios-player.jpeg) | ![TOP5](screenshots/ios-lyrics.jpeg) |

## 🏗️ 技术架构

| 层级     | 技术                | 说明                              |
| -------- | ------------------- | --------------------------------- |
| **UI**   | Flutter + Riverpod  | Material 3 动态主题（封面色提取） |
| **桥接** | flutter_rust_bridge | Dart ↔ Rust FFI                   |
| **核心** | Rust                | 音频解码、频谱分析、元数据解析、文件扫描 |

### Rust 核心模块

```
rust/src/
├── api/          # FFI 接口（player、scanner、metadata）
├── audio/        # 音频播放引擎（rodio）+ 频谱分析（realfft）
├── network/      # 网络层模块（网易云歌词）
├── models/       # 数据模型（Song、Lyrics、Library）
└── storage/      # 本地持久化（JSON）
```

### Flutter UI 结构

```
lib/
├── main.dart             # 入口（动态主题）
├── pages/
│   ├── home_page.dart    # 歌曲库列表
│   ├── player_page.dart  # 播放页（三种视觉风格）+ 全屏歌词
│   ├── play_stats_page.dart      # 播放统计
│   ├── lyrics_editor_page.dart   # 歌词编辑器（LRC 打轴）
│   ├── listening_report_page.dart # 听歌报告（Wrapped 风格）
│   └── listening_calendar_page.dart # 听歌打卡日历（GitHub 贡献图风）
├── services/
│   ├── web_remote.dart        # Web 遥控 HTTP+WebSocket 服务器
│   ├── web_remote_html.dart   # 遥控页面内嵌 HTML
│   ├── webdav_service.dart    # WebDAV 协议通信（列目录/下载/缓存）
│   ├── dlna_service.dart      # DLNA 设备发现（SSDP）+ UPnP 控制（SOAP）
│   ├── media_stream_server.dart   # 本地 HTTP 媒体流服务器（为 DLNA 设备提供音频）
│   ├── listening_calendar_service.dart # 听歌日历数据持久化
│   ├── song_tag_service.dart  # 歌曲标签管理与持久化
│   └── cover_cache_service.dart # 音频嵌入封面提取与本地文件缓存服务
├── widgets/
│   ├── mini_player.dart       # 底部迷你播放栏
│   ├── lyrics_view.dart       # 歌词滚动组件（支持长按分享）
│   ├── lyrics_card.dart       # 歌词卡片生成与导出
│   ├── karaoke_lyric_line.dart # 卡拉OK逐字平滑渐变渲染组件
│   ├── word_sync_dialog.dart  # 逐字时间戳打轴与微调对话框
│   ├── spectrum_view.dart     # 频谱可视化组件（柱状）
│   ├── vinyl_disc.dart        # 黑胶唱片旋转组件
│   ├── particles_bg.dart      # 粒子背景动画
│   ├── web_remote_sheet.dart  # Web 遥控管理面板
│   ├── webdav_sheet.dart      # WebDAV 音乐源管理面板
│   ├── sleep_timer_sheet.dart # 睡前定时器面板
│   ├── speed_control_sheet.dart # 变速控制面板
│   ├── cast_sheet.dart        # DLNA 投放设备选择面板
│   ├── song_tag_sheet.dart    # 歌曲标签编辑面板
│   ├── export_dialog.dart     # 音频转码导出对话框
│   ├── album_grid_view.dart   # 专辑网格及详情半屏弹窗
│   └── artist_grid_view.dart  # 艺术家网格、拼贴与渐变头像及详情半屏
└── providers/
    ├── app_providers.dart      # Riverpod 状态管理（播放器+歌曲库）
    ├── spectrum.dart           # 频谱常量
    ├── dynamic_theme.dart      # 封面色提取动态主题
    ├── player_style.dart       # 播放页视觉风格（标准/模糊/黑胶）
    ├── lyrics_alignment.dart   # 歌词对齐方式（居左/居中/居右）及持久化
    ├── playback_speed.dart     # 播放速度控制
    ├── sleep_timer.dart        # 睡前定时器
    ├── web_remote_provider.dart # Web 遥控服务状态
    ├── webdav_provider.dart    # WebDAV 音乐源状态
    ├── cast_provider.dart      # DLNA 投放状态管理
    ├── song_tag_provider.dart  # 歌曲标签筛选状态
    ├── macos_status_bar.dart   # macOS 菜单栏歌词控制器
    ├── library_views_provider.dart # 专辑与艺术家内存聚类分组 Provider
    └── wakelock_provider.dart  # 屏幕常亮控制（播放页与歌词页防熄屏）
```

### macOS 原生模块

```
macos/Runner/
├── AppDelegate.swift                  # 启动注册 / 关闭按钮策略 / Dock 重新激活 / 退出清理
├── MainFlutterWindow.swift            # 在 awakeFromNib 中 attach 状态栏歌词控制器
├── MainWindowDelegate.swift           # windowShouldClose 拦截：关闭=隐藏不退出
└── StatusBarLyricsController.swift    # NSStatusItem + NSMenu + setText 去重
```

菜单栏歌词的 Dart 端通过 `MethodChannel('com.jmusic.app/macos_status_bar')` 与 Swift 端通信：Dart 推送 `setEnabled / setText / showMainWindow / dispose`，Swift 端把菜单点击通过 `onMenuAction` 回送给 Dart。偏好以 Dart 端 `SharedPreferences` 为唯一来源，键为 `status_bar_lyrics_enabled`，默认启用。

## 📦 下载与安装 (macOS)

您可以直接从 GitHub Releases 下载已打包好的 Mac 版本：

1. 下载 `JMusic-mac.zip` 并解压得到应用文件。
2. **⚠️ 兼容性注意**：当前发布的版本**仅兼容搭载 Apple Silicon (M1/M2/M3等 M系列芯片)** 的 Mac，暂不支持 Intel 芯片的 Mac 电脑。
3. **遇到“应用已损坏”或“无法验证开发者”怎么办？**
   由于应用未经过 Apple 开发者签名公证，首次打开时会被 macOS 拦截。请打开**终端 (Terminal)**，执行以下命令移除安全隔离属性：
   ```bash
   xattr -cr /你的解压路径/你的应用名称.app
   ```
   _(小提示：你可以先输入 `xattr -cr ` —— 注意结尾有个空格，然后把解压出来的 app 文件直接拖进终端窗口，再按回车键即可)_

## 🛠️ 本地开发与构建

### 环境要求

- Flutter SDK ≥ 3.11
- Rust toolchain（`rustup`）
- macOS: Xcode + CocoaPods
- Android:
  - **Android SDK** 和 **JDK 17** (通常通过安装 Android Studio 自动配置)
  - **Android NDK** (需要在 Android Studio 的 SDK Manager -> SDK Tools 中勾选 `NDK (Side by side)` 进行安装)
  - **Rust Android 跨平台编译目标**:
    ```bash
    rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android i686-linux-android
    ```

### 运行

```bash
# 安装依赖
flutter pub get

# macOS
cd macos && pod install && cd ..
flutter run -d macos

# 其他平台
flutter run -d windows
flutter run -d linux
flutter run -d <android-device-id> # 运行到安卓设备或模拟器
```

### 构建

```bash
flutter build macos
flutter build windows
flutter build linux
flutter build apk         # 构建 Android APK 包
flutter build appbundle   # 构建 Google Play 的 AAB 格式包
# 彻底清理缓存并重新构建（当遇到桥接代码哈希值不匹配、Bad state 等报错时使用）
# 1. 清理 Rust 编译缓存
cd rust
cargo clean
cd ..
# 2. 清理 Android 构建缓存 (如果本地未配置 Java 环境变量，此步可跳过)
cd android
./gradlew clean
cd ..
# 3. 清理 Flutter 缓存并重新生成桥接代码（确保在项目根目录下运行）
flutter clean
flutter_rust_bridge_codegen generate
# 4. 重新构建（建议在手机/模拟器上先手动卸载旧版本，防止动态库缓存残留）
flutter build apk
```

### 🖼️ 更新应用图标

如果需要更换或更新应用图标，请将新的正方形图标图片放置于根目录的 `assets/icon.png` 下，然后运行以下命令自动生成各平台图标：

```bash
flutter pub run flutter_launcher_icons
```

生成完毕后，如果你正在运行程序，需要停止 (`q`) 然后重新运行 `flutter run -d <platform>` 或构建才能看到新图标！

## 📄 License

MIT
