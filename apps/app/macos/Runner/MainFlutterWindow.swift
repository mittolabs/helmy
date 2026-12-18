import ApplicationServices
import AVFoundation
import Cocoa
import CoreAudio
import CoreImage
import ScreenCaptureKit
import Security
import FlutterMacOS
import desktop_multi_window
import ServiceManagement
import Speech
import UserNotifications
import WebKit

/// Helmy's main window. Flutter makes it (its windowing, so panel tabs can
/// have windows of their own drawn by the same engine: a window made here
/// cannot share the engine with those), titled "Helmy"; this finds it and
/// gives it Helmy's look and ways, as MainFlutterWindow did when the window
/// was made here.
enum HelmyWindow {
  /// The main window, once Flutter has made it.
  static weak var main: NSWindow?

  /// Brings the main window to the front, out of the Dock too.
  static func show() {
    if main?.isMiniaturized == true { main?.deminiaturize(nil) }
    main?.makeKeyAndOrderFront(nil)
  }
  static var dropTarget: HelmyDropTarget?

  /// Watches for the main window, and adopts it as soon as it is made.
  static func watch(engine: FlutterEngine) {
    Timer.scheduledTimer(withTimeInterval: 0.02, repeats: true) { timer in
      guard let w = NSApp.windows.first(where: { $0.title == "Helmy" && flutterView(in: $0) != nil })
      else { return }
      timer.invalidate()
      adopt(w, messenger: engine.binaryMessenger)
      // The floating player's plugin attaches to the app's main window: now
      // there is one.
      (NSApp.delegate as? FlutterAppDelegate)?.mainFlutterWindow = w
      FlutterMultiWindowPlugin.register(with: engine.registrar(forPlugin: "FlutterMultiWindowPlugin"))
    }
  }

  /// The Flutter view a window Flutter made draws in.
  static func flutterView(in window: NSWindow) -> NSView? {
    controller(in: window)?.view
  }

  /// The Flutter view controller a window Flutter made draws with.
  static func controller(in window: NSWindow) -> FlutterViewController? {
    func find(_ vc: NSViewController?) -> FlutterViewController? {
      guard let vc else { return nil }
      if let f = vc as? FlutterViewController { return f }
      for c in vc.children { if let f = find(c) { return f } }
      return nil
    }
    return find(window.contentViewController)
  }

  /// The window drawing Flutter's view [id].
  static func window(ofView id: Int64) -> NSWindow? {
    NSApp.windows.first { controller(in: $0).map { Int64($0.viewIdentifier) } == id }
  }

  // Controls in a window's title strip (the panel's tabs) that are dragged
  // themselves: the window server moves a window by its title strip before
  // the app sees the press, from the regions its views say can move it, so
  // each such control gets a view over it that says it cannot. Clicks go
  // through it to Flutter's view beneath. By window number, then id.
  private static var noDragViews: [Int: [String: NoDragView]] = [:]

  /// Control [id] in Flutter's view [view] at [rect] (Flutter's coordinates,
  /// top-left origin); nil: gone.
  static func setNoDrag(view: Int64, id: String, rect: NSRect?) {
    guard let w = window(ofView: view), let host = flutterView(in: w) else { return }
    var views = noDragViews[w.windowNumber, default: [:]]
    guard let rect else {
      views.removeValue(forKey: id)?.removeFromSuperview()
      noDragViews[w.windowNumber] = views
      return
    }
    let frame = NSRect(
      x: rect.minX, y: host.isFlipped ? rect.minY : host.bounds.height - rect.maxY,
      width: rect.width, height: rect.height)
    if let v = views[id] {
      v.frame = frame
    } else {
      let v = NoDragView(frame: frame)
      host.addSubview(v)
      views[id] = v
    }
    noDragViews[w.windowNumber] = views
  }

  /// A tab's window, once Flutter has made it: a window like any other on a
  /// Mac (full screen, Split View, tiling at a screen's edges, Stage
  /// Manager), and, dragged out, where it was let go.
  static func tabWindowReady(title: String, atPointer: Bool, kind: String) -> Bool {
    guard let w = NSApp.windows.last(where: { $0.title == title }) else { return false }
    w.collectionBehavior.insert([.managed, .fullScreenPrimary, .fullScreenAllowsTiling])
    w.styleMask.insert([.resizable, .miniaturizable, .closable])
    // Where the last window of this kind was (a terminal's, a page's): on any
    // screen still there, the same place and size; else beside the main one.
    let key = "helmy.tabWindow.\(kind)"
    if let saved = UserDefaults.standard.string(forKey: key).map(NSRectFromString),
       saved.width > 200, saved.height > 150,
       NSScreen.screens.contains(where: { $0.visibleFrame.intersects(saved) }) {
      w.setFrame(saved, display: true)
    }
    for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
      NotificationCenter.default.addObserver(forName: name, object: w, queue: .main) { _ in
        if !w.styleMask.contains(.fullScreen) {
          UserDefaults.standard.set(NSStringFromRect(w.frame), forKey: key)
        }
      }
    }
    if atPointer {
      let p = NSEvent.mouseLocation
      var origin = NSPoint(x: p.x - 80, y: p.y - w.frame.height + 14)
      if let screen = NSScreen.screens.first(where: { NSMouseInRect(p, $0.frame, false) }) {
        let f = screen.visibleFrame
        origin.x = min(max(origin.x, f.minX), f.maxX - w.frame.width)
        origin.y = min(max(origin.y, f.minY), f.maxY - w.frame.height)
      }
      w.setFrameOrigin(origin)
    }
    w.makeKeyAndOrderFront(nil)
    return true
  }

  static func adopt(_ w: NSWindow, messenger: FlutterBinaryMessenger) {
    main = w
    // Hidden behind the splash until Flutter has drawn its first frame.
    if !Splash.shared.finished { w.alphaValue = 0 }
    w.setFrame(NSRect(x: 0, y: 0, width: 1200, height: 800), display: true)
    w.center()
    // As narrow as a phone: the layout steps down to one column.
    w.minSize = NSSize(width: 360, height: 480)

    // Content runs under a transparent title bar; the app pads its top rows.
    w.titleVisibility = .hidden
    w.titlebarAppearsTransparent = true
    w.styleMask.insert(.fullSizeContentView)
    w.isMovableByWindowBackground = true
    // A taller title bar, as Finder's and Safari's: an empty unified toolbar
    // centers the window's buttons lower, and the app's title row with them
    // (titleLine in window_layout.dart).
    let toolbar = NSToolbar(identifier: "helmy")
    toolbar.showsBaselineSeparator = false
    w.toolbar = toolbar
    w.toolbarStyle = .unifiedCompact

    // Files dropped on it, told to Dart as desktop_drop tells them: the
    // plugin finds its window through a view of its own, which there is not.
    if let view = flutterView(in: w) {
      let channel = FlutterMethodChannel(name: "desktop_drop", binaryMessenger: messenger)
      let target = HelmyDropTarget(frame: view.bounds, channel: channel)
      target.autoresizingMask = [.width, .height]
      view.addSubview(target)
      channel.setMethodCallHandler(target.handle(_:result:))
      dropTarget = target
    }

    // In sight or not: focused (on top, being looked at), or not focused or
    // in the Dock. What a notification was about is seen once it is in sight.
    for (name, seen) in [
      (NSWindow.didBecomeKeyNotification, true),
      (NSWindow.didResignKeyNotification, false),
      (NSWindow.didMiniaturizeNotification, false),
    ] {
      NotificationCenter.default.addObserver(forName: name, object: w, queue: .main) { _ in
        Notifier.shared.tell("inSight", seen)
      }
    }

    // Full screen hides the window's buttons; the app's title row moves left
    // into their place.
    for (name, on) in [
      (NSWindow.willEnterFullScreenNotification, true),
      (NSWindow.willExitFullScreenNotification, false),
    ] {
      NotificationCenter.default.addObserver(forName: name, object: w, queue: .main) { _ in
        Notifier.shared.tell("fullScreen", on)
      }
    }
    if let pending = compactAsked { setCompact(pending) }
  }

  /// Asked before the window was made: applied when it is.
  private static var compactAsked: Bool?

  /// On: the first run's window, small and of one size, no full screen. Off:
  /// the usual window, resizable, at its usual size.
  static func setCompact(_ on: Bool) {
    guard let w = main else {
      compactAsked = on
      return
    }
    compactAsked = nil
    if on {
      w.styleMask.remove(.resizable)
      w.collectionBehavior.remove(.fullScreenPrimary)
      w.collectionBehavior.insert(.fullScreenNone)
    } else {
      w.styleMask.insert(.resizable)
      w.collectionBehavior.remove(.fullScreenNone)
      w.collectionBehavior.insert(.fullScreenPrimary)
    }
    w.standardWindowButton(.zoomButton)?.isEnabled = !on
    w.setContentSize(on ? NSSize(width: 620, height: 700) : NSSize(width: 1200, height: 800))
    w.center()
  }

  /// The close button with keep-running on: hidden, so the engine and every
  /// session behind it keep running; the Dock icon brings it back.
  static func hide() {
    main?.orderOut(nil)
  }
}

/// Files dragged onto a window, told over the desktop_drop channel as that
/// plugin tells them (its own target is not public): where the pointer is,
/// and on drop each file's path, a bookmark outside the app's container, and
/// whether it is a folder. File promises (from browsers, Mail) are received
/// into a folder of their own.
final class HelmyDropTarget: NSView {
  private let channel: FlutterMethodChannel
  private let itemsLock = NSLock()

  init(frame: NSRect, channel: FlutterMethodChannel) {
    self.channel = channel
    super.init(frame: frame)
    var types = NSFilePromiseReceiver.readableDraggedTypes.map { NSPasteboard.PasteboardType($0) }
    types.append(.fileURL)
    types.append(NSPasteboard.PasteboardType("NSFilenamesPboardType"))
    registerForDraggedTypes(types)
  }

  required init?(coder: NSCoder) { fatalError("not from a nib") }

  /// Clicks and the rest go to Flutter's view beneath: only drags stop here.
  override func hitTest(_ point: NSPoint) -> NSView? { nil }


  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let map = call.arguments as? NSDictionary,
          let bookmark = (map["apple-bookmark"] as? FlutterStandardTypedData)?.data
    else { return result(FlutterMethodNotImplemented) }
    var stale = false
    let url = try? URL(
      resolvingBookmarkData: bookmark, options: [.withSecurityScope], relativeTo: nil,
      bookmarkDataIsStale: &stale)
    switch call.method {
    case "startAccessingSecurityScopedResource":
      result(url?.startAccessingSecurityScopedResource() ?? false)
    case "stopAccessingSecurityScopedResource":
      url?.stopAccessingSecurityScopedResource()
      result(true)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
    channel.invokeMethod("entered", arguments: point(sender.draggingLocation))
    return .copy
  }

