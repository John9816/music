import Cocoa
import FlutterMacOS
import AVKit
import MediaPlayer

class MainFlutterWindow: NSWindow, NSWindowDelegate, AVRoutePickerViewDelegate {
  private var shortcutChannel: FlutterMethodChannel?
  private var lyricStatusItem: NSStatusItem?
  private var hideOnClose = true
  private var lastStatusOptions: [String: Any] = [:]
  private var castChannel: FlutterMethodChannel?
  private var castPlayer: AVPlayer?
  private var castRoutePicker: AVRoutePickerView?
  private var audioRoutePicker: AVRoutePickerView?
  private var fullscreenRequest: FlutterResult?
  private var fullscreenTransition = false
  private var castRouteObservation: NSKeyValueObservation?
  private var systemMediaChannel: FlutterMethodChannel?
  private var remoteCommandTargets: [Any] = []
  private var remoteCommandsConfigured = false
  private var currentArtworkURL: String?
  private var currentArtwork: MPMediaItemArtwork?

  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()

    // 保留标准红绿灯，隐藏标题栏文字，让按钮悬浮在深色内容上（fullSizeContentView）
    styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    title = ""
    // Flutter 的全部控件都绘制在同一个 NSView 中。开启整窗背景拖动会让
    // NSWindow 抢先处理轻微移动的点击，导致部分 Flutter 按钮收不到事件。
    isMovableByWindowBackground = false
    isOpaque = false
    appearance = NSAppearance(named: .darkAqua)
    // 与 Flutter 内容区的森林绿底色一致，避免标题栏或启动阶段闪白。
    backgroundColor = NSColor(
      srgbRed: 13.0 / 255.0, green: 33.0 / 255.0, blue: 22.0 / 255.0, alpha: 1.0)
    hasShadow = true
    minSize = NSSize(width: 840, height: 600)
    setContentSize(NSSize(width: 1280, height: 800))
    center()
    collectionBehavior.insert(.fullScreenPrimary)
    delegate = self

