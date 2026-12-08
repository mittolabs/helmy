// Helmy measuring itself, in the real app built for profiling:
//
//   fvm flutter run -d macos --profile -t bench/chat_bench.dart \
//     --dart-define=OUT=/path/to/bench.json
//
// A chat of 200 items in a throwaway folder, scrolled end to end four times
// while Flutter reports each frame's build and raster time; then ten
// messages sent, timed from send to the bubble on screen and to the first
// words of the answer. The connection answers at once, so what is timed is
// Helmy's own share. It writes OUT and quits. Nothing is clicked or typed:
// it drives itself.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:helmy/data/repositories/conversation_repository.dart';
import 'package:helmy/data/repositories/conversation_repository_engines.dart';
import 'package:helmy/data/repositories/session_repository.dart';
import 'package:helmy/data/repositories/session_repository_local.dart';
import 'package:helmy/data/repositories/settings_repository.dart';
import 'package:helmy/data/services/engines/agent_engine.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/engine_router.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/data/services/storage_service.dart';
import 'package:helmy/domain/models/chat_item.dart';
import 'package:helmy/domain/models/engine.dart';
import 'package:helmy/domain/models/memory.dart';
import 'package:helmy/domain/models/session.dart';
import 'package:helmy/ui/chat/view_models/chat_view_model.dart';
import 'package:helmy/ui/chat/widgets/chat_screen.dart';
import 'package:helmy/ui/core/ashlar/app.dart';
import 'package:helmy/ui/core/ashlar/app_theme.dart';
import 'package:helmy/utils/result.dart';
import 'package:provider/provider.dart';

import '../testing/fake_repositories.dart';

const out = String.fromEnvironment('OUT');

final _results = <String, Object?>{'items': 200};