  override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
    channel.invokeMethod("updated", arguments: point(sender.draggingLocation))
    return .copy
  }

  override func draggingExited(_ sender: NSDraggingInfo?) {
    channel.invokeMethod("exited", arguments: nil)
  }

  private lazy var queue: OperationQueue = {
    let q = OperationQueue()
    q.qualityOfService = .userInitiated
    return q
  }()

  override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
    let pb = sender.draggingPasteboard
    var items: [[String: Any]] = []
    var seen = Set<String>()
    let group = DispatchGroup()

    func push(_ url: URL, fromPromise: Bool) {
      itemsLock.lock(); defer { itemsLock.unlock() }
      let path = url.path
      if !seen.insert(path).inserted { return }
      let folder = (try? url.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
      let bundle = Bundle.main.bundleIdentifier ?? ""
      let container = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Containers/\(bundle)", isDirectory: true).path
      let inside = path.hasPrefix(container) || path.hasPrefix(FileManager.default.temporaryDirectory.path)
      let mark: Any = inside
        ? NSNull()
        : ((try? url.bookmarkData(options: [.withSecurityScope], includingResourceValuesForKeys: nil, relativeTo: nil)) ?? NSNull())
      items.append(["path": path, "apple-bookmark": mark, "isDirectory": folder, "fromPromise": fromPromise])
    }

    let urls = (pb.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    let legacy = (pb.propertyList(forType: NSPasteboard.PasteboardType("NSFilenamesPboardType")) as? [String]) ?? []
    if !urls.isEmpty || !legacy.isEmpty {
      urls.forEach { push($0, fromPromise: false) }
      legacy.forEach { push(URL(fileURLWithPath: $0), fromPromise: false) }
    } else if let receivers = pb.readObjects(forClasses: [NSFilePromiseReceiver.self], options: nil) as? [NSFilePromiseReceiver] {
      let dest = FileManager.default.temporaryDirectory
        .appendingPathComponent("Drops/\(UUID().uuidString)", isDirectory: true)
      try? FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
      for r in receivers {
        group.enter()
        r.receivePromisedFiles(atDestination: dest, options: [:], operationQueue: queue) { url, error in
          defer { group.leave() }
          if error == nil { push(url, fromPromise: true) }
        }
      }
    }
    group.notify(queue: .main) { self.channel.invokeMethod("performOperation_macos", arguments: items) }
    return true
  }

  private func point(_ location: NSPoint) -> [CGFloat] {
    let p = convert(location, from: nil)
    return [p.x, bounds.height - p.y]
  }
}

/// The window Helmy shows while it starts, before Flutter has drawn anything:
/// Helmy dreaming on a card, breathing, with its name. It follows the theme
/// set in Helmy (read from its settings, since Dart is not running yet), stays
/// at least four seconds, and fades out when Dart says
/// it is ready, or after a while regardless.
final class Splash {
  static let shared = Splash()

  /// Long enough to see Helmy breathe a little: the owner's choice.
  static let minimum: TimeInterval = 4.0
  private var window: NSWindow?
  private var status: NSTextField?
  private var shownAt = Date()

  /// What Helmy is doing as it starts, as it says it; only real steps.
  func say(_ text: String) {
    status?.stringValue = text
  }
  private var done: (() -> Void)?

  func show(then: @escaping () -> Void) {
    done = then
    let dark = Splash.isDark()
    let size = NSSize(width: 320, height: 440)
    let w = NSWindow(
      contentRect: NSRect(origin: .zero, size: size), styleMask: [.borderless],
      backing: .buffered, defer: false)
    w.isOpaque = false
    w.backgroundColor = .clear
    w.hasShadow = true
    w.level = .floating
    w.isReleasedWhenClosed = false

    let card = NSView(frame: NSRect(origin: .zero, size: size))
    card.wantsLayer = true
    card.layer?.cornerRadius = 28
    card.layer?.backgroundColor = (dark ? NSColor.black : NSColor.white).cgColor
    card.layer?.borderWidth = 0.5
    card.layer?.borderColor = NSColor(white: dark ? 1 : 0, alpha: 0.12).cgColor

    let side: CGFloat = 220
    let picture = NSImageView(
      frame: NSRect(x: (size.width - side) / 2, y: 178, width: side, height: side))
    picture.image = NSImage(named: "SplashHelmy")
    picture.imageScaling = .scaleProportionallyUpOrDown
    picture.wantsLayer = true
    card.addSubview(picture)

    let ink = dark ? NSColor.white : NSColor.black
    let name = NSTextField(labelWithString: "Helmy")
    name.font = .systemFont(ofSize: 22, weight: .semibold)
    name.textColor = ink
    name.alignment = .center
    name.frame = NSRect(x: 0, y: 128, width: size.width, height: 30)
    card.addSubview(name)

    let tagline = NSTextField(labelWithString: "Dream it, do it.")
    tagline.font = .systemFont(ofSize: 13)
    tagline.textColor = ink.withAlphaComponent(0.55)
    tagline.alignment = .center
    tagline.frame = NSRect(x: 0, y: 104, width: size.width, height: 20)
    card.addSubview(tagline)

    // The version, read from the app itself.
    if let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String {
      let version = NSTextField(labelWithString: "Version \(v)")
      version.font = .systemFont(ofSize: 11)
      version.textColor = ink.withAlphaComponent(0.4)
      version.alignment = .center
      version.frame = NSRect(x: 0, y: 84, width: size.width, height: 16)
      card.addSubview(version)
    }

    let step = NSTextField(labelWithString: "Starting…")
    step.font = .systemFont(ofSize: 11)
    step.textColor = ink.withAlphaComponent(0.55)
    step.alignment = .center
    step.frame = NSRect(x: 0, y: 66, width: size.width, height: 16)
    card.addSubview(step)
    status = step

    // At the foot, as the sites have it: the mark, "Powered by Mittolabs",
    // then the notice, small and quiet.
    let mark = NSImageView()
    mark.image = NSImage(named: dark ? "MittolabsWhite" : "Mittolabs")
    mark.imageScaling = .scaleProportionallyUpOrDown
    let powered = NSTextField(labelWithAttributedString: {
      let s = NSMutableAttributedString(
        string: "Powered by ",
        attributes: [.font: NSFont.systemFont(ofSize: 12), .foregroundColor: ink.withAlphaComponent(0.55)])
      s.append(NSAttributedString(
        string: "Mittolabs",
        attributes: [.font: NSFont.systemFont(ofSize: 12, weight: .semibold), .foregroundColor: ink]))
      return s
    }())
    powered.sizeToFit()
    let markSide: CGFloat = 16
    let rowWidth = markSide + 6 + powered.frame.width
    let rowX = (size.width - rowWidth) / 2
    mark.frame = NSRect(x: rowX, y: 44, width: markSide, height: markSide * 87 / 96)
    powered.frame.origin = NSPoint(x: rowX + markSide + 6, y: 42)
    card.addSubview(mark)
    card.addSubview(powered)

    let year = Calendar.current.component(.year, from: Date())
    let notice = NSTextField(labelWithString: "© \(year) Mittolabs · BSD license")
    notice.font = .systemFont(ofSize: 11)
    notice.textColor = ink.withAlphaComponent(0.4)
    notice.alignment = .center
    notice.frame = NSRect(x: 0, y: 20, width: size.width, height: 16)
    card.addSubview(notice)

    w.contentView = card
    w.center()
    w.orderFrontRegardless()
    window = w
    shownAt = Date()

    // Breathing: a slow rise and fall, scaled from the picture's middle.
    if let layer = picture.layer {
      let frame = layer.frame
      layer.anchorPoint = CGPoint(x: 0.5, y: 0.5)
      layer.frame = frame
      let breathe = CABasicAnimation(keyPath: "transform.scale")
      breathe.fromValue = 1.0
      breathe.toValue = 1.035
      breathe.duration = 1.6
      breathe.autoreverses = true
      breathe.repeatCount = .infinity
      breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
      layer.add(breathe, forKey: "breathe")
    }

    // If Dart never says it is ready, the app still shows.
    DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in self?.finish() }
  }

  /// Faded out: the main window shows from here, made before or after.
  private(set) var finished = false

  /// Dart is ready: fade out, no sooner than [minimum] after showing.
  func finish() {
    guard let w = window else { return }
    say("Ready")
    window = nil
    let wait = max(0, Splash.minimum - Date().timeIntervalSince(shownAt))
    DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
      self?.finished = true
      self?.done?()
      self?.done = nil
      NSAnimationContext.runAnimationGroup({ context in
        context.duration = 0.4
        w.animator().alphaValue = 0
      }, completionHandler: { w.close() })
    }
  }

  /// The theme set in Helmy: light, dark, or the system's.
  private static func isDark() -> Bool {
    let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)
      .first?.appendingPathComponent(Bundle.main.bundleIdentifier ?? "")
      .appendingPathComponent("settings.json")
    if let url = support, let data = try? Data(contentsOf: url),
      let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
      let theme = json["theme"] as? String
    {
      if theme == "light" { return false }
      if theme == "dark" { return true }
    }
    return NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
  }
}

