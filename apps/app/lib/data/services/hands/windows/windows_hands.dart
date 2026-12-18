import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import '../../../../domain/hands.dart';
import '../hands_driver.dart';

/// Hands on Windows: UI Automation for what is in a window and for using it,
/// SendInput for the rest. In an isolate of its own, as on the Mac: an app slow
/// to answer would otherwise hold Helmy's windows still.
///
/// Places are in the screen's own pixels, as UI Automation and SendInput give
/// and take them (Helmy is aware of each monitor's scale).
class WindowsHands implements HandsDriver {
  WindowsHands({int? own}) : _own = own ?? pid;

  /// Helmy itself: never read, never used.
  final int _own;

  Future<SendPort>? _worker;
  Isolate? _isolate;

  Future<SendPort> _start() async {
    final port = ReceivePort();
    _isolate = await Isolate.spawn(_run, (port.sendPort, _own), debugName: 'hands');
    return await port.first as SendPort;
  }

  Future<Object?> _ask(String op, [List<Object?> args = const []]) async {
    if (const {
      'press',
      'set',
      'type',
      'key',
      'point',
      'click',
      'drag',
      'scroll',
      'menu',
      'open',
    }.contains(op)) {
      AgentInput.mark();
    }
    final to = await (_worker ??= _start());
    final back = ReceivePort();
    to.send((op, args, back.sendPort));
    final (ok, answer, code) = await back.first as (bool, Object?, String);
    if (op != 'read') AgentInput.mark();
    if (!ok) throw HandsTrouble('$answer', code: code);
    return answer;
  }

  /// Windows asks no permission to use other apps: an app run as
  /// administrator is the one it keeps out (it says so when it meets one).
  @override
  Future<bool> allowed() async => true;
  @override
  Future<WindowView> read({int? pid}) async => await _ask('read', [pid]) as WindowView;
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
  Future<void> open(String what) => _ask('open', [what]);

  @override
  Future<void> close() async {
    _isolate?.kill();
    _isolate = null;
    _worker = null;
  }

  static Future<void> _run((SendPort, int) start) async {
    final (back, own) = start;
    final port = ReceivePort();
    final ua = _Ua(own);
    back.send(port.sendPort);
    await for (final message in port) {
      final (op, args, reply) = message as (String, List<Object?>, SendPort);
      try {
        reply.send((true, await ua.act(op, args), ''));
      } on HandsTrouble catch (t) {
        reply.send((false, t.message, t.code));
      } on WindowsException catch (e) {
        reply.send((false, _said(e), 'other'));
      } on Object catch (e) {
        reply.send((false, '$e', 'other'));
      }
    }
  }

  static String _said(WindowsException e) => switch (e.hr) {
    // UIA_E_ELEMENTNOTAVAILABLE: gone since it was read.
    final h when h == -2147220991 => 'That control is gone. Look again.',
    // E_ACCESSDENIED: an app run as administrator.
    final h when h == -2147024891 =>
      'Windows keeps Helmy out of that app, because it runs as administrator. Ask the person to do '
          'this step.',
    _ => e.toString(),
  };
}

/// One top-level window, as Windows lists them front to back.
typedef _Win = ({HWND hwnd, int pid, String app, String title, Box box});

/// The calls themselves, on the worker's isolate.
class _Ua {
  _Ua(this.own) {
    CoInitializeEx(COINIT_MULTITHREADED);
    // Places in the screen's own pixels, whatever each monitor's scale.
    SetThreadDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
    _ua = CoCreateInstance<IUIAutomation>(CUIAutomation.toNative(), null, CLSCTX_INPROC_SERVER);
    _cache = _ua.createCacheRequest()!;
    for (final p in _asked) {
      _cache.addProperty(p);
    }
    _cache.treeScope = TreeScope_Element;
    _children = _ua.createCacheRequest()!;
    for (final p in _asked) {
      _children.addProperty(p);
    }
    _children.treeScope = TreeScope_Children;
    _controlView = _ua.controlViewCondition!;
    _children.treeFilter = _controlView;
  }

  final int own;
  late final IUIAutomation _ua;
  late final IUIAutomationCacheRequest _cache, _children;
  late final IUIAutomationCondition _controlView;

  /// On every event Helmy sends, so the person's own are told apart
  /// (the same tag the Mac puts on its events).
  static const agentTag = 0x48454C4D;

  static const _asked = [
    UIA_ControlTypePropertyId, UIA_NamePropertyId, UIA_BoundingRectanglePropertyId, //
    UIA_IsEnabledPropertyId, UIA_HasKeyboardFocusPropertyId, UIA_IsPasswordPropertyId,
    UIA_HelpTextPropertyId, UIA_ValueValuePropertyId, UIA_ToggleToggleStatePropertyId,
    UIA_SelectionItemIsSelectedPropertyId, UIA_HeadingLevelPropertyId, UIA_IsOffscreenPropertyId,
    UIA_ExpandCollapseExpandCollapseStatePropertyId, UIA_IsValuePatternAvailablePropertyId,
  ];