void _say(String what) {
  _results['reached'] = what;
  stdout.writeln('BENCH $what');
  if (out.isNotEmpty) {
    File(out).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(_results));
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Whatever happens, it ends, saying how far it got.
  Timer(const Duration(seconds: 120), () {
    _say('stopped after 120 s');
    exit(1);
  });
  final root = await Directory.systemTemp.createTemp('helmy-bench');
  final storage = StorageService(root: () async => root);
  final sessions = SessionRepositoryLocal(storage);
  final meter = UsageMeter();
  final repo = ConversationRepositoryEngines(
    engines: EngineRegistry([_Instant()]),
    router: HeadroomRouter(meter),
    meter: meter,
    storage: storage,
    sessions: sessions,
  );
  final s = (await sessions.create(cwd: root.path, title: 'Bench') as Ok).value as Session;
  repo.of(s.id)
    ..loaded = true
    ..items.addAll(_chat(200));
  final vm = ChatViewModel(sessionId: s.id, sessions: sessions, conversations: repo);
  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider<SettingsRepository>.value(value: FakeSettingsRepository()),
        ChangeNotifierProvider<SessionRepository>.value(value: sessions),
        ChangeNotifierProvider<ConversationRepository>.value(value: repo),
      ],
      child: AshlarApp(
        theme: appTheme,
        darkTheme: appDarkTheme,
        themeMode: .dark,
        home: ChatScreen(viewModel: vm),
      ),
    ),
  );
  await Future<void>.delayed(const Duration(seconds: 2));

  // Scrolling, end to end, four times.
  final frames = <FrameTiming>[];
  void keep(List<FrameTiming> t) => frames.addAll(t);
  final list = _longest();
  final results = _results;
  _say('drawn');
  // Sitting still: how many frames it builds with nothing happening.
  var idle = 0;
  final stamps = <Duration>{};
  void count(Duration _) {
    idle++;
    if (stamps.length < 20) stamps.add(SchedulerBinding.instance.currentFrameTimeStamp);
  }

  SchedulerBinding.instance.addPersistentFrameCallback(count);
  final idleFrom = idle;
  await Future<void>.delayed(const Duration(seconds: 4));
  results['idleFramesIn4s'] = idle - idleFrom;
  // Frames that come without the clock moving: the window is not being
  // shown (a display asleep or locked). Animations never finish then, so
  // nothing that waits on one can be timed.
  final frozen = idle - idleFrom > 20 && stamps.length < 3;
  results['frameClock'] = frozen
      ? 'frozen: the window is not being shown, so animations never finish'
      : 'running';
  _say('idle');
  if (list == null) {
    results['scroll'] = 'no scrollable list found';
  } else {
    final p = list.position;
    results['extentPx'] = p.maxScrollExtent.round();
    SchedulerBinding.instance.addTimingsCallback(keep);
    var drawn = 0;
    SchedulerBinding.instance.addPersistentFrameCallback((_) => drawn++);
    final watch = Timer.periodic(const Duration(seconds: 2), (_) {
      stdout.writeln(
        'BENCH at ${p.pixels.round()} of ${p.maxScrollExtent.round()}, frames built $drawn, timed ${frames.length}',
      );
    });
    // At a fast fling's speed, 4,000 px a second at 120 frames a second
    // (about 33 px a frame), 20,000 px at each end of the chat and back. Each
    // step is one jump and one frame, timed from the jump to the frame's end:
    // the UI thread's share (build, layout, paint). Stepped by hand, as this
    // does not rely on the frame clock moving.
    const step = 4000 / 120, span = 20000.0;
    final ui = <int>[];
    Future<void> walk(double from, double to) async {
      final n = ((to - from).abs() / step).ceil();
      for (var i = 1; i <= n; i++) {
        final w = Stopwatch()..start();
        p.jumpTo(from + (to - from) * i / n);
        WidgetsBinding.instance.scheduleFrame();
        await WidgetsBinding.instance.endOfFrame;
        ui.add(w.elapsedMicroseconds);
      }
    }

    final top = p.minScrollExtent, end = p.maxScrollExtent;
    p.jumpTo(top);
    await WidgetsBinding.instance.endOfFrame;
    await walk(top, top + span);
    await walk(top + span, top);
    p.jumpTo(end);
    await WidgetsBinding.instance.endOfFrame;
    await walk(end, end - span);
    await walk(end - span, end);
    results['uiThreadPerFrameMs'] = _spreadFrames(ui);
    results['scrolledPx'] = (span * 4).round();
    watch.cancel();
    // Timings arrive in batches: let the last one come.
    await Future<void>.delayed(const Duration(milliseconds: 500));
    SchedulerBinding.instance.removeTimingsCallback(keep);
    results['rasterizedFrames'] = frames.length;
  }

  _say('scrolled');
  if (frozen) {
    results['sendToBubbleMs'] = 'not measured: frame clock frozen';
    results['sendToFirstWordsMs'] = 'not measured: frame clock frozen';
  } else {
    // Send to bubble, and to the first words of the answer.
    final bubble = <int>[], first = <int>[];
    for (var i = 0; i < 10; i++) {
      final token = 'bench message $i ${DateTime.now().microsecondsSinceEpoch}';
      final w = Stopwatch()..start();
      unawaited(vm.send.execute(token));
      await _until(() => _shows(token));
      bubble.add(w.elapsedMicroseconds);
      _say('bubble $i');
      await _until(() => _shows('Answer to: $token'));
      first.add(w.elapsedMicroseconds);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    }
    results['sendToBubbleMs'] = _spread(bubble);
    results['sendToFirstWordsMs'] = _spread(first);
  }

  _say('done');
  await root.delete(recursive: true);
  exit(0);
}

