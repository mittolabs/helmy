import 'dart:async';
import 'dart:io';

import 'package:dbus/dbus.dart';

import '../../../../domain/hands.dart';
import '../hands_driver.dart';
import 'linux_input.dart';

/// Hands on Linux: AT-SPI, the desktop's accessibility bus, for what is in a
/// window and for using it (GTK, Qt, Firefox, Chromium and Electron apps all
/// speak it); the pointer and keys through [LinuxInput] for the rest.
///
/// On Wayland an app does not know where its window is on the screen, so
/// places are only what AT-SPI can tell: controls are pressed by what they do,
/// and the pointer goes where a picture shows.
class LinuxHands implements HandsDriver {
  LinuxHands({int? own, LinuxInput Function()? input})
    : _own = own ?? pid,
      _makeInput = input ?? LinuxInput.forSession;

  final int _own;
  final LinuxInput Function() _makeInput;
  LinuxInput? _input;
  LinuxInput get _in {
    AgentInput.mark();
    return _input ??= _makeInput();
  }

  DBusClient? _a11y;
  final _session = DBusClient.session();

  /// The accessibility bus: asked of the session bus, and turned on for apps
  /// that only speak when something listens (Chromium, Electron).
  Future<DBusClient> _bus() async {
    if (_a11y case final b?) return b;
    final r = await _session.callMethod(
      destination: 'org.a11y.Bus',
      path: DBusObjectPath('/org/a11y/bus'),
      interface: 'org.a11y.Bus',
      name: 'GetAddress',
    );
    try {
      await _session.callMethod(
        destination: 'org.a11y.Bus',
        path: DBusObjectPath('/org/a11y/bus'),
        interface: 'org.freedesktop.DBus.Properties',
        name: 'Set',
        values: [
          const DBusString('org.a11y.Status'),
          const DBusString('IsEnabled'),
          const DBusVariant(DBusBoolean(true)),
        ],
      );
    } on Object {
      // Read-only on some desktops: apps then go by their own setting.
    }
    return _a11y = DBusClient(DBusAddress(r.values.first.asString()));
  }

  @override
  Future<bool> allowed() async {
    try {
      await _bus();
      return true;
    } on Object {
      return false;
    }
  }

  // The controls the agent has been told of.
  final _refs = <String, _Node>{};
  final _byNode = <_Node, String>{};
  int _next = 0;
  int _pid = 0;
  _Node? _window;

  static const _role = {
    43: 'button', 7: 'checkbox', 11: 'choice', 79: 'field', 61: 'text area', 88: 'link', //
    27: 'image', 32: 'row', 35: 'menu item', 8: 'menu item', 45: 'menu item', 33: 'menu',
    44: 'option', 51: 'slider', 52: 'stepper', 37: 'tab', 29: 'text', 116: 'text', 73: 'text',
    83: 'heading',
    56: 'cell',
    91: 'row',
    90: 'row',
    62: 'button',
    130: 'switch',
    129: 'menu button',
    40: 'field', 98: 'choice',
  };
  static const _writable = {'field', 'text area'};

  // States, by their place in GetState's two numbers.
  static bool _has(List<int> s, int bit) =>
      s.length > bit ~/ 32 && s[bit ~/ 32] & (1 << bit % 32) != 0;
  static const _active = 1,
      _checked = 4,
      _editable = 7,
      _enabled = 8,
      _expanded = 10,
      _focused = 12;
  static const _iconified = 15, _selected = 23, _sensitive = 24, _showing = 25, _visible = 30;

  Future<List<DBusValue>> _call(
    _Node n,
    String iface,
    String name, [
    List<DBusValue> values = const [],
  ]) async {
    final bus = await _bus();
    final r = await bus.callMethod(
      destination: n.bus,
      path: DBusObjectPath(n.path),
      interface: 'org.a11y.atspi.$iface',
      name: name,
      values: values,
    );
    return r.values;
  }

