import Carbon.HIToolbox
import Cocoa
import FlutterMacOS

/// Hands on the Mac, beside what Dart does itself (mac_hands.dart): its bar
/// and the layer it draws on, both over every app and drawn by Flutter from
/// the one engine; the keys that reach it from anywhere; and word of the
/// person using the Mac themselves.
final class Hands: NSObject {
  static let shared = Hands()
  private var channel: FlutterMethodChannel?
  private weak var engine: FlutterEngine?

  private var bar: HandsPanel?
  private var over: HandsPanel?
  /// The person's orb, in the bottom right corner.
  private var you: HandsPanel?
  private var monitors: [Any] = []
  private var hotKey: EventHotKeyRef?
  private var hotKeyHandler: EventHandlerRef?
  private var solid: [NSRect] = []
  private var lastEsc = Date.distantPast
  private var lastPerson = Date.distantPast
  /// The talk key (right Option) is held.
  private var talking = false
  private var snap: Timer?

  /// Its windows, kept out of the pictures an agent is given.
  static var windowNumbers: [CGWindowID] {
    [shared.bar, shared.over, shared.you].compactMap { $0 }.map { CGWindowID($0.windowNumber) }
  }

  func attach(to engine: FlutterEngine) {
    self.engine = engine
    let ch = FlutterMethodChannel(name: "helmy/hands", binaryMessenger: engine.binaryMessenger)
    channel = ch
    ch.setMethodCallHandler { [weak self] call, result in
      guard let self else { return result(nil) }
      let a = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "keys":
        self.shortcut(key: a["key"] as? Int, mods: a["mods"] as? [String] ?? [])
        result(nil)
      case "bar":
        a["on"] as? Bool == true ? self.showBar() : self.hideBar()
        result(nil)
      case "size":
        self.size(width: a["w"] as? Double ?? 440, height: a["h"] as? Double ?? 56)
        result(nil)
      case "away":
        self.away()
        result(nil)
      case "takeKeys":
        let p = a["which"] as? String == "you" ? self.you : self.bar
        p?.makeKeyAndOrderFront(nil)
        if let v = p?.flutter { p?.makeFirstResponder(v.view) }
        result(nil)
      case "youSize":
        self.resize(.you, to: NSSize(width: a["w"] as? Double ?? 80, height: a["h"] as? Double ?? 80))
        result(nil)
      case "front":
        HelmyWindow.show()
        NSApp.activate(ignoringOtherApps: true)
        result(nil)
      case "giveKeys":
        self.bar?.resignKey()
        result(nil)
      case "drag":
        if let e = NSApp.currentEvent { self.bar?.performDrag(with: e) }
        result(nil)
      case "over":
        self.solid = (a["solid"] as? [[Double]] ?? []).map { NSRect(x: $0[0], y: $0[1], width: $0[2], height: $0[3]) }
        self.showOver(a["on"] as? Bool == true)
        result(nil)
      case "listen":
        if a["on"] as? Bool == true {
          Dictation.shared.start(goesOn: true, names: a["names"] as? [String] ?? [], tell: { [weak self] text, last in
            let v = Dictation.shared.voice
            self?.channel?.invokeMethod("heard", arguments: [
              "text": text, "final": last, "voice": v.score.map { Double($0) } as Any, "voiceId": v.id as Any, "voiceSeconds": v.seconds,
            ])
          }, speaking: { [weak self] on in
            self?.channel?.invokeMethod("speaking", arguments: ["on": on])
          }) { result($0) }
        } else {
          Dictation.shared.stop()
          result(nil)
        }
      case "settle":
        Dictation.shared.settle()
        result(nil)
      case "barBox":
        guard let bar = self.bar, bar.isVisible, let top = NSScreen.screens.first?.frame.maxY else { return result(nil) }
        let f = bar.frame
        result([f.minX, top - f.maxY, f.width, f.height].map { Double($0) })
      case "aside":
        self.asideTo = a["to"] as? String
        self.place(animate: true)
        result(nil)
      case "voice":
        result(VoicePrint.shared.about)
      case "voiceForget":
        VoicePrint.shared.forget()
        result(nil)
      case "voiceConfirm":
        if let id = a["id"] as? Int { VoicePrint.shared.confirm(id) }
        result(nil)
      case "voiceRecord":
        if a["on"] as? Bool == true {
          result(VoiceRecorder.shared.start())
        } else {
          VoiceRecorder.shared.stop { result($0) }
        }
      case "screen":
        let b = CGDisplayBounds(CGMainDisplayID())
        result([b.width, b.height])
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  /// Puts Helmy's own window in the Dock and the app behind it back in use,
  /// so what the person was doing is in front again. A full screen window
  /// cannot be minimized, and stays.
  private func away() {
    guard let main = HelmyWindow.main, main.isVisible, !main.isMiniaturized,
          !main.styleMask.contains(.fullScreen) else { return }
    let wasActive = NSApp.isActive
    // Found before it goes: the Dock's animation takes a moment.
    let next = wasActive ? Snapshots.windows().first?["pid"] as? Int : nil
    main.miniaturize(nil)
    guard let next, let app = NSRunningApplication(processIdentifier: pid_t(next)) else { return }
    if #available(macOS 14.0, *) {
      NSApp.yieldActivation(to: app)
      app.activate()
    } else {
      app.activate(options: .activateIgnoringOtherApps)
    }
  }

  // Its windows.

  private static var mainScreen: NSScreen? {
    NSScreen.screens.first {
      ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID) == CGMainDisplayID()
    } ?? NSScreen.main
  }