  /// The controls the agent has been told of, kept so a ref goes on meaning
  /// the same one.
  final _refs = <String, IUIAutomationElement>{};
  final _byId = <String, String>{};
  int _next = 0;
  int _pid = 0;
  HWND? _hwnd;

  Future<Object?> act(String op, List<Object?> a) async {
    switch (op) {
      case 'read':
        return _read(a[0] as int?);
      case 'press':
        await _press(a[0]! as String);
      case 'focus':
        _el(a[0]! as String).setFocus();
      case 'set':
        await _set(a[0]! as String, a[1]! as String);
      case 'type':
        await _type(a[0]! as String);
      case 'key':
        await _key(a[0]! as String, (a[1]! as List).cast<String>());
      case 'point':
        final x = a[0]! as double, y = a[1]! as double;
        // Twice: some pages only notice it moving.
        _move(x - 2, y);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        _move(x, y);
      case 'click':
        await _click(a[0]! as double, a[1]! as double, right: a[2]! as bool, count: a[3]! as int);
      case 'drag':
        await _drag(a[0]! as double, a[1]! as double, a[2]! as double, a[3]! as double);
      case 'scroll':
        _scroll(a[0]! as double, a[1]! as double, a[2]! as double, a[3]! as double);
      case 'menu':
        await _menu((a[0]! as List).cast<String>());
      case 'open':
        await _open(a[0]! as String);
    }
    return null;
  }

  // Reading.

  /// Every window a person would call one, front to back.
  List<_Win> _windows() {
    final out = <_Win>[];
    var h = GetTopWindow(null).value;
    while (!h.isNull) {
      if (_isWindow(h)) {
        final p = _pidOf(h);
        out.add((hwnd: h, pid: p, app: _appOf(p, h), title: _titleOf(h), box: _rectOf(h)));
      }
      h = GetWindow(h, GW_HWNDNEXT).value;
    }
    return out;
  }

  bool _isWindow(HWND h) {
    if (!IsWindowVisible(h) || IsIconic(h)) return false;
    final ex = GetWindowLongPtr(h, GWL_EXSTYLE).value;
    if (ex & WS_EX_TOOLWINDOW != 0) return false;
    // Store apps keep windows that are there but never shown: "cloaked".
    final cloaked = calloc<Uint32>();
    try {
      try {
        DwmGetWindowAttribute(h, DWMWA_CLOAKED, cloaked, sizeOf<Uint32>());
        if (cloaked.value != 0) return false;
      } on WindowsException {
        // Not known: shown.
      }
    } finally {
      calloc.free(cloaked);
    }
    final b = _rectOf(h);
    return b.w > 80 && b.h > 60;
  }

  int _pidOf(HWND h) {
    final p = calloc<Uint32>();
    try {
      GetWindowThreadProcessId(h, p);
      return p.value;
    } finally {
      calloc.free(p);
    }
  }

  String _titleOf(HWND h) {
    final n = GetWindowTextLength(h).value;
    if (n == 0) return '';
    final buf = wsalloc(n + 1);
    try {
      GetWindowText(h, PWSTR(buf), n + 1);
      return buf.toDartString();
    } finally {
      free(buf);
    }
  }

  Box _rectOf(HWND h) {
    final r = calloc<RECT>();
    try {
      // The window as it is seen, without the invisible frame Windows adds.
      try {
        DwmGetWindowAttribute(h, DWMWA_EXTENDED_FRAME_BOUNDS, r, sizeOf<RECT>());
      } on WindowsException {
        GetWindowRect(h, r);
      }
      return _box(r.ref);
    } finally {
      calloc.free(r);
    }
  }

  static Box _box(RECT r) => (
    x: r.left.toDouble(),
    y: r.top.toDouble(),
    w: (r.right - r.left).toDouble(),
    h: (r.bottom - r.top).toDouble(),
  );

  final _exes = <int, String>{};