  Future<DBusValue?> _prop(_Node n, String iface, String name) async {
    final bus = await _bus();
    try {
      final r = await bus.callMethod(
        destination: n.bus,
        path: DBusObjectPath(n.path),
        interface: 'org.freedesktop.DBus.Properties',
        name: 'Get',
        values: [DBusString('org.a11y.atspi.$iface'), DBusString(name)],
      );
      return r.values.first.asVariant();
    } on Object {
      return null;
    }
  }

  Future<List<_Node>> _children(_Node n) async {
    try {
      final v = await _call(n, 'Accessible', 'GetChildren');
      return [
        for (final c in v.first.asArray())
          if (c.asStruct() case [final b, final p]) _Node(b.asString(), p.asObjectPath().value),
      ].where((c) => c.path != '/org/a11y/atspi/null').toList();
    } on Object {
      return const [];
    }
  }

  Future<List<int>> _state(_Node n) async {
    try {
      return (await _call(n, 'Accessible', 'GetState')).first.asUint32Array().toList();
    } on Object {
      return const [];
    }
  }

  Future<int> _roleOf(_Node n) async {
    try {
      return (await _call(n, 'Accessible', 'GetRole')).first.asUint32();
    } on Object {
      return 0;
    }
  }

  Future<String> _name(_Node n) async => (await _prop(n, 'Accessible', 'Name'))?.asString() ?? '';

  Future<Box?> _extents(_Node n) async {
    try {
      // 0: on the screen.
      final v = (await _call(n, 'Component', 'GetExtents', [const DBusUint32(0)])).first.asStruct();
      final b = (
        x: v[0].asInt32().toDouble(),
        y: v[1].asInt32().toDouble(),
        w: v[2].asInt32().toDouble(),
        h: v[3].asInt32().toDouble(),
      );
      return b.w <= 0 || b.h <= 0 || b.w > 30000 ? null : b;
    } on Object {
      return null;
    }
  }

  final _pids = <String, int>{};

  Future<int> _pidOf(String bus) async {
    if (_pids[bus] case final p?) return p;
    try {
      final b = await _bus();
      final r = await b.callMethod(
        destination: 'org.freedesktop.DBus',
        path: DBusObjectPath('/org/freedesktop/DBus'),
        interface: 'org.freedesktop.DBus',
        name: 'GetConnectionUnixProcessID',
        values: [DBusString(bus)],
      );
      return _pids[bus] = r.values.first.asUint32();
    } on Object {
      return 0;
    }
  }

  /// Every app's windows that show, the active one first.
  Future<List<({_Node node, int pid, String app, String title, bool active})>> _windows() async {
    final root = _Node('org.a11y.atspi.Registry', '/org/a11y/atspi/accessible/root');
    final apps = await _children(root);
    final out = <({_Node node, int pid, String app, String title, bool active})>[];
    await Future.wait([
      for (final app in apps)
        () async {
          final p = await _pidOf(app.bus);
          if (p == _own || p == 0) return;
          final name = await _name(app);
          for (final w in await _children(app)) {
            final s = await _state(w);
            if (!_has(s, _showing) || _has(s, _iconified)) continue;
            out.add((
              node: w,
              pid: p,
              app: _pretty(name),
              title: await _name(w),
              active: _has(s, _active),
            ));
          }
        }(),
    ]);
    out.sort((a, b) => (b.active ? 1 : 0) - (a.active ? 1 : 0));
    return out;
  }

  static String _pretty(String app) => switch (app.toLowerCase()) {
    'firefox' => 'Firefox',
    'google-chrome' || 'chrome' => 'Google Chrome',
    'chromium' || 'chromium-browser' => 'Chromium',
    'brave-browser' || 'brave' => 'Brave Browser',
    'gnome-terminal-server' => 'Terminal',
    'nautilus' || 'org.gnome.nautilus' => 'Files',
    'gedit' || 'org.gnome.gedit' || 'gnome-text-editor' => 'Text Editor',
    'code' => 'Visual Studio Code',
    _ => app.isEmpty ? app : app[0].toUpperCase() + app.substring(1),
  };

