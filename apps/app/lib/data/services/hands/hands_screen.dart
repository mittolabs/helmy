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

  /// How much the last sentence heard sounded like the person, its id to learn from, and
  /// the seconds of speech it was judged on: nil score when it could not tell.
  HandsVoice get lastVoice;

  /// Whether it knows the person's voice: {known, at (ms), seconds}.
  Future<Map<String, Object?>> voice();

  /// Starts recording the person reading (null, or why not), or stops and
  /// learns their voice from it (null, or why not).
  Future<String?> voiceRecord({required bool on});
  Future<void> voiceForget();
  Future<void> voiceConfirm(int id);

  /// Flutter's views for Helmy (the bar), the drawings and the person's orb, once the desktop
  /// has made their windows; null while there is none.
  Stream<HandsViews> get views;

  /// Which side Helmy sits on: left, center or right.
  Stream<String> get side;

  Future<void> listenForKeys(({int key, List<String> mods})? shortcut);

  /// The talk key, held (true) or let go (false), in any app.
  Stream<bool> get talk;

  /// The talk key, as the person would name it; null where a held key cannot
  /// be heard, and Hands hears everything said instead.
  String? get talkKey;

  /// Ends the sentence being said now, not after a pause: the talk key was let go.
  Future<void> settle();

  /// Shows the bar (in the corner it was left in), or takes it away.
  Future<void> bar({required bool on});

  /// The bar's size, as what is in it needs.
  Future<void> size(double width, double height);

  /// Minimizes Helmy's own window, and puts the app behind it back in use.
  Future<void> away();

  /// Brings Helmy's own window forward, out of the Dock too.
  Future<void> front();

  /// Gives the keyboard to the bar, without bringing Helmy forward.
  Future<void> takeKeys();

  /// Gives the keyboard to the person's orb, to type in it.
  Future<void> takeKeysForYou();

  /// The person's orb's size, as what is in it needs: it is kept in the bottom right corner.
  Future<void> youSize(double width, double height);

  /// The bar follows the pointer until it is let go.
  Future<void> drag();

  /// Shows or hides the layer drawings are on. It lets clicks through but
  /// over [solid], in points on the screen.
  Future<void> over({required bool on, List<Box> solid = const []});

  /// Starts listening, or stops. Why it could not, or null.
  Future<String?> listen({required bool on, List<String> names = const []});

  /// A picture of the screen, and how large the screen is in points.
  /// A picture of the screen, or of [box] on it (in points), held to the
  /// screen; [of] is the part it shows, null for all of it. [sharp]: as sharp as
  /// the screen, for showing the person, not the model.
  Future<({MacShot shot, double width, double height, Box? of})> picture({
    Box? box,
    bool sharp = false,
  });

  /// Where its own bar is, in points from the top left; null when hidden.
  Future<Box?> barBox();

  /// Moves the bar: left, center or right, at the top.
  Future<void> aside(String to);

  /// The main screen, in points.
  Future<({double width, double height})?> screenSize();
}

/// Whose voice a sentence was in: VoicePrint's score, its id, the seconds of speech.
typedef HandsVoice = ({double? score, int? id, double seconds});

/// Hands' Flutter views: Helmy's (the bar), the drawings', and the person's orb's.
typedef HandsViews = ({int? bar, int? over, int? you});