  /// The program's path, for its name and as its id.
  String _exeOf(int pid) => _exes[pid] ??= () {
    final p = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, pid).value;
    if (p.isNull) return '';
    final buf = wsalloc(1024);
    final size = calloc<Uint32>()..value = 1024;
    try {
      return QueryFullProcessImageName(p, PROCESS_NAME_WIN32, PWSTR(buf), size).value
          ? buf.toDartString()
          : '';
    } finally {
      free(buf);
      calloc.free(size);
      CloseHandle(p);
    }
  }();

  /// What a person calls the app: the program's own name, from its file.
  String _appOf(int pid, HWND h) {
    final exe = _exeOf(pid);
    final stem = exe.split(r'\').last.replaceAll(RegExp(r'\.exe$', caseSensitive: false), '');
    // A Store app's windows belong to the frame that hosts them: its title names it.
    if (stem.toLowerCase() == 'applicationframehost') {
      final t = _titleOf(h);
      return t.contains(' - ') ? t.split(' - ').last : t;
    }
    return _known[stem.toLowerCase()] ?? stem;
  }

  static const _known = {
    'chrome': 'Google Chrome', 'msedge': 'Microsoft Edge', 'firefox': 'Firefox', //
    'brave': 'Brave Browser', 'explorer': 'File Explorer', 'notepad': 'Notepad',
    'winword': 'Word', 'excel': 'Excel', 'powerpnt': 'PowerPoint', 'outlook': 'Outlook',
    'olk': 'Outlook', 'code': 'Visual Studio Code', 'windowsterminal': 'Terminal',
    'slack': 'Slack', 'teams': 'Microsoft Teams', 'ms-teams': 'Microsoft Teams',
    'spotify': 'Spotify', 'discord': 'Discord', 'mspaint': 'Paint', 'calc': 'Calculator',
  };

  WindowView _read(int? pid) {
    final windows = _windows().where((w) => w.pid != own).toList();
    final fg = GetForegroundWindow();
    final front = pid != null
        ? windows.where((w) => w.pid == pid).firstOrNull
        : windows.where((w) => w.hwnd == fg).firstOrNull ?? windows.firstOrNull;
    if (front == null) {
      return const WindowView(pid: 0, app: 'The desktop', title: 'no window is open');
    }
    if (front.pid != _pid) _forget();
    _pid = front.pid;
    _hwnd = front.hwnd;
    final walk = _Walk(front.box);
    final root = _ua.elementFromHandleBuildCache(front.hwnd, _cache);
    if (root != null) {
      _descend(root, walk, 0);
      root.release();
    }
    // A menu or a list that drops down is a window of its own, over the app.
    for (final w in _popups(front.pid, front.hwnd)) {
      final e = _ua.elementFromHandleBuildCache(w, _cache);
      if (e == null) continue;
      _descend(e, _Walk.within(walk)..window = null, 0);
      e.release();
    }
    final seen = <String>{};
    return WindowView(
      pid: front.pid,
      app: front.app,
      appId: _exeOf(front.pid),
      title: front.title,
      box: front.box,
      controls: walk.out,
      cut: walk.cut,
      others: [
        for (final w in windows)
          if (!identical(w, front))
            if (w.title.isEmpty ? w.app : '${w.app}: ${w.title}' case final s when seen.add(s)) s,
      ],
    );
  }

  /// [pid]'s windows that hang over its window: menus, drop-downs.
  List<HWND> _popups(int pid, HWND main) {
    final out = <HWND>[];
    var h = GetTopWindow(null).value;
    while (!h.isNull) {
      if (h != main && IsWindowVisible(h) && _pidOf(h) == pid) {
        final style = GetWindowLongPtr(h, GWL_STYLE).value;
        final cls = _classOf(h);
        if (style & WS_POPUP != 0 &&
            (cls == '#32768' || cls.contains('DropDown') || cls.contains('Popup'))) {
          out.add(h);
        }
      }
      h = GetWindow(h, GW_HWNDNEXT).value;
    }
    return out;
  }

  String _classOf(HWND h) {
    final buf = wsalloc(256);
    try {
      GetClassName(h, PWSTR(buf), 256);
      return buf.toDartString();
    } finally {
      free(buf);
    }
  }

  static const _roles = {
    50000: 'button', 50002: 'checkbox', 50003: 'choice', 50004: 'field', 50005: 'link', //
    50006: 'image', 50007: 'row', 50011: 'menu item', 50010: 'menu', 50013: 'option',
    50015: 'slider', 50016: 'stepper', 50019: 'tab', 50020: 'text', 50024: 'row', 50029: 'row',
    50030: 'text area', 50031: 'menu button', 50035: 'button',
  };
  static const _writable = {'field', 'text area'};

  /// What [e] holds of [p], from its cache.
  Object? _v(IUIAutomationElement e, int p) {
    final v = e.getCachedPropertyValue(UIA_PROPERTY_ID(p));
    try {
      return switch (v.ref.vt) {
        VT_BSTR => v.ref.bstrVal.isNull ? '' : v.ref.bstrVal.toDartString(),
        VT_BOOL => v.ref.boolVal,
        VT_I4 => v.ref.lVal,
        VT_R8 => v.ref.dblVal,
        _ => null,
      };
    } finally {
      VariantClear(v);
      free(v);
    }
  }

  Box? _boxIn(IUIAutomationElement e) {
    final r = e.cachedBoundingRectangle;
    try {
      final b = _box(r.ref);
      return b.w <= 0 || b.h <= 0 ? null : b;
    } finally {
      free(r);
    }
  }

  void _descend(IUIAutomationElement e, _Walk w, int depth) {
    if (w.full || depth > 60) {
      w.cut = w.cut || w.full;
      return;
    }
    final type = (_v(e, UIA_ControlTypePropertyId) as int?) ?? 0;
    final box = _boxIn(e);
    // Scrolled out of sight, with all that is in it.
    if (box != null && w.hides(box)) {
      w.cut = true;
      return;
    }
    if (_v(e, UIA_IsOffscreenPropertyId) == true && box == null) return;
    var kind = _roles[type];
    final secret = _v(e, UIA_IsPasswordPropertyId) == true;
    // A choice you can type in is a field.
    if (kind == 'choice' && _v(e, UIA_IsValuePatternAvailablePropertyId) == true) {
      final expanded = _v(e, UIA_ExpandCollapseExpandCollapseStatePropertyId);
      if (expanded == null) kind = 'field';
    }
    final heading = _v(e, UIA_HeadingLevelPropertyId);
    if (kind == 'text' && heading is int && heading != HeadingLevel_None) kind = 'heading';
    var name = '${_v(e, UIA_NamePropertyId) ?? ''}'.trim();
    var value = secret ? '' : '${_v(e, UIA_ValueValuePropertyId) ?? ''}'.trim();
    bool? on;
    if (const {'checkbox', 'option', 'tab', 'row', 'menu item'}.contains(kind)) {
      final toggle = _v(e, UIA_ToggleToggleStatePropertyId);
      final picked = _v(e, UIA_SelectionItemIsSelectedPropertyId);
      on = toggle is int ? toggle == ToggleState_On : (picked == true ? true : null);
      if (kind != 'row' && kind != 'menu item') value = '';
    }
    if ((kind == 'text' || kind == 'heading') && (name.isEmpty || name == value)) {
      (name, value) = (value.isEmpty ? name : value, '');
    }
    if (name.isEmpty) name = '${_v(e, UIA_HelpTextPropertyId) ?? ''}'.trim();

    final kids = e.findAllBuildCache(TreeScope_Children, _controlView, _cache);
    final children = <IUIAutomationElement>[
      if (kids != null)
        for (var i = 0; i < kids.length; i++) ?kids.getElement(i),
    ];
    kids?.release();
    try {
      var inside = w;
      var keep = kind != null && (box == null || (box.w > 0 && box.h > 0));
      if (keep && (kind == 'row' || (name.isEmpty && !_writable.contains(kind)))) {
        final words = <String>[];
        for (final c in children) {
          _gather(c, words, 0);
        }
        if (name.isEmpty) name = words.join(' · ');
        inside = w.quiet();
      } else if (keep && const {'button', 'link', 'menu item', 'heading'}.contains(kind)) {
        inside = w.quiet();
      }
      if ((kind == 'text' || kind == 'heading') && (name.isEmpty || w.silent)) keep = false;
      if ((kind == 'image' || kind == 'row') && name.isEmpty) keep = false;
      if (kind == 'image' && w.silent) keep = false;
      if (keep) {
        w.out.add(
          Control(
            ref: _refOf(e),
            role: kind!,
            name: name,
            value: value,
            box: box,
            enabled: _v(e, UIA_IsEnabledPropertyId) != false,
            focused: _v(e, UIA_HasKeyboardFocusPropertyId) == true,
            on: on,
            secret: secret,
          ),
        );
      }
      // A menu bar's items are reached by the menu step; a closed choice's by opening it.
      if (kind == 'menu' ||
          kind == 'choice' &&
              _v(e, UIA_ExpandCollapseExpandCollapseStatePropertyId) !=
                  ExpandCollapseState_Expanded) {
        return;
      }
      for (final c in children) {
        _descend(c, inside, depth + 1);
      }
    } finally {
      for (final c in children) {
        c.release();
      }
    }
  }

  void _gather(IUIAutomationElement e, List<String> words, int depth) {
    if (depth > 6 || words.length >= 6) return;
    final type = _v(e, UIA_ControlTypePropertyId);
    if (type == 50020 || type == 50004 || type == 50006) {
      final s = '${_v(e, UIA_NamePropertyId) ?? ''}'.trim();
      if (s.isNotEmpty && !words.contains(s)) words.add(s);
    }
    final kids = e.findAllBuildCache(TreeScope_Children, _controlView, _cache);
    if (kids == null) return;
    for (var i = 0; i < kids.length && i < 12; i++) {
      final c = kids.getElement(i);
      if (c == null) continue;
      _gather(c, words, depth + 1);
      c.release();
    }
    kids.release();
  }

  /// [e]'s ref: the one it had, else a new one. Known by its runtime id.
  String _refOf(IUIAutomationElement e) {
    final id = _idOf(e);
    if (id != null) {
      if (_byId[id] case final r?) return r;
    }
    final ref = 'e${++_next}';
    e.addRef();
    _refs[ref] = e;
    if (id != null) _byId[id] = ref;
    return ref;
  }

  String? _idOf(IUIAutomationElement e) {
    try {
      final a = e.getRuntimeId();
      try {
        final n = calloc<Int32>();
        try {
          final lo = SafeArrayGetLBound(a, 1), hi = SafeArrayGetUBound(a, 1);
          final parts = <int>[];
          for (var i = lo; i <= hi; i++) {
            n.value = i;
            final v = calloc<Int32>();
            SafeArrayGetElement(a, n, v);
            parts.add(v.value);
            calloc.free(v);
          }
          return parts.join('.');
        } finally {
          calloc.free(n);
        }
      } finally {
        SafeArrayDestroy(a);
      }
    } on WindowsException {
      return null;
    }
  }

  void _forget() {
    for (final e in _refs.values) {
      e.release();
    }
    _refs.clear();
    _byId.clear();
  }

  IUIAutomationElement _el(String ref) =>
      _refs[ref] ??
      (throw HandsTrouble(
        'There is no $ref in this window now. Look again and use a ref from there.',
      ));

  // Using.

  T? _pattern<T extends IUnknown>(IUIAutomationElement e, int id) {
    try {
      final p = e.getCurrentPattern(UIA_PATTERN_ID(id));
      if (p == null) return null;
      final t = p.queryInterface<T>();
      p.release();
      return t;
    } on WindowsException {
      return null;
    }
  }

  Box? _boxNow(IUIAutomationElement e) {
    final r = e.currentBoundingRectangle;
    try {
      final b = _box(r.ref);
      return b.w <= 0 || b.h <= 0 ? null : b;
    } finally {
      free(r);
    }
  }

  Future<void> _press(String ref) async {
    final e = _el(ref);
    if (_pattern<IUIAutomationInvokePattern>(e, UIA_InvokePatternId) case final p?) {
      try {
        return p.invoke();
      } finally {
        p.release();
      }
    }
    if (_pattern<IUIAutomationTogglePattern>(e, UIA_TogglePatternId) case final p?) {
      try {
        return p.toggle();
      } finally {
        p.release();
      }
    }
    // Rows and the like are chosen, not pressed.
    if (_pattern<IUIAutomationSelectionItemPattern>(e, UIA_SelectionItemPatternId) case final p?) {
      try {
        return p.select();
      } finally {
        p.release();
      }
    }
    if (_pattern<IUIAutomationExpandCollapsePattern>(e, UIA_ExpandCollapsePatternId)
        case final p?) {
      try {
        return p.currentExpandCollapseState == ExpandCollapseState_Expanded
            ? p.collapse()
            : p.expand();
      } finally {
        p.release();
      }
    }
    if (_pattern<IUIAutomationLegacyIAccessiblePattern>(e, UIA_LegacyIAccessiblePatternId)
        case final p?) {
      try {
        return p.doDefaultAction();
      } on WindowsException {
        // Then by the pointer.
      } finally {
        p.release();
      }
    }
    final b = _boxNow(e);
    if (b == null) throw HandsTrouble('$ref cannot be pressed.');
    await _click(b.x + b.w / 2, b.y + b.h / 2);
  }

  void _notSecret(IUIAutomationElement e) {
    if (e.currentIsPassword) {
      throw const HandsTrouble(
        'That is a password field. The person types passwords themselves: ask them to, and wait.',
      );
    }
  }

  Future<void> _set(String ref, String value) async {
    final e = _el(ref);
    _notSecret(e);
    if (_pattern<IUIAutomationValuePattern>(e, UIA_ValuePatternId) case final p?) {
      try {
        if (!p.currentIsReadOnly) {
          final b = value.toBstr();
          try {
            p.setValue(b);
          } finally {
            SysFreeString(b);
          }
          await Future<void>.delayed(const Duration(milliseconds: 25));
          final now = p.currentValue;
          final said = now.isNull ? '' : now.toDartString();
          SysFreeString(now);
          if (said.trim() == value.trim()) return;
        }
      } on WindowsException {
        // By the keyboard, as a person.
      } finally {
        p.release();
      }
    }
    try {
      e.setFocus();
    } on WindowsException {
      final b = _boxNow(e);
      if (b == null) throw HandsTrouble('$ref takes no text.');
      await _click(b.x + b.w / 2, b.y + b.h / 2);
    }
    await Future<void>.delayed(const Duration(milliseconds: 40));
    await _key('a', const ['ctrl']);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await _type(value);
  }

  /// Keys go to the window that was read: it is brought forward first, and
  /// never typed into while another is in front (Helmy's own bar, asking).
  Future<void> _toApp() async {
    final h = _hwnd;
    if (h == null || _pid == 0) throw const HandsTrouble('Look at a window first.');
    if (_pidOf(GetForegroundWindow()) == _pid) return;
    SetForegroundWindow(h);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    if (_pidOf(GetForegroundWindow()) != _pid) {
      throw const HandsTrouble(
        'Windows would not bring that window forward to type in it. Bring it forward with open, '
        'and look again.',
      );
    }
  }

  Future<void> _type(String text) async {
    await _toApp();
    final at = _ua.getFocusedElement();
    if (at != null) {
      try {
        _notSecret(at);
      } finally {
        at.release();
      }
    }
    final lines = text.split('\n');
    for (var l = 0; l < lines.length; l++) {
      if (l > 0) _press1(VK_RETURN);
      final units = lines[l].codeUnits;
      final inputs = calloc<INPUT>(units.length * 2);
      try {
        for (var i = 0; i < units.length; i++) {
          for (final (k, up) in [(i * 2, false), (i * 2 + 1, true)]) {
            inputs[k]
              ..type = INPUT_KEYBOARD
              ..ki.wVk = const VIRTUAL_KEY(0)
              ..ki.wScan = units[i]
              ..ki.dwFlags = up ? KEYEVENTF_UNICODE | KEYEVENTF_KEYUP : KEYEVENTF_UNICODE
              ..ki.dwExtraInfo = agentTag;
          }
        }
        // In pieces, so a slow app takes each.
        for (var i = 0; i < units.length * 2; i += 32) {
          final n = (units.length * 2 - i).clamp(0, 32);
          SendInput(n, inputs + i, sizeOf<INPUT>());
          await Future<void>.delayed(const Duration(milliseconds: 4));
        }
      } finally {
        calloc.free(inputs);
      }
    }
  }

  static const _codes = {
    'return': 0x0D, 'enter': 0x0D, 'tab': 0x09, 'space': 0x20, 'delete': 0x08, 'backspace': 0x08,
    'escape': 0x1B, 'forwarddelete': 0x2E, 'home': 0x24, 'end': 0x23, 'pageup': 0x21, //
    'pagedown': 0x22, 'left': 0x25, 'up': 0x26, 'right': 0x27, 'down': 0x28,
    '-': 0xBD, '=': 0xBB, '[': 0xDB, ']': 0xDD, ';': 0xBA, "'": 0xDE, ',': 0xBC, '.': 0xBE,
    '/': 0xBF, r'\': 0xDC, '`': 0xC0,
  };

  static int? codeOf(String key) {
    final k = key.toLowerCase();
    if (_codes[k] case final c?) return c;
    if (RegExp(r'^[a-z0-9]$').hasMatch(k)) return k.toUpperCase().codeUnitAt(0);
    if (RegExp(r'^f([1-9]|1[0-2])$').firstMatch(k) case final m?) return 0x6F + int.parse(m[1]!);
    return null;
  }

  /// Keys that move the caret or select are "extended": without the flag,
  /// arrows type numbers on some keyboards.
  static const _extended = {0x21, 0x22, 0x23, 0x24, 0x25, 0x26, 0x27, 0x28, 0x2D, 0x2E};

  void _press1(int vk, {bool up = false, bool both = true}) {
    final input = calloc<INPUT>(2);
    try {
      for (final (i, u) in both ? [(0, false), (1, true)] : [(0, up)]) {
        input[i]
          ..type = INPUT_KEYBOARD
          ..ki.wVk = VIRTUAL_KEY(vk)
          ..ki.dwFlags =
              (u ? KEYEVENTF_KEYUP : const KEYBD_EVENT_FLAGS(0)) |
              (_extended.contains(vk) ? KEYEVENTF_EXTENDEDKEY : const KEYBD_EVENT_FLAGS(0))
          ..ki.dwExtraInfo = agentTag;
      }
      SendInput(both ? 2 : 1, input, sizeOf<INPUT>());
    } finally {
      calloc.free(input);
    }
  }

  Future<void> _key(String key, List<String> mods) async {
    final code = codeOf(key);
    if (code == null) throw HandsTrouble('No key called "$key".');
    await _toApp();
    // The model knows the Mac's keys: cmd is Ctrl here.
    final held = [
      if (mods.contains('cmd') || mods.contains('ctrl')) 0x11,
      if (mods.contains('alt')) 0x12,
      if (mods.contains('shift')) 0x10,
      if (mods.contains('win') || mods.contains('super')) 0x5B,
    ];
    for (final m in held) {
      _press1(m, both: false);
    }
    _press1(code);
    for (final m in held.reversed) {
      _press1(m, up: true, both: false);
    }
  }

  /// Only on the window that was read, and never on Helmy's own.
  void _mayPoint(double x, double y) {
    final pt = calloc<POINT>();
    try {
      pt.ref
        ..x = x.round()
        ..y = y.round();
      final h = WindowFromPoint(pt.ref);
      if (h.isNull) return;
      final top = GetAncestor(h, GA_ROOT);
      final p = _pidOf(top);
      if (p == own) throw const HandsTrouble("That is Helmy's own window, which you may not use.");
      if (p != _pid && _pid != 0) {
        throw const HandsTrouble(
          'Another window is over that place. Bring the app forward with open, and look again.',
        );
      }
    } finally {
      calloc.free(pt);
    }
  }

  /// [x], [y] as SendInput takes them: 0 to 65535 over all the screens.
  (int, int) _absolute(double x, double y) {
    final left = GetSystemMetrics(SM_XVIRTUALSCREEN), top = GetSystemMetrics(SM_YVIRTUALSCREEN);
    final w = GetSystemMetrics(SM_CXVIRTUALSCREEN), h = GetSystemMetrics(SM_CYVIRTUALSCREEN);
    return (((x - left) * 65535 / (w - 1)).round(), ((y - top) * 65535 / (h - 1)).round());
  }

  void _mouse(MOUSE_EVENT_FLAGS flags, double x, double y, {int data = 0}) {
    final (ax, ay) = _absolute(x, y);
    final input = calloc<INPUT>();
    try {
      input.ref
        ..type = INPUT_MOUSE
        ..mi.dx = ax
        ..mi.dy = ay
        ..mi.mouseData = data
        ..mi.dwFlags = flags | MOUSEEVENTF_ABSOLUTE | MOUSEEVENTF_VIRTUALDESK
        ..mi.dwExtraInfo = agentTag;
      SendInput(1, input, sizeOf<INPUT>());
    } finally {
      calloc.free(input);
    }
  }

  void _move(double x, double y) => _mouse(MOUSEEVENTF_MOVE, x, y);

  Future<void> _click(double x, double y, {bool right = false, int count = 1}) async {
    _mayPoint(x, y);
    _move(x, y);
    for (var i = 1; i <= count; i++) {
      _mouse(right ? MOUSEEVENTF_RIGHTDOWN : MOUSEEVENTF_LEFTDOWN, x, y);
      _mouse(right ? MOUSEEVENTF_RIGHTUP : MOUSEEVENTF_LEFTUP, x, y);
      if (i < count) await Future<void>.delayed(const Duration(milliseconds: 30));
    }
  }

  Future<void> _drag(double x, double y, double toX, double toY) async {
    _mayPoint(x, y);
    _mayPoint(toX, toY);
    _move(x, y);
    _mouse(MOUSEEVENTF_LEFTDOWN, x, y);
    for (var i = 1; i <= 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 14));
      _move(x + (toX - x) * i / 10, y + (toY - y) * i / 10);
    }
    _mouse(MOUSEEVENTF_LEFTUP, toX, toY);
  }

  void _scroll(double x, double y, double down, double across) {
    _mayPoint(x, y);
    _move(x, y);
    // A line is a third of a notch, as the Mac's lines are.
    if (down != 0) _mouse(MOUSEEVENTF_WHEEL, x, y, data: (-down * 40).round());
    if (across != 0) _mouse(MOUSEEVENTF_HWHEEL, x, y, data: (across * 40).round());
  }

  Future<void> _menu(List<String> path) async {
    if (path.isEmpty) throw const HandsTrouble('Give the menu as a path: ["File", "Save"].');
    final h = _hwnd;
    if (h == null || _pid == 0) throw const HandsTrouble('Look at a window first.');
    String plain(String s) =>
        s.toLowerCase().replaceAll('&', '').replaceAll('…', '').replaceAll('...', '').trim();
    final root = _ua.elementFromHandle(h);
    if (root == null) throw const HandsTrouble('This app has no menu bar.');
    final bar = _find(root, (type, _) => type == 50010);
    root.release();
    if (bar == null) throw const HandsTrouble('This app has no menu bar.');
    var within = bar;
    try {
      for (final (i, step) in path.indexed) {
        var found = _find(within, (type, name) => type == 50011 && plain(name) == plain(step));
        // An opened menu is a window of its own, over the app.
        if (found == null && i > 0) {
          for (final w in _popups(_pid, h)) {
            final e = _ua.elementFromHandle(w);
            if (e == null) continue;
            found = _find(e, (type, name) => type == 50011 && plain(name) == plain(step));
            e.release();
            if (found != null) break;
          }
        }
        if (found == null) {
          throw HandsTrouble('No "$step" ${i == 0 ? 'menu' : 'in ${path[i - 1]}'}.');
        }
        if (!found.currentIsEnabled) {
          found.release();
          throw HandsTrouble('${path.join(' > ')} is not available right now.');
        }
        final last = i == path.length - 1;
        if (!last) {
          if (_pattern<IUIAutomationExpandCollapsePattern>(found, UIA_ExpandCollapsePatternId)
              case final p?) {
            p.expand();
            p.release();
          } else {
            await _pressElement(found);
          }
          await Future<void>.delayed(const Duration(milliseconds: 180));
        } else {
          await _pressElement(found);
        }
        within.release();
        within = found;
      }
    } finally {
      within.release();
    }
  }

  Future<void> _pressElement(IUIAutomationElement e) async {
    final ref = _refOf(e);
    await _press(ref);
  }

  /// The first under [e], breadth first, that [test] takes.
  IUIAutomationElement? _find(IUIAutomationElement e, bool Function(int type, String name) test) {
    final all = e.findAllBuildCache(TreeScope_Descendants, _controlView, _cache);
    if (all == null) return null;
    try {
      for (var i = 0; i < all.length && i < 2000; i++) {
        final c = all.getElement(i);
        if (c == null) continue;
        if (test(
          (_v(c, UIA_ControlTypePropertyId) as int?) ?? 0,
          '${_v(c, UIA_NamePropertyId) ?? ''}',
        )) {
          return c;
        }
        c.release();
      }
      return null;
    } finally {
      all.release();
    }
  }

  // Opening.

  Future<void> _open(String what) async {
    final place =
        what.contains('://') ||
        what.startsWith('mailto:') ||
        RegExp(r'^[a-zA-Z]:\\').hasMatch(what);
    if (place) {
      final r = using(
        (a) => ShellExecute(null, a.pcwstr('open'), a.pcwstr(what), null, null, SW_SHOWNORMAL),
      );
      if (r.address <= 32) throw HandsTrouble('Could not open $what.');
      return;
    }
    // Already open: brought forward, as the Mac's open does.
    final name = what.toLowerCase();
    for (final w in _windows()) {
      if (w.pid == own) continue;
      if (w.app.toLowerCase() == name || w.app.toLowerCase().contains(name)) {
        if (IsIconic(w.hwnd)) ShowWindow(w.hwnd, SW_RESTORE);
        SetForegroundWindow(w.hwnd);
        return;
      }
    }
    final id =
        (await startApps())[what] ??
        (await startApps()).entries
            .where((e) => e.key.toLowerCase().contains(name))
            .firstOrNull
            ?.value;
    if (id == null) throw HandsTrouble('No app called "$what" here.');
    final r = await Process.run('explorer.exe', ['shell:AppsFolder\\$id']);
    // Explorer gives 1 even when it opened it.
    if (r.exitCode > 1) throw HandsTrouble('Could not open $what.');
  }
}

/// Windows' virtual key for a key Hands names, as a shortcut registers it.
int? windowsKeyCode(String key) => _Ua.codeOf(key);

Map<String, String>? _startApps;

/// The apps in the Start menu, by name, with the id that opens each: those
/// from the Store, and the rest.
Future<Map<String, String>> startApps() async {
  if (_startApps case final s?) return s;
  final r = await Process.run('powershell.exe', [
    '-NoProfile',
    '-NonInteractive',
    '-Command',
    r'Get-StartApps | ForEach-Object { $_.Name + "`t" + $_.AppID }',
  ]);
  final out = <String, String>{};
  for (final line in '${r.stdout}'.split('\n')) {
    final parts = line.trim().split('\t');
    if (parts.length == 2 && parts[0].isNotEmpty) out[parts[0]] = parts[1];
  }
  return _startApps = out;
}

/// The apps on this computer, by name, for hearing them said.
Future<List<String>> windowsApps() async => (await startApps()).keys.toList();

/// One read of a window, as it goes (as the Mac's).
class _Walk {
  _Walk(this.window) : out = [], until = DateTime.now().add(const Duration(milliseconds: 1400));
  _Walk.within(_Walk w) : out = w.out, until = w.until, window = w.window, top = w;

  static const most = 350;
  final List<Control> out;
  final DateTime until;
  Box? window;
  bool silent = false;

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