  private func panel(_ frame: NSRect, level: NSWindow.Level) -> HandsPanel? {
    guard let engine else { return nil }
    let p = HandsPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    p.level = level
    p.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle, .fullScreenAuxiliary]
    p.isOpaque = false
    p.backgroundColor = .clear
    p.hasShadow = false
    p.hidesOnDeactivate = false
    p.isReleasedWhenClosed = false
    let v = FlutterViewController(engine: engine, nibName: nil, bundle: nil)
    v.backgroundColor = .clear
    // It is rarely the key window, and still sees the pointer.
    v.mouseTrackingMode = .always
    p.flutter = v
    p.contentViewController = v
    p.setFrame(frame, display: true)
    return p
  }

  private func tellViews() {
    channel?.invokeMethod("views", arguments: [
      "bar": bar?.flutter.map { Int($0.viewIdentifier) } as Any,
      "over": over?.flutter.map { Int($0.viewIdentifier) } as Any,
      "you": you?.flutter.map { Int($0.viewIdentifier) } as Any,
    ])
  }

  private func showBar() {
    if bar == nil {
      bar = panel(NSRect(x: 0, y: 0, width: 440, height: 64), level: .statusBar)
      NotificationCenter.default.addObserver(
        self, selector: #selector(moved), name: NSWindow.didMoveNotification, object: bar)
      tellViews()
    }
    place()
    bar?.orderFrontRegardless()
    if you == nil {
      you = panel(NSRect(x: 0, y: 0, width: 80, height: 80), level: .statusBar)
      tellViews()
    }
    placeYou()
    you?.orderFrontRegardless()
    watch(true)
  }

  /// The person's orb keeps the bottom right corner, over the Dock's height, whatever its size.
  private func placeYou(_ size: NSSize? = nil) {
    guard let you, let screen = Hands.mainScreen else { return }
    let f = screen.visibleFrame, w = size?.width ?? you.frame.width, h = size?.height ?? you.frame.height
    if abs(you.frame.width - w) < 1, abs(you.frame.height - h) < 1, abs(you.frame.minX - (f.maxX - w - 8)) < 1 { return }
    you.setFrame(NSRect(x: f.maxX - w - 8, y: f.minY + 8, width: w, height: h), display: true)
  }

  private func hideBar() {
    bar?.orderOut(nil)
    you?.orderOut(nil)
    watch(false)
  }

  /// Which top corner it is kept in: left, center or right.
  private var corner: String {
    get { UserDefaults.standard.string(forKey: "helmy.hands.side") ?? "right" }
    set { UserDefaults.standard.set(newValue, forKey: "helmy.hands.side") }
  }

  private var placing = false
  private var toldSide: String?

  /// Where the agent moved it, for now: the person's own choice is kept.
  private var asideTo: String?

  private func place(_ size: NSSize? = nil, animate: Bool = false) {
    guard let bar, let screen = Hands.mainScreen else { return }
    let f = screen.visibleFrame, w = size?.width ?? bar.frame.width, h = size?.height ?? bar.frame.height
    let at = asideTo ?? corner
    let x = at == "left" ? f.minX + 8 : at == "right" ? f.maxX - w - 8 : f.midX - w / 2
    placing = true
    bar.setFrame(NSRect(x: x, y: f.maxY - h - 4, width: w, height: h), display: true, animate: animate)
    placing = false
    // His line goes to the side of him with the room: on the left, to his right.
    if at != toldSide {
      toldSide = at
      channel?.invokeMethod("side", arguments: ["at": at])
    }
  }

  private func size(width: Double, height: Double) {
    guard let bar else { return }
    if abs(bar.frame.width - width) < 1, abs(bar.frame.height - height) < 1 { return }
    resize(.bar, to: NSSize(width: width, height: height))
  }

  // Resizing a window lays its Flutter view out again inside the resize, and that layout
  // can send a new size (an animation's next frame) before the resize returns. Applied there,
  // resizes nested until AppKit aborted the app at 63 deep (2026-12-16). So a size that comes
  // during a resize waits, and is applied after it, one at a time.
  private enum Sized { case bar, you }
  private var sizing: Set<Sized> = []
  private var waiting: [Sized: NSSize] = [:]

  private func resize(_ which: Sized, to size: NSSize) {
    waiting[which] = size
    if sizing.contains(which) { return }
    sizing.insert(which)
    var rounds = 0
    while let next = waiting.removeValue(forKey: which), rounds < 4 {
      rounds += 1
      which == .bar ? place(next) : placeYou(next)
    }
    sizing.remove(which)
    // Still more: the rest on the next turn of the run loop, not in this one.
    if waiting[which] != nil {
      DispatchQueue.main.async { [weak self] in
        guard let self, let next = self.waiting.removeValue(forKey: which) else { return }
        self.resize(which, to: next)
      }
    }
  }

  /// Let go of, it goes to the nearest of its three places.
  @objc private func moved() {
    if placing { return }
    snap?.invalidate()
    snap = Timer.scheduledTimer(withTimeInterval: 0.12, repeats: true) { [weak self] t in
      guard NSEvent.pressedMouseButtons == 0 else { return }
      t.invalidate()
      guard let self, let bar = self.bar, let screen = Hands.mainScreen else { return }
      let third = screen.visibleFrame.width / 3, x = bar.frame.midX - screen.visibleFrame.minX
      self.asideTo = nil
      self.corner = x < third ? "left" : x > third * 2 ? "right" : "center"
      self.place(animate: true)
    }
  }

  private func showOver(_ on: Bool) {
    guard on else {
      over?.orderOut(nil)
      return
    }
    guard let screen = Hands.mainScreen else { return }
    if over == nil {
      // Under the bar, over everything else.
      over = panel(screen.frame, level: NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue - 1))
      over?.keys = false
      tellViews()
    }
    over?.setFrame(screen.frame, display: true)
    through()
    over?.orderFrontRegardless()
  }

  /// Clicks go through the drawings to the app beneath, but at their x.
  private func through() {
    guard let over, let screen = Hands.mainScreen else { return }
    let m = NSEvent.mouseLocation
    let p = NSPoint(x: m.x - screen.frame.minX, y: screen.frame.maxY - m.y)
    over.ignoresMouseEvents = !solid.contains { $0.contains(p) }
  }

  // The person, and the keys.

  private func watch(_ on: Bool) {
    monitors.forEach(NSEvent.removeMonitor)
    monitors = []
    if !on, talking { talk(false) }
    guard on else { return }
    let kinds: NSEvent.EventTypeMask = [
      .mouseMoved, .leftMouseDown, .rightMouseDown, .leftMouseDragged, .scrollWheel, .keyDown, .flagsChanged,
    ]
    if let g = NSEvent.addGlobalMonitorForEvents(matching: kinds, handler: { [weak self] e in self?.saw(e) }) {
      monitors.append(g)
    }
    if let l = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved, .keyDown, .flagsChanged], handler: { [weak self] e in
      if e.type == .flagsChanged { self?.held(e) } else if e.type == .mouseMoved { self?.through() } else if e.keyCode == 53 { self?.esc() }
      return e
    }) {
      monitors.append(l)
    }
  }

  private func saw(_ e: NSEvent) {
    if e.type == .mouseMoved { through() }
    // An agent's own events carry its tag.
    if e.cgEvent?.getIntegerValueField(.eventSourceUserData) == ScreenShare.agentTag { return }
    // Holding the talk key is talking to Hands, not taking over.
    if e.type == .flagsChanged { return held(e) }
    if e.type == .keyDown, e.keyCode == 53 { esc() }
    // A nudge of the desk is not the person taking over.
    if e.type == .mouseMoved, abs(e.deltaX) + abs(e.deltaY) < 3 { return }
    if Date().timeIntervalSince(lastPerson) < 0.1 { return }
    lastPerson = Date()
    channel?.invokeMethod("person", arguments: nil)
  }

  /// Right Option, down or up: the left one stays the person's, for typing.
  private func held(_ e: NSEvent) {
    // NX_DEVICERALTKEYMASK: the right Option key, of the two.
    let down = e.modifierFlags.rawValue & 0x40 != 0
    if down != talking { talk(down) }
  }

  private func talk(_ on: Bool) {
    talking = on
    channel?.invokeMethod("talk", arguments: ["on": on])
  }

  private func esc() {
    if Date().timeIntervalSince(lastEsc) < 1 {
      lastEsc = .distantPast
      channel?.invokeMethod("stop", arguments: nil)
    } else {
      lastEsc = Date()
      // Once: a pen in the person's hand is put down.
      channel?.invokeMethod("esc", arguments: nil)
    }
  }

  /// The shortcut, in every app: the system's own hot key, so it needs no
  /// permission and the app in front does not see it.
  private func shortcut(key: Int?, mods: [String]) {
    if let hotKey { UnregisterEventHotKey(hotKey) }
    hotKey = nil
    guard let key else { return }
    if hotKeyHandler == nil {
      var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
      InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in
        DispatchQueue.main.async { Hands.shared.channel?.invokeMethod("open", arguments: nil) }
        return noErr
      }, 1, &kind, nil, &hotKeyHandler)
    }
    var held: UInt32 = 0
    if mods.contains("cmd") { held |= UInt32(cmdKey) }
    if mods.contains("shift") { held |= UInt32(shiftKey) }
    if mods.contains("alt") { held |= UInt32(optionKey) }
    if mods.contains("ctrl") { held |= UInt32(controlKey) }
    RegisterEventHotKey(
      UInt32(key), held, EventHotKeyID(signature: OSType(0x484C_4D48), id: 1), GetApplicationEventTarget(), 0, &hotKey)
  }
}

/// A panel over other apps that can take the keyboard without bringing
/// Helmy forward: the app being used stays the one in front.
final class HandsPanel: NSPanel {
  var flutter: FlutterViewController?
  var keys = true
  override var canBecomeKey: Bool { keys }
  override var canBecomeMain: Bool { false }
}
