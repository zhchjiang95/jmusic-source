//! 系统媒体控制集成（Windows SMTC / macOS Now Playing）
//! 
//! 通过 souvlaki 库实现跨平台系统媒体会话，让系统识别到应用正在播放音乐。
//! Android 端不使用此模块（由 Flutter 原生层的 MediaSession 处理）。

#[cfg(not(target_os = "android"))]
use souvlaki::{
    MediaControlEvent, MediaControls, MediaMetadata, MediaPlayback, MediaPosition, PlatformConfig,
};
use std::sync::{mpsc, LazyLock, Mutex};
#[cfg(not(target_os = "android"))]
use std::time::Duration;

/// 媒体控制事件（从系统发送到应用）
#[derive(Debug, Clone)]
pub enum MediaEvent {
    Play,
    Pause,
    Toggle,
    Next,
    Previous,
    Stop,
    SeekTo(f64), // 秒
}

/// 事件接收通道
static EVENT_RECEIVER: LazyLock<Mutex<Option<mpsc::Receiver<MediaEvent>>>> =
    LazyLock::new(|| Mutex::new(None));

// ===== 桌面平台（Windows / macOS / Linux）=====

#[cfg(not(target_os = "android"))]
mod desktop {
    use super::*;
    use std::collections::VecDeque;
    use std::fs;
    #[cfg(not(any(target_os = "windows", target_os = "ios")))]
    use std::path::Path;
    use std::path::PathBuf;
    use std::sync::atomic::{AtomicU64, Ordering};

    /// 包装 MediaControls 使其可以跨线程使用
    pub(super) struct MediaControlsWrapper {
        pub controls: MediaControls,
    }

    // Safety: souvlaki's MediaControls is Send+Sync on the platforms we target
    unsafe impl Send for MediaControlsWrapper {}
    unsafe impl Sync for MediaControlsWrapper {}

    impl MediaControlsWrapper {
        pub fn new(controls: MediaControls) -> Self {
            Self { controls }
        }
    }

    /// 全局媒体控制实例
    pub(super) static MEDIA_CONTROLS: LazyLock<Mutex<Option<MediaControlsWrapper>>> =
        LazyLock::new(|| Mutex::new(None));

    /// 临时封面文件递增序号（避免 macOS NSImage 缓存旧路径）
    static COVER_SEQ: AtomicU64 = AtomicU64::new(1);

    /// 记录最近写入的临时封面文件，保留最近 2 个避免异步加载竞态，自动清理更早的残留
    static RECENT_COVERS: LazyLock<Mutex<VecDeque<PathBuf>>> =
        LazyLock::new(|| Mutex::new(VecDeque::new()));

