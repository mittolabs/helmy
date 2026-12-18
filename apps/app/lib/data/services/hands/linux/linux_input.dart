import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:ffi/ffi.dart';

import '../hands_driver.dart';

/// The pointer and the keyboard on Linux: X11's XTest where the session is
/// X11, else the desktop portal's Remote Desktop (Wayland), which asks the
/// person once and may be told to remember.
abstract class LinuxInput {
  static LinuxInput forSession() => isWayland ? PortalInput() : XInput();

  static bool get isWayland =>
      Platform.environment['XDG_SESSION_TYPE'] == 'wayland' ||
      (Platform.environment['WAYLAND_DISPLAY'] ?? '').isNotEmpty &&
          (Platform.environment['DISPLAY'] ?? '').isEmpty;

  Future<void> move(double x, double y);

  /// [button]: 1 left, 3 right.
  Future<void> button(int button, {required bool down});

  /// Lines down (negative is up), and across.
  Future<void> scroll(int down, int across);

  /// A key by its X keysym, down or up.
  Future<void> keysym(int sym, {required bool down});

  /// Text, a character at a time.
  Future<void> text(String text) async {
    for (final r in text.runes) {
      final sym = keysymOf(r);
      await keysym(sym, down: true);
      await keysym(sym, down: false);
    }
  }

  Future<void> close() async {}

  /// The keysym of a character: Latin-1 is itself, the rest Unicode's.
  static int keysymOf(int rune) => switch (rune) {
    0x0A => 0xFF0D, // Return
    0x09 => 0xFF09, // Tab
    < 0x100 => rune,
    _ => 0x01000000 + rune,
  };

  /// The keysyms of the keys Hands names.
  static int? symOf(String key) {
    final k = key.toLowerCase();
    if (_syms[k] case final s?) return s;
    if (RegExp(r'^[a-z0-9]$').hasMatch(k)) return k.codeUnitAt(0);
    if (RegExp(r'^f([1-9]|1[0-2])$').firstMatch(k) case final m?) return 0xFFBD + int.parse(m[1]!);
    if (k.length == 1) return k.codeUnitAt(0);
    return null;
  }

  static const _syms = {
    'return': 0xFF0D, 'enter': 0xFF0D, 'tab': 0xFF09, 'space': 0x20, 'delete': 0xFF08, //
    'backspace': 0xFF08, 'escape': 0xFF1B, 'forwarddelete': 0xFFFF, 'home': 0xFF50,
    'end': 0xFF57, 'pageup': 0xFF55, 'pagedown': 0xFF56, 'left': 0xFF51, 'up': 0xFF52,
    'right': 0xFF53, 'down': 0xFF54,
  };

  /// The model knows the Mac's keys: cmd is Ctrl here.
  static List<int> modsOf(List<String> mods) => [
    if (mods.contains('cmd') || mods.contains('ctrl')) 0xFFE3,
    if (mods.contains('alt')) 0xFFE9,
    if (mods.contains('shift')) 0xFFE1,
    if (mods.contains('super') || mods.contains('win')) 0xFFEB,
  ];
}

// X11.

final class _Display extends Opaque {}

typedef _XOpenDisplayC = Pointer<_Display> Function(Pointer<Utf8>);
typedef _XFlushC = Int32 Function(Pointer<_Display>);
typedef _XKeysymToKeycodeC = Uint8 Function(Pointer<_Display>, UnsignedLong);
typedef _FakeKeyC = Int32 Function(Pointer<_Display>, Uint32, Int32, UnsignedLong);
typedef _FakeButtonC = Int32 Function(Pointer<_Display>, Uint32, Int32, UnsignedLong);
typedef _FakeMotionC = Int32 Function(Pointer<_Display>, Int32, Int32, Int32, UnsignedLong);
typedef _DisplayKeycodesC = Int32 Function(Pointer<_Display>, Pointer<Int32>, Pointer<Int32>);
typedef _GetMappingC = Pointer<UnsignedLong> Function(
  Pointer<_Display>,
  Uint8,
  Int32,
  Pointer<Int32>,
);
typedef _ChangeMappingC = Int32 Function(
  Pointer<_Display>,
  Int32,
  Int32,
  Pointer<UnsignedLong>,
  Int32,
);
typedef _XFreeC = Int32 Function(Pointer<Void>);
typedef _XSyncC = Int32 Function(Pointer<_Display>, Int32);