/// Notifications and the dock badge for the Dart side, over "helmy/notify".
/// A click on a notification brings the app forward and tells Dart which
/// session it was about.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
  static let shared = Notifier()
  private var channel: FlutterMethodChannel?

  /// Tells the Dart side something about the window.
  func tell(_ method: String, _ arguments: Any?) {
    channel?.invokeMethod(method, arguments: arguments)
  }

  func attach(to messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: "helmy/notify", binaryMessenger: messenger)
    self.channel = channel
    UNUserNotificationCenter.current().delegate = self
    channel.setMethodCallHandler { [weak self] call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "ready":
        Splash.shared.finish()
        result(nil)
      case "splash":
        Splash.shared.say(args["text"] as? String ?? "")
        result(nil)
      case "notify":
        let banner = args["banner"] as? Bool ?? true
        let sound = args["sound"] as? Bool ?? true
        if banner {
          self?.post(
            title: args["title"] as? String ?? "",
            body: args["body"] as? String ?? "",
            sessionId: args["sessionId"] as? String ?? "",
            thumbsUp: args["thumbsUp"] as? Bool ?? false,
            sound: sound)
        } else if sound {
          NSSound(named: "Glass")?.play()
        }
        result(nil)
      case "playSound":
        NSSound(named: args["name"] as? String ?? "Pop")?.play()
        result(nil)
      case "quitGuard":
        AppDelegate.guardQuit = args["on"] as? Bool ?? false
        result(nil)
      case "copyImage":
        // Flutter's clipboard holds text only; a picture goes through AppKit.
        let path = args["path"] as? String ?? ""
        if let image = NSImage(contentsOfFile: path) {
          NSPasteboard.general.clearContents()
          result(NSPasteboard.general.writeObjects([image]))
        } else {
          result(false)
        }
      case "pasteImage":
        // A picture on the clipboard, saved where Dart says, as PNG.
        let dest = args["path"] as? String ?? ""
        guard let image = NSImage(pasteboard: NSPasteboard.general),
              let tiff = image.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]) else {
          result(nil)
          return
        }
        do {
          try png.write(to: URL(fileURLWithPath: dest))
          result(dest)
        } catch {
          result(nil)
        }
      case "openAtLogin":
        if #available(macOS 13.0, *) {
          if let on = args["on"] as? Bool {
            do {
              if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch {
              result(FlutterError(code: "login", message: error.localizedDescription, details: nil))
              return
            }
          }
          result(SMAppService.mainApp.status == .enabled)
        } else {
          result(nil)
        }
      case "keepRunning":
        AppDelegate.keepRunning = args["on"] as? Bool ?? true
        result(nil)
      case "compactWindow":
        // The first run: a small window of one size; after it, the usual one.
        HelmyWindow.setCompact(args["on"] as? Bool ?? false)
        result(nil)
      case "hideMain":
        // The close button, with keep-running on.
        HelmyWindow.hide()
        result(nil)
      case "tabWindowReady":
        result(HelmyWindow.tabWindowReady(
          title: args["title"] as? String ?? "", atPointer: args["atPointer"] as? Bool ?? false,
          kind: args["kind"] as? String ?? "tab"))
      case "noDrag":
        let r = args["rect"] as? [Double]
        HelmyWindow.setNoDrag(
          view: (args["view"] as? NSNumber)?.int64Value ?? -1, id: args["id"] as? String ?? "",
          rect: r.map { NSRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) })
        result(nil)
      case "pointerOverMain":
        // A tab's window dragged back: whether the pointer is over the main
        // window, showing and not hidden by another of Helmy's in front.
        guard let main = HelmyWindow.main, main.isVisible, !main.isMiniaturized else { return result(false) }
        let p = NSEvent.mouseLocation
        let number = NSWindow.windowNumber(at: p, belowWindowWithWindowNumber: 0)
        result(NSMouseInRect(p, main.frame, false) && (number == main.windowNumber || number == 0))
      case "notificationsAllowed":
        // Whether macOS lets Helmy notify: false only when the user said no
        // (not before it was ever asked).
        UNUserNotificationCenter.current().getNotificationSettings { s in
          DispatchQueue.main.async { result(s.authorizationStatus != .denied) }
        }
      case "isActive":
        // In front and showing: a hidden or minimized window is not in sight,
        // though the app may still be the active one.
        let window = HelmyWindow.main
        result(NSApp.isActive && (window?.isVisible ?? false) && !(window?.isMiniaturized ?? true))
      case "clearNotification":
        // A session's notification, gone from Notification Center once seen.
        let id = args["sessionId"] as? String ?? ""
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [id])
        result(nil)
      case "badge":
        let count = args["count"] as? Int ?? 0
        NSApp.dockTile.badgeLabel = count > 0 ? "\(count)" : nil
        result(nil)
      case "dictate":
        // Speech from the microphone, as words while it is spoken.
        if args["on"] as? Bool == true {
          Dictation.shared.start { result($0) }
        } else {
          Dictation.shared.stop()
          result(nil)
        }
      case "speak":
        // Words said aloud in the Mac's own voice; told when they end.
        Speaker.shared.say(args["text"] as? String ?? "")
        result(nil)
      case "stopSpeaking":
        Speaker.shared.stop()
        result(nil)
      case "transcribe":
        // A sound file's words, recognized on this Mac.
        Transcriber.transcribe(path: args["path"] as? String ?? "") { text, error in
          if let text { result(text) } else {
            result(FlutterError(code: "transcribe", message: error, details: nil))
          }
        }
      case "titleBarDoubleClick":
        // What a double-click on a title bar does, as set in Desktop & Dock.
        let window = NSApp.mainWindow ?? HelmyWindow.main
        switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
        case "Minimize": window?.performMiniaturize(nil)
        case "None": break
        default: window?.performZoom(nil)
        }
        result(nil)
      case "face":
        DockFace.shared.show(args["face"] as? String)
        result(nil)
      case "snapWindows":
        result(Snapshots.windows())
      case "snapCapture":
        // Off the main thread: screencapture takes a moment.
        let id = args["id"] as? Int ?? 0
        let path = args["path"] as? String ?? ""
        DispatchQueue.global(qos: .userInitiated).async {
          let ok = Snapshots.capture(id, to: path)
          DispatchQueue.main.async { result(ok) }
        }
      case "snapText":
        let pid = args["pid"] as? Int ?? 0
        let title = args["title"] as? String ?? ""
        DispatchQueue.global(qos: .userInitiated).async {
          let text = Snapshots.text(pid: pid, title: title)
          DispatchQueue.main.async { result(text) }
        }
      case "snapAllowed":
        result(["record": Snapshots.canRecord(), "read": Snapshots.trusted(prompt: false)])
      case "snapAskRecord":
        result(Snapshots.askRecord())
      case "snapAskRead":
        result(Snapshots.trusted(prompt: true))
      case "snapKeys":
        Snapshots.shared.onKeys = { [weak self] w in self?.tell("snapshot", w) }
        var extra: (String, NSEvent.ModifierFlags)? = nil
        if let ch = args["char"] as? String, !ch.isEmpty {
          var mods: NSEvent.ModifierFlags = []
          if args["cmd"] as? Bool ?? false { mods.insert(.command) }
          if args["shift"] as? Bool ?? false { mods.insert(.shift) }
          if args["alt"] as? Bool ?? false { mods.insert(.option) }
          extra = (ch.lowercased(), mods)
        }
        result(Snapshots.shared.keys(args["on"] as? Bool ?? false, extra: extra))
      case "mac":
        MacActions.run(args, result)
      case "activate":
        NSApp.activate(ignoringOtherApps: true)
        result(nil)
      case "apps":
        // Which of these apps (by bundle id) are installed: where, their
        // name, when last used, and their icon. Off the main thread: asking
        // Spotlight for the dates can take a moment.
        let ids = args["ids"] as? [String] ?? []
        DispatchQueue.global(qos: .userInitiated).async {
          let found = ids.compactMap { Notifier.app($0) }
          DispatchQueue.main.async { result(found) }
        }
      case "webSnapshot":
        // A picture of the page in the Preview panel, as PNG, at the
        // screen's sharpness; nil when there is none.
        Notifier.snapshot(path: args["path"] as? String ?? "") { result($0) }
      case "webPage":
        // The page in the Preview panel: the largest web view in the window.
        result(Notifier.webPage(args["do"] as? String ?? "", args))
      case "vaultSet":
        // A secret kept in the login Keychain, never on disk in the clear.
        result(Vault.set(args["account"] as? String ?? "", args["value"] as? String ?? ""))
      case "vaultGet":
        result(Vault.get(args["account"] as? String ?? ""))
      case "vaultDelete":
        result(Vault.delete(args["account"] as? String ?? ""))
      case "keysTo":
        // The keyboard to Helmy's own view (which passes keys on to the page
        // it means them for) or back to the web view that had it.
        result(Notifier.keysTo(args["to"] as? String ?? "app"))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// The web view the keyboard was taken from, to give it back.
  private static weak var keysFrom: NSView?

  /// Moves the keyboard: "app", from a web view to the Flutter view of its
  /// window (macOS hands some keys, the arrows, Esc, Enter, to neither
  /// otherwise); "page", back to that web view. True when it moved.
  static func keysTo(_ to: String) -> Bool {
    guard let w = NSApp.keyWindow else { return false }
    if to == "page" {
      guard let web = keysFrom, web.window === w else { return false }
      return w.makeFirstResponder(web)
    }
    var v = w.firstResponder as? NSView
    while let x = v, !(x is WKWebView) { v = x.superview }
    guard let web = v, let flutter = HelmyWindow.flutterView(in: w) else { return false }
    keysFrom = web
    return w.makeFirstResponder(flutter)
  }

  /// The largest web view in the main window: the Preview panel's page.
  static func previewWebView() -> WKWebView? {
    func all(_ v: NSView) -> [WKWebView] {
      (v as? WKWebView).map { [$0] } ?? v.subviews.flatMap(all)
    }
    guard let root = (NSApp.mainWindow ?? HelmyWindow.main)?.contentView else { return nil }
    return all(root).max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
  }

  /// Saves a picture of the Preview panel's page to [path]; the path, or nil.
  static func snapshot(path: String, done: @escaping (String?) -> Void) {
    guard let web = previewWebView() else { return done(nil) }
    web.takeSnapshot(with: nil) { image, _ in
      guard let image, let tiff = image.tiffRepresentation,
            let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
      else { return done(nil) }
      do {
        try png.write(to: URL(fileURLWithPath: path))
        done(path)
      } catch {
        done(nil)
      }
    }
  }

  /// Does [action] to the largest web view in the main window (the Preview
  /// panel's): its inspector, its zoom, a reload past the cache, or the
  /// appearance the page sees. False when there is no page.
  /// An installed app by bundle id: its path, name, when it was last used
  /// (milliseconds since 1970, or nil when macOS has not recorded it) and
  /// its icon as a 64-pixel PNG.
  static func app(_ id: String) -> [String: Any]? {
    guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return nil }
    var out: [String: Any] = ["id": id, "path": url.path]
    let name = FileManager.default.displayName(atPath: url.path)
    out["name"] = name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    if let item = NSMetadataItem(url: url),
       let used = item.value(forAttribute: "kMDItemLastUsedDate") as? Date {
      out["lastUsed"] = Int(used.timeIntervalSince1970 * 1000)
    }
    let icon = NSWorkspace.shared.icon(forFile: url.path)
    let size = NSSize(width: 64, height: 64)
    if let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0) {
      NSGraphicsContext.saveGraphicsState()
      NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
      icon.draw(in: NSRect(origin: .zero, size: size))
      NSGraphicsContext.restoreGraphicsState()
      if let png = rep.representation(using: .png, properties: [:]) {
        out["icon"] = FlutterStandardTypedData(bytes: png)
      }
    }
    return out
  }

  static func webPage(_ action: String, _ args: [String: Any]) -> Bool {
    func all(_ v: NSView) -> [WKWebView] {
      (v as? WKWebView).map { [$0] } ?? v.subviews.flatMap(all)
    }
    guard let root = (NSApp.mainWindow ?? HelmyWindow.main)?.contentView,
          let web = all(root).max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
    else { return false }
    switch action {
    case "inspect":
      // WebKit's own inspector, as Safari opens it: developer extras on for
      // the page, then shown.
      if #available(macOS 13.3, *) { web.isInspectable = true }
      web.configuration.preferences.setValue(true, forKey: "developerExtrasEnabled")
      guard let inspector = web.perform(NSSelectorFromString("_inspector"))?.takeUnretainedValue() as? NSObject,
            inspector.responds(to: NSSelectorFromString("show"))
      else { return false }
      inspector.perform(NSSelectorFromString("show"))
      // Docked to the page; without this some versions open it nowhere.
      if inspector.responds(to: NSSelectorFromString("attach")) {
        inspector.perform(NSSelectorFromString("attach"))
      }
      return true
    case "inspecting":
      // Whether the inspector is showing, so a press is never reported as
      // working when it did not.
      guard let inspector = web.perform(NSSelectorFromString("_inspector"))?.takeUnretainedValue() as? NSObject,
            inspector.responds(to: NSSelectorFromString("isVisible"))
      else { return false }
      return inspector.value(forKey: "visible") as? Bool ?? false
    case "zoom":
      web.pageZoom = CGFloat(args["zoom"] as? Double ?? 1)
      return true
    case "hardReload":
      web.reloadFromOrigin()
      return true
    case "appearance":
      switch args["appearance"] as? String {
      case "light": web.appearance = NSAppearance(named: .aqua)
      case "dark": web.appearance = NSAppearance(named: .darkAqua)
      default: web.appearance = nil
      }
      return true
    default:
      return false
    }
  }

  /// Helmy's thumbs up as a notification picture. macOS moves an attachment's
  /// file into its own store, so each notification gets a fresh copy.
  private static func thumbsUp() -> UNNotificationAttachment? {
    guard let image = NSImage(named: "ThumbsUp"), let tiff = image.tiffRepresentation,
          let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
    else { return nil }
    let file = FileManager.default.temporaryDirectory
      .appendingPathComponent("thumbs-up-\(UUID().uuidString).png")
    do {
      try png.write(to: file)
      return try UNNotificationAttachment(identifier: "thumbs-up", url: file)
    } catch {
      return nil
    }
  }

  private func post(title: String, body: String, sessionId: String, thumbsUp: Bool, sound: Bool) {
    let center = UNUserNotificationCenter.current()
    center.requestAuthorization(options: [.alert, .sound, .badge]) { granted, _ in
      guard granted else { return }
      let content = UNMutableNotificationContent()
      content.title = title
      content.body = body
      content.sound = sound ? .default : nil
      content.userInfo = ["sessionId": sessionId]
      if thumbsUp, let picture = Notifier.thumbsUp() {
        content.attachments = [picture]
      }
      // One notification per session: a newer one replaces the older.
      center.add(UNNotificationRequest(identifier: sessionId, content: content, trigger: nil))
    }
  }

  // Shown even while the app is in front: Dart only asks when the session in
  // question is not the one on screen.
  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    willPresent notification: UNNotification,
    withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
  ) {
    completionHandler(notification.request.content.sound == nil ? [.banner] : [.banner, .sound])
  }

  func userNotificationCenter(
    _ center: UNUserNotificationCenter,
    didReceive response: UNNotificationResponse,
    withCompletionHandler completionHandler: @escaping () -> Void
  ) {
    let sessionId = response.notification.request.content.userInfo["sessionId"] as? String
    DispatchQueue.main.async {
      NSApp.activate(ignoringOtherApps: true)
      HelmyWindow.show()
      if let sessionId { self.channel?.invokeMethod("open", arguments: sessionId) }
    }
    completionHandler()
  }
}