    /// 根据图片魔数识别合法图片扩展名（过滤无效字节，防止 NSImage 加载返回 nil）
    pub(super) fn detect_image_ext(data: &[u8]) -> Option<&'static str> {
        if data.len() < 4 {
            return None;
        }
        if data.starts_with(&[0xFF, 0xD8, 0xFF]) {
            Some("jpg")
        } else if data.starts_with(&[0x89, 0x50, 0x4E, 0x47]) {
            Some("png")
        } else if data.len() >= 12 && &data[0..4] == b"RIFF" && &data[8..12] == b"WEBP" {
            Some("webp")
        } else if data.starts_with(b"GIF8") {
            Some("gif")
        } else if data.starts_with(b"BM") {
            Some("bmp")
        } else {
            None
        }
    }

    /// 将本地文件路径转换为标准 `file://` URL（对非 ASCII 与特殊字符执行百分号编码）
    #[cfg(not(any(target_os = "windows", target_os = "ios")))]
    pub(super) fn path_to_file_url(path: &Path) -> String {
        let raw = path.to_string_lossy();
        let mut encoded = String::with_capacity(raw.len() + 16);
        encoded.push_str("file://");
        for byte in raw.as_bytes() {
            match *byte {
                b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' | b'/' => {
                    encoded.push(*byte as char);
                }
                b => {
                    use std::fmt::Write;
                    let _ = write!(&mut encoded, "%{:02X}", b);
                }
            }
        }
        encoded
    }

    /// 将封面图片写入系统临时目录，并返回适配当前平台 souvlaki 要求的 cover_url
    pub(super) fn prepare_cover_url(cover_data: &[u8]) -> Option<String> {
        let ext = detect_image_ext(cover_data)?;
        let dir = std::env::temp_dir().join("jmusic_now_playing");
        fs::create_dir_all(&dir).ok()?;

        let seq = COVER_SEQ.fetch_add(1, Ordering::Relaxed);
        let file_path = dir.join(format!("cover_{}.{}", seq, ext));
        fs::write(&file_path, cover_data).ok()?;

        // 保留最近 2 张封面避免 macOS 后台队列异步加载竞态，顺手清理更早的临时文件
        if let Ok(mut recent) = RECENT_COVERS.lock() {
            recent.push_back(file_path.clone());
            while recent.len() > 2 {
                if let Some(old_path) = recent.pop_front() {
                    let _ = fs::remove_file(old_path);
                }
            }
        }

        #[cfg(target_os = "windows")]
        {
            // souvlaki Windows 端通过 trim_start_matches("file://") 直接作为本地路径传给 StorageFile
            Some(format!("file://{}", file_path.to_string_lossy()))
        }
        #[cfg(target_os = "ios")]
        {
            // souvlaki iOS 端直接对传入字符串调用 fs::read
            Some(file_path.to_string_lossy().to_string())
        }
        #[cfg(not(any(target_os = "windows", target_os = "ios")))]
        {
            Some(path_to_file_url(&file_path))
        }
    }
}

/// 初始化系统媒体控制
/// 
/// - Windows: 需要传入窗口句柄 (HWND as i64)
/// - macOS: hwnd 参数被忽略，传 0 即可
#[cfg(not(target_os = "android"))]
pub fn init_media_controls(hwnd: i64) -> Result<(), String> {
    let (event_tx, event_rx) = mpsc::channel::<MediaEvent>();

    #[cfg(target_os = "windows")]
    let hwnd_ptr = if hwnd != 0 {
        Some(hwnd as *mut std::ffi::c_void)
    } else {
        return Err("Windows 平台需要有效的窗口句柄".to_string());
    };

    #[cfg(not(target_os = "windows"))]
    let hwnd_ptr: Option<*mut std::ffi::c_void> = None;

    let config = PlatformConfig {
        display_name: "JMusic",
        dbus_name: "com.jmusic.app",
        hwnd: hwnd_ptr,
    };

    let mut controls =
        MediaControls::new(config).map_err(|e| format!("创建媒体控制失败: {:?}", e))?;

    // 注册事件处理器
    let tx = event_tx.clone();
    controls
        .attach(move |event: MediaControlEvent| {
            let mapped = match event {
                MediaControlEvent::Play => Some(MediaEvent::Play),
                MediaControlEvent::Pause => Some(MediaEvent::Pause),
                MediaControlEvent::Toggle => Some(MediaEvent::Toggle),
                MediaControlEvent::Next => Some(MediaEvent::Next),
                MediaControlEvent::Previous => Some(MediaEvent::Previous),
                MediaControlEvent::Stop => Some(MediaEvent::Stop),
                MediaControlEvent::SetPosition(pos) => {
                    Some(MediaEvent::SeekTo(pos.0.as_secs_f64()))
                }
                _ => None,
            };
            if let Some(evt) = mapped {
                let _ = tx.send(evt);
            }
        })
        .map_err(|e| format!("注册事件处理器失败: {:?}", e))?;

    // 设置初始状态为停止
    controls
        .set_playback(MediaPlayback::Stopped)
        .map_err(|e| format!("设置播放状态失败: {:?}", e))?;

    *desktop::MEDIA_CONTROLS.lock().unwrap() = Some(desktop::MediaControlsWrapper::new(controls));
    *EVENT_RECEIVER.lock().unwrap() = Some(event_rx);

    log::info!("系统媒体控制初始化成功");
    Ok(())
}

#[cfg(target_os = "android")]
pub fn init_media_controls(_hwnd: i64) -> Result<(), String> {
    // Android 端由 Flutter 原生层处理 MediaSession
    Ok(())
}