    // 窗口拖动通道：Flutter 顶部预留区拖动时按增量移动窗口
    let registrar = flutterViewController.registrar(forPlugin: "DuckMusicWindow")
    shortcutChannel = FlutterMethodChannel(
      name: "duckmusic/desktop-shortcuts", binaryMessenger: registrar.messenger)
    DispatchQueue.main.async { [weak self] in self?.configureSettingsMenu() }
    let channel = FlutterMethodChannel(
      name: "duckmusic/window", binaryMessenger: registrar.messenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(code: "window_unavailable", message: nil, details: nil))
        return
      }
      if call.method == "isFullScreen" {
        result(self.styleMask.contains(.fullScreen))
      } else if call.method == "setFullScreen",
        let enabled = call.arguments as? Bool
      {
        if self.fullscreenTransition {
          result(false)
        } else if self.styleMask.contains(.fullScreen) == enabled {
          result(true)
        } else {
          self.fullscreenTransition = true
          self.fullscreenRequest = result
          self.toggleFullScreen(nil)
        }
      } else if call.method == "moveBy",
        let args = call.arguments as? [String: Double]
      {
        guard !self.styleMask.contains(.fullScreen), !self.fullscreenTransition else {
          result(nil)
          return
        }
        var frame = self.frame
        frame.origin.x += args["dx"] ?? 0
        frame.origin.y -= args["dy"] ?? 0
        self.setFrame(frame, display: false)
        result(nil)
      } else if call.method == "toggleVisibility" {
        if self.isVisible && NSApp.isActive {
          self.orderOut(nil)
        } else {
          self.showMainWindow()
        }
        result(nil)
      } else if call.method == "showWindow" {
        self.showMainWindow()
        result(nil)
      } else if call.method == "setStatusLyrics",
        let args = call.arguments as? [String: Any]
      {
        self.lastStatusOptions = args
        self.hideOnClose = args["hideOnClose"] as? Bool ?? true
        self.updateStatusLyrics(args)
        result(nil)
      } else {
        result(FlutterMethodNotImplemented)
      }
    }

    let castRegistrar = flutterViewController.registrar(forPlugin: "DuckMusicCast")
    let castChannel = FlutterMethodChannel(
      name: "com.751152.duckmusic/cast", binaryMessenger: castRegistrar.messenger)
    self.castChannel = castChannel
    castChannel.setMethodCallHandler { [weak self] call, result in
      self?.handleCastCall(call, result: result)
    }

    // 系统媒体卡：与 iOS 端共用同一套通道协议（见 ios/Runner/AppDelegate.swift），
    // 让 macOS 也能在「正在播放」控制中心与媒体键上控制播放。
    let systemMediaRegistrar = flutterViewController.registrar(
      forPlugin: "DuckMusicSystemMedia")
    let systemMediaChannel = FlutterMethodChannel(
      name: "com.751152.duckmusic/system_media",
      binaryMessenger: systemMediaRegistrar.messenger)
    self.systemMediaChannel = systemMediaChannel
    systemMediaChannel.setMethodCallHandler { [weak self] call, result in
      self?.handleSystemMediaCall(call, result: result)
    }

  }

  func windowWillEnterFullScreen(_ notification: Notification) {
    fullscreenTransition = true
  }

  func windowWillExitFullScreen(_ notification: Notification) {
    fullscreenTransition = true
  }

  func windowDidEnterFullScreen(_ notification: Notification) {
    finishFullscreenTransition(success: true)
  }

  func windowDidExitFullScreen(_ notification: Notification) {
    finishFullscreenTransition(success: true)
  }

  func windowDidFailToEnterFullScreen(_ window: NSWindow) {
    finishFullscreenTransition(success: false)
  }

  func windowDidFailToExitFullScreen(_ window: NSWindow) {
    finishFullscreenTransition(success: false)
  }

  private func finishFullscreenTransition(success: Bool) {
    fullscreenTransition = false
    let request = fullscreenRequest
    fullscreenRequest = nil
    request?(success)
  }

  deinit {
    removeRemoteCommandTargets()
  }

  // MARK: - 系统媒体卡（MPNowPlayingInfoCenter / MPRemoteCommandCenter）

  private func handleSystemMediaCall(
    _ call: FlutterMethodCall,
    result: @escaping FlutterResult
  ) {
    switch call.method {
    case "initialize":
      configureRemoteCommands()
      result(nil)
    case "update":
      guard let arguments = call.arguments as? [String: Any] else {
        result(FlutterError(code: "invalid_arguments", message: nil, details: nil))
        return
      }
      updateSystemMedia(arguments)
      result(nil)
    case "clear":
      clearSystemMedia()
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func configureRemoteCommands() {
    guard !remoteCommandsConfigured else { return }
    remoteCommandsConfigured = true
    let commandCenter = MPRemoteCommandCenter.shared()

    remoteCommandTargets.append(commandCenter.playCommand.addTarget { [weak self] _ in
      self?.systemMediaChannel?.invokeMethod("play", arguments: nil)
      return .success
    })
    remoteCommandTargets.append(commandCenter.pauseCommand.addTarget { [weak self] _ in
      self?.systemMediaChannel?.invokeMethod("pause", arguments: nil)
      return .success
    })
    remoteCommandTargets.append(commandCenter.previousTrackCommand.addTarget { [weak self] _ in
      self?.systemMediaChannel?.invokeMethod("previous", arguments: nil)
      return .success
    })
    remoteCommandTargets.append(commandCenter.nextTrackCommand.addTarget { [weak self] _ in
      self?.systemMediaChannel?.invokeMethod("next", arguments: nil)
      return .success
    })
    remoteCommandTargets.append(
      commandCenter.changePlaybackPositionCommand.addTarget { [weak self] event in
        guard let event = event as? MPChangePlaybackPositionCommandEvent else {
          return .commandFailed
        }
        self?.systemMediaChannel?.invokeMethod(
          "seek",
          arguments: ["positionMs": Int(event.positionTime * 1000)]
        )
        return .success
      }
    )
  }

  private func updateSystemMedia(_ arguments: [String: Any]) {
    configureRemoteCommands()
    let playing = arguments["playing"] as? Bool ?? false
    let commandCenter = MPRemoteCommandCenter.shared()
    commandCenter.playCommand.isEnabled = !playing
    commandCenter.pauseCommand.isEnabled = playing
    commandCenter.previousTrackCommand.isEnabled = arguments["hasPrevious"] as? Bool ?? false
    commandCenter.nextTrackCommand.isEnabled = arguments["hasNext"] as? Bool ?? false
    commandCenter.changePlaybackPositionCommand.isEnabled = true

    // macOS 没有 AVAudioSession，无需配置音频会话。

    let duration = Double(arguments["durationMs"] as? Int ?? 0) / 1000
    let position = Double(arguments["positionMs"] as? Int ?? 0) / 1000
    var info: [String: Any] = [
      MPMediaItemPropertyTitle: arguments["title"] as? String ?? "",
      MPMediaItemPropertyArtist: arguments["artist"] as? String ?? "",
      MPMediaItemPropertyAlbumTitle: arguments["album"] as? String ?? "",
      MPMediaItemPropertyPlaybackDuration: duration,
      MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
      MPNowPlayingInfoPropertyPlaybackRate: playing ? 1.0 : 0.0,
      MPNowPlayingInfoPropertyDefaultPlaybackRate: 1.0,
      MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
    ]
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    MPNowPlayingInfoCenter.default().playbackState = playing ? .playing : .paused

    let artworkURL = arguments["artworkUrl"] as? String
    if artworkURL == currentArtworkURL, let currentArtwork {
      info[MPMediaItemPropertyArtwork] = currentArtwork
      MPNowPlayingInfoCenter.default().nowPlayingInfo = info
      return
    }
    currentArtworkURL = artworkURL
    currentArtwork = nil
    guard let artworkURL, let url = URL(string: artworkURL) else { return }
    var artworkRequest = URLRequest(url: url)
    let artworkHost = url.host?.lowercased()
    if artworkHost == "music.126.net" || artworkHost?.hasSuffix(".music.126.net") == true {
      artworkRequest.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
      artworkRequest.setValue(
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15",
        forHTTPHeaderField: "User-Agent"
      )
    }
    URLSession.shared.dataTask(with: artworkRequest) { [weak self] data, response, _ in
      guard
        let self,
        self.currentArtworkURL == artworkURL,
        let httpResponse = response as? HTTPURLResponse,
        (200...299).contains(httpResponse.statusCode),
        let data,
        let image = NSImage(data: data)
      else {
        DispatchQueue.main.async {
          if self?.currentArtworkURL == artworkURL {
            self?.currentArtworkURL = nil
          }
        }
        return
      }
      let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
      DispatchQueue.main.async {
        guard self.currentArtworkURL == artworkURL else { return }
        self.currentArtwork = artwork
        var latestInfo = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? info
        latestInfo[MPMediaItemPropertyArtwork] = artwork
        MPNowPlayingInfoCenter.default().nowPlayingInfo = latestInfo
      }
    }.resume()
  }

  private func clearSystemMedia() {
    currentArtworkURL = nil
    currentArtwork = nil
    MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    MPNowPlayingInfoCenter.default().playbackState = .stopped
    let commandCenter = MPRemoteCommandCenter.shared()
    commandCenter.playCommand.isEnabled = false
    commandCenter.pauseCommand.isEnabled = false
    commandCenter.previousTrackCommand.isEnabled = false
    commandCenter.nextTrackCommand.isEnabled = false
    commandCenter.changePlaybackPositionCommand.isEnabled = false
  }

  private func removeRemoteCommandTargets() {
    let commandCenter = MPRemoteCommandCenter.shared()
    for target in remoteCommandTargets {
      commandCenter.playCommand.removeTarget(target)
      commandCenter.pauseCommand.removeTarget(target)
      commandCenter.previousTrackCommand.removeTarget(target)
      commandCenter.nextTrackCommand.removeTarget(target)
      commandCenter.changePlaybackPositionCommand.removeTarget(target)
    }
    remoteCommandTargets.removeAll()
  }

  private func handleCastCall(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "startCast":
      guard
        let arguments = call.arguments as? [String: Any],
        let rawURL = arguments["url"] as? String,
        let url = URL(string: rawURL),
        url.scheme?.lowercased() == "https",
        url.host != nil
      else {
        result(FlutterError(code: "invalid_url", message: "投屏地址无效", details: nil))
        return
      }
      presentCastPicker(url: url, result: result)
    case "showRoutePicker":
      presentAudioRoutePicker(result: result)
    case "stopCast":
      resetCastPlayer(notify: true)
      result(nil)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func presentAudioRoutePicker(result: @escaping FlutterResult) {
    guard let content = contentView else {
      result(FlutterError(code: "unavailable", message: "无法显示音频输出设备", details: nil))
      return
    }

    audioRoutePicker?.removeFromSuperview()
    let picker = AVRoutePickerView(frame: NSRect(x: 0, y: 0, width: 2, height: 2))
    picker.delegate = self
    picker.alphaValue = 0.01
    picker.isRoutePickerButtonBordered = false
    content.addSubview(picker)
    picker.layoutSubtreeIfNeeded()
    audioRoutePicker = picker

    guard let button = routeButton(in: picker) else {
      picker.removeFromSuperview()
      audioRoutePicker = nil
      result(FlutterError(code: "unavailable", message: "无法打开音频输出设备", details: nil))
      return
    }
    button.performClick(nil)
    result(["supported": true, "message": "请选择音频输出设备"])
  }

  private func presentCastPicker(url: URL, result: @escaping FlutterResult) {
    resetCastPlayer(notify: false)
    let player = AVPlayer(url: url)
    player.allowsExternalPlayback = true
    let picker = AVRoutePickerView(frame: NSRect(x: 0, y: 0, width: 2, height: 2))
    picker.player = player
    picker.delegate = self
    picker.alphaValue = 0.01
    picker.isRoutePickerButtonBordered = false
    contentView?.addSubview(picker)
    picker.layoutSubtreeIfNeeded()

    castPlayer = player
    castRoutePicker = picker
    castRouteObservation = player.observe(
      \.isExternalPlaybackActive,
      options: [.new]
    ) { [weak self] observedPlayer, _ in
      DispatchQueue.main.async {
        guard let self = self else { return }
        if observedPlayer.isExternalPlaybackActive {
          observedPlayer.play()
          self.notifyCastState(connected: true)
        } else {
          observedPlayer.pause()
          self.notifyCastState(connected: false)
        }
      }
    }

    guard let button = routeButton(in: picker) else {
      resetCastPlayer(notify: false)
      result(FlutterError(code: "unavailable", message: "无法打开投屏设备列表", details: nil))
      return
    }
    button.performClick(nil)
    result([
      "supported": true,
      "connected": player.isExternalPlaybackActive,
      "pauseLocal": player.isExternalPlaybackActive,
      "message": player.isExternalPlaybackActive ? "已连接 AirPlay 设备" : "请选择 AirPlay 设备",
    ])
  }

  func routePickerViewDidEndPresentingRoutes(_ routePickerView: AVRoutePickerView) {
    if routePickerView === audioRoutePicker {
      audioRoutePicker = nil
      DispatchQueue.main.async {
        routePickerView.removeFromSuperview()
      }
      return
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self, weak routePickerView] in
      guard let self = self, let picker = routePickerView,
        picker === self.castRoutePicker, let player = self.castPlayer
      else { return }
      if player.isExternalPlaybackActive {
        player.play()
        self.notifyCastState(connected: true)
      } else {
        player.pause()
        self.notifyCastState(connected: false)
      }
    }
  }

  private func notifyCastState(connected: Bool) {
    castChannel?.invokeMethod(
      "castStateChanged",
      arguments: [
        "connected": connected,
        "pauseLocal": connected,
        "message": connected ? "已连接 AirPlay 设备" : "AirPlay 已断开",
      ]
    )
  }

  private func resetCastPlayer(notify: Bool) {
    castRouteObservation?.invalidate()
    castRouteObservation = nil
    castPlayer?.pause()
    castPlayer?.replaceCurrentItem(with: nil)
    castPlayer = nil
    castRoutePicker?.removeFromSuperview()
    castRoutePicker = nil
    if notify { notifyCastState(connected: false) }
  }

  private func routeButton(in view: NSView) -> NSButton? {
    if let button = view as? NSButton { return button }
    for subview in view.subviews {
      if let button = routeButton(in: subview) { return button }
    }
    return nil
  }

  private func showMainWindow() {
    makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
  }

  private func configureSettingsMenu() {
    guard let menu = NSApp.mainMenu?.items.first?.submenu else { return }
    // Reuse the XIB's Preferences item, including in localized menus.
    let item = menu.items.first { $0.keyEquivalent == "," } ??
      menu.insertItem(withTitle: "设置…", action: nil, keyEquivalent: ",",
                      at: min(2, menu.numberOfItems))
    item.title = "设置…"
    item.target = self
    item.action = #selector(openDesktopSettings(_:))
    item.keyEquivalentModifierMask = .command
  }

  @objc private func openDesktopSettings(_ sender: Any?) {
    if !isVisible { showMainWindow() }
    shortcutChannel?.invokeMethod("perform", arguments: "preferences")
  }

  // AppKit resolves command equivalents before a Flutter view sees keyDown.
  // Leave editing, close, fullscreen and application menu commands to AppKit.
  override func performKeyEquivalent(with event: NSEvent) -> Bool {
    let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
    guard flags.contains(.command), let channel = shortcutChannel,
          !(firstResponder is NSTextView), let key = event.charactersIgnoringModifiers?.lowercased()
    else { return super.performKeyEquivalent(with: event) }
    let action: String?
    switch flags {
    case [.command]:
      if event.keyCode == 43 || key == "," || key == "，" {
        action = "preferences"
      } else {
        action = ["1":"home", "2":"library", "3":"settings",
                  "l":"like", "s":"shuffle", "r":"loop", "d":"status"][key]
      }
    case [.command, .control]:
      action = key == "u" ? "lyrics" : nil
    case [.command, .option]:
      action = key == "u" ? "queue" : nil
    case [.command, .shift]:
      action = key == "f" ? "player" : nil
    default:
      action = nil
    }
    guard let action = action else { return super.performKeyEquivalent(with: event) }
    if !event.isARepeat { channel.invokeMethod("perform", arguments: action) }
    return true
  }

  func windowShouldClose(_ sender: NSWindow) -> Bool {
    guard hideOnClose else { return true }
    orderOut(nil)
    updateStatusLyrics(lastStatusOptions)
    return false
  }

  func windowDidBecomeKey(_ notification: Notification) {
    updateStatusLyrics(lastStatusOptions)
  }

  private func updateStatusLyrics(_ options: [String: Any]) {
    let pause = options["paused"] as? String ?? "playing"
    let enabled = options["enabled"] as? Bool == true && pause != "hide"
    let iconOnly = !enabled && hideOnClose && !isVisible
    if !enabled && !iconOnly {
      if let item = lyricStatusItem {
        NSStatusBar.system.removeStatusItem(item)
      }
      lyricStatusItem = nil
      return
    }

    if lyricStatusItem == nil {
      lyricStatusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
      lyricStatusItem?.button?.toolTip = "DuckMusic状态栏歌词"
      lyricStatusItem?.button?.target = self
      lyricStatusItem?.button?.action = #selector(statusItemClicked)
    }
    guard let item = lyricStatusItem, let button = item.button else { return }
    if iconOnly {
      item.length = NSStatusItem.squareLength
      button.attributedTitle = NSAttributedString(string: "♫")
      button.alphaValue = 1
      button.toolTip = "显示 DuckMusic"
      return
    }

    let text = options["text"] as? String ?? ""
    let first = text.isEmpty ? "DuckMusic" : text
    let second = options["second"] as? String ?? ""
    let color: NSColor
    switch options["color"] as? String {
    case "red":
      color = NSColor(srgbRed: 0.94, green: 0.26, blue: 0.35, alpha: 1)
    case "cover":
      let argb = (options["artwork"] as? NSNumber)?.uint32Value ?? 0xffffff
      color = NSColor(srgbRed: CGFloat((argb >> 16) & 255) / 255,
                      green: CGFloat((argb >> 8) & 255) / 255,
                      blue: CGFloat(argb & 255) / 255, alpha: 1)
    default:
      color = .white
    }

    let cap = CGFloat(min(320, max(180, options["width"] as? Int ?? 240)))
    var available = cap
    if #available(macOS 12.0, *), let area = NSScreen.main?.auxiliaryTopRightArea {
      available = min(cap, max(90, area.width - 180))
    }
    let paragraph = NSMutableParagraphStyle()
    paragraph.alignment = .center
    paragraph.lineBreakMode = .byTruncatingTail
    let font = NSFont.systemFont(ofSize: second.isEmpty ? 12 : 9, weight: .medium)
    let title = NSMutableAttributedString(string: first,
      attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
    if !second.isEmpty {
      title.append(NSAttributedString(string: "\n" + second,
        attributes: [.font: NSFont.systemFont(ofSize: 8), .foregroundColor: color.withAlphaComponent(0.78),
                     .paragraphStyle: paragraph]))
    }
    item.length = min(available, ceil(title.size().width) + 18)
    button.cell?.usesSingleLineMode = second.isEmpty
    button.cell?.lineBreakMode = .byTruncatingTail
    button.attributedTitle = title
    button.toolTip = [first, second].filter { !$0.isEmpty }.joined(separator: "\n")
    let alpha: CGFloat = pause == "fade" ? 0.42 : 1
    if options["animate"] as? Bool == true && button.alphaValue != alpha {
      NSAnimationContext.runAnimationGroup { context in
        context.duration = 0.35
        button.animator().alphaValue = alpha
      }
    } else {
      button.alphaValue = alpha
    }
  }

  @objc private func statusItemClicked() {
    showMainWindow()
  }
}