/// Helmy's face in the Dock, changed with what it is doing: waking up,
/// thinking,
/// answering, needs you, working in the background, done, went wrong,
/// offline, dozing.
/// Drawn exactly as macOS draws the app icon (the same tile, the head at the
/// same size and place, white or black by the Mac's icon style), so only the
/// face changes. No face is the app icon itself.
final class DockFace {
  static let shared = DockFace()
  private var face: String?
  private var watching: NSKeyValueObservation?

  func show(_ name: String?) {
    if watching == nil {
      // Redrawn when the Mac switches between light and dark.
      watching = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
        DispatchQueue.main.async { self?.draw() }
      }
    }
    guard name != face else { return }
    face = name
    draw()
  }

  /// The Dock's icons follow "Icon & widget style" in System Settings, not
  /// the light or dark appearance: they stay light unless that says dark.
  private var darkIcons: Bool {
    let style = UserDefaults.standard.string(forKey: "AppleIconAppearanceTheme") ?? ""
    if style.contains("Dark") { return true }
    if style.contains("Automatic") {
      return NSApp.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
    }
    return false
  }

  private func draw() {
    guard let name = face, let head = NSImage(named: "Face-\(name)") else {
      NSApp.applicationIconImage = nil
      return
    }
    let dark = darkIcons
    let size: CGFloat = 1024
    let icon = NSImage(size: NSSize(width: size, height: size), flipped: false) { _ in
      // macOS's icon grid: an 824-point rounded square, centered.
      let shape = NSBezierPath(
        roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
      (dark ? NSColor(white: 17.0 / 255, alpha: 1) : NSColor.white).setFill()
      shape.fill()
      shape.addClip()
      // The faces are laid out like the app icon's layer (a 1024 canvas, the
      // head inside 86% of the tile, centred), so one drawn over the whole
      // canvas lands on the icon's head exactly. The same head on both tiles;
      // the dark tile is #111111, not black, so the helmet's edge still shows.
      NSAppearance(named: dark ? .darkAqua : .aqua)!.performAsCurrentDrawingAppearance {
        head.draw(
          in: NSRect(x: 0, y: 0, width: 1024, height: 1024), from: .zero, operation: .sourceOver,
          fraction: 1)
      }
      return true
    }
    NSApp.applicationIconImage = icon
  }
}

/// Speech in a sound file, as text, by macOS's own recognizer: on this Mac
/// when it can (the sound never leaves it), in the user's language. Asks the
/// user's permission the first time.
enum Transcriber {
  static func transcribe(path: String, done: @escaping (String?, String?) -> Void) {
    let finish = { (text: String?, error: String?) in
      DispatchQueue.main.async { done(text, error) }
    }
    SFSpeechRecognizer.requestAuthorization { status in
      guard status == .authorized else {
        return finish(nil, "Speech recognition is not allowed for Helmy.")
      }
      guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable else {
        return finish(nil, "Speech recognition is not available.")
      }
      let request = SFSpeechURLRecognitionRequest(url: URL(fileURLWithPath: path))
      request.shouldReportPartialResults = false
      // Names it would not know, spelled as they are.
      request.contextualStrings = ["Helmy", "Mittolabs"]
      if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
      var answered = false
      recognizer.recognitionTask(with: request) { result, error in
        if answered { return }
        if let result, result.isFinal {
          answered = true
          finish(result.bestTranscription.formattedString, nil)
        } else if let error {
          answered = true
          // No speech in it is an empty transcript, not a failure.
          let nsError = error as NSError
          if nsError.code == 1110 { finish("", nil) } else { finish(nil, error.localizedDescription) }
        }
      }
    }
  }
}

/// Dictation: the microphone, recognized as it is spoken, on this Mac where
/// it can be. Each change of the words goes to Dart ("dictation": text, and
/// whether it is final); a pause of a second and a half ends what was said
/// ("final"), and listening stops.
final class Dictation {
  static let shared = Dictation()
  private var engine = AVAudioEngine()
  private var request: SFSpeechAudioBufferRecognitionRequest?
  private var task: SFSpeechRecognitionTask?
  private var quiet: Timer?
  private var said = ""

  /// The recognizer of macOS 26 (SpokenWords), where it can be used.
  private var newer: AnyObject?
  /// Names the older recognizer should know, beside Helmy's own.
  private var names: [String] = []
  /// Each start and stop, so a start still getting ready knows it is over.
  private var turn = 0

  /// Whether a pause only ends a sentence, and listening goes on (Hands).
  private var goesOn = false
  private var tell: (String, Bool) -> Void = Dictation.toChat
  private var speaking: (Bool) -> Void = { _ in }

  /// For Hands: the sound, to tell whose voice a sentence was in, and where
  /// the sentence being said began in it.
  let sound = HeardSound()
  private var began = 0

  /// How much the last sentence told sounded like the person (VoicePrint),
  /// and its id there: nil when it could not tell.
  private(set) var voice: (score: Float?, id: Int?, seconds: Double) = (nil, nil, 0)
  private static let toChat: (String, Bool) -> Void = { text, last in
    Notifier.shared.tell("dictation", ["text": text, "final": last])
  }

  /// Starts listening; [done] gets nil, or why it could not.
  func start(
    goesOn: Bool = false, names: [String] = [], tell: ((String, Bool) -> Void)? = nil,
    speaking: @escaping (Bool) -> Void = { _ in },
    _ done: @escaping (String?) -> Void
  ) {
    stop()
    self.goesOn = goesOn
    self.names = names
    self.speaking = speaking
    let mine = turn
    self.tell = tell ?? Dictation.toChat
    SFSpeechRecognizer.requestAuthorization { status in
      guard status == .authorized else {
        return DispatchQueue.main.async { done("Speech recognition is not allowed for Helmy. Allow it in System Settings, Privacy & Security, Speech Recognition.") }
      }
      AVCaptureDevice.requestAccess(for: .audio) { allowed in
        DispatchQueue.main.async {
          guard allowed else {
            return done("Helmy may not use the microphone. Allow it in System Settings, Privacy & Security, Microphone.")
          }
          self.begin(mine, done)
        }
      }
    }
  }