/// [esc]: Esc pressed once, which puts a pen down; twice is [stop].
enum HandsKey { open, stop, esc }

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
        case 'esc':
          _keys.add(.esc);
        case 'person':
          _person.add(null);
        case 'talk' when a is Map:
          _talk.add(a['on'] == true);
        case 'heard' when a is Map:
          if (a['final'] == true) {
            lastVoice = (
              score: (a['voice'] as num?)?.toDouble(),
              id: (a['voiceId'] as num?)?.toInt(),
              seconds: (a['voiceSeconds'] as num?)?.toDouble() ?? 0,
            );
          }
          _heard.add((text: '${a['text'] ?? ''}', last: a['final'] == true));
        case 'speaking' when a is Map:
          _speaking.add(a['on'] == true);
        case 'side' when a is Map:
          _side.add('${a['at'] ?? 'right'}');
        case 'views' when a is Map:
          _views.add((
            bar: (a['bar'] as num?)?.toInt(),
            over: (a['over'] as num?)?.toInt(),
            you: (a['you'] as num?)?.toInt(),
          ));
      }
    });
  }

  static const _ch = MethodChannel('helmy/hands');
  final MacNative _native;
  final _keys = StreamController<HandsKey>.broadcast();
  final _person = StreamController<void>.broadcast();
  final _talk = StreamController<bool>.broadcast();
  final _heard = StreamController<({String text, bool last})>.broadcast();
  final _views = StreamController<HandsViews>.broadcast();
  final _side = StreamController<String>.broadcast();
  @override
  Stream<String> get side => _side.stream;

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
  Stream<HandsViews> get views => _views.stream;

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
  Stream<bool> get talk => _talk.stream;
  @override
  String? get talkKey => 'right Option';
  @override
  Future<void> settle() => _call('settle');
  @override
  Future<void> bar({required bool on}) => _call('bar', {'on': on});
  @override
  Future<void> size(double width, double height) => _call('size', {'w': width, 'h': height});
  @override
  HandsVoice lastVoice = (score: null, id: null, seconds: 0);
  @override
  Future<Map<String, Object?>> voice() async =>
      (await _ch.invokeMapMethod<String, Object?>('voice')) ?? const {'known': false};
  @override
  Future<String?> voiceRecord({required bool on}) =>
      _ch.invokeMethod<String>('voiceRecord', {'on': on}).timeout(const Duration(minutes: 2));
  @override
  Future<void> voiceForget() => _call('voiceForget');
  @override
  Future<void> voiceConfirm(int id) => _ch.invokeMethod('voiceConfirm', {'id': id});
  @override
  Future<void> away() => _call('away');
  @override
  Future<void> front() => _call('front');
  @override
  Future<void> takeKeys() => _call('takeKeys');
  @override
  Future<void> takeKeysForYou() => _call('takeKeys', {'which': 'you'});
  @override
  Future<void> youSize(double width, double height) => _call('youSize', {'w': width, 'h': height});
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
  Future<({MacShot shot, double width, double height, Box? of})> picture({
    Box? box,
    bool sharp = false,
  }) async {
    final size = (await _ch.invokeListMethod<double>('screen'))!;
    final of = box == null ? null : held(box, size[0], size[1]);
    // Smaller or blurrier, the agent pointed worse (2026-12-16). Shown to the person zoomed in,
    // it needs the screen's own pixels.
    final shot = sharp
        ? await _native.shot(maxWidth: (size[0] * 2).round(), quality: .9, box: of)
        : await _native.shot(maxWidth: 1280, quality: .7, box: of);
    return (shot: shot, width: size[0], height: size[1], of: of);
  }

  /// [box] inside a screen of [w] by [h]; null when that leaves nothing.
  static Box? held(Box box, double w, double h) {
    final x = box.x.clamp(0.0, w), y = box.y.clamp(0.0, h);
    final r = (box.x + box.w).clamp(0.0, w), b = (box.y + box.h).clamp(0.0, h);
    return r - x < 40 || b - y < 40 ? null : (x: x, y: y, w: r - x, h: b - y);
  }

  @override
  Future<Box?> barBox() async {
    final b = await _ch.invokeListMethod<double>('barBox');
    return b == null || b.length < 4 ? null : (x: b[0], y: b[1], w: b[2], h: b[3]);
  }

  @override
  Future<void> aside(String to) => _ch.invokeMethod('aside', {'to': to});
  @override
  Future<({double width, double height})?> screenSize() async {
    final s = await _ch.invokeListMethod<double>('screen');
    return s == null || s.length < 2 ? null : (width: s[0], height: s[1]);
  }
}
