import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import '../../../../domain/hands.dart';
import '../hands_driver.dart';
import 'mac_ax.g.dart';

/// Hands on a Mac: AXUIElement for what is in a window and for using it,
/// CGEvent for the rest. In an isolate of its own, since an app slow to
/// answer would otherwise hold Helmy's windows still.
class MacHands implements HandsDriver {
  MacHands({int? own, this.only}) : _own = own ?? pid;

  /// One app to read and use whatever is in front: for trying it out.
  final int? only;

  /// Helmy itself: never read, never used. An agent that could would say yes
  /// to its own questions.
  final int _own;

  Future<SendPort>? _worker;
  Isolate? _isolate;

  Future<SendPort> _start() async {
    final port = ReceivePort();
    _isolate = await Isolate.spawn(_run, (port.sendPort, _own), debugName: 'hands');
    return await port.first as SendPort;
  }

  Future<Object?> _ask(String op, [List<Object?> args = const []]) async {
    final to = await (_worker ??= _start());
    final back = ReceivePort();
    to.send((op, args, back.sendPort));
    final (ok, answer, code) = await back.first as (bool, Object?, String);
    if (!ok) throw HandsTrouble('$answer', code: code);
    return answer;
  }

  /// The Mac's code for [key], as a shortcut registers it.
  static int? codeOf(String key) => _Ax._codes[key.toLowerCase()];

  @override
  Future<bool> allowed() async => await _ask('allowed') as bool;
  @override
  Future<WindowView> read({int? pid}) async => await _ask('read', [pid ?? only]) as WindowView;
  @override
  Future<void> press(String ref) => _ask('press', [ref]);
  @override
  Future<void> focus(String ref) => _ask('focus', [ref]);
  @override
  Future<void> set(String ref, String value) => _ask('set', [ref, value]);
  @override
  Future<void> type(String text) => _ask('type', [text]);
  @override
  Future<void> key(String key, List<String> mods) => _ask('key', [key, mods]);
  @override
  Future<void> point(double x, double y) => _ask('point', [x, y]);

  @override
  Future<void> click(double x, double y, {bool right = false, int count = 1}) =>
      _ask('click', [x, y, right, count]);
  @override
  Future<void> drag(double x, double y, double toX, double toY) => _ask('drag', [x, y, toX, toY]);
  @override
  Future<void> scroll(double x, double y, {double down = 0, double across = 0}) =>
      _ask('scroll', [x, y, down, across]);
  @override
  Future<void> menu(List<String> path) => _ask('menu', [path]);

  @override
  Future<void> open(String what) async {
    final place = what.contains('://') || what.startsWith('/') || what.startsWith('mailto:');
    final r = await Process.run('/usr/bin/open', place ? [what] : ['-a', what]);
    if (r.exitCode != 0) {
      throw HandsTrouble(place ? 'Could not open $what.' : 'No app called "$what" here.');
    }
  }

  @override
  Future<void> close() async {
    _isolate?.kill();
    _isolate = null;
    _worker = null;
  }

  static Future<void> _run((SendPort, int) start) async {
    final (back, own) = start;
    final port = ReceivePort();
    final ax = _Ax(own);
    back.send(port.sendPort);
    await for (final message in port) {
      final (op, args, reply) = message as (String, List<Object?>, SendPort);
      try {
        reply.send((true, await ax.act(op, args), ''));
      } on HandsTrouble catch (t) {
        reply.send((false, t.message, t.code));
      } on Object catch (e) {
        reply.send((false, '$e', 'other'));
      }
    }
  }
}

typedef _El = Pointer<__El>;

/// AXUIElementRef, by a name of this file's own (the generated one is private).
final class __El extends Opaque {}

/// The calls themselves, on the worker's isolate.
class _Ax {
  _Ax(this.own);
  final int own;

  final _c = MacAx(
    DynamicLibrary.open(
      '/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices',
    ),
  );

  /// On every event Helmy's agents post, so the person's own are told apart
  /// (ScreenShare.agentTag in MainFlutterWindow.swift).
  static const _agentTag = 0x48454C4D;

  final _words = <String, Pointer<CFString>>{};

  /// The controls the agent has been told of, kept so a ref goes on meaning
  /// the same one.
  final _refs = <String, _El>{};
  final _byHash = <int, List<String>>{};
  int _next = 0;
  int _pid = 0;
  final _woken = <int>{};