  /// With the newer recognizer where it can hear this language, else the older.
  private func begin(_ mine: Int, _ done: @escaping (String?) -> Void) {
    guard #available(macOS 26.0, *) else { return done(listen()) }
    Task { @MainActor in
      var words: SpokenWords?
      if let locale = await SpokenWords.ready() { words = await SpokenWords(locale) }
      // Stopped, or started again, while it got ready.
      guard mine == self.turn else {
        words?.stop()
        return done(nil)
      }
      guard let words else { return done(self.listen()) }
      self.said = ""
      words.changed = { [weak self] text in
        guard let self, !text.isEmpty, text != self.said else { return }
        self.said = text
        self.tell(text, false)
        self.waitForQuiet()
      }
      if self.goesOn {
        words.speaking = { [weak self] on in
          guard let self else { return }
          // A little before: the voice was heard a moment before it was told.
          if on { self.began = max(0, self.sound.now - 8_000) }
          self.speaking(on)
          // Told from the sound as it comes in: the timer needs the main thread.
          DispatchQueue.main.async { Ducker.shared.duck(on) }
        }
        words.ended = { [weak self] text in
          guard let self, self.newer === words else { return }
          self.quiet?.invalidate()
          self.said = ""
          let heard = self.sound.since(self.began)
          self.began = self.sound.now
          VoicePrint.shared.check(heard) { [weak self] score, id, seconds in
            guard let self, self.newer === words else { return }
            self.voice = (score, id, seconds)
            self.tell(text, true)
            self.voice = (nil, nil, 0)
          }
        }
      }
      words.failed = { [weak self] _ in
        guard let self, self.newer === words else { return }
        // The older one takes over, mid-conversation.
        words.stop()
        self.newer = nil
        self.hushMicrophone()
        if self.listen() != nil { self.stop() }
      }
      self.newer = words
      self.sound.clear()
      let sound = self.sound, hands = self.goesOn
      let why = self.openMicrophone { b in
        words.append(b)
        if hands { sound.append(b) }
      }
      words.filtered = self.filtered
      if why != nil { self.stop() }
      done(why)
    }
  }

  /// Whether the Mac's own sound is taken out of what the microphone hears.
  private var filtered = false

  /// Hands listens the whole time, so what the Mac plays is taken out: a
  /// song's words were once sent on as the person's (2026-12-16).
  private func openMicrophone(_ take: @escaping (AVAudioPCMBuffer) -> Void) -> String? {
    let why = goesOn && open(filtering: true, take) == nil ? nil : open(filtering: false, take)
    if why == nil {
      taking = take
      keepListening()
    }
    return why
  }

  /// Where the sound goes while listening, to open the microphone again.
  private var taking: ((AVAudioPCMBuffer) -> Void)?
  private var watch: Timer?
  /// When the microphone last sent sound (CFAbsoluteTime).
  private let lastSound = Locked(0.0)

  /// A microphone sends sound all the time, silence too: when none comes, it is
  /// gone, and it is opened again on the one the computer uses now. Earbuds
  /// taken off left Hands listening to nothing for good (2026-12-17); some
  /// earbuds start with the filter and send nothing at all (the same day).
  private func keepListening() {
    watch?.invalidate()
    let mine = turn
    watch = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] t in
      guard let self, self.turn == mine, let take = self.taking else { return t.invalidate() }
      guard CFAbsoluteTimeGetCurrent() - self.lastSound.withLock({ $0 }) > 1.2 else { return }
      // A filter that sent nothing is not tried again on the same microphone.
      let filtering = self.goesOn && !self.filtered
      NSLog("Helmy: the microphone sent nothing; opening it again\(filtering ? "" : " without the filter")")
      if !filtering || self.open(filtering: true, take) != nil {
        // None at all: it tries again in a moment, for one plugged in.
        _ = self.open(filtering: false, take)
      }
      if #available(macOS 26.0, *), let words = self.newer as? SpokenWords { words.filtered = self.filtered }
    }
  }

  private func open(filtering: Bool, _ take: @escaping (AVAudioPCMBuffer) -> Void) -> String? {
    // Made anew: one that filtered, or failed to, keeps its odd format.
    hushMicrophone()
    engine = AVAudioEngine()
    filtered = false
    let input = engine.inputNode
    if filtering {
      do { try input.setVoiceProcessingEnabled(true) } catch { return error.localizedDescription }
      // Turned up, what is left of the music would be heard again.
      input.isVoiceProcessingAGCEnabled = false
      if #available(macOS 14.0, *) {
        // What plays is turned down as little as macOS allows.
        input.voiceProcessingOtherAudioDuckingConfiguration = .init(
          enableAdvancedDucking: false, duckingLevel: .min)
      }
    }
    let format = input.outputFormat(forBus: 0)
    guard format.channelCount > 0, format.sampleRate > 0 else { return "There is no microphone." }
    let lastSound = self.lastSound
    // A moment to start in.
    lastSound.withLock { $0 = CFAbsoluteTimeGetCurrent() }
    input.installTap(onBus: 0, bufferSize: 1024, format: format) { buffer, _ in
      lastSound.withLock { $0 = CFAbsoluteTimeGetCurrent() }
      if let one = Dictation.oneChannel(buffer) { take(one) }
    }
    engine.prepare()
    do { try engine.start() } catch {
      input.removeTap(onBus: 0)
      return "The microphone could not be started: \(error.localizedDescription)"
    }
    filtered = filtering
    return nil
  }

  /// The filter gives a channel for each microphone and more (9 on a MacBook
  /// Pro), all the same: the first is enough, and recognizers want one.
  private static func oneChannel(_ buffer: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
    guard buffer.format.channelCount > 2, let from = buffer.floatChannelData else { return buffer }
    guard let format = AVAudioFormat(standardFormatWithSampleRate: buffer.format.sampleRate, channels: 1),
          let one = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: buffer.frameLength),
          let to = one.floatChannelData
    else { return nil }
    one.frameLength = buffer.frameLength
    to[0].update(from: from[0], count: Int(buffer.frameLength))
    return one
  }

  private func hushMicrophone() {
    if engine.isRunning { engine.stop() }
    engine.inputNode.removeTap(onBus: 0)
  }

  private func listen() -> String? {
    guard let recognizer = SFSpeechRecognizer(), recognizer.isAvailable else {
      return "Speech recognition is not available right now."
    }
    let request = SFSpeechAudioBufferRecognitionRequest()
    request.shouldReportPartialResults = true
    request.contextualStrings = ["Helmy", "Mittolabs"] + names
    if recognizer.supportsOnDeviceRecognition { request.requiresOnDeviceRecognition = true }
    self.request = request
    said = ""
    if !engine.isRunning, let why = openMicrophone({ [weak self] in self?.request?.append($0) }) {
      return why
    }
    task = recognizer.recognitionTask(with: request) { [weak self] result, error in
      guard let self else { return }
      DispatchQueue.main.async {
        // Word of a sentence already ended.
        guard self.request === request else { return }
        if let result {
          self.said = result.bestTranscription.formattedString
          let last = result.isFinal
          self.tell(self.said, last)
          if last { self.ended() } else { self.waitForQuiet() }
        } else if error != nil {
          self.tell(self.said, true)
          self.ended(afterError: true)
        }
      }
    }
    return nil
  }

  /// The talk key was let go: what was said ends now, not after a pause.
  func settle() {
    guard let quiet, quiet.isValid else { return }
    quiet.fire()
  }

  /// A pause after words ends them.
  private func waitForQuiet() {
    quiet?.invalidate()
    // The newer recognizer tells the end of a sentence itself while it goes
    // on; this is for a room too loud to have silence in it.
    let wait = goesOn && newer != nil ? 2.5 : 1.5
    quiet = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
      guard let self, !self.said.isEmpty else { return }
      if #available(macOS 26.0, *), let words = self.newer as? SpokenWords {
        return words.settle { [weak self] text in
          guard let self, self.newer === words else { return }
          self.said = ""
          self.tell(text, true)
          if !self.goesOn { self.stop() }
        }
      }
      self.tell(self.said, true)
      self.ended()
    }
  }

  /// A sentence ended: the next is listened for, or it stops.
  private func ended(afterError: Bool = false) {
    guard goesOn else { return stop() }
    quiet?.invalidate()
    let old = request
    request = nil
    old?.endAudio()
    task?.cancel()
    task = nil
    // Silence for a while is an error to the recognizer: again, not at once.
    DispatchQueue.main.asyncAfter(deadline: .now() + (afterError ? 0.3 : 0)) { [weak self] in
      guard let self, self.goesOn, self.request == nil, self.engine.isRunning else { return }
      if self.listen() != nil { self.stop() }
    }
  }

  func stop() {
    turn += 1
    goesOn = false
    watch?.invalidate()
    watch = nil
    taking = nil
    Ducker.shared.up()
    quiet?.invalidate()
    quiet = nil
    hushMicrophone()
    if #available(macOS 26.0, *) { (newer as? SpokenWords)?.stop() }
    newer = nil
    request?.endAudio()
    task?.cancel()
    request = nil
    task = nil
  }
}

/// Words said aloud in the Mac's own voice ("spoken" to Dart when done).
final class Speaker: NSObject, AVSpeechSynthesizerDelegate {
  static let shared = Speaker()
  private let synth = AVSpeechSynthesizer()

  override init() {
    super.init()
    synth.delegate = self
  }

  func say(_ text: String) {
    synth.stopSpeaking(at: .immediate)
    guard !text.isEmpty else { return Notifier.shared.tell("spoken", true) }
    synth.speak(AVSpeechUtterance(string: text))
  }

  func stop() { synth.stopSpeaking(at: .immediate) }

  func speechSynthesizer(_ s: AVSpeechSynthesizer, didFinish u: AVSpeechUtterance) {
    Notifier.shared.tell("spoken", true)
  }

  func speechSynthesizer(_ s: AVSpeechSynthesizer, didCancel u: AVSpeechUtterance) {
    Notifier.shared.tell("spoken", false)
  }
}

/// About Helmy, from the app's menu: asks the app to show its own window.
final class About: NSObject {
  static let shared = About()