/// The chat's list: the scrollable with the most to scroll.
ScrollableState? _longest() {
  ScrollableState? best;
  void visit(Element e) {
    if (e is StatefulElement && e.state is ScrollableState) {
      final s = e.state as ScrollableState;
      if (s.position.hasContentDimensions &&
          (best == null || s.position.maxScrollExtent > best!.position.maxScrollExtent)) {
        best = s;
      }
    }
    e.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return best;
}

/// Whether a frame has been built with [text] in it.
bool _shows(String text) {
  var found = false;
  void visit(Element e) {
    if (found) return;
    final w = e.widget;
    if (w is RichText && w.text.toPlainText().contains(text)) {
      found = true;
      return;
    }
    e.visitChildren(visit);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(visit);
  return found;
}

Future<void> _until(bool Function() done) async {
  final w = Stopwatch()..start();
  while (!done()) {
    if (w.elapsed > const Duration(seconds: 10)) throw TimeoutException('never shown');
    WidgetsBinding.instance.scheduleFrame();
    await WidgetsBinding.instance.endOfFrame;
  }
}

Map<String, Object> _spreadFrames(List<int> us) {
  final v = [for (final u in us) u / 1000]..sort();
  String at(double p) => v[((v.length - 1) * p).round()].toStringAsFixed(2);
  return {
    'frames': v.length,
    'p50': at(.5),
    'p90': at(.9),
    'p99': at(.99),
    'max': v.last.toStringAsFixed(2),
    'over 8.3 ms (120 Hz)': v.where((x) => x > 1000 / 120).length,
    'over 16.7 ms (60 Hz)': v.where((x) => x > 1000 / 60).length,
  };
}

Map<String, String> _spread(List<int> us) {
  final v = [for (final u in us) u / 1000]..sort();
  String r(double x) => x.toStringAsFixed(1);
  return {'min': r(v.first), 'p50': r(v[v.length ~/ 2]), 'max': r(v.last)};
}

/// A chat as one reads in practice: asks, answers with code, and steps.
List<ChatItem> _chat(int n) => [
  for (var i = 0; i < n; i++)
    switch (i % 4) {
      0 => UserMessage('Step $i: make the settings page load faster, and keep the tests green.'),
      1 => ToolCall(
        id: 't$i',
        name: 'Read',
        input: {'file_path': '/repo/lib/settings_$i.dart'},
      )..result = 'class Settings$i {}\n' * 20,
      2 => ToolCall(
        id: 'e$i',
        name: 'Edit',
        input: {
          'file_path': '/repo/lib/settings_$i.dart',
          'old_string': 'final a = load();\n' * 3,
          'new_string': 'final a = await loadOnce();\n' * 3,
        },
      )..result = 'ok',
      _ => AssistantText(
        'a$i',
        'Done. The page now loads its **settings once** and keeps them:\n\n'
            '```dart\nfinal settings = await loadOnce();\nreturn SettingsPage(settings);\n```\n\n'
            '- The list builds lazily.\n- `flutter test` passes: 812 tests.\n\n'
            'Next I would cache the fonts, which take ${i % 7 + 2} ms on the first frame.',
      ),
    },
];

/// A connection that answers at once, naming the message it answers (the last
/// line of what it was sent: the first also carries the earlier chat).
class _Instant implements AgentEngine {
  @override
  final info = const EngineInfo(id: 'instant', name: 'Instant', capabilities: {Capability.tools});
  @override
  Future<List<ModelChoice>> models() async => const [];
  @override
  Future<EngineRun> start(EngineLaunch launch, List<ChatItem> items) async => _Run(items);
  @override
  Future<String?> unavailableReason() async => null;
  @override
  Future<List<MemoryFile>> memoryFiles() async => const [];
  @override
  Future<List<MemoryNote>> memoryNotes() async => const [];
  @override
  Future<List<SlashCommand>> commands(String cwd) async => const [];
  @override
  Future<Usage?> readUsage() async => null;
  @override
  Future<List<({String name, String status})>> servers() async => const [];
  @override
  Future<Set<Capability>> connected() async => const {};
  @override
  Future<Answer?> ask(String instructions, String question) async => null;
}

class _Run implements EngineRun {
  _Run(this.items);
  final List<ChatItem> items;
  final _changes = StreamController<bool>.broadcast();
  @override
  final status = EngineStatus();
  @override
  Stream<bool> get changes => _changes.stream;
  @override
  String? get exitDetail => null;
  @override
  void send(String text, {List<String> attachments = const []}) {
    scheduleMicrotask(() {
      items
        ..add(AssistantText('r${items.length}', 'Answer to: ${text.trim().split('\n').last}'))
        ..add(TurnSummary(ok: true));
      _changes.add(true);
    });
  }

  @override
  Future<bool> steer(String text, {List<String> attachments = const []}) async => false;
  @override
  void interrupt() {}
  @override
  void answer(PermissionPrompt prompt, PermissionAnswer answer, {String? why}) {}
  @override
  void answerQuestion(PermissionPrompt prompt) {}
  @override
  void compact() {}
  @override
  void stopTask(String taskId) {}
  @override
  void setLevel(PermissionLevel level) {}
  @override
  Future<void> close() => _changes.close();
}