  Pointer<CFString> _str(String s) => _words[s] ??= _cf(s);

  Pointer<CFString> _cf(String s) {
    final units = s.codeUnits;
    final p = malloc<UnsignedShort>(units.length + 1);
    for (var i = 0; i < units.length; i++) {
      p[i] = units[i];
    }
    final r = _c.CFStringCreateWithCharacters(nullptr, p, units.length);
    malloc.free(p);
    return r;
  }

  String? _string(Pointer<Void> v) {
    if (v == nullptr || _c.CFGetTypeID(v) != _c.CFStringGetTypeID()) return null;
    final s = v.cast<CFString>();
    // Documents can be whole books: the start is enough to know them by.
    final n = _c.CFStringGetLength(s).clamp(0, 4000);
    final p = malloc<UnsignedShort>(n + 1);
    final range = malloc<CFRange>();
    range.ref
      ..location = 0
      ..length = n;
    _c.CFStringGetCharacters(s, range.ref, p);
    final out = String.fromCharCodes([for (var i = 0; i < n; i++) p[i]]);
    malloc
      ..free(p)
      ..free(range);
    return out;
  }

  num? _number(Pointer<Void> v) {
    if (v == nullptr) return null;
    final t = _c.CFGetTypeID(v);
    if (t == _c.CFBooleanGetTypeID()) return _c.CFBooleanGetValue(v.cast()) != 0 ? 1 : 0;
    if (t != _c.CFNumberGetTypeID()) return null;
    final d = malloc<Double>();
    _c.CFNumberGetValue(v.cast(), 13 /* double */, d.cast());
    final out = d.value;
    malloc.free(d);
    return out == out.roundToDouble() && out.abs() < 1e15 ? out.round() : out;
  }

  (double, double)? _pair(Pointer<Void> v, int type) {
    if (v == nullptr || _c.CFGetTypeID(v) != _c.AXValueGetTypeID()) return null;
    if (_c.AXValueGetType(v.cast()) != type) return null;
    final p = malloc<Double>(2);
    final ok = _c.AXValueGetValue(v.cast(), type, p.cast()) != 0;
    final out = ok ? (p[0], p[1]) : null;
    malloc.free(p);
    return out;
  }

  List<Pointer<Void>> _items(Pointer<Void> v) {
    if (v == nullptr || _c.CFGetTypeID(v) != _c.CFArrayGetTypeID()) return const [];
    return [
      for (var i = 0; i < _c.CFArrayGetCount(v.cast()); i++)
        _c.CFArrayGetValueAtIndex(v.cast(), i).cast<Void>(),
    ];
  }

  /// [name] of [e], retained: the caller lets it go. Null when it has none.
  Pointer<Void>? _attr(_El e, String name) {
    final out = malloc<Pointer<Void>>()..value = nullptr;
    final r = _c.AXUIElementCopyAttributeValue(e.cast(), _str(name), out);
    final v = out.value;
    malloc.free(out);
    return r == 0 && v != nullptr ? v : null;
  }

  String? _text(_El e, String name) {
    final v = _attr(e, name);
    if (v == null) return null;
    final s = _string(v);
    _c.CFRelease(v);
    return s;
  }

  static const _asked = [
    'AXRole', 'AXSubrole', 'AXTitle', 'AXDescription', 'AXValue', 'AXEnabled', 'AXFocused', //
    'AXPosition', 'AXSize', 'AXChildren', 'AXSelected', 'AXPlaceholderValue', 'AXHelp',
  ];
  late final Pointer<Void> _askedArray = () {
    final p = malloc<Pointer<Void>>(_asked.length);
    for (var i = 0; i < _asked.length; i++) {
      p[i] = _str(_asked[i]).cast();
    }
    final callbacks = malloc<CFArrayCallBacks>()..ref = _c.kCFTypeArrayCallBacks;
    final a = _c.CFArrayCreate(nullptr, p, _asked.length, callbacks);
    malloc.free(p);
    return a.cast<Void>();
  }();