  @override
  Future<WindowView> read({int? pid}) async {
    final windows = await _windows();
    final front = pid == null
        ? windows.firstOrNull
        : windows.where((w) => w.pid == pid).firstOrNull;
    if (front == null) {
      return const WindowView(pid: 0, app: 'The desktop', title: 'no window is open');
    }
    if (front.pid != _pid) _forget();
    _pid = front.pid;
    _window = front.node;
    final box = await _extents(front.node);
    final walk = _Walk(box);
    await _descend(front.node, walk, 0);
    final seen = <String>{};
    return WindowView(
      pid: front.pid,
      app: front.app,
      appId: await _exeOf(front.pid),
      title: front.title,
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

  Future<String> _exeOf(int pid) async {
    try {
      return await Link('/proc/$pid/exe').target();
    } on Object {
      return '';
    }
  }

  Future<void> _descend(_Node n, _Walk w, int depth) async {
    if (w.full || depth > 60) {
      w.cut = w.cut || w.full;
      return;
    }
    final (role, state, name0, kids) = await (_roleOf(n), _state(n), _name(n), _children(n)).wait;
    if (state.isNotEmpty && !_has(state, _showing) && !_has(state, _visible)) return;
    var kind = _role[role];
    final box = kind == null ? null : await _extents(n);
    if (box != null && w.hides(box)) {
      w.cut = true;
      return;
    }
    final secret = role == 40;
    if (kind == 'text area' && !_has(state, _editable)) kind = 'text';
    var name = name0.trim();
    var value = '';
    bool? on;
    if (const {'checkbox', 'option', 'switch', 'tab', 'button'}.contains(kind)) {
      if (_has(state, _checked) || kind != 'button') {
        on = _has(state, _checked) || _has(state, _selected);
      }
      if (kind == 'button' && !_has(state, _checked)) on = null;
    } else if (const {'row', 'cell', 'menu item'}.contains(kind)) {
      on = _has(state, _selected) || _has(state, _checked) ? true : null;
    }
    if (!secret && (_writable.contains(kind) || kind == 'text' || kind == 'heading')) {
      value = (await _text(n)).trim();
    }
    if (kind == 'slider' || kind == 'stepper') {
      final v = await _prop(n, 'Value', 'CurrentValue');
      if (v != null) value = '${v.asDouble()}';
    }
    if ((kind == 'text' || kind == 'heading') && (name.isEmpty || name == value)) {
      (name, value) = (value.isEmpty ? name : value, '');
    }
    if (name.isEmpty) name = (await _prop(n, 'Accessible', 'Description'))?.asString().trim() ?? '';

    var inside = w;
    var keep = kind != null;
    if (keep && (kind == 'row' || kind == 'cell' || (name.isEmpty && !_writable.contains(kind)))) {
      final words = <String>[];
      for (final c in kids.take(12)) {
        await _gather(c, words, 0);
      }
      if (name.isEmpty) name = words.join(' · ');
      inside = w.quiet();
    } else if (keep && const {'button', 'link', 'menu item', 'heading'}.contains(kind)) {
      inside = w.quiet();
    }
    if ((kind == 'text' || kind == 'heading') && (name.isEmpty || w.silent)) keep = false;
    if ((kind == 'image' || kind == 'row' || kind == 'cell') && name.isEmpty) keep = false;
    if ((kind == 'image' || kind == 'cell') && w.silent) keep = false;
    if (keep) {
      w.out.add(
        Control(
          ref: _refOf(n),
          role: kind!,
          name: name,
          value: value,
          box: box,
          enabled: state.isEmpty || _has(state, _enabled) || _has(state, _sensitive),
          focused: _has(state, _focused),
          on: on,
          secret: secret,
        ),
      );
    }
    // A menu bar's items are reached by the menu step; a closed choice's by opening it.
    if (kind == 'menu' && !_has(state, _expanded)) return;
    if (kind == 'choice' && !_has(state, _expanded)) return;
    // Siblings at once: a slow app answers each in turn anyway.
    for (final c in kids) {
      await _descend(c, inside, depth + 1);
    }
  }

  Future<String> _text(_Node n) async {
    try {
      final count = (await _prop(n, 'Text', 'CharacterCount'))?.asInt32() ?? 0;
      if (count == 0) return '';
      final v = await _call(n, 'Text', 'GetText', [
        const DBusInt32(0),
        DBusInt32(count.clamp(0, 4000)),
      ]);
      return v.first.asString();
    } on Object {
      return '';
    }
  }

  Future<void> _gather(_Node n, List<String> words, int depth) async {
    if (depth > 6 || words.length >= 6) return;
    final role = await _roleOf(n);
    if (role == 29 || role == 116 || role == 73 || role == 27 || role == 79) {
      final s = (await _name(n)).trim();
      final t = s.isEmpty ? (await _text(n)).trim() : s;
      if (t.isNotEmpty && !words.contains(t)) words.add(t);
    }
    for (final c in (await _children(n)).take(12)) {
      await _gather(c, words, depth + 1);
    }
  }

  String _refOf(_Node n) {
    if (_byNode[n] case final r?) return r;
    final ref = 'e${++_next}';
    _refs[ref] = n;
    _byNode[n] = ref;
    return ref;
  }

  void _forget() {
    _refs.clear();
    _byNode.clear();
  }

  _Node _el(String ref) =>
      _refs[ref] ??
      (throw HandsTrouble(
        'There is no $ref in this window now. Look again and use a ref from there.',
      ));

  // Using.

  /// Its actions, by name: click, press, activate, toggle, expand...
  Future<List<String>> _actions(_Node n) async {
    try {
      final v = await _call(n, 'Action', 'GetActions');
      return [for (final a in v.first.asArray()) a.asStruct()[0].asString()];
    } on Object {
      return const [];
    }
  }

  @override
  Future<void> press(String ref) async {
    final n = _el(ref);
    final names = await _actions(n);
    for (final want in const [
      'click',
      'press',
      'activate',
      'toggle',
      'jump',
      'open',
      'expand or contract',
      'expand',
    ]) {
      final i = names.indexOf(want);
      if (i < 0) continue;
      final ok = (await _call(n, 'Action', 'DoAction', [DBusInt32(i)])).first.asBoolean();
      if (ok) return;
    }
    // Rows and the like are chosen, not pressed: by their list.
    try {
      final parent = (await _prop(n, 'Accessible', 'Parent'))?.asStruct();
      final index = (await _call(n, 'Accessible', 'GetIndexInParent')).first.asInt32();
      if (parent case [final b, final p]) {
        final list = _Node(b.asString(), p.asObjectPath().value);
        if ((await _call(list, 'Selection', 'SelectChild', [DBusInt32(index)])).first.asBoolean()) {
          return;
        }
      }
    } on Object {
      // Then by the pointer.
    }
    if (names.isNotEmpty) {
      if ((await _call(n, 'Action', 'DoAction', [const DBusInt32(0)])).first.asBoolean()) return;
    }
    final b = await _extents(n);
    if (b == null || LinuxInput.isWayland) {
      throw HandsTrouble('$ref cannot be pressed. Point at it in a picture.');
    }
    await click(b.x + b.w / 2, b.y + b.h / 2);
  }

  @override
  Future<void> focus(String ref) async {
    try {
      await _call(_el(ref), 'Component', 'GrabFocus');
    } on Object {
      throw HandsTrouble('$ref cannot take the keyboard.');
    }
  }

  Future<void> _notSecret(_Node n) async {
    if (await _roleOf(n) == 40) {
      throw const HandsTrouble(
        'That is a password field. The person types passwords themselves: ask them to, and wait.',
      );
    }
  }

  @override
  Future<void> set(String ref, String value) async {
    final n = _el(ref);
    await _notSecret(n);
    try {
      final ok = (await _call(n, 'EditableText', 'SetTextContents', [
        DBusString(value),
      ])).first.asBoolean();
      if (ok && (await _text(n)).trim() == value.trim()) return;
    } on Object {
      // By the keyboard, as a person.
    }
    await focus(ref);
    await Future<void>.delayed(const Duration(milliseconds: 40));
    await key('a', const ['ctrl']);
    await type(value);
  }

  /// What has the keyboard in the app last read.
  Future<_Node?> _focusedIn(_Node n, int depth) async {
    if (depth > 40) return null;
    final s = await _state(n);
    if (_has(s, _focused)) return n;
    for (final c in await _children(n)) {
      if (!_has(await _state(c), _showing)) continue;
      if (await _focusedIn(c, depth + 1) case final f?) return f;
    }
    return null;
  }

  @override
  Future<void> type(String text) async {
    final w = _window;
    if (w == null) throw const HandsTrouble('Look at a window first.');
    final at = await _focusedIn(w, 0);
    if (at != null) await _notSecret(at);
    // Into the text itself where the app allows it: no keys, no layout to get wrong.
    if (at != null) {
      try {
        final caret = (await _prop(at, 'Text', 'CaretOffset'))?.asInt32();
        if (caret != null && caret >= 0) {
          final ok = (await _call(at, 'EditableText', 'InsertText', [
            DBusInt32(caret),
            DBusString(text),
            DBusInt32(text.length),
          ])).first.asBoolean();
          if (ok) return;
        }
      } on Object {
        // By the keyboard.
      }
    }
    await _in.text(text);
  }

  @override
  Future<void> key(String key, List<String> mods) async {
    final sym = LinuxInput.symOf(key);
    if (sym == null) throw HandsTrouble('No key called "$key".');
    final held = LinuxInput.modsOf(mods);
    for (final m in held) {
      await _in.keysym(m, down: true);
    }
    await _in.keysym(sym, down: true);
    await _in.keysym(sym, down: false);
    for (final m in held.reversed) {
      await _in.keysym(m, down: false);
    }
  }

  @override
  Future<void> point(double x, double y) async {
    await _in.move(x - 2, y);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await _in.move(x, y);
  }

  @override
  Future<void> click(double x, double y, {bool right = false, int count = 1}) async {
    await _in.move(x, y);
    for (var i = 0; i < count; i++) {
      await _in.button(right ? 3 : 1, down: true);
      await _in.button(right ? 3 : 1, down: false);
      if (i < count - 1) await Future<void>.delayed(const Duration(milliseconds: 30));
    }
  }

  @override
  Future<void> drag(double x, double y, double toX, double toY) async {
    await _in.move(x, y);
    await _in.button(1, down: true);
    for (var i = 1; i <= 10; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 14));
      await _in.move(x + (toX - x) * i / 10, y + (toY - y) * i / 10);
    }
    await _in.button(1, down: false);
  }

