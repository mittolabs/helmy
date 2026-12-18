import 'dart:async';
import 'dart:typed_data';

import 'package:helmy/data/services/engines/agent_engine.dart';
import 'package:helmy/data/services/hands/hands_driver.dart';
import 'package:helmy/data/services/hands/hands_screen.dart';
import 'package:helmy/data/services/mac/mac_control.dart';
import 'package:helmy/domain/hands.dart';
import 'package:helmy/domain/models/chat_item.dart';
import 'package:helmy/domain/models/engine.dart';
import 'package:helmy/domain/models/memory.dart';

/// A screen that only keeps what it was told.
class FakeScreen implements HandsScreen {
  final keysIn = StreamController<HandsKey>.broadcast(sync: true);
  final personIn = StreamController<void>.broadcast(sync: true);
  final heardIn = StreamController<({String text, bool last})>.broadcast(sync: true);
  final speakingIn = StreamController<bool>.broadcast(sync: true);
  final talkIn = StreamController<bool>.broadcast(sync: true);

  /// Null: no talk key here, so everything heard counts.
  @override
  String? talkKey;
  @override
  Stream<bool> get talk => talkIn.stream;
  @override
  Future<void> settle() async => did.add('settle');
  final did = <String>[];
  String? cannotListen;

  /// Thrown when a picture is asked for.
  Object? cannotSee;

  @override
  Stream<HandsKey> get keys => keysIn.stream;
  @override
  Stream<void> get person => personIn.stream;
  @override
  Stream<({String text, bool last})> get heard => heardIn.stream;
  @override
  Stream<bool> get speaking => speakingIn.stream;
  @override
  Stream<HandsViews> get views => const Stream.empty();
  @override
  Stream<String> get side => const Stream.empty();
  @override
  Future<void> bar({required bool on}) async => did.add('bar $on');
  @override
  Future<void> listenForKeys(({int key, List<String> mods})? shortcut) async {}
  @override
  Future<String?> listen({required bool on, List<String> names = const []}) async =>
      on ? cannotListen : null;
  @override
  Future<void> over({required bool on, List<Box> solid = const []}) async => did.add('over $on');
  @override
  Future<({MacShot shot, double width, double height, Box? of})> picture({
    Box? box,
    bool sharp = false,
  }) async {
    pictures++;
    boxes.add(box);
    if (cannotSee case final e?) throw e;
    return (
      shot: (jpeg: Uint8List.fromList([pictures]), width: 1000, height: 500),
      width: 2000.0,
      height: 1000.0,
      of: null,
    );
  }

  int pictures = 0;
  final boxes = <Box?>[];
  @override
  Future<Box?> barBox() async => (x: 500.0, y: 30.0, w: 460.0, h: 120.0);
  @override
  Future<void> aside(String to) async => did.add('aside $to');
  @override
  Future<({double width, double height})?> screenSize() async => (width: 2000.0, height: 1000.0);
  @override
  Future<void> size(double width, double height) async {}
  @override
  HandsVoice lastVoice = (score: null, id: null, seconds: 0);
  final confirmed = <int>[];
  @override
  Future<Map<String, Object?>> voice() async => const {'known': false};
  @override
  Future<String?> voiceRecord({required bool on}) async => null;
  @override
  Future<void> voiceForget() async {}
  @override
  Future<void> voiceConfirm(int id) async => confirmed.add(id);
  @override
  Future<void> away() async => did.add('away');
  @override
  Future<void> takeKeys() async {}
  @override
  Future<void> front() async {}
  @override
  Future<void> takeKeysForYou() async {}
  @override
  Future<void> youSize(double width, double height) async {}
  @override
  Future<void> drag() async {}
}

/// A window that records what is done to it.
class FakeDriver implements HandsDriver {
  FakeDriver(this.view);
  WindowView view;
  final did = <String>[];

  @override
  Future<bool> allowed() async => true;
  @override
  Future<WindowView> read({int? pid}) async => view;
  @override
  Future<void> press(String ref) async => did.add('press $ref');
  @override
  Future<void> focus(String ref) async => did.add('focus $ref');
  @override
  Future<void> set(String ref, String value) async => did.add('set $ref $value');
  @override
  Future<void> type(String text) async => did.add('type $text');
  @override
  Future<void> key(String key, List<String> mods) async =>
      did.add('key ${[...mods, key].join('+')}');
  @override
  Future<void> click(double x, double y, {bool right = false, int count = 1}) async =>
      did.add('click $x $y');
  @override
  Future<void> point(double x, double y) async => did.add('point $x $y');
  @override
  Future<void> drag(double x, double y, double toX, double toY) async => did.add('drag');
  @override
  Future<void> scroll(double x, double y, {double down = 0, double across = 0}) async =>
      did.add('scroll $down');
  @override
  Future<void> menu(List<String> path) async => did.add('menu ${path.join('>')}');
  @override
  Future<void> open(String what) async => did.add('open $what');
  @override
  Future<void> close() async {}
}

/// A connection that keeps what it was sent and ends a turn when told.
class FakeEngine implements AgentEngine {
  FakeEngine([this.id = 'claude']);
  final String id;
  final runs = <FakeRun>[];
  EngineLaunch? launch;

  @override
  EngineInfo get info => EngineInfo(id: id, name: 'Claude Code');
  @override
  Future<EngineRun> start(EngineLaunch launch, List<ChatItem> items) async {
    this.launch = launch;
    final r = FakeRun(items);
    runs.add(r);
    return r;
  }

  @override
  Future<String?> unavailableReason() async => null;
  @override
  Future<List<ModelChoice>> models() async => const [];
  @override
  Future<List<MemoryFile>> memoryFiles() async => const [];
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class FakeRun implements EngineRun {
  FakeRun(this.items);
  final List<ChatItem> items;
  final sent = <String>[], steered = <String>[];

  /// How many files went with each message, sent or added.
  final withFiles = <int>[];
  int interrupts = 0;
  bool closed = false;
  final _changes = StreamController<bool>.broadcast(sync: true);

  void end([String? words]) {
    if (words != null) items.add(AssistantText('k${items.length}', words));
    items.add(TurnSummary(ok: true));
    _changes.add(true);
  }

  @override
  final status = EngineStatus();
  @override
  Stream<bool> get changes => _changes.stream;
  @override
  String? get exitDetail => null;
  @override
  void send(String text, {List<String> attachments = const []}) {
    withFiles.add(attachments.length);
    sent.add(text);
  }

  @override
  Future<bool> steer(String text, {List<String> attachments = const []}) async {
    withFiles.add(attachments.length);
    steered.add(text);
    return true;
  }

  @override
  void interrupt() => interrupts++;
  @override
  Future<void> close() async => closed = true;
  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