  Future<Object?> act(String op, List<Object?> a) async {
    if (op == 'allowed') return _c.AXIsProcessTrusted() != 0;
    if (_c.AXIsProcessTrusted() == 0) {
      throw const HandsTrouble(
        'Helmy needs the Accessibility permission to use other apps.',
        code: 'accessibility',
      );
    }
    switch (op) {
      case 'read':
        return _read(a[0] as int?);
      case 'press':
        await _press(a[0]! as String);
      case 'focus':
        _focus(_el(a[0]! as String));
      case 'set':
        await _set(a[0]! as String, a[1]! as String);
      case 'type':
        await _type(a[0]! as String);
      case 'key':
        _key(a[0]! as String, (a[1]! as List).cast<String>());
      case 'point':
        final x = a[0]! as double, y = a[1]! as double;
        // Anywhere, over other windows too: it presses nothing, and off the app
        // is where it goes to close what hangs under it. Twice: some pages only
        // notice it moving.
        _mouse(5, x - 2, y);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        _mouse(5, x, y);
      case 'click':
        await _click(a[0]! as double, a[1]! as double, right: a[2]! as bool, count: a[3]! as int);
      case 'drag':
        await _drag(a[0]! as double, a[1]! as double, a[2]! as double, a[3]! as double);
      case 'scroll':
        _scroll(a[0]! as double, a[1]! as double, a[2]! as double, a[3]! as double);
      case 'menu':
        await _menu((a[0]! as List).cast<String>());
    }
    return null;
  }

  // Reading.

  /// Every window showing, front to back.
  List<({int pid, String app, String title, Box box, int layer})> _windows() {
    final list = _c.CGWindowListCopyWindowInfo(1 | 16, 0);
    if (list == nullptr) return const [];
    Pointer<Void> get(Pointer<Void> d, String k) =>
        _c.CFDictionaryGetValue(d.cast(), _str(k).cast());
    final out = [
      for (final w in _items(list.cast()))
        (
          pid: _number(get(w, 'kCGWindowOwnerPID'))?.toInt() ?? 0,
          app: _string(get(w, 'kCGWindowOwnerName')) ?? '',
          title: _string(get(w, 'kCGWindowName')) ?? '',
          layer: _number(get(w, 'kCGWindowLayer'))?.toInt() ?? 0,
          box: () {
            final b = get(w, 'kCGWindowBounds');
            double n(String k) => b == nullptr ? 0 : _number(get(b, k))?.toDouble() ?? 0;
            return (x: n('X'), y: n('Y'), w: n('Width'), h: n('Height'));
          }(),
        ),
    ];
    _c.CFRelease(list.cast());
    return out;
  }

  WindowView _read(int? pid) {
    final windows = _windows()
        .where((w) => w.layer == 0 && w.pid != own && w.box.w > 80 && w.box.h > 60)
        .toList();
    final front = pid == null
        ? windows.firstOrNull
        : windows.where((w) => w.pid == pid).firstOrNull;
    final p = pid ?? front?.pid;
    if (p == null) {
      return const WindowView(pid: 0, app: 'The desktop', title: 'no window is open');
    }
    if (p != _pid) _forget();
    _pid = p;
    final app = _c.AXUIElementCreateApplication(p).cast<__El>();
    _c.AXUIElementSetMessagingTimeout(app.cast(), 1.5);
    // Chrome and Electron build their controls only once something asks.
    var waking = false;
    if (_woken.add(p)) {
      for (final k in ['AXManualAccessibility', 'AXEnhancedUserInterface']) {
        if (_c.AXUIElementSetAttributeValue(app.cast(), _str(k), _c.kCFBooleanTrue.cast()) == 0) {
          waking = true;
          break;
        }
      }
    }
    final root = _attr(app, 'AXFocusedWindow') ?? _attr(app, 'AXMainWindow') ?? _first(app);
    // Its own place, not the first window the system lists for the app.
    final box = (root == null ? null : _boxOf(root.cast())) ?? front?.box;
    final walk = _Walk(root == null ? null : box);
    if (waking && root != null) {
      sleep(const Duration(milliseconds: 350));
    }
    final title = root == null
        ? front?.title ?? ''
        : _text(root.cast(), 'AXTitle') ?? front?.title ?? '';
    if (root != null) {
      _descend(root.cast(), walk, 0);
    }
    // A menu pulled down, or a right-click's, hangs off the app.
    final children = _attr(app, 'AXChildren');
    if (children != null) {
      for (final c in _items(children)) {
        if (_text(c.cast(), 'AXRole') == 'AXMenu') _descend(c.cast(), walk..window = null, 0);
      }
      _c.CFRelease(children);
    }
    if (root != null) _c.CFRelease(root);
    _c.CFRelease(app.cast());
    final seen = <String>{};
    return WindowView(
      pid: p,
      app: front?.app ?? 'App $p',
      appId: _bundleId(p),
      title: title,
      box: box,
      controls: walk.out,
      cut: walk.cut,
      others: [
        for (final w in windows)
          if (!identical(w, front))
            if (w.title.isEmpty ? w.app : '${w.app}: ${w.title}' case final s when seen.add(s)) s,
      ],
    );
  }