  @override
  Future<void> scroll(double x, double y, {double down = 0, double across = 0}) async {
    await _in.move(x, y);
    await _in.scroll(down.round(), across.round());
  }

  @override
  Future<void> menu(List<String> path) async {
    if (path.isEmpty) throw const HandsTrouble('Give the menu as a path: ["File", "Save"].');
    final w = _window;
    if (w == null) throw const HandsTrouble('Look at a window first.');
    String plain(String s) =>
        s.toLowerCase().replaceAll('_', '').replaceAll('…', '').replaceAll('...', '').trim();
    Future<_Node?> find(_Node under, String step, int depth) async {
      if (depth > 12) return null;
      for (final c in await _children(under)) {
        final role = await _roleOf(c);
        if ((role == 35 || role == 8 || role == 45 || role == 33) &&
            plain(await _name(c)) == plain(step)) {
          return c;
        }
        if (await find(c, step, depth + 1) case final f?) return f;
      }
      return null;
    }

    var under = w;
    for (final (i, step) in path.indexed) {
      final found = await find(under, step, 0);
      if (found == null) throw HandsTrouble('No "$step" ${i == 0 ? 'menu' : 'in ${path[i - 1]}'}.');
      final names = await _actions(found);
      final act = [
        'click',
        'press',
        'activate',
      ].map(names.indexOf).firstWhere((x) => x >= 0, orElse: () => 0);
      await _call(found, 'Action', 'DoAction', [DBusInt32(act)]);
      await Future<void>.delayed(const Duration(milliseconds: 180));
      under = found;
    }
  }