/// XTest, as xdotool uses it: a character no key makes is put on a spare key
/// for the moment it is typed.
class XInput extends LinuxInput {
  XInput() {
    final x11 = DynamicLibrary.open('libX11.so.6');
    final xtst = DynamicLibrary.open('libXtst.so.6');
    _flush = x11.lookupFunction<_XFlushC, int Function(Pointer<_Display>)>('XFlush');
    _sync = x11.lookupFunction<_XSyncC, int Function(Pointer<_Display>, int)>('XSync');
    _toCode = x11.lookupFunction<_XKeysymToKeycodeC, int Function(Pointer<_Display>, int)>(
      'XKeysymToKeycode',
    );
    _key = xtst.lookupFunction<_FakeKeyC, int Function(Pointer<_Display>, int, int, int)>(
      'XTestFakeKeyEvent',
    );
    _button = xtst.lookupFunction<_FakeButtonC, int Function(Pointer<_Display>, int, int, int)>(
      'XTestFakeButtonEvent',
    );
    _motion = xtst
        .lookupFunction<_FakeMotionC, int Function(Pointer<_Display>, int, int, int, int)>(
          'XTestFakeMotionEvent',
        );
    _codes = x11
        .lookupFunction<
          _DisplayKeycodesC,
          int Function(Pointer<_Display>, Pointer<Int32>, Pointer<Int32>)
        >('XDisplayKeycodes');
    _getMap = x11
        .lookupFunction<
          _GetMappingC,
          Pointer<UnsignedLong> Function(Pointer<_Display>, int, int, Pointer<Int32>)
        >('XGetKeyboardMapping');
    _changeMap = x11
        .lookupFunction<
          _ChangeMappingC,
          int Function(Pointer<_Display>, int, int, Pointer<UnsignedLong>, int)
        >('XChangeKeyboardMapping');
    _free = x11.lookupFunction<_XFreeC, int Function(Pointer<Void>)>('XFree');
    final open = x11.lookupFunction<_XOpenDisplayC, Pointer<_Display> Function(Pointer<Utf8>)>(
      'XOpenDisplay',
    );
    _d = open(nullptr);
    if (_d == nullptr) {
      throw const HandsTrouble(
        'Helmy could not reach the display (X11) to use the pointer and keys.',
      );
    }
  }

  late final Pointer<_Display> _d;
  late final int Function(Pointer<_Display>) _flush;
  late final int Function(Pointer<_Display>, int) _sync, _toCode;
  late final int Function(Pointer<_Display>, int, int, int) _key, _button;
  late final int Function(Pointer<_Display>, int, int, int, int) _motion;
  late final int Function(Pointer<_Display>, Pointer<Int32>, Pointer<Int32>) _codes;
  late final Pointer<UnsignedLong> Function(Pointer<_Display>, int, int, Pointer<Int32>) _getMap;
  late final int Function(Pointer<_Display>, int, int, Pointer<UnsignedLong>, int) _changeMap;
  late final int Function(Pointer<Void>) _free;

  @override
  Future<void> move(double x, double y) async {
    _motion(_d, -1, x.round(), y.round(), 0);
    _flush(_d);
  }

  @override
  Future<void> button(int button, {required bool down}) async {
    _button(_d, button, down ? 1 : 0, 0);
    _flush(_d);
  }