  Pointer<Void>? _first(_El app) {
    final all = _attr(app, 'AXWindows');
    if (all == null) return null;
    final w = _items(all).firstOrNull;
    if (w != null) _c.CFRetain(w);
    _c.CFRelease(all);
    return w;
  }

  final _ids = <int, String>{};

  /// The app's bundle id, from its own Info.plist.
  String _bundleId(int pid) => _ids[pid] ??= () {
    try {
      final exe = '${Process.runSync('/bin/ps', ['-o', 'comm=', '-p', '$pid']).stdout}'.trim();
      final at = exe.indexOf('.app/Contents/');
      if (at < 0) return '';
      final plist = '${exe.substring(0, at)}.app/Contents/Info';
      return '${Process.runSync('/usr/bin/defaults', ['read', plist, 'CFBundleIdentifier']).stdout}'
          .trim();
    } on Object {
      return '';
    }
  }();

  static const _roles = {
    'AXButton': 'button', 'AXMenuButton': 'menu button', 'AXPopUpButton': 'choice', //
    'AXTextField': 'field', 'AXTextArea': 'text area', 'AXComboBox': 'field',
    'AXSearchField': 'field', 'AXCheckBox': 'checkbox', 'AXRadioButton': 'option',
    'AXLink': 'link', 'AXSlider': 'slider', 'AXIncrementor': 'stepper',
    'AXMenuItem': 'menu item', 'AXMenuBarItem': 'menu', 'AXDisclosureTriangle': 'disclosure',
    'AXStaticText': 'text', 'AXHeading': 'heading', 'AXImage': 'image', 'AXRow': 'row',
    'AXCell': 'cell', 'AXColorWell': 'color', 'AXDateField': 'field', 'AXTabButton': 'tab',
    'AXSwitch': 'switch', 'AXToggle': 'switch',
  };
  static const _titleButtons = {
    'AXCloseButton': 'Close this window',
    'AXMinimizeButton': 'Minimize this window',
    'AXFullScreenButton': 'Make this window full screen',
    'AXZoomButton': 'Zoom this window',
  };
  static const _writable = {'field', 'text area'};