  @override
  Future<void> open(String what) async {
    final place = what.contains('://') || what.startsWith('/') || what.startsWith('mailto:');
    if (place) {
      final r = await Process.run('xdg-open', [what]);
      if (r.exitCode != 0) throw HandsTrouble('Could not open $what.');
      return;
    }
    final app = (await desktopApps()).entries
        .where((e) => e.key.toLowerCase() == what.toLowerCase())
        .followedBy(
          (await desktopApps()).entries.where(
            (e) => e.key.toLowerCase().contains(what.toLowerCase()),
          ),
        )
        .firstOrNull;
    if (app == null) throw HandsTrouble('No app called "$what" here.');
    final r = await Process.run('gio', ['launch', app.value]);
    if (r.exitCode != 0) {
      final id = app.value.split('/').last.replaceAll('.desktop', '');
      final g = await Process.run('gtk-launch', [id]);
      if (g.exitCode != 0) throw HandsTrouble('Could not open $what.');
    }
  }

  @override
  Future<void> close() async {
    await _input?.close();
    _input = null;
    await _a11y?.close();
    _a11y = null;
  }
}

/// An object on the accessibility bus: its app's bus name, and its path.
class _Node {
  _Node(this.bus, this.path);
  final String bus, path;
  @override
  bool operator ==(Object o) => o is _Node && o.bus == bus && o.path == path;
  @override
  int get hashCode => Object.hash(bus, path);
}

