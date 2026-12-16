import 'dart:async';

import 'package:flutter/services.dart';

import '../../../domain/hands.dart';
import '../mac/mac_control.dart';

/// What Hands needs of the desktop beside its driver: its bar and its
/// drawings over other apps, the keys that reach it from anywhere, and the
/// microphone. Injectable for tests.
abstract class HandsScreen {
  /// Pressed in any app: the shortcut; Esc twice within a second.
  Stream<HandsKey> get keys;

  /// The person moved the pointer, clicked, scrolled or typed themselves.
  Stream<void> get person;

  /// What is heard, as it is said; [last] when a pause ended it.
  Stream<({String text, bool last})> get heard;

  /// A voice began after a pause, before any words of it; false when it was
  /// only a noise.
  Stream<bool> get speaking;

  /// Flutter's views for the bar and the drawings, once the desktop has
  /// made their windows; null while there is none.
  Stream<({int? bar, int? over})> get views;

  Future<void> listenForKeys(({int key, List<String> mods})? shortcut);

  /// Shows the bar (in the corner it was left in), or takes it away.
  Future<void> bar({required bool on});

  /// The bar's size, as what is in it needs.
  Future<void> size(double width, double height);

  /// Minimizes Helmy's own window, and puts the app behind it back in use.
  Future<void> away();

  /// Gives the keyboard to the bar, without bringing Helmy forward.
  Future<void> takeKeys();

  /// The bar follows the pointer until it is let go.
  Future<void> drag();

  /// Shows or hides the layer drawings are on. It lets clicks through but
  /// over [solid], in points on the screen.
  Future<void> over({required bool on, List<Box> solid = const []});

  /// Starts listening, or stops. Why it could not, or null.
  Future<String?> listen({required bool on, List<String> names = const []});

  /// A picture of the screen, and how large the screen is in points.
  Future<({MacShot shot, double width, double height})> picture();

  /// Where its own bar is, in points from the top left; null when hidden.
  Future<Box?> barBox();

  /// Moves the bar: left, center or right, at the top.
  Future<void> aside(String to);
}

enum HandsKey { open, stop }

/// Through `helmy/hands` in Hands.swift.
class ChannelHandsScreen implements HandsScreen {
  ChannelHandsScreen(this._native) {
    _ch.setMethodCallHandler((call) async {
      final a = call.arguments;
      switch (call.method) {
        case 'open':
          _keys.add(.open);
        case 'stop':
          _keys.add(.stop);
        case 'person':
          _person.add(null);
        case 'heard' when a is Map:
          _heard.add((text: '${a['text'] ?? ''}', last: a['final'] == true));
        case 'speaking' when a is Map:
          _speaking.add(a['on'] == true);
        case 'views' when a is Map:
          _views.add((bar: (a['bar'] as num?)?.toInt(), over: (a['over'] as num?)?.toInt()));
      }
    });
  }

  static const _ch = MethodChannel('helmy/hands');
  final MacNative _native;
  final _keys = StreamController<HandsKey>.broadcast();
  final _person = StreamController<void>.broadcast();
  final _heard = StreamController<({String text, bool last})>.broadcast();
  final _views = StreamController<({int? bar, int? over})>.broadcast();

  @override
  Stream<HandsKey> get keys => _keys.stream;
  @override
  Stream<void> get person => _person.stream;
  @override
  Stream<({String text, bool last})> get heard => _heard.stream;
  final _speaking = StreamController<bool>.broadcast();
  @override
  Stream<bool> get speaking => _speaking.stream;
  @override
  Stream<({int? bar, int? over})> get views => _views.stream;

  Future<T?> _call<T>(String method, [Map<String, Object?> args = const {}]) async {
    try {
      return await _ch.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<void> listenForKeys(({int key, List<String> mods})? shortcut) =>
      _call('keys', {'key': shortcut?.key, 'mods': shortcut?.mods});
  @override
  Future<void> bar({required bool on}) => _call('bar', {'on': on});
  @override
  Future<void> size(double width, double height) => _call('size', {'w': width, 'h': height});
  @override
  Future<void> away() => _call('away');
  @override
  Future<void> takeKeys() => _call('takeKeys');
  @override
  Future<void> drag() => _call('drag');
  @override
  Future<void> over({required bool on, List<Box> solid = const []}) => _call('over', {
    'on': on,
    'solid': [
      for (final b in solid) [b.x, b.y, b.w, b.h],
    ],
  });
  @override
  Future<String?> listen({required bool on, List<String> names = const []}) =>
      _call('listen', {'on': on, 'names': names});

  @override
  Future<({MacShot shot, double width, double height})> picture() async {
    final shot = await _native.shot();
    final size = await _ch.invokeListMethod<double>('screen');
    return (shot: shot, width: size![0], height: size[1]);
  }

  @override
  Future<Box?> barBox() async {
    final b = await _ch.invokeListMethod<double>('barBox');
    return b == null || b.length < 4 ? null : (x: b[0], y: b[1], w: b[2], h: b[3]);
  }

  @override
  Future<void> aside(String to) => _ch.invokeMethod('aside', {'to': to});
}