  @override
  Future<void> scroll(int down, int across) async {
    // Buttons 4 and 5 are up and down; 6 and 7 left and right.
    for (var i = 0; i < down.abs(); i++) {
      final b = down > 0 ? 5 : 4;
      _button(_d, b, 1, 0);
      _button(_d, b, 0, 0);
    }
    for (var i = 0; i < across.abs(); i++) {
      final b = across > 0 ? 7 : 6;
      _button(_d, b, 1, 0);
      _button(_d, b, 0, 0);
    }
    _flush(_d);
  }

  int? _spare;

  /// A key no keysym is on, to borrow.
  int _spareKey() => _spare ??= () {
    final lo = calloc<Int32>(), hi = calloc<Int32>(), per = calloc<Int32>();
    try {
      _codes(_d, lo, hi);
      final n = hi.value - lo.value + 1;
      final map = _getMap(_d, lo.value, n, per);
      try {
        for (var k = n - 1; k >= 0; k--) {
          var empty = true;
          for (var j = 0; j < per.value; j++) {
            if (map[k * per.value + j] != 0) empty = false;
          }
          if (empty) return lo.value + k;
        }
      } finally {
        _free(map.cast());
      }
      // None empty: the last one, put back after.
      return hi.value;
    } finally {
      calloc
        ..free(lo)
        ..free(hi)
        ..free(per);
    }
  }();

  @override
  Future<void> keysym(int sym, {required bool down}) async {
    var code = _toCode(_d, sym);
    if (code == 0) {
      code = _spareKey();
      final syms = calloc<UnsignedLong>(2);
      syms[0] = sym;
      syms[1] = sym;
      _changeMap(_d, code, 2, syms, 1);
      calloc.free(syms);
      _sync(_d, 0);
    }
    _key(_d, code, down ? 1 : 0, 0);
    _flush(_d);
  }

  @override
  Future<void> text(String text) async {
    for (final r in text.runes) {
      final sym = LinuxInput.keysymOf(r);
      // An upper-case letter is its key with Shift.
      final upper = r >= 0x41 && r <= 0x5A;
      if (upper) await keysym(0xFFE1, down: true);
      await keysym(upper ? r + 0x20 : sym, down: true);
      await keysym(upper ? r + 0x20 : sym, down: false);
      if (upper) await keysym(0xFFE1, down: false);
      await Future<void>.delayed(const Duration(milliseconds: 3));
    }
  }
}

// Wayland.

/// The desktop portal's Remote Desktop, with a screen cast for where the
/// pointer goes: the person is asked once, and the answer is kept (persist).
class PortalInput extends LinuxInput {
  PortalInput({this.tokenFile});

  /// Where the portal's restore token is kept, so it does not ask again.
  final File? tokenFile;

  final _bus = DBusClient.session();
  static const _portal = 'org.freedesktop.portal.Desktop';
  static final _path = DBusObjectPath('/org/freedesktop/portal/desktop');
  DBusObjectPath? _session;
  int? _stream;
  Future<void>? _starting;
  int _n = 0;

  Future<Map<String, DBusValue>> _request(
    String interface,
    String method,
    List<DBusValue> args,
    Map<String, DBusValue> options,
  ) async {
    // Its own name on the bus comes with the first call.
    if (_bus.uniqueName.isEmpty) {
      await _bus.callMethod(
        destination: 'org.freedesktop.DBus',
        path: DBusObjectPath('/org/freedesktop/DBus'),
        interface: 'org.freedesktop.DBus',
        name: 'GetId',
      );
    }
    final token = 'helmy${pid}_${++_n}';
    final sender = _bus.uniqueName.substring(1).replaceAll('.', '_');
    final handle = DBusObjectPath('/org/freedesktop/portal/desktop/request/$sender/$token');
    final response = DBusSignalStream(
      _bus,
      interface: 'org.freedesktop.portal.Request',
      name: 'Response',
      path: handle,
    ).first;
    // The match is added as the stream is listened to: an answer that came
    // before it would be missed (CreateSession answers at once).
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await _bus.callMethod(
      destination: _portal,
      path: _path,
      interface: interface,
      name: method,
      values: [
        ...args,
        DBusDict.stringVariant({...options, 'handle_token': DBusString(token)}),
      ],
    );
    final r = await response.timeout(const Duration(minutes: 2));
    final code = r.values[0].asUint32();
    if (code != 0) {
      throw HandsTrouble(
        code == 1
            ? 'Using the pointer and keys was not allowed. Hands asks again next time.'
            : 'The desktop would not let Helmy use the pointer and keys.',
        code: 'declined',
      );
    }
    return {for (final e in r.values[1].asStringVariantDict().entries) e.key: e.value};
  }