Map<String, String>? _apps;

/// The apps this computer offers, by name, with the .desktop file that opens each.
Future<Map<String, String>> desktopApps() async {
  if (_apps case final a?) return a;
  final home = Platform.environment['HOME'] ?? '';
  final dirs = [
    '$home/.local/share/applications',
    ...(Platform.environment['XDG_DATA_DIRS'] ?? '/usr/local/share:/usr/share')
        .split(':')
        .map((d) => '$d/applications'),
    '/var/lib/flatpak/exports/share/applications',
    '$home/.local/share/flatpak/exports/share/applications',
  ];
  final out = <String, String>{};
  for (final d in dirs) {
    final dir = Directory(d);
    if (!dir.existsSync()) continue;
    for (final f in dir.listSync().whereType<File>()) {
      if (!f.path.endsWith('.desktop')) continue;
      try {
        final lines = f.readAsLinesSync();
        final entry = lines
            .skipWhile((l) => l.trim() != '[Desktop Entry]')
            .skip(1)
            .takeWhile((l) => !l.startsWith('['));
        String? get(String k) =>
            entry.where((l) => l.startsWith('$k=')).firstOrNull?.substring(k.length + 1).trim();
        if (get('NoDisplay') == 'true' || get('Hidden') == 'true' || get('Type') != 'Application') {
          continue;
        }
        final name = get('Name');
        if (name != null && name.isNotEmpty) out.putIfAbsent(name, () => f.path);
      } on Object {
        continue;
      }
    }
  }
  return _apps = out;
}

/// The apps on this computer, by name, for hearing them said.
Future<List<String>> linuxApps() async => (await desktopApps()).keys.toList();

/// One read of a window, as it goes (as the Mac's).
class _Walk {
  _Walk(this.window) : out = [], until = DateTime.now().add(const Duration(milliseconds: 2500));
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