  void _descend(_El e, _Walk w, int depth) {
    if (w.full || depth > 60) {
      w.cut = w.cut || w.full;
      return;
    }
    final out = malloc<Pointer<Void>>()..value = nullptr;
    final r = _c.AXUIElementCopyMultipleAttributeValues(
      e.cast(),
      _askedArray.cast(),
      0,
      out.cast(), //
    );
    final got = out.value;
    malloc.free(out);
    if (r != 0 || got == nullptr) return;
    final v = _items(got.cast());
    final role = _string(v[0]) ?? '', sub = _string(v[1]) ?? '';
    final pos = _pair(v[7], 1), size = _pair(v[8], 2);
    final box = pos == null || size == null ? null : (x: pos.$1, y: pos.$2, w: size.$1, h: size.$2);
    // Scrolled out of sight, with all that is in it.
    if (box != null && box.w > 1 && box.h > 1 && w.hides(box)) {
      w.cut = true;
      _c.CFRelease(got.cast());
      return;
    }
    var kind = _roles[role];
    if (sub == 'AXTabButton') kind = 'tab';
    if (sub == 'AXSwitch' || sub == 'AXToggle') kind = 'switch';
    final secret = sub == 'AXSecureTextField';
    String said(int i) => (_string(v[i]) ?? '').trim();
    var name = [said(2), said(3)].firstWhere((s) => s.isNotEmpty, orElse: () => '');
    final raw = v[4];
    final number = _number(raw);
    var value = secret ? '' : (_string(raw) ?? (number == null ? '' : '$number')).trim();
    bool? on;
    if (const {'checkbox', 'option', 'switch', 'tab'}.contains(kind)) {
      on = number == null ? null : number != 0;
      value = '';
    } else if (const {'row', 'cell', 'menu item'}.contains(kind)) {
      on = _number(v[10]) == 1 ? true : null;
    }
    if (kind == 'text' || kind == 'heading') {
      if (name.isEmpty || name == value) (name, value) = (value.isEmpty ? name : value, '');
    }
    if (name.isEmpty && _writable.contains(kind)) name = said(11);
    // The three at the top of a window have no name of their own.
    name = _titleButtons[sub] ?? name;
    if (name.isEmpty) name = said(12);
    final children = _items(v[9]);

    var inside = w;
    var keep = kind != null && (box == null || (box.w > 0 && box.h > 0));
    // A row is known by the words in it; what can be pressed in it is listed too.
    if (keep && (kind == 'row' || kind == 'cell' || (name.isEmpty && !_writable.contains(kind)))) {
      final words = <String>[];
      for (final c in children) {
        _gather(c.cast(), words, 0);
      }
      if (name.isEmpty) name = words.join(' · ');
      inside = w.quiet();
    } else if (keep && const {'button', 'link', 'menu item', 'heading'}.contains(kind)) {
      inside = w.quiet();
    }
    // Words already in what holds them, and things with nothing to call them.
    if ((kind == 'text' || kind == 'heading') && (name.isEmpty || w.silent)) keep = false;
    if ((kind == 'image' || kind == 'row' || kind == 'cell') && name.isEmpty) keep = false;
    if (kind == 'image' && w.silent) keep = false;
    if (kind == 'cell' && w.silent) keep = false;
    if (keep) {
      w.out.add(
        Control(
          ref: _refOf(e),
          role: kind!,
          name: name,
          value: value,
          box: box,
          enabled: _number(v[5]) != 0,
          focused: _number(v[6]) == 1,
          on: on,
          secret: secret,
        ),
      );
    }
    // A menu's items are under it even while it is closed: the menu step reaches those.
    if (role != 'AXMenuBar' && !(kind == 'menu item' || kind == 'choice')) {
      for (final c in children) {
        _descend(c.cast(), inside, depth + 1);
      }
    } else if (kind == 'choice' || kind == 'menu item') {
      for (final c in children) {
        // Open now, so on the screen.
        final at = _attr(c.cast(), 'AXSize');
        final open = at != null && (_pair(at, 2)?.$2 ?? 0) > 4;
        if (at != null) _c.CFRelease(at);
        if (open) _descend(c.cast(), _Walk.within(w)..window = null, depth + 1);
      }
    }
    _c.CFRelease(got.cast());
  }

  void _gather(_El e, List<String> words, int depth) {
    if (depth > 6 || words.length >= 6) return;
    final role = _text(e, 'AXRole') ?? '';
    if (role == 'AXStaticText' || role == 'AXTextField') {
      final s = (_text(e, 'AXValue') ?? _text(e, 'AXTitle') ?? '').trim();
      if (s.isNotEmpty && !words.contains(s)) words.add(s);
    } else if (role == 'AXImage') {
      final s = (_text(e, 'AXDescription') ?? '').trim();
      if (s.isNotEmpty && !words.contains(s)) words.add(s);
    }
    final kids = _attr(e, 'AXChildren');
    if (kids == null) return;
    for (final c in _items(kids).take(12)) {
      _gather(c.cast(), words, depth + 1);
    }
    _c.CFRelease(kids);
  }

  /// [e]'s ref: the one it had, else a new one.
  String _refOf(_El e) {
    final h = _c.CFHash(e.cast());
    final same = _byHash[h] ??= [];
    for (final r in same) {
      if (_c.CFEqual(_refs[r]!.cast(), e.cast()) != 0) return r;
    }
    final ref = 'e${++_next}';
    _c.CFRetain(e.cast());
    _refs[ref] = e;
    same.add(ref);
    return ref;
  }

  void _forget() {
    for (final e in _refs.values) {
      _c.CFRelease(e.cast());
    }
    _refs.clear();
    _byHash.clear();
  }

  _El _el(String ref) =>
      _refs[ref] ??
      (throw HandsTrouble(
        'There is no $ref in this window now. Look again and use a ref from there.',
      ));

  // Using.