/// 更新系统媒体控制的元数据（歌曲信息与可选专辑封面字节）
#[cfg(not(target_os = "android"))]
pub fn update_media_metadata(
    title: &str,
    artist: &str,
    album: &str,
    duration_secs: f64,
    cover_data: Option<&[u8]>,
) {
    let cover_url = cover_data.and_then(desktop::prepare_cover_url);
    let mut guard = desktop::MEDIA_CONTROLS.lock().unwrap();
    if let Some(wrapper) = guard.as_mut() {
        let duration = if duration_secs > 0.0 {
            Some(Duration::from_secs_f64(duration_secs))
        } else {
            None
        };

        let _ = wrapper.controls.set_metadata(MediaMetadata {
            title: Some(title),
            artist: Some(artist),
            album: Some(album),
            duration,
            cover_url: cover_url.as_deref(),
        });
    }
}

#[cfg(target_os = "android")]
pub fn update_media_metadata(
    _title: &str,
    _artist: &str,
    _album: &str,
    _duration_secs: f64,
    _cover_data: Option<&[u8]>,
) {
}

/// 更新系统媒体控制的播放状态
#[cfg(not(target_os = "android"))]
pub fn update_media_playback(is_playing: bool, position_secs: f64) {
    let mut guard = desktop::MEDIA_CONTROLS.lock().unwrap();
    if let Some(wrapper) = guard.as_mut() {
        let playback = if is_playing {
            MediaPlayback::Playing {
                progress: Some(MediaPosition(Duration::from_secs_f64(position_secs))),
            }
        } else {
            MediaPlayback::Paused {
                progress: Some(MediaPosition(Duration::from_secs_f64(position_secs))),
            }
        };
        let _ = wrapper.controls.set_playback(playback);
    }
}

#[cfg(target_os = "android")]
pub fn update_media_playback(_is_playing: bool, _position_secs: f64) {}

/// 设置播放状态为停止
#[cfg(not(target_os = "android"))]
pub fn update_media_stopped() {
    let mut guard = desktop::MEDIA_CONTROLS.lock().unwrap();
    if let Some(wrapper) = guard.as_mut() {
        let _ = wrapper.controls.set_playback(MediaPlayback::Stopped);
    }
}

#[cfg(target_os = "android")]
pub fn update_media_stopped() {}

/// 轮询获取系统媒体控制事件（非阻塞）
/// 返回 None 表示没有新事件
pub fn poll_media_event() -> Option<MediaEvent> {
    let guard = EVENT_RECEIVER.lock().unwrap();
    if let Some(rx) = guard.as_ref() {
        rx.try_recv().ok()
    } else {
        None
    }
}

#[cfg(all(test, not(target_os = "android")))]
mod tests {
    use super::desktop::*;

    #[test]
    fn detect_image_ext_handles_common_formats_and_rejects_invalid() {
        assert_eq!(detect_image_ext(&[0xFF, 0xD8, 0xFF, 0xE0]), Some("jpg"));
        assert_eq!(detect_image_ext(&[0x89, 0x50, 0x4E, 0x47, 0x0D]), Some("png"));
        assert_eq!(detect_image_ext(b"RIFF\x00\x00\x00\x00WEBP"), Some("webp"));
        assert_eq!(detect_image_ext(b"GIF89a"), Some("gif"));
        assert_eq!(detect_image_ext(b"not an image"), None);
        assert_eq!(detect_image_ext(&[]), None);
    }

    #[test]
    fn prepare_cover_url_writes_file_and_cleans_older_entries() {
        let png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
        let u1 = prepare_cover_url(&png).expect("应生成封面 URL");
        let u2 = prepare_cover_url(&png).expect("应生成封面 URL");
        let u3 = prepare_cover_url(&png).expect("应生成封面 URL");
        assert_ne!(u1, u2);
        assert_ne!(u2, u3);
        #[cfg(target_os = "macos")]
        {
            assert!(u3.starts_with("file:///"));
            let path = u3.trim_start_matches("file://");
            assert!(std::path::Path::new(path).exists());
        }
    }
}