  static func take() {
    for item in NSApp.mainMenu?.items.first?.submenu?.items ?? []
    where item.action == #selector(NSApplication.orderFrontStandardAboutPanel(_:)) {
      item.target = About.shared
      item.action = #selector(About.show(_:))
    }
    // Help: the first-run tour, again.
    if let help = NSApp.mainMenu?.items.first(where: { $0.title == "Help" })?.submenu {
      let tour = NSMenuItem(title: "Show the Tour", action: #selector(About.tour(_:)), keyEquivalent: "")
      tour.target = About.shared
      help.insertItem(tour, at: 0)
    }
  }

  @objc func tour(_ sender: Any?) {
    NSApp.activate(ignoringOtherApps: true)
    Notifier.shared.tell("tour", true)
  }

  // The Mac's own About window: Helmy, its version, and the notice. The
  // open-source credits live on the site, not in the app.
  @objc func show(_ sender: Any?) {
    NSApp.activate(ignoringOtherApps: true)
    NSApp.orderFrontStandardAboutPanel(options: [
      .credits: NSAttributedString(string: ""),
      NSApplication.AboutPanelOptionKey(rawValue: "Copyright"):
        "© \(Calendar.current.component(.year, from: Date())) Mittolabs · BSD license",
    ])
  }


}


/// SnapShots: a window of any app, captured into the message being written,
/// with the text in it where macOS gives it (its accessibility data), as T3
/// Code has them. Both Shift keys together take the window in front.
final class Snapshots {
  static let shared = Snapshots()
  private var monitors: [Any] = []
  private var last = Date.distantPast
  var onKeys: (([String: Any]) -> Void)?

  /// Whether macOS lets Helmy see other apps' windows' pixels.
  static func canRecord() -> Bool { CGPreflightScreenCaptureAccess() }

  /// Asks for screen recording: macOS shows its prompt once, then only the
  /// settings pane grants it.
  static func askRecord() -> Bool { CGRequestScreenCaptureAccess() }

  /// Whether Helmy may read other apps' windows (and hear keys anywhere).
  static func trusted(prompt: Bool) -> Bool {
    let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: prompt] as CFDictionary
    return AXIsProcessTrustedWithOptions(options)
  }

  /// The windows on screen, front to back, other than the menu bar's and
  /// the Dock's: id, app, its process, title.
  static func windows(includeHelmy: Bool = false) -> [[String: Any]] {
    guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
      as? [[String: Any]] else { return [] }
    let me = ProcessInfo.processInfo.processIdentifier
    return list.compactMap { w in
      guard (w[kCGWindowLayer as String] as? Int) == 0,
            let id = w[kCGWindowNumber as String] as? Int,
            let pid = w[kCGWindowOwnerPID as String] as? Int32,
            let app = w[kCGWindowOwnerName as String] as? String,
            let bounds = w[kCGWindowBounds as String] as? [String: CGFloat],
            (bounds["Width"] ?? 0) > 80, (bounds["Height"] ?? 0) > 60
      else { return nil }
      if pid == me && !includeHelmy { return nil }
      return ["id": id, "pid": Int(pid), "app": app, "title": w[kCGWindowName as String] as? String ?? ""]
    }
  }

  /// The window in front of the app in front: what both Shift keys take.
  static func front() -> [String: Any]? {
    guard let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier else { return nil }
    return windows(includeHelmy: true).first { ($0["pid"] as? Int) == Int(pid) }
  }

  /// The window [id] as a PNG at [path]: its own pixels, not what covers it.
  static func capture(_ id: Int, to path: String) -> Bool {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
    p.arguments = ["-x", "-o", "-l\(id)", path]
    do { try p.run() } catch { return false }
    p.waitUntilExit()
    return p.terminationStatus == 0 && FileManager.default.fileExists(atPath: path)
  }

  /// The text in a window of [pid] titled [title] (else its focused one), as
  /// an outline of what is in it: roles, names, values. Nil when Helmy may
  /// not read it, or the app does not say. Stops at a second and a half.
  static func text(pid: Int, title: String) -> String? {
    guard trusted(prompt: false) else { return nil }
    let app = AXUIElementCreateApplication(pid_t(pid))
    AXUIElementSetMessagingTimeout(app, 1.0)
    func attr(_ e: AXUIElement, _ name: String) -> AnyObject? {
      var v: AnyObject?
      return AXUIElementCopyAttributeValue(e, name as CFString, &v) == .success ? v : nil
    }
    var window: AXUIElement?
    if let all = attr(app, kAXWindowsAttribute) as? [AXUIElement] {
      window = all.first { (attr($0, kAXTitleAttribute) as? String) == title }
    }
    if window == nil, let w = attr(app, kAXFocusedWindowAttribute) { window = (w as! AXUIElement) }
    guard let root = window else { return nil }
    let until = Date().addingTimeInterval(1.5)
    var lines: [String] = []
    func walk(_ e: AXUIElement, _ depth: Int) {
      if lines.count >= 600 || depth > 30 || Date() > until { return }
      let role = (attr(e, kAXRoleAttribute) as? String ?? "").replacingOccurrences(of: "AX", with: "")
      let words = [kAXTitleAttribute, kAXValueAttribute, kAXDescriptionAttribute]
        .compactMap { attr(e, $0) as? String }
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
      if !words.isEmpty {
        var seen = Set<String>()
        let unique = words.filter { seen.insert($0).inserted }
        lines.append(String(repeating: "  ", count: min(depth, 12)) + "- \(role): " + unique.joined(separator: " | "))
      }
      for child in attr(e, kAXChildrenAttribute) as? [AXUIElement] ?? [] { walk(child, depth + 1) }
    }
    walk(root, 0)
    return lines.isEmpty ? nil : lines.joined(separator: "\n")
  }

  /// Both Shift keys together, in any app: on or off. True when on and
  /// macOS lets Helmy hear keys in other apps.
  func keys(_ on: Bool, extra: (String, NSEvent.ModifierFlags)? = nil) -> Bool {
    for m in monitors { NSEvent.removeMonitor(m) }
    monitors = []
    guard on else { return false }
    // A shortcut of the user's own, beside both Shift keys.
    if let (char, mods) = extra {
      let press: (NSEvent) -> Bool = { [weak self] e in
        let held = e.modifierFlags.intersection([.command, .shift, .option, .control])
        guard held == mods, (e.charactersIgnoringModifiers ?? "").lowercased() == char,
              let self, Date().timeIntervalSince(self.last) > 0.8 else { return false }
        self.last = Date()
        if let w = Snapshots.front() { self.onKeys?(w) }
        return true
      }
      if let g = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { _ = press($0) }) {
        monitors.append(g)
      }
      if let l = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { press($0) ? nil : $0 }) {
        monitors.append(l)
      }
    }
    let handle: (NSEvent) -> Void = { [weak self] e in
      let raw = e.modifierFlags.rawValue
      // The left and right Shift keys' own bits, and no other modifier.
      let both = raw & 0x2 != 0 && raw & 0x4 != 0
      let others = e.modifierFlags.intersection([.command, .option, .control])
      guard both, others.isEmpty, let self, Date().timeIntervalSince(self.last) > 0.8 else { return }
      self.last = Date()
      if let w = Snapshots.front() { self.onKeys?(w) }
    }
    if let g = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: handle) { monitors.append(g) }
    if let l = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { handle($0); return $0 }) {
      monitors.append(l)
    }
    return Snapshots.trusted(prompt: false)
  }
}