  Box? _boxOf(_El e) {
    final p = _attr(e, 'AXPosition'), s = _attr(e, 'AXSize');
    final at = p == null ? null : _pair(p, 1), size = s == null ? null : _pair(s, 2);
    if (p != null) _c.CFRelease(p);
    if (s != null) _c.CFRelease(s);
    return at == null || size == null ? null : (x: at.$1, y: at.$2, w: size.$1, h: size.$2);
  }

  Future<void> _press(String ref) async {
    final e = _el(ref);
    final names = malloc<Pointer<Void>>()..value = nullptr;
    _c.AXUIElementCopyActionNames(e.cast(), names.cast());
    final can = [for (final n in _items(names.value)) _string(n) ?? ''];
    if (names.value != nullptr) _c.CFRelease(names.value);
    malloc.free(names);
    for (final a in const ['AXPress', 'AXConfirm', 'AXPick', 'AXOpen']) {
      if (!can.contains(a)) continue;
      final r = _c.AXUIElementPerformAction(e.cast(), _str(a));
      // -25204: the app did not answer in time, as when it opened a dialog
      // it waits in. What it did shows in the next read.
      if (r == 0 || r == -25204) return;
    }
    // Rows and the like are chosen, not pressed.
    if (_c.AXUIElementSetAttributeValue(
          e.cast(),
          _str('AXSelected'),
          _c.kCFBooleanTrue.cast(), //
        ) ==
        0) {
      return;
    }
    final b = _boxOf(e);
    if (b == null) throw HandsTrouble('$ref cannot be pressed.');
    await _click(b.x + b.w / 2, b.y + b.h / 2);
  }

  void _focus(_El e) =>
      _c.AXUIElementSetAttributeValue(e.cast(), _str('AXFocused'), _c.kCFBooleanTrue.cast());

  void _notSecret(_El e) {
    if (_text(e, 'AXSubrole') == 'AXSecureTextField') {
      throw const HandsTrouble(
        'That is a password field. The person types passwords themselves: ask them to, and wait.',
      );
    }
  }

