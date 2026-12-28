import AVFoundation
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var iosAudioChannel: FlutterMethodChannel?

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    configureAudioSession()
    registerAudioNotifications()
    // 启用锁屏与耳机线控的远程控制事件接收
    application.beginReceivingRemoteControlEvents()
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)

    // 建立原生音频事件通道（用于通知 Flutter 处理拔耳机、来电中断等事件）
    iosAudioChannel = FlutterMethodChannel(
      name: "com.jmusic.app/ios_audio",
      binaryMessenger: engineBridge.applicationRegistrar.messenger()
    )
  }

  /// 配置 iOS 音频会话为后台音乐播放模式（支持静音键播放、锁屏后台播放、蓝牙/AirPlay 输出）
  private func configureAudioSession() {
    let session = AVAudioSession.sharedInstance()
    do {
      try session.setCategory(.playback, mode: .default, options: [])
      try session.setActive(true)
    } catch {
      NSLog("[JMusic iOS] 配置 AVAudioSession 失败: \(error.localizedDescription)")
    }
  }

  /// 监听音频中断（来电/闹钟/语音）及输出设备变化（拔出耳机/断开蓝牙）
  private func registerAudioNotifications() {
    let center = NotificationCenter.default
    center.addObserver(
      self,
      selector: #selector(handleAudioInterruption(_:)),
      name: AVAudioSession.interruptionNotification,
      object: AVAudioSession.sharedInstance()
    )
    center.addObserver(
      self,
      selector: #selector(handleAudioRouteChange(_:)),
      name: AVAudioSession.routeChangeNotification,
      object: AVAudioSession.sharedInstance()
    )
  }

  @objc private func handleAudioInterruption(_ notification: Notification) {
    guard
      let userInfo = notification.userInfo,
      let typeValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
      let type = AVAudioSession.InterruptionType(rawValue: typeValue)
    else { return }

    switch type {
    case .began:
      // 音频被系统中断（例如来电），通知 Flutter 同步暂停状态
      DispatchQueue.main.async {
        self.iosAudioChannel?.invokeMethod("onAudioEvent", arguments: "pause")
      }
    case .ended:
      // 中断结束，重新激活音频会话；若系统建议恢复播放则通知 Flutter 恢复
      configureAudioSession()
      if let optionsValue = userInfo[AVAudioSessionInterruptionOptionKey] as? UInt {
        let options = AVAudioSession.InterruptionOptions(rawValue: optionsValue)
        if options.contains(.shouldResume) {
          DispatchQueue.main.async {
            self.iosAudioChannel?.invokeMethod("onAudioEvent", arguments: "resume")
          }
        }
      }
    @unknown default:
      break
    }
  }

  @objc private func handleAudioRouteChange(_ notification: Notification) {
    guard
      let userInfo = notification.userInfo,
      let reasonValue = userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt,
      let reason = AVAudioSession.RouteChangeReason(rawValue: reasonValue)
    else { return }

    // 耳机拔出或蓝牙设备断开时自动暂停播放（符合 iOS 规范，防止公放尴尬）
    if reason == .oldDeviceUnavailable {
      DispatchQueue.main.async {
        self.iosAudioChannel?.invokeMethod("onAudioEvent", arguments: "pause")
      }
    }
  }
}