/// What Helmy does on this Mac for the user, from its own process: pressing
/// the lock and media keys (which needs Accessibility), where sound plays,
/// quitting apps, ejecting drives. Answers "accessibility" when the
/// permission is missing, for the Dart side to say so with its fix.
enum MacActions {
  static func run(_ args: [String: Any], _ result: @escaping FlutterResult) {
    switch args["do"] as? String ?? "" {
    case "lock":
      guard Snapshots.trusted(prompt: false) else { return result("accessibility") }
      // Control-Command-Q, macOS's own Lock Screen; q is key 12.
      press(12, [.maskControl, .maskCommand])
      result(nil)
    case "media":
      guard Snapshots.trusted(prompt: false) else { return result("accessibility") }
      media(Int32(args["key"] as? Int ?? 16))
      result(nil)
    case "outputs":
      let current = defaultOutput()
      result(outputDevices().map { ["id": Int($0), "name": name(of: $0), "current": $0 == current] })
    case "setOutput":
      var id = AudioDeviceID(args["id"] as? Int ?? 0)
      var address = AudioObjectPropertyAddress(
        mSelector: kAudioHardwarePropertyDefaultOutputDevice,
        mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
      let status = AudioObjectSetPropertyData(
        AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
        UInt32(MemoryLayout<AudioDeviceID>.size), &id)
      result(status == noErr)
    case "apps":
      result(NSWorkspace.shared.runningApplications
        .filter { $0.activationPolicy == .regular && $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        .map { ["name": $0.localizedName ?? "", "bundle": $0.bundleIdentifier ?? "", "pid": Int($0.processIdentifier)] })
    case "quit":
      let wanted = (args["name"] as? String ?? "").lowercased()
      let apps = NSWorkspace.shared.runningApplications.filter { $0.activationPolicy == .regular }
      let app = apps.first { ($0.localizedName ?? "").lowercased() == wanted || $0.bundleIdentifier?.lowercased() == wanted }
        ?? apps.first { ($0.localizedName ?? "").lowercased().contains(wanted) }
      guard let app else { return result("No open app is called \(args["name"] as? String ?? "that").") }
      if app.processIdentifier == ProcessInfo.processInfo.processIdentifier {
        return result("That is Helmy itself; it stays open.")
      }
      let done = (args["force"] as? Bool ?? false) ? app.forceTerminate() : app.terminate()
      result(done ? nil : "\(app.localizedName ?? "It") didn't take the request to quit.")
    case "drives":
      result(ejectable().map { $0.1 })
    case "eject":
      let drives = ejectable()
      DispatchQueue.global(qos: .userInitiated).async {
        var ejected: [String] = [], failed: [String] = []
        for (url, name) in drives {
          do {
            try NSWorkspace.shared.unmountAndEjectDevice(at: url)
            ejected.append(name)
          } catch {
            failed.append(name)
          }
        }
        DispatchQueue.main.async { result(["ejected": ejected, "failed": failed]) }
      }
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  static func press(_ key: CGKeyCode, _ flags: CGEventFlags) {
    let source = CGEventSource(stateID: .hidSystemState)
    for down in [true, false] {
      let e = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
      e?.flags = flags
      e?.setIntegerValueField(.eventSourceUserData, value: ScreenShare.tag)
      e?.post(tap: .cghidEventTap)
    }
  }

  /// A media key (16 play/pause, 17 next, 18 previous), as the keyboard
  /// sends it: a system-defined event, down then up.
  static func media(_ key: Int32) {
    for down in [true, false] {
      let state: Int32 = down ? 0xA : 0xB
      let event = NSEvent.otherEvent(
        with: .systemDefined, location: .zero,
        modifierFlags: NSEvent.ModifierFlags(rawValue: UInt(state << 8)),
        timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
        data1: Int((key << 16) | (state << 8)), data2: -1)
      event?.cgEvent?.post(tap: .cghidEventTap)
    }
  }

  static func outputDevices() -> [AudioDeviceID] {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDevices,
      mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var size: UInt32 = 0
    let system = AudioObjectID(kAudioObjectSystemObject)
    guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
    var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
    guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
    return ids.filter { id in
      var streams = AudioObjectPropertyAddress(
        mSelector: kAudioDevicePropertyStreams,
        mScope: kAudioDevicePropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
      var n: UInt32 = 0
      return AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &n) == noErr && n > 0
    }
  }

  static func defaultOutput() -> AudioDeviceID {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioHardwarePropertyDefaultOutputDevice,
      mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var id = AudioDeviceID(0)
    var size = UInt32(MemoryLayout<AudioDeviceID>.size)
    AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
    return id
  }

  static func name(of id: AudioDeviceID) -> String {
    var address = AudioObjectPropertyAddress(
      mSelector: kAudioObjectPropertyName,
      mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    var name: Unmanaged<CFString>?
    var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
    guard AudioObjectGetPropertyData(id, &address, 0, nil, &size, &name) == noErr, let name else { return "" }
    return name.takeRetainedValue() as String
  }

  /// External drives and disk images: everything mounted but the Mac's own.
  static func ejectable() -> [(URL, String)] {
    let keys: [URLResourceKey] = [.volumeIsEjectableKey, .volumeIsRemovableKey, .volumeIsInternalKey, .volumeNameKey]
    let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
    return urls.compactMap { url in
      guard url.path != "/", let v = try? url.resourceValues(forKeys: Set(keys)) else { return nil }
      let external = v.volumeIsEjectable == true || v.volumeIsRemovable == true || v.volumeIsInternal == false
      return external ? (url, v.volumeName ?? url.lastPathComponent) : nil
    }
  }
}

/// This Mac's screen, for a paired phone to see and use: frames from
/// ScreenCaptureKit as JPEG, one at a time as Dart asks for the next (so a
/// slow network drops frames rather than queueing them), input posted as
/// real mouse and key events, and the mark that says someone is watching.
enum ScreenShare {
  static var channel: FlutterMethodChannel?

  static func attach(to messenger: FlutterBinaryMessenger) {
    let ch = FlutterMethodChannel(name: "helmy/screen", binaryMessenger: messenger)
    channel = ch
    ch.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "start":
        guard #available(macOS 12.3, *) else { return result("This needs macOS 12.3 or later.") }
        guard CGPreflightScreenCaptureAccess() else { return result("record") }
        ScreenStream.shared.start(maxWidth: args["maxWidth"] as? Int ?? 1600, fps: args["fps"] as? Int ?? 12) { error in
          DispatchQueue.main.async {
            if error == nil { ShareMark.shared.show(args["mark"] as? String ?? "A phone is viewing this screen") }
            result(error)
          }
        }
      case "next":
        if #available(macOS 12.3, *) { ScreenStream.shared.next() }
        result(nil)
      case "stop":
        if #available(macOS 12.3, *) { ScreenStream.shared.stop() }
        ShareMark.shared.hide()
        result(nil)
      case "input":
        result(input(args))
      case "shot":
        shot(
          maxWidth: args["maxWidth"] as? Int ?? 1280, quality: args["quality"] as? Double ?? 0.7,
          box: (args["box"] as? [Double]).flatMap { $0.count == 4 ? CGRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) : nil },
          result)
      case "agentMark":
        if let text = args["text"] as? String { ShareMark.agent.show(text) } else { ShareMark.agent.hide() }
        result(nil)
      case "allowed":
        result(["record": CGPreflightScreenCaptureAccess(), "control": Snapshots.trusted(prompt: false)])
      case "askRecord":
        result(CGRequestScreenCaptureAccess())
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    ShareMark.shared.onStop = {
      if #available(macOS 12.3, *) { ScreenStream.shared.stop() }
      channel?.invokeMethod("stopped", arguments: "mark")
    }
    ShareMark.agent.onStop = { channel?.invokeMethod("agentStopped", arguments: nil) }
  }

  /// The screen being shared, in global points.
  static var bounds: CGRect { CGDisplayBounds(CGMainDisplayID()) }

  private static var lastClick = (at: Date.distantPast, point: CGPoint.zero, count: 0)

  /// Set on every event an agent posts, so the person's own are told apart.
  static let agentTag: Int64 = 0x48454C4D
  static var tag: Int64 = 0

  /// When the person last moved, clicked, scrolled or typed: watched from an
  /// agent's first action on.
  private static var personAt = Date.distantPast
  private static var watching = false

  private static func watchPerson() {
    if watching { return }
    watching = true
    let kinds: NSEvent.EventTypeMask = [
      .mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .scrollWheel, .keyDown,
    ]
    NSEvent.addGlobalMonitorForEvents(matching: kinds) { e in
      if e.cgEvent?.getIntegerValueField(.eventSourceUserData) != agentTag { personAt = Date() }
    }
  }

  /// One picture of the main screen, JPEG at most maxWidth pixels wide, with
  /// its size; or a FlutterError: "record" when Screen Recording is not allowed.
  /// [box]: only that part of the screen, in points from its top left.
  static func shot(maxWidth: Int, quality: Double, box: CGRect? = nil, _ result: @escaping FlutterResult) {
    guard #available(macOS 14.0, *) else {
      return result(FlutterError(code: "old", message: "Seeing the screen needs macOS 14 or later.", details: nil))
    }
    guard CGPreflightScreenCaptureAccess() else {
      return result(FlutterError(code: "record", message: "Screen Recording is not allowed.", details: nil))
    }
    let scale = NSScreen.main?.backingScaleFactor ?? 2
    Task {
      do {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first
        else { throw NSError(domain: "helmy", code: 1, userInfo: [NSLocalizedDescriptionKey: "No screen to see."]) }
        let config = SCStreamConfiguration()
        let part = box ?? CGRect(x: 0, y: 0, width: display.width, height: display.height)
        if box != nil { config.sourceRect = part }
        let width = min(Double(maxWidth), Double(part.width) * scale)
        config.width = Int(width)
        config.height = Int(width * Double(part.height) / Double(part.width))
        config.showsCursor = true
        let image = try await SCScreenshotManager.captureImage(
          contentFilter: SCContentFilter(
            display: display,
            // Not Helmy's own bar and drawings: an agent would read them as the app's.
            excludingWindows: content.windows.filter { Hands.windowNumbers.contains($0.windowID) }),
          configuration: config)
        let jpeg = NSBitmapImageRep(cgImage: image).representation(
          using: .jpeg, properties: [.compressionFactor: quality])
        DispatchQueue.main.async {
          guard let jpeg else {
            return result(FlutterError(code: "shot", message: "The picture could not be made.", details: nil))
          }
          result(["data": FlutterStandardTypedData(bytes: jpeg), "width": image.width, "height": image.height])
        }
      } catch {
        DispatchQueue.main.async {
          result(FlutterError(code: "shot", message: error.localizedDescription, details: nil))
        }
      }
    }
  }

  /// A phone's touch or key, or an agent's, as this Mac's own; "accessibility"
  /// when Helmy may not post events, "person" when an agent's comes while the
  /// person is using the Mac (in the last [quiet] seconds).
  static func input(_ a: [String: Any]) -> String? {
    guard Snapshots.trusted(prompt: false) else { return "accessibility" }
    let agent = a["agent"] as? Bool ?? false
    if agent {
      watchPerson()
      if Date().timeIntervalSince(personAt) < (a["quiet"] as? Double ?? 3) { return "person" }
    }
    tag = agent ? agentTag : 0
    defer { tag = 0 }
    let b = bounds
    let p = CGPoint(
      x: b.minX + max(0, min(1, a["x"] as? Double ?? 0.5)) * b.width,
      y: b.minY + max(0, min(1, a["y"] as? Double ?? 0.5)) * b.height)
    func mouse(_ type: CGEventType, _ button: CGMouseButton = .left, clicks: Int = 1) {
      let e = CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: p, mouseButton: button)
      e?.setIntegerValueField(.mouseEventClickState, value: Int64(clicks))
      e?.setIntegerValueField(.eventSourceUserData, value: tag)
      e?.post(tap: .cghidEventTap)
    }
    switch a["kind"] as? String ?? "" {
    case "move":
      mouse(.mouseMoved)
    case "click":
      // Two clicks close in time and place are a double click, as on the Mac.
      let near = hypot(p.x - lastClick.point.x, p.y - lastClick.point.y) < 12
      let count = a["count"] as? Int ?? (near && Date().timeIntervalSince(lastClick.at) < 0.45 ? lastClick.count + 1 : 1)
      lastClick = (Date(), p, count)
      mouse(.mouseMoved)
      mouse(.leftMouseDown, clicks: count)
      mouse(.leftMouseUp, clicks: count)
    case "right":
      mouse(.mouseMoved)
      mouse(.rightMouseDown, .right)
      mouse(.rightMouseUp, .right)
    case "down":
      mouse(.mouseMoved)
      mouse(.leftMouseDown)
    case "drag":
      mouse(.leftMouseDragged)
    case "up":
      mouse(.leftMouseUp)
    case "scroll":
      mouse(.mouseMoved)
      let e = CGEvent(
        scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
        wheel1: Int32(a["dy"] as? Double ?? 0), wheel2: Int32(a["dx"] as? Double ?? 0), wheel3: 0)
      e?.setIntegerValueField(.eventSourceUserData, value: tag)
      e?.post(tap: .cghidEventTap)
    case "text":
      for ch in (a["text"] as? String ?? "").utf16 {
        var c = ch
        for down in [true, false] {
          let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: down)
          e?.keyboardSetUnicodeString(stringLength: 1, unicodeString: &c)
          e?.setIntegerValueField(.eventSourceUserData, value: tag)
          e?.post(tap: .cghidEventTap)
        }
      }
    case "key":
      // A US layout's key codes: named keys, and letters and digits for
      // shortcuts (⌘C), whatever the Mac's own layout prints for them.
      let codes: [String: CGKeyCode] = [
        "return": 36, "tab": 48, "space": 49, "delete": 51, "escape": 53,
        "forwarddelete": 117, "home": 115, "end": 119, "pageup": 116, "pagedown": 121,
        "left": 123, "right": 124, "down": 125, "up": 126,
        "a": 0, "s": 1, "d": 2, "f": 3, "h": 4, "g": 5, "z": 6, "x": 7, "c": 8, "v": 9,
        "b": 11, "q": 12, "w": 13, "e": 14, "r": 15, "y": 16, "t": 17, "o": 31, "u": 32,
        "i": 34, "p": 35, "l": 37, "j": 38, "k": 40, "n": 45, "m": 46,
        "1": 18, "2": 19, "3": 20, "4": 21, "6": 22, "5": 23, "9": 25, "7": 26, "8": 28, "0": 29,
        "-": 27, "=": 24, "[": 33, "]": 30, ";": 41, "'": 39, ",": 43, ".": 47, "/": 44, "\\": 42, "`": 50,
        "f1": 122, "f2": 120, "f3": 99, "f4": 118, "f5": 96, "f6": 97, "f7": 98, "f8": 100,
        "f9": 101, "f10": 109, "f11": 103, "f12": 111,
      ]
      guard let code = codes[(a["key"] as? String ?? "").lowercased()] else { return "unknown key" }
      var flags: CGEventFlags = []
      let mods = a["mods"] as? [String] ?? []
      if mods.contains("cmd") { flags.insert(.maskCommand) }
      if mods.contains("shift") { flags.insert(.maskShift) }
      if mods.contains("alt") { flags.insert(.maskAlternate) }
      if mods.contains("ctrl") { flags.insert(.maskControl) }
      MacActions.press(code, flags)
    default:
      return "unknown input"
    }
    return nil
  }
}

@available(macOS 12.3, *)
final class ScreenStream: NSObject, SCStreamOutput, SCStreamDelegate {
  static let shared = ScreenStream()
  private var stream: SCStream?
  private let queue = DispatchQueue(label: "helmy.screen")
  private let context = CIContext()