  Future<void> _set(String ref, String value) async {
    final e = _el(ref);
    _notSecret(e);
    final settable = malloc<UnsignedChar>()..value = 0;
    _c.AXUIElementIsAttributeSettable(e.cast(), _str('AXValue'), settable);
    final can = settable.value != 0;
    malloc.free(settable);
    _focus(e);
    if (can) {
      final v = _cf(value);
      final r = _c.AXUIElementSetAttributeValue(e.cast(), _str('AXValue'), v.cast());
      _c.CFRelease(v.cast());
      if (r == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        if ((_text(e, 'AXValue') ?? value).trim() == value.trim()) return;
      }
    }
    // Apps that say yes and change nothing: by the keyboard, as a person.
    if (!_has(e)) {
      final b = _boxOf(e);
      if (b == null) throw HandsTrouble('$ref takes no text.');
      await _click(b.x + b.w / 2, b.y + b.h / 2);
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    _key('a', const ['cmd']);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await _type(value);
  }

  bool _has(_El e) {
    final v = _attr(e, 'AXFocused');
    final on = v != null && _number(v) == 1;
    if (v != null) _c.CFRelease(v);
    return on;
  }

  void _post(Pointer<Void> e, {bool toApp = false}) {
    _c.CGEventSetIntegerValueField(e.cast(), 42 /* eventSourceUserData */, _agentTag);
    // Keys go to the app being used, never to whatever is in front by then
    // (Helmy's own bar, asking the person something).
    toApp ? _c.CGEventPostToPid(_pid, e.cast()) : _c.CGEventPost(0, e.cast());
    _c.CFRelease(e.cast());
  }

  Future<void> _type(String text) async {
    if (_pid == 0) throw const HandsTrouble('Look at a window first.');
    final app = _c.AXUIElementCreateApplication(_pid).cast<__El>();
    final at = _attr(app, 'AXFocusedUIElement');
    try {
      if (at != null) _notSecret(at.cast());
    } finally {
      if (at != null) _c.CFRelease(at);
      _c.CFRelease(app.cast());
    }
    final lines = text.split('\n');
    for (var l = 0; l < lines.length; l++) {
      if (l > 0) _key('return', const []);
      final units = lines[l].codeUnits;
      for (var i = 0; i < units.length;) {
        var n = (units.length - i).clamp(0, 16);
        // Never half of a character kept in two.
        if (i + n < units.length && (units[i + n - 1] & 0xFC00) == 0xD800) n--;
        final p = malloc<UnsignedShort>(n);
        for (var k = 0; k < n; k++) {
          p[k] = units[i + k];
        }
        for (final down in const [true, false]) {
          final e = _c.CGEventCreateKeyboardEvent(nullptr, 0, down);
          _c.CGEventKeyboardSetUnicodeString(e, n, p);
          _post(e.cast(), toApp: true);
        }
        malloc.free(p);
        i += n;
        await Future<void>.delayed(const Duration(milliseconds: 4));
      }
    }
  }

  /// A US layout's key codes, whatever the Mac's own layout prints for them.
  static const _codes = {
    'return': 36, 'enter': 36, 'tab': 48, 'space': 49, 'delete': 51, 'backspace': 51, 'escape': 53,
    'forwarddelete': 117, 'home': 115, 'end': 119, 'pageup': 116, 'pagedown': 121, //
    'left': 123, 'right': 124, 'down': 125, 'up': 126,
    'a': 0, 's': 1, 'd': 2, 'f': 3, 'h': 4, 'g': 5, 'z': 6, 'x': 7, 'c': 8, 'v': 9, 'b': 11,
    'q': 12, 'w': 13, 'e': 14, 'r': 15, 'y': 16, 't': 17, 'o': 31, 'u': 32, 'i': 34, 'p': 35,
    'l': 37, 'j': 38, 'k': 40, 'n': 45, 'm': 46,
    '1': 18, '2': 19, '3': 20, '4': 21, '6': 22, '5': 23, '9': 25, '7': 26, '8': 28, '0': 29,
    '-': 27, '=': 24, '[': 33, ']': 30, ';': 41, "'": 39, ',': 43, '.': 47, '/': 44, r'\': 42,
    '`': 50, 'f1': 122, 'f2': 120, 'f3': 99, 'f4': 118, 'f5': 96, 'f6': 97, 'f7': 98, 'f8': 100,
    'f9': 101, 'f10': 109, 'f11': 103, 'f12': 111,
  };

  void _key(String key, List<String> mods) {
    if (_pid == 0) throw const HandsTrouble('Look at a window first.');
    final code = _codes[key.toLowerCase()];
    if (code == null) throw HandsTrouble('No key called "$key".');
    var flags = 0;
    if (mods.contains('shift')) flags |= 0x20000;
    if (mods.contains('ctrl')) flags |= 0x40000;
    if (mods.contains('alt')) flags |= 0x80000;
    if (mods.contains('cmd')) flags |= 0x100000;
    for (final down in const [true, false]) {
      final e = _c.CGEventCreateKeyboardEvent(nullptr, code, down);
      _c.CGEventSetFlags(e, flags);
      _post(e.cast(), toApp: true);
    }
  }

  /// Only on the window that was read: another over it was never looked at,
  /// so nothing asked about it. And never on Helmy itself: its own bar is
  /// where the person says yes.
  void _mayPoint(double x, double y) {
    for (final w in _windows()) {
      final b = w.box;
      if (x < b.x || y < b.y || x > b.x + b.w || y > b.y + b.h) continue;
      // What is drawn over the screen lets clicks through, and covers all of it.
      if (w.pid != _pid && w.layer > 0 && b.w > 1000) continue;
      if (w.pid == own) {
        throw const HandsTrouble("That is Helmy's own window, which you may not use.");
      }
      if (w.pid != _pid) {
        throw const HandsTrouble(
          'Another window is over that place. Bring the app forward with open, and look again.',
        );
      }
      return;
    }
  }

  void _mouse(int type, double x, double y, {int button = 0, int count = 1}) {
    final p = malloc<CGPoint>();
    p.ref
      ..x = x
      ..y = y;
    final e = _c.CGEventCreateMouseEvent(nullptr, type, p.ref, button);
    malloc.free(p);
    _c.CGEventSetIntegerValueField(e, 1 /* mouseEventClickState */, count);
    _post(e.cast());
  }

  Future<void> _click(double x, double y, {bool right = false, int count = 1}) async {
    _mayPoint(x, y);
    _mouse(5, x, y);
    for (var i = 1; i <= count; i++) {
      _mouse(right ? 3 : 1, x, y, button: right ? 1 : 0, count: i);
      _mouse(right ? 4 : 2, x, y, button: right ? 1 : 0, count: i);
      if (i < count) await Future<void>.delayed(const Duration(milliseconds: 30));
    }
  }

  Future<void> _drag(double x, double y, double toX, double toY) async {
    _mayPoint(x, y);
    _mayPoint(toX, toY);
    _mouse(5, x, y);
    _mouse(1, x, y);
    for (var i = 1; i <= 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 14));
      _mouse(6, x + (toX - x) * i / 10, y + (toY - y) * i / 10);
    }
    _mouse(2, toX, toY);
  }

  void _scroll(double x, double y, double down, double across) {
    _mayPoint(x, y);
    _mouse(5, x, y);
    final e = _c.CGEventCreateScrollWheelEvent2(
      nullptr,
      1 /* lines */,
      2,
      -down.round(),
      -across.round(),
      0, //
    );
    _post(e.cast());
  }

  Future<void> _menu(List<String> path) async {
    if (path.isEmpty) throw const HandsTrouble('Give the menu as a path: ["File", "Save"].');
    if (_pid == 0) throw const HandsTrouble('Look at a window first.');
    final app = _c.AXUIElementCreateApplication(_pid).cast<__El>();
    final bar = _attr(app, 'AXMenuBar');
    _c.CFRelease(app.cast());
    if (bar == null) throw const HandsTrouble('This app has no menu bar.');
    String plain(String s) => s.toLowerCase().replaceAll('…', '').replaceAll('...', '').trim();
    // A menu holds its items in an AXMenu.
    (List<(String, _El)>, List<Pointer<Void>>) under(_El e) {
      final items = <(String, _El)>[], held = <Pointer<Void>>[];
      final kids = _attr(e, 'AXChildren');
      if (kids == null) return (items, held);
      held.add(kids);
      for (final k in _items(kids)) {
        if (_text(k.cast(), 'AXRole') == 'AXMenu') {
          final (more, also) = under(k.cast());
          items.addAll(more);
          held.addAll(also);
        } else {
          items.add((_text(k.cast(), 'AXTitle') ?? '', k.cast()));
        }
      }
      return (items, held);
    }

    final held = <Pointer<Void>>[bar];
    try {
      var at = bar.cast<__El>();
      for (final (i, step) in path.indexed) {
        final (items, more) = under(at);
        held.addAll(more);
        final found = items.where((m) => plain(m.$1) == plain(step)).firstOrNull;
        if (found == null) {
          final names = [
            for (final m in items)
              if (m.$1.isNotEmpty) m.$1,
          ].take(40).join(', ');
          throw HandsTrouble(
            'No "$step" ${i == 0 ? 'menu' : 'in ${path[i - 1]}'}. There is: $names.',
          );
        }
        at = found.$2;
      }
      final v = _attr(at, 'AXEnabled');
      final off = v != null && _number(v) == 0;
      if (v != null) _c.CFRelease(v);
      if (off) throw HandsTrouble('${path.join(' > ')} is not available right now.');
      _c.AXUIElementPerformAction(at.cast(), _str('AXPress'));
    } finally {
      held.forEach(_c.CFRelease);
    }
  }
}