  Future<void> _start() => _starting ??= () async {
    const rd = 'org.freedesktop.portal.RemoteDesktop';
    final created = await _request(rd, 'CreateSession', [], {
      'session_handle_token': DBusString('helmy$pid'),
    });
    final session = DBusObjectPath(created['session_handle']!.asString());
    final token = tokenFile != null && tokenFile!.existsSync()
        ? tokenFile!.readAsStringSync().trim()
        : '';
    await _request(
      rd,
      'SelectDevices',
      [session],
      {
        'types': const DBusUint32(3),
        // Kept until the person takes it back.
        'persist_mode': const DBusUint32(2),
        if (token.isNotEmpty) 'restore_token': DBusString(token),
      },
    );
    await _request(
      'org.freedesktop.portal.ScreenCast',
      'SelectSources',
      [session],
      {'types': const DBusUint32(1), 'multiple': const DBusBoolean(false)},
    );
    final started = await _request(rd, 'Start', [session, const DBusString('')], {});
    if (started['restore_token'] case final t?) tokenFile?.writeAsStringSync(t.asString());
    final streams = started['streams']?.asArray() ?? const [];
    _stream = streams.isEmpty ? null : streams.first.asStruct()[0].asUint32();
    _session = session;
  }();

  Future<void> _call(String name, List<DBusValue> values) async {
    try {
      await _start();
    } on Object {
      _starting = null;
      rethrow;
    }
    await _bus.callMethod(
      destination: _portal,
      path: _path,
      interface: 'org.freedesktop.portal.RemoteDesktop',
      name: name,
      values: [_session!, DBusDict.stringVariant({}), ...values],
    );
  }

  @override
  Future<void> move(double x, double y) async {
    final s = _stream;
    await _start();
    if (_stream == null && s == null) {
      throw const HandsTrouble(
        'The desktop gave no screen to point on. Use the controls by their refs.',
      );
    }
    await _call('NotifyPointerMotionAbsolute', [
      DBusUint32(_stream!),
      DBusDouble(x),
      DBusDouble(y),
    ]);
  }

  @override
  Future<void> button(int button, {required bool down}) => _call('NotifyPointerButton', [
    // Linux's own codes: BTN_LEFT, BTN_RIGHT.
    DBusInt32(button == 3 ? 0x111 : 0x110),
    DBusUint32(down ? 1 : 0),
  ]);

  @override
  Future<void> scroll(int down, int across) async {
    if (down != 0) await _call('NotifyPointerAxisDiscrete', [const DBusUint32(0), DBusInt32(down)]);
    if (across != 0) {
      await _call('NotifyPointerAxisDiscrete', [const DBusUint32(1), DBusInt32(across)]);
    }
  }

  @override
  Future<void> keysym(int sym, {required bool down}) =>
      _call('NotifyKeyboardKeysym', [DBusInt32(sym), DBusUint32(down ? 1 : 0)]);

  @override
  Future<void> close() async {
    if (_session case final s?) {
      try {
        await _bus.callMethod(
          destination: _portal,
          path: s,
          interface: 'org.freedesktop.portal.Session',
          name: 'Close',
        );
      } on Object {
        // Gone already.
      }
    }
    await _bus.close();
  }
}