  /// The newest frame not yet sent, and whether Dart is waiting for one.
  private var latest: CVPixelBuffer?
  private var wanted = false

  func start(maxWidth: Int, fps: Int, done: @escaping (String?) -> Void) {
    if stream != nil { queue.async { self.wanted = true }; return done(nil) }
    SCShareableContent.getExcludingDesktopWindows(false, onScreenWindowsOnly: true) { content, error in
      guard let content,
        let display = content.displays.first(where: { $0.displayID == CGMainDisplayID() }) ?? content.displays.first
      else { return done(error?.localizedDescription ?? "No screen to share.") }
      let config = SCStreamConfiguration()
      // The display's pixels, at most maxWidth wide: sharp enough to read.
      let scale = NSScreen.main?.backingScaleFactor ?? 2
      let width = min(Double(maxWidth), Double(display.width) * scale)
      config.width = Int(width)
      config.height = Int(width * Double(display.height) / Double(display.width))
      config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(max(1, fps)))
      config.showsCursor = true
      config.pixelFormat = kCVPixelFormatType_32BGRA
      config.queueDepth = 3
      let s = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: config, delegate: self)
      do {
        try s.addStreamOutput(self, type: .screen, sampleHandlerQueue: self.queue)
      } catch {
        return done(error.localizedDescription)
      }
      s.startCapture { error in
        if let error { return done(error.localizedDescription) }
        self.stream = s
        self.queue.async { self.wanted = true }
        done(nil)
      }
    }
  }

  func stop() {
    stream?.stopCapture { _ in }
    stream = nil
    queue.async {
      self.latest = nil
      self.wanted = false
    }
  }

  /// Dart is ready for another frame: the newest at once, else the next.
  func next() {
    queue.async {
      if let b = self.latest {
        self.latest = nil
        self.send(b)
      } else {
        self.wanted = true
      }
    }
  }

  func stream(_ stream: SCStream, didOutputSampleBuffer sample: CMSampleBuffer, of type: SCStreamOutputType) {
    guard type == .screen, let buffer = sample.imageBuffer else { return }
    // Only frames with something new in them.
    if let info = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
      let raw = info.first?[.status] as? Int, SCFrameStatus(rawValue: raw) != .complete
    {
      return
    }
    if wanted {
      wanted = false
      send(buffer)
    } else {
      latest = buffer
    }
  }

  private func send(_ buffer: CVPixelBuffer) {
    let image = CIImage(cvPixelBuffer: buffer)
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
      let jpeg = context.jpegRepresentation(
        of: image, colorSpace: space,
        options: [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): 0.55])
    else { return }
    DispatchQueue.main.async {
      ScreenShare.channel?.invokeMethod("frame", arguments: FlutterStandardTypedData(bytes: jpeg))
    }
  }

  func stream(_ stream: SCStream, didStopWithError error: Error) {
    self.stream = nil
    DispatchQueue.main.async {
      ShareMark.shared.hide()
      ScreenShare.channel?.invokeMethod("stopped", arguments: error.localizedDescription)
    }
  }
}

/// The mark at the top of the screen while a phone watches it: who, and a
/// Stop that ends it at once. Floats over everything, on every Space.
final class ShareMark {
  static let shared = ShareMark(row: 0)

  /// While an agent uses this Mac: below the phone's mark when both show.
  static let agent = ShareMark(row: 1)

  init(row: Int) { self.row = row }
  private let row: Int
  var onStop: (() -> Void)?
  private var panel: NSPanel?
  private var label: NSTextField?

  func show(_ text: String) {
    if let panel {
      label?.stringValue = text
      panel.orderFrontRegardless()
      return
    }
    let p = NSPanel(
      contentRect: NSRect(x: 0, y: 0, width: 340, height: 36),
      styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.level = .statusBar
    p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = true
    p.hidesOnDeactivate = false
    let box = NSVisualEffectView(frame: p.contentRect(forFrameRect: p.frame))
    box.material = .hudWindow
    box.blendingMode = .behindWindow
    box.state = .active
    box.wantsLayer = true
    box.layer?.cornerRadius = 18
    box.layer?.masksToBounds = true
    let dot = NSView(frame: NSRect(x: 14, y: 13, width: 10, height: 10))
    dot.wantsLayer = true
    dot.layer?.backgroundColor = NSColor.systemRed.cgColor
    dot.layer?.cornerRadius = 5
    let label = NSTextField(labelWithString: text)
    label.font = .systemFont(ofSize: 13, weight: .medium)
    label.frame = NSRect(x: 32, y: 9, width: 228, height: 18)
    label.lineBreakMode = .byTruncatingTail
    let stop = NSButton(title: "Stop", target: self, action: #selector(stopPressed))
    stop.bezelStyle = .rounded
    stop.controlSize = .small
    stop.frame = NSRect(x: 268, y: 6, width: 62, height: 24)
    box.addSubview(dot)
    box.addSubview(label)
    box.addSubview(stop)
    p.contentView = box
    if let screen = NSScreen.screens.first(where: { ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == CGMainDisplayID() }) ?? NSScreen.main {
      let f = screen.visibleFrame
      p.setFrameOrigin(NSPoint(x: f.midX - 170, y: f.maxY - 46 - CGFloat(row) * 44))
    }
    p.orderFrontRegardless()
    panel = p
    self.label = label
  }

  func hide() {
    panel?.orderOut(nil)
    panel = nil
    label = nil
  }

  @objc private func stopPressed() {
    hide()
    onStop?()
  }
}

/// Over a control in a window's title strip that is dragged itself: the press
/// lands here, so the window is not moved from it (it says it cannot be), and
/// the press, drag and release go on to Flutter's view beneath, as do clicks.
final class NoDragView: NSView {
  override var mouseDownCanMoveWindow: Bool { false }

  // The window server moves a window by its title strip before any view
  // sees the press, from whether the window is movable then: so it is made
  // unmovable while the pointer is over a control here, before any press.
  override func updateTrackingAreas() {
    super.updateTrackingAreas()
    trackingAreas.forEach(removeTrackingArea)
    addTrackingArea(NSTrackingArea(
      rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
      owner: self, userInfo: nil))
  }
  override func mouseEntered(with event: NSEvent) { window?.isMovable = false }
  override func mouseExited(with event: NSEvent) {
    // Mid-drag (a tab leaving the strip), movable again once let go.
    if NSEvent.pressedMouseButtons & 1 == 0 { window?.isMovable = true }
  }
  override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
  private var flutter: NSView? { superview }
  override func mouseDown(with event: NSEvent) { flutter?.mouseDown(with: event) }
  override func mouseDragged(with event: NSEvent) { flutter?.mouseDragged(with: event) }
  override func mouseUp(with event: NSEvent) {
    flutter?.mouseUp(with: event)
    if !NSMouseInRect(convert(event.locationInWindow, from: nil), bounds, isFlipped) { window?.isMovable = true }
  }
  override func mouseMoved(with event: NSEvent) { flutter?.mouseMoved(with: event) }
  override func rightMouseDown(with event: NSEvent) { flutter?.rightMouseDown(with: event) }
  override func rightMouseUp(with event: NSEvent) { flutter?.rightMouseUp(with: event) }
  override func scrollWheel(with event: NSEvent) { flutter?.scrollWheel(with: event) }
}


/// Helmy's vault: secrets in the login Keychain, under one service, by
/// account ("<scope>|<NAME>"). Only Helmy reads them back.
enum Vault {
  static let service = "Helmy Vault"

  static func set(_ account: String, _ value: String) -> Bool {
    guard !account.isEmpty, let data = value.data(using: .utf8) else { return false }
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    let status = SecItemUpdate(query as CFDictionary, [kSecValueData as String: data] as CFDictionary)
    if status == errSecSuccess { return true }
    guard status == errSecItemNotFound else { return false }
    var add = query
    add[kSecValueData as String] = data
    add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlocked
    return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
  }

  static func get(_ account: String) -> String? {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
      kSecReturnData as String: true,
      kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var out: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &out) == errSecSuccess,
          let data = out as? Data else { return nil }
    return String(data: data, encoding: .utf8)
  }

  static func delete(_ account: String) -> Bool {
    let query: [String: Any] = [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: account,
    ]
    let status = SecItemDelete(query as CFDictionary)
    return status == errSecSuccess || status == errSecItemNotFound
  }
}