/// One read of a window, as it goes.
class _Walk {
  _Walk(this.window) : out = [], until = DateTime.now().add(const Duration(milliseconds: 1400));
  _Walk.within(_Walk w) : out = w.out, until = w.until, window = w.window, top = w;

  static const most = 350;
  final List<Control> out;
  final DateTime until;

  /// What is outside it is out of sight.
  Box? window;

  /// Inside something already named by its words.
  bool silent = false;

  /// Something was left out; kept on the walk this one is part of.
  bool get cut => top?.cut ?? _cut;
  set cut(bool v) => top == null ? _cut = v : top!.cut = v;
  bool _cut = false;
  _Walk? top;

  bool get full => out.length >= most || DateTime.now().isAfter(until);

  _Walk quiet() => _Walk.within(this)..silent = true;

  bool hides(Box b) {
    final w = window;
    if (w == null) return false;
    return b.x >= w.x + w.w || b.y >= w.y + w.h || b.x + b.w <= w.x || b.y + b.h <= w.y;
  }
}

/// The apps on this Mac, by name: those the person installed, then Apple's.
List<String> installedApps() => [
  for (final folder in ['/Applications', '/System/Applications'])
    if (Directory(folder) case final d when d.existsSync())
      for (final f in d.listSync())
        if (f.path.endsWith('.app')) f.path.split('/').last.replaceAll('.app', ''),
];
