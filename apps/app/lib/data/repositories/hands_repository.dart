import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../domain/hands.dart';
import '../../domain/model_names.dart';
import '../../domain/models/chat_item.dart';
import '../../domain/models/engine.dart';
import '../../domain/models/settings.dart';
import '../services/learner.dart';
import 'lesson_repository.dart';
import '../../domain/spoken.dart';
import '../services/engines/agent_engine.dart';
import '../services/engines/engine_registry.dart';
import '../services/engines/usage_meter.dart';
import '../services/hands/hands_driver.dart';
import '../services/hands/hands_log.dart';
import '../services/hands/hands_screen.dart';
import '../services/hands/hands_tools.dart';
import '../services/helmy_tools.dart';
import '../services/mac/mac_control.dart';

/// Where Hands is.
enum HandsState {
  /// Its bar is away and nothing runs.
  off,

  /// Waiting to be told.
  ready,
  working,

  /// Working, but the person has the pointer: it goes on when they stop.
  yours,

  /// A step waits for the person's yes.
  asking,

  /// Half the plan is used: it waits for the person to say go on.
  paused,
}

enum HandsWho { you, agent, did, trouble }

/// One line of what happened, shown in the bar.
class HandsLine {
  HandsLine(this.who, this.text, {this.code});
  final HandsWho who;
  String text;

  /// What went wrong, where there is a fix for it (HandsTrouble.code).
  final String? code;
}

/// Hands: told by voice or typing, an agent uses this computer's apps while
/// the person watches. One session at a time, on one of the person's own
/// connections, from the bar opening to it closing. All of it is kept in
/// [log], unless the person turned that off.
class HandsRepository extends ChangeNotifier {
  HandsRepository({
    required this._engines,
    required this._meter,
    required this._settings,
    required this._driver,
    required this._screen,
    required this._cwd,
    this._names = _noNames,
    this.log,
    this._lessons,
    this._learner,
    this.quiet = const Duration(milliseconds: 900),
    this.settle = const Duration(milliseconds: 60),
    this.patience = const Duration(seconds: 45),
  }) {
    _subs.addAll([
      _screen.keys.listen((k) {
        switch (k) {
          case .open:
            unawaited(isOpen ? close() : open());
          case .stop:
            if (busy) stop();
        }
      }),
      _screen.person.listen((_) => _personAt = DateTime.now()),
      _screen.heard.listen(_onHeard),
      _screen.speaking.listen(_onVoice),
    ]);
  }

  final EngineRegistry _engines;
  final UsageMeter _meter;
  final AppSettings Function() _settings;
  final HandsDriver _driver;
  final HandsScreen _screen;
  final String Function() _cwd;

  /// Where chats are kept; null where they are not.
  final HandsLog? log;

  /// Names a recognizer gets wrong: the apps and projects on this computer.
  final List<String> Function() _names;
  static List<String> _noNames() => const [];

  /// How long the person has to leave the pointer alone before it goes on.
  final Duration quiet;

  /// Between two reads, to tell a window that has come to rest.
  final Duration settle;

  final _subs = <StreamSubscription<Object?>>[];

  HandsState state = .off;
  final List<HandsLine> lines = [];
  final List<HandsMark> marks = [];

  /// Where its pointer is drawn, and what it is about to use.
  Box? aim;

  /// The question a step waits on.
  String? question;
  Completer<bool>? _asked;

  bool listening = false;

  /// The words being said now.
  String hearing = '';

  /// The connection and model answering, as they name themselves, and why
  /// they were picked when the person left it to Helmy.
  String? model;
  String? why;

  bool get isOpen => state != .off;
  bool get busy => const {HandsState.working, HandsState.yours, HandsState.asking}.contains(state);

  /// How much of the plan is used, as measured; null when nothing was.
  double? get used => _engine == null ? null : _meter.usedNow(_engine!.info.id);

  AgentEngine? _engine;
  EngineRun? _run;
  Future<EngineRun?>? _starting;
  final LessonRepository? _lessons;
  final Learner? _learner;
  StreamSubscription<bool>? _changes;
  final _items = <ChatItem>[];
  bool _inTurn = false;

  /// Bumped by Stop and by closing: a step from before does nothing.
  int _epoch = 0;

  WindowView? _view;

  /// The last picture's size against the screen's, for its x and y.
  ({double x, double y})? _scale;
  DateTime _personAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Whose allowance the person agreed to go on with, until it resets.
  final _agreed = <String>{};
  ({String text, bool spoken})? _held;

  void _is(HandsState s) {
    state = s;
    notifyListeners();
  }

  // Opening and closing.

  Future<void> open() async {
    if (isOpen) return _screen.takeKeys();
    if (_settings().handsKeeps) {
      log?.begin({
        'system': Platform.operatingSystemVersion,
        'speed': _settings().handsSpeed.name,
        'asks first': _settings().handsAsks,
      });
    }
    _is(.ready);
    await _screen.bar(on: true);
    await _screen.away();
    await _screen.takeKeys();
    try {
      if (!await _driver.allowed()) {
        _trouble('Allow Accessibility for Helmy, so it can use other apps.', 'accessibility');
      }
    } on Object catch (e) {
      _trouble('$e', null);
    }
    // Started now, so the first thing asked is not also waiting on it.
    unawaited(_started());
    if (_settings().handsListens) await listen(on: true);
  }

  Future<void> close() async {
    if (!isOpen) return;
    _cutShort();
    await listen(on: false);
    state = .off;
    lines.clear();
    marks.clear();
    aim = null;
    _view = null;
    _scale = null;
    _held = null;
    _heldShut = null;
    _askedToSee = false;
    _fading?.cancel();
    _watching?.cancel();
    _forget();
    notifyListeners();
    _logSaid();
    unawaited(_learn(closing: true));
    log?.end();
    await _screen.over(on: false);
    await _screen.bar(on: false);
    await _end();
  }

  Future<void> _end() async {
    final run = _run;
    _run = null;
    _starting = null;
    _inTurn = false;
    await _changes?.cancel();
    _items.clear();
    await run?.close();
  }

  /// The connection it runs on: the person's choice, else the quickest of
  /// theirs that has room.
  Future<({AgentEngine engine, EnginePin pin, String? why})?> _pick() async {
    final s = _settings();
    bool can(AgentEngine e) => s.uses(e.info.id) && runsOn(e.info.id);
    if (s.handsPin case final pin?) {
      final e = _engines.byId(pin.engineId);
      if (e != null && can(e)) return (engine: e, pin: pin, why: null);
    }
    final here = [
      for (final e in _engines.engines)
        if (can(e) && await e.unavailableReason() == null) e,
    ];
    // Measured 2026-12-15, a look and a press: Claude Code's small model
    // 0.6 s, its middle one 1 s.
    here.sort((a, b) {
      int rank(AgentEngine e) =>
          (_meter.nearlyOut(e.info.id) ? 10 : 0) +
          (e.info.localOnly
              ? 5
              : e.info.id.startsWith('claude')
              ? 0
              : 1);
      return rank(a).compareTo(rank(b));
    });
    final e = here.firstOrNull;
    if (e == null) return null;
    if (e.info.id.startsWith('claude')) {
      return (
        engine: e,
        pin: EnginePin(engineId: e.info.id, model: 'haiku', effort: 'low'),
        why: 'Auto: the quickest model you have, for acting as you speak',
      );
    }
    final m = e.info.localOnly ? null : smallestModel(await e.models());
    return (
      engine: e,
      pin: EnginePin(
        engineId: e.info.id,
        model: m?.id,
        effort: leastEffort(m),
        fast: m?.fast ?? false,
      ),
      why: e.info.localOnly
          ? 'Auto: the model on this computer, with nothing online to use'
          : 'Auto: the small model of the connection with room',
    );
  }

  /// Whether Hands can run on [engineId]: those that can be started with
  /// Helmy's instructions and tools and nothing else.
  static bool runsOn(String engineId) =>
      engineId.startsWith('claude') || engineId.startsWith('codex');

  /// Which start is the latest: one from before a close leaves the next alone.
  int _starts = 0;

  Future<EngineRun?> _started() => _starting ??= () async {
    final epoch = _epoch, start = ++_starts;
    void gone() {
      if (start == _starts) _starting = null;
    }

    try {
      final p = await _pick();
      if (p == null) {
        _trouble('Hands needs Claude Code or Codex, turned on in Settings > Connections.', null);
        gone();
        return null;
      }
      _engine = p.engine;
      model = [p.engine.info.name, if (p.pin.model case final m?) modelLabel(m)].join(' · ');
      why = p.why;
      notifyListeners();
      final told = HandsTools.prompt(
        note: _settings().handsNote,
        names: _names(),
        asks: _settings().handsAsks,
        learned: LessonRepository.asInstructions(_lessons?.forHands ?? const []),
      );
      log?.add('engine', {
        'text': model,
        'model': p.pin.model,
        'effort': p.pin.effort,
        'why': why,
        'used': used,
        'instructions': told,
      });
      final run = await p.engine.start(
        EngineLaunch(
          cwd: _cwd(),
          level: .ask,
          sessionId: HelmyTools.handsSession,
          model: p.pin.model,
          effort: p.pin.effort,
          fast: p.pin.fast,
          only: told,
        ),
        _items,
      );
      if (!isOpen || epoch != _epoch) {
        await run.close();
        gone();
        return null;
      }
      _run = run;
      _changes = run.changes.listen(_onChange, onDone: () => _onExit(run));
      return run;
    } on Object catch (e) {
      gone();
      _trouble('$e'.replaceFirst('Bad state: ', ''), null);
      return null;
    }
  }();

  void _onExit(EngineRun run) {
    if (!identical(run, _run)) return;
    _run = null;
    _starting = null;
    if (_inTurn) {
      _inTurn = false;
      _trouble(run.exitDetail ?? 'The connection ended.', null);
      _is(.ready);
    }
  }

  void _onChange(bool ended) {
    final run = _run;
    if (run == null) return;
    _awaited();
    _meter.report(_engine!.info.id, run.status.usage);
    if (run.status.model case final m?) model = '${_engine!.info.name} · ${modelLabel(m)}';
    // Its words, as they come: the last line, until something is done after it.
    final said = _items.whereType<AssistantText>().lastOrNull;
    if (said != null && said.text.trim().isNotEmpty) {
      final words = said.text.trim();
      if (!identical(_saidItem, said)) {
        _saidItem = said;
        lines.add(_saidLine = HandsLine(.agent, words));
      } else {
        _saidLine?.text = words;
      }
    }
    if (ended) {
      _inTurn = false;
      _silence?.cancel();
      aim = null;
      final end = _items.whereType<TurnSummary>().lastOrNull;
      _logSaid();
      if (_saidLine case final said? when identical(lines.lastOrNull, said)) {
        final words = said.text;
        _talk.add('Hands: ${words.length > 200 ? '${words.substring(0, 200)}…' : words}');
      }
      log?.add('end', {
        'ok': end?.ok,
        'ms': end?.durationMs,
        'cost': end?.costUsd,
        'error': end?.error,
        'model': run.status.model,
        'used': used,
      });
      if (end != null && !end.ok && end.error != null && !_stopped) _trouble(end.error!, null);
      final gaveUp = _saidLine;
      final again =
          state != .paused &&
          !_stopped &&
          !_declined &&
          !_lookedAgain &&
          (end?.ok ?? false) &&
          gaveUp != null &&
          lines.lastOrNull == gaveUp &&
          saysBlind(gaveUp.text);
      _stopped = false;
      _forget();
      if (again) {
        _lookedAgain = true;
        unawaited(_lookAgain(gaveUp));
      } else if (state != .paused) {
        state = .ready;
      }
      unawaited(_draw());
      if (!again) unawaited(_learn());
    }
    notifyListeners();
  }

  AssistantText? _saidItem;
  HandsLine? _saidLine;
  bool _stopped = false;

  AssistantText? _loggedItem;
  String _loggedText = '';

  /// Its words are written once they are whole: at the next step, or the end.
  void _logSaid() {
    final said = _saidItem;
    if (said == null || (identical(said, _loggedItem) && said.text == _loggedText)) return;
    _loggedItem = said;
    _loggedText = said.text;
    if (said.text.trim().isNotEmpty) log?.add('said', {'text': said.text.trim()});
  }

  void _trouble(String text, String? code) {
    log?.add('trouble', {'text': text, 'code': code});
    lines.add(HandsLine(.trouble, text, code: code));
    notifyListeners();
  }

  // Learning.

  /// The talk so far, for what it teaches, and how far it was read.
  final _talk = <String>[];
  int _learnedTo = 0;
  DateTime? _learnedAt;
  Future<void> _learning = Future.value();
  bool _isLearning = false;

  static final _teaches = RegExp(
    r"^no\b|\b(remember|from now on|next time|always|never|i meant|i mean|when i say|instead|wrong|"
    r"not that|not what|that's not|that is not|i said|i told you)\b",
    caseSensitive: false,
  );

  /// Reads what is new in the talk for what the person usually means, and
  /// keeps it with what Helmy has learned: at once after a correction, else
  /// every few minutes, and at the end.
  Future<void> _learn({bool closing = false}) async {
    final lessons = _lessons, learner = _learner;
    final from = _learnedTo, id = log?.current;
    if (lessons == null || learner == null) {
      _talk.clear();
      return;
    }
    // One at a time; what is left is read the next time.
    if (_isLearning && !closing) return;
    final fresh = _talk.skip(from).toList();
    final said = fresh.where((l) => l.startsWith('Person: ')).map((l) => l.substring(8));
    final taught = said.any(_teaches.hasMatch);
    final waited =
        _learnedAt == null || DateTime.now().difference(_learnedAt!) > const Duration(minutes: 5);
    final worth = taught || (said.length > 1 && (closing || (waited && said.length > 5)));
    // A little of what came before, to know what was corrected.
    final before = _talk.take(from).toList();
    if (worth || closing) _learnedTo = _talk.length;
    if (closing) {
      _talk.clear();
      _learnedTo = 0;
      _learnedAt = null;
    }
    if (!worth) return;
    if (!closing) _learnedAt = DateTime.now();
    final earlier = before.skip(before.length > 8 ? before.length - 8 : 0);
    final talk = [
      if (earlier.isNotEmpty) ...['(Read before, for what led here:)', ...earlier, '(New:)'],
      ...fresh,
    ].join('\n');
    final previous = _learning;
    _isLearning = true;
    return _learning = () async {
      await previous;
      try {
        final known = lessons.forHands;
        // Never one learned in Helmy's chats: speech is heard wrong too often
        // to rewrite what was typed.
        bool mine(Lesson l) => l.sessionId == HelmyTools.handsSession;
        final found = await learner.learn(talk, known: known, inHands: true, mayReplace: mine);
        for (final (i, f) in found.indexed) {
          if (known.any((l) => l.text.toLowerCase() == f.text.toLowerCase())) continue;
          final n = f.replaces;
          final old = n != null && n > 0 && n <= known.length && mine(known[n - 1])
              ? known[n - 1]
              : null;
          final was = old?.text;
          // What their words mean holds wherever they say them.
          final scope = f.everywhere || f.kind == 'meaning' ? everywhere : usingApps;
          if (old != null) {
            await lessons.edit(old.id, text: f.text, scope: scope);
          } else {
            await lessons.add(
              Lesson(
                id: '${DateTime.now().microsecondsSinceEpoch}-$i',
                text: f.text,
                scope: scope,
                kind: f.kind,
                learnedAt: DateTime.now(),
                sessionId: HelmyTools.handsSession,
              ),
            );
          }
          log?.addTo(id, 'learned', {'text': f.text, 'instead of': was});
          if (!closing && isOpen) {
            // Over the answer, which stays what is read first.
            final at = lines.lastOrNull?.who == HandsWho.agent ? lines.length - 1 : lines.length;
            lines.insert(at, HandsLine(.did, 'Learned: ${f.text}'));
            notifyListeners();
          }
        }
      } on Object catch (e) {
        log?.addTo(id, 'unlearned', {'text': '$e'});
      } finally {
        _isLearning = false;
      }
    }();
  }

  // Being told.

  /// Tells it [text]. [whole]: the person paused and went on, and this is all
  /// of it, [text] being the rest.
  Future<void> tell(
    String text, {
    String? whole,

    /// Heard, not typed: names in it may be wrong.
    bool spoken = false,
  }) async {
    final said = text.trim();
    if (said.isEmpty || !isOpen) return;
    if (meansStop(said)) return stop();
    log?.add('you', {'text': said, 'spoken': spoken, 'goes on': whole != null});
    final last = _talk.lastIndexWhere((l) => l.startsWith('Person: '));
    if (whole != null && last >= _learnedTo) {
      _talk[last] = 'Person: $whole';
    } else {
      _talk.add('Person: $said');
    }
    final open = lines.lastOrNull;
    if (whole != null && open?.who == HandsWho.you) {
      open!.text = whole;
    } else {
      lines.add(HandsLine(.you, said));
    }
    _lookedAgain = false;
    // What was pointed at was for the question before.
    marks.removeWhere((m) => !m.keep);
    unawaited(_draw());
    notifyListeners();
    if (_mustAgree()) {
      final held = _held;
      _held = (text: whole ?? (held == null ? said : '${held.text} $said'), spoken: spoken);
      return _is(.paused);
    }
    final epoch = _epoch;
    final run = await _started();
    if (run == null || epoch != _epoch) return;
    final heard = spoken ? '[spoken] ' : '';
    final mark = whole != null ? '[goes on] ' : '';
    final eyes = meansLook(whole ?? said);
    if (!_inTurn) _declined = false;
    var (here, seen) = await (_look(), eyes ? _glance() : Future.value(null)).wait;
    // A window with next to nothing in its text is all picture.
    if (seen == null && !eyes && (_view?.controls.length ?? 9) < 4) seen = await _glance();
    if (epoch != _epoch) return;
    final message =
        '$heard$mark${whole ?? said}\n\n$here${seen == null ? '' : '\n\n${seen.words}'}';
    final files = [?seen?.file];
    if (state != .asking) state = .working;
    notifyListeners();
    final steered = _inTurn && await run.steer(message, attachments: files);
    log?.add('sent', {'text': message, 'added to the turn under way': steered}, seen?.jpeg);
    if (steered) return _awaited();
    _inTurn = true;
    run.send(message, attachments: files);
    _awaited();
  }

  // Looking.

  /// The person said no in this turn: asking them what instead is right.
  bool _declined = false;

  /// What they had said when closing a whole window was held back.
  String? _heldShut;

  /// It was sent back for giving up or asking, once for each thing it is told:
  /// most questions answer themselves at a second try.
  bool _lookedAgain = false;

  /// The person was shown how to allow pictures, once while it is open.
  bool _askedToSee = false;
  final _files = <File>[];

  Future<({Uint8List jpeg, String words})> _shoot() async {
    // One after the other: waited for together, a refusal comes out as
    // another kind of error, and the person is never shown how to allow it
    // (2026-12-16).
    final bar = await _screen.barBox();
    final p = await _screen.picture();
    final s = _scale = (x: p.width / p.shot.width, y: p.height / p.shot.height);
    return (
      jpeg: p.shot.jpeg,
      words:
          'The picture is the whole screen, ${p.shot.width} by ${p.shot.height}: give x and y in it.'
          '${bar == null ? '' : ' Your own bar, left out of it, is at x ${(bar.x / s.x).round()}, '
                    'y ${(bar.y / s.y).round()}, ${(bar.w / s.x).round()} by ${(bar.h / s.y).round()}.'}',
    );
  }

  /// A picture to go with a message, as a file that is gone after the turn.
  /// Null when Helmy may not take one: the text still goes.
  Future<({String file, String words, Uint8List jpeg})?> _glance() async {
    try {
      final p = await _shoot();
      final f = File(
        '${Directory.systemTemp.path}/helmy-hands-${DateTime.now().microsecondsSinceEpoch}.jpg',
      );
      f.writeAsBytesSync(p.jpeg, flush: true);
      _files.add(f);
      return (file: f.path, words: p.words, jpeg: p.jpeg);
    } on MacUseTrouble catch (t) {
      if (t.code == 'record') _mayNotSee();
      log?.add('unseen', {'text': t.message});
      return null;
    } on Object catch (e) {
      log?.add('unseen', {'text': '$e'});
      return null;
    }
  }

  void _mayNotSee() {
    if (_askedToSee) return;
    _askedToSee = true;
    _trouble('Allow Screen Recording for Helmy, so it can see pictures of the screen.', 'record');
  }

  void _forget() {
    for (final f in _files) {
      try {
        f.deleteSync();
      } on FileSystemException {
        // Gone already.
      }
    }
    _files.clear();
  }

  /// It gave up for not seeing, without having looked: it is shown the
  /// screen and goes on, and the person never reads the giving up.
  Future<void> _lookAgain(HandsLine gaveUp) async {
    final epoch = _epoch, run = _run;
    final seen = await _glance();
    if (epoch != _epoch || run == null || _inTurn) return;
    if (seen == null) {
      state = .ready;
      return notifyListeners();
    }
    lines.remove(gaveUp);
    _saidItem = null;
    _inTurn = true;
    final message =
        'This is from Helmy, not the person. They did not see that answer: you stopped before '
        'trying all you could. Here is the screen. Work out what they meant, find what you need '
        'there, do it, and answer again as if for the first time. If it is already done, only say so. '
        'If two choices still fit equally well, or it cannot be found, ask again in one line.'
        '\n\n${seen.words}';
    log?.add('sent', {'text': message, 'answer held back': true}, seen.jpeg);
    run.send(message, attachments: [seen.file]);
    _awaited();
    notifyListeners();
  }

  Future<String> _look() async {
    final before = _view;
    try {
      final v = _view = await _driver.read();
      return v.since(before);
    } on HandsTrouble catch (t) {
      _trouble(t.message, t.code);
      return 'The window in front could not be read: ${t.message}';
    }
  }

  bool _mustAgree() {
    final e = _engine;
    if (e == null || !_settings().handsAsks) return false;
    final part = used;
    return part != null && part >= .5 && !_agreed.contains(_window(e.info.id));
  }

  /// The fullest window that is open, by when it resets.
  String _window(String id) {
    final u = _meter.usageOf(id);
    final w = (u?.windows ?? const <UsageWindow>[]).where((w) => w.used >= .5);
    return '$id ${w.isEmpty ? u?.resetsAt : w.map((w) => '${w.name} ${w.resetsAt}').join()}';
  }

  /// The person says go on, past half the plan.
  void goOn() {
    if (state != .paused) return;
    _agreed.add(_window(_engine!.info.id));
    final held = _held;
    _held = null;
    _is(.ready);
    if (held != null) {
      lines.removeLast();
      unawaited(tell(held.text, spoken: held.spoken));
    }
  }

  /// Ends the task under way; the bar stays.
  void stop() {
    if (!busy) return;
    _cutShort();
    log?.add('stopped');
    lines.add(HandsLine(.did, 'Stopped'));
    _is(.ready);
    unawaited(_draw());
  }

  void _cutShort() {
    _epoch++;
    _asked?.complete(false);
    _asked = null;
    question = null;
    aim = null;
    _pause?.cancel();
    _silence?.cancel();
    if (_inTurn) {
      _stopped = true;
      _run?.interrupt();
    }
  }

  /// How long the agent may say and do nothing before it is given up on.
  final Duration patience;
  Timer? _silence;

  /// Its tools being used right now: then it waits for us, not we for it.
  int _calls = 0;

  /// Once it never answered at all (2026-12-16), and the bar said Working for
  /// good. The connection is made anew: nothing more may come of this one.
  void _awaited() {
    _silence?.cancel();
    if (!_inTurn || _calls > 0 || state == .off || state == .paused) return;
    _silence = Timer(patience, () {
      if (!_inTurn || _calls > 0) return;
      final who = _engine?.info.name ?? 'The agent';
      _cutShort();
      _stopped = false;
      unawaited(_end());
      _trouble('$who stopped answering. Say it again.', null);
      _is(.ready);
      unawaited(_draw());
    });
  }

  void answer(bool yes) {
    final asked = _asked;
    if (asked == null) return;
    _asked = null;
    question = null;
    log?.add('answer', {'text': yes ? 'Yes' : 'No'});
    if (state == .asking) state = .working;
    notifyListeners();
    asked.complete(yes);
  }

  // Listening.

  Timer? _pause;

  /// A voice is heard, maybe before any words of it.
  bool _voice = false;

  /// The last sentence that ended, when, and whether what is being said now
  /// began so soon after that it is the rest of it.
  String _whole = '';
  DateTime _endedAt = DateTime.fromMillisecondsSinceEpoch(0);
  bool _goesOn = false;

  bool get _talking => _voice || hearing.isNotEmpty;

  void _began(Duration soon) {
    if (_talking || _whole.isEmpty) return;
    _goesOn = DateTime.now().difference(_endedAt) < soon;
  }

  void _onVoice(bool on) {
    if (!listening) return;
    if (on) _began(const Duration(milliseconds: 1200));
    _voice = on;
    if (!on && hearing.isEmpty) _goesOn = false;
  }

  Future<void> listen({required bool on}) async {
    if (on == listening) return;
    _pause?.cancel();
    hearing = '';
    _voice = _goesOn = false;
    _whole = '';
    log?.add('listen', {'text': on ? 'On' : 'Off'});
    if (!on) {
      listening = false;
      notifyListeners();
      await _screen.listen(on: false);
      return;
    }
    final why = await _screen.listen(on: true, names: _names());
    if (!isOpen) {
      // Closed while the microphone was getting ready.
      return _screen.listen(on: false).then((_) {});
    }
    if (why == null) {
      listening = true;
      notifyListeners();
    } else {
      _trouble(why, why.contains('Microphone') ? 'microphone' : 'speech');
    }
  }

  /// An answer was taken from words that had not ended.
  bool _answered = false;

  /// The person says no, past half the plan: what they said is let go.
  void _leave() {
    _held = null;
    _is(.ready);
  }

  /// Words as they are said. Only a sentence that has ended is told on: the
  /// recognizer knows its end by silence, not by words coming in slowly.
  void _onHeard(({String text, bool last}) heard) {
    if (!listening) return;
    final h = (text: withHelmy(heard.text), last: heard.last);
    if (h.last) {
      log?.add('heard', {'text': h.text, if (h.text != heard.text) 'recognized as': heard.text});
    }
    // Words come about a second after the voice does.
    if (h.text.isNotEmpty) _began(const Duration(milliseconds: 2200));
    hearing = h.last ? '' : h.text;
    if (h.last) _voice = false;
    notifyListeners();
    _pause?.cancel();
    if (meansStop(h.text)) {
      _whole = '';
      return stop();
    }
    // An answer out loud is as good as a press.
    if (state == .asking || state == .paused) {
      void say() {
        final yes = meansAnswer(h.text);
        if (yes == null) return;
        _answered = !h.last;
        if (state == .paused) {
          yes ? goOn() : _leave();
        } else {
          answer(yes);
        }
      }

      if (meansAnswer(h.text) != null) {
        // "Yes" may be the start of "yes, but": a moment tells.
        h.last ? say() : _pause = Timer(const Duration(milliseconds: 350), say);
        return;
      }
      // More than an answer: new words, and not a yes to what was asked.
      if (!h.last) return;
      if (state == .asking) answer(false);
    }
    if (!h.last) return;
    final was = _answered, goesOn = _goesOn;
    _answered = _goesOn = false;
    if (was && meansAnswer(h.text) != null) return;
    // A breath, or a full stop with nothing before it.
    if (!h.text.contains(RegExp(r'[\p{L}\p{N}]', unicode: true))) return;
    final whole = goesOn && _whole.isNotEmpty ? '$_whole ${h.text}' : null;
    _whole = whole ?? h.text;
    _endedAt = DateTime.now();
    unawaited(tell(h.text, whole: whole, spoken: true));
  }

  // Its tools.

  /// What `hands_look` and `hands_do` answer (HelmyTools.hands).
  Future<Map<String, Object?>> call(String name, Map args) async {
    _logSaid();
    final clock = Stopwatch()..start();
    log?.add('call', {'text': const JsonEncoder.withIndent('  ').convert(args), 'tool': name});
    Map<String, Object?> r;
    _calls++;
    _silence?.cancel();
    try {
      r = await _call(name, args);
    } on Object catch (e) {
      // Whatever went wrong, it is answered and written down.
      r = {
        'content': [
          {'type': 'text', 'text': 'That did not work: $e'},
        ],
        'isError': true,
      };
    } finally {
      _calls--;
    }
    _awaited();
    final parts = (r['content'] as List?) ?? const [];
    String? jpeg;
    final words = <String>[];
    for (final p in parts.whereType<Map>()) {
      p['type'] == 'image' ? jpeg = '${p['data']}' : words.add('${p['text']}');
    }
    log?.add('result', {
      'text': words.join('\n'),
      'error': r['isError'],
      'ms': clock.elapsedMilliseconds,
    }, jpeg == null ? null : base64Decode(jpeg));
    return r;
  }

  Future<Map<String, Object?>> _call(String name, Map args) async {
    Map<String, Object?> says(String text, {bool error = false, Uint8List? picture}) => {
      'content': [
        {'type': 'text', 'text': text},
        if (picture != null)
          {'type': 'image', 'mimeType': 'image/jpeg', 'data': base64Encode(picture)},
      ],
      'isError': error,
    };
    if (!isOpen || !_inTurn) return says('The person closed this or stopped it.', error: true);
    final epoch = _epoch;
    try {
      if (name == 'hands_look') {
        final v = _view = await _driver.read();
        if (args['picture'] != true) return says(v.text);
        final p = await _shoot();
        return says('${v.text}\n\n${p.words}', picture: p.jpeg);
      }
      final steps = [...((args['steps'] as List?) ?? const []).whereType<Map>()];
      if (steps.isEmpty) return says('No steps given.', error: true);
      final before = _view;
      var typed = false;
      for (final (i, s) in steps.indexed) {
        // What was typed may not have been taken: a guest to be picked from a
        // list, a date it did not understand. It is looked at before it goes.
        if (typed && _finishes(s)) {
          await Future<void>.delayed(settle * 10);
          final now = await _settled(epoch);
          final seen = await _see();
          return says(
            'The $i before it were done; "${s['do']}" was not, yet. Check that every field took what '
            'you typed, and that whoever or whatever is picked from a list is picked, put right what '
            'is not, then do it.\n\n${now.since(before)}${seen == null ? '' : '\n\n${seen.words}'}',
            picture: seen?.jpeg,
          );
        }
        if (const {'set', 'type'}.contains(s['do'])) {
          typed = typed || _view?['${s['ref'] ?? ''}']?.role == 'field';
        }
        try {
          await _step(s, epoch);
        } on HandsTrouble catch (t) {
          if (t.code == 'accessibility' || t.code == 'record') _trouble(t.message, t.code);
          if (t.code == 'stopped') return says(t.message, error: true);
          final done = i == 0 ? 'Nothing was done.' : 'The $i before it were done.';
          final now = await _settled(epoch);
          final seen = const {'accessibility', 'record', 'declined'}.contains(t.code)
              ? null
              : await _see();
          return says(
            'Step ${i + 1} (${s['do']}) did not work: ${t.message} $done\n\n${now.since(before)}'
            '${seen == null ? '' : '\n\nHow the screen looks now. ${seen.words}'}',
            error: true,
            picture: seen?.jpeg,
          );
        }
      }
      // Pointing and talking change nothing to read again.
      if (steps.every((s) => const {'show', 'clear', 'say', 'aside'}.contains(s['do']))) {
        return says('Done.');
      }
      var now = await _settled(epoch);
      // What a field suggests comes a moment after the typing, and often only
      // the picture has it.
      final typedLast = _typedLast(steps, now);
      if (typedLast) {
        await Future<void>.delayed(settle * 10);
        now = await _settled(epoch);
      }
      // Nothing in the text to show for it, or a move only eyes can follow:
      // it sees for itself before it goes on or says it is done.
      final seen = typedLast || now.gist == before?.gist || steps.any((s) => s['do'] == 'point')
          ? await _see()
          : null;
      return says(
        '${now.since(before)}${seen == null ? '' : '\n\nHow the screen looks now. Check it before you go on; if it did not do what they want, try another way now, without asking. ${seen.words}'}',
        picture: seen?.jpeg,
      );
    } on HandsTrouble catch (t) {
      if (t.code == 'accessibility' || t.code == 'record') _trouble(t.message, t.code);
      return says(t.message, error: true);
    } on MacUseTrouble catch (t) {
      if (t.code != 'record') return says(t.message, error: true);
      _trouble('Allow Screen Recording for Helmy, so it can see pictures of the screen.', 'record');
      return says(
        'Helmy may not take pictures of the screen yet; the person is shown how to allow it. '
        'Work from the text for now.',
        error: true,
      );
    }
  }

  static final _finish = RegExp(
    r'^(save|send|submit|post|publish|pay|buy|book|order|invite|confirm|create|schedule|done)\b',
    caseSensitive: false,
  );

  /// Whether a step sends a form off.
  bool _finishes(Map s) =>
      const {'press', 'click'}.contains(s['do']) &&
      _finish.hasMatch(_view?['${s['ref'] ?? ''}']?.name ?? '${s['what'] ?? ''}');

  /// Whether the last thing done was typing in a field of one line.
  bool _typedLast(List<Map> steps, WindowView now) {
    final s = steps.lastWhere((s) => s['do'] != 'wait', orElse: () => const {});
    if (!const {'set', 'type'}.contains(s['do']) || isTerminal(now)) return false;
    final c = now['${s['ref'] ?? ''}'] ?? now.controls.where((c) => c.focused).firstOrNull;
    return c != null && c.role == 'field' && !c.secret;
  }

  /// A picture for a tool's answer, when one can be had.
  Future<({Uint8List jpeg, String words})?> _see() async {
    try {
      return await _shoot();
    } on MacUseTrouble catch (t) {
      if (t.code == 'record') _mayNotSee();
      log?.add('unseen', {'text': t.message});
      return null;
    } on Object catch (e) {
      log?.add('unseen', {'text': '$e'});
      return null;
    }
  }

  void _live(int epoch) {
    if (epoch != _epoch || !isOpen) {
      throw const HandsTrouble('The person stopped this. Do nothing more.', code: 'stopped');
    }
  }

  /// The window once it has come to rest: two reads the same, or a second
  /// and a half.
  Future<WindowView> _settled(int epoch) async {
    final end = DateTime.now().add(settle * 25);
    await Future<void>.delayed(settle);
    var v = await _driver.read();
    while (DateTime.now().isBefore(end)) {
      _live(epoch);
      await Future<void>.delayed(settle);
      final next = await _driver.read();
      final same = next.gist == v.gist;
      v = next;
      if (same) break;
    }
    _view = v;
    notifyListeners();
    return v;
  }

  /// Waits while the person is using the pointer or the keyboard: theirs
  /// comes first, always.
  Future<void> _yield(int epoch) async {
    bool theirs() => DateTime.now().difference(_personAt) < quiet;
    if (!theirs()) return;
    log?.add('waits', {'text': 'The person is using the mouse or keyboard.'});
    _is(.yours);
    while (theirs()) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      _live(epoch);
    }
    _is(.working);
  }

  ({double x, double y}) _at(Object? x, Object? y) {
    final s = _scale;
    if (x is! num || y is! num) throw const HandsTrouble('Give a ref, or x and y.');
    if (s == null) {
      throw const HandsTrouble(
        'x and y are in a picture: call hands_look with picture true first.',
      );
    }
    return (x: x * s.x, y: y * s.y);
  }

  Box _boxFor(Map s, WindowView v) {
    if ('${s['ref'] ?? ''}' case final ref when ref.isNotEmpty) {
      final c = v[ref];
      if (c == null) {
        throw HandsTrouble('There is no $ref in ${v.heading} now. Use a ref listed there.');
      }
      final b = c.box;
      if (b == null) throw HandsTrouble('$ref has no place on the screen.');
      return b;
    }
    final p = _at(s['x'], s['y']);
    final far = s['w'] is num && s['h'] is num ? _at(s['w'], s['h']) : (x: 0.0, y: 0.0);
    return (x: p.x, y: p.y, w: far.x, h: far.y);
  }

  Future<void> _step(Map s, int epoch) async {
    _live(epoch);
    final what = '${s['do']}';
    switch (what) {
      case 'say':
        lines.add(HandsLine(.agent, '${s['words'] ?? ''}'.trim()));
        return notifyListeners();
      case 'clear':
        marks.clear();
        return _draw();
      case 'show':
        final v = _view ??= await _driver.read();
        marks.add(
          HandsMark(
            id: 'm${DateTime.now().microsecondsSinceEpoch}',
            kind: const {'circle', 'box', 'arrow', 'note'}.contains(s['kind'])
                ? '${s['kind']}'
                : 'circle',
            box: _boxFor(s, v),
            words: '${s['words'] ?? ''}',
            color: RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch('${s['color']}') ? '${s['color']}' : '',
            ref: '${s['ref'] ?? ''}',
            keep: s['keep'] == true,
          ),
        );
        _fade();
        return _draw();
      case 'aside':
        return _screen.aside(const {'left', 'right'}.contains(s['to']) ? '${s['to']}' : 'center');
      case 'wait':
        return _wait(s, epoch);
    }
    // It moves on: what it pointed at is no longer the point.
    if (marks.any((m) => !m.keep)) {
      marks.removeWhere((m) => !m.keep);
      await _draw();
    }
    await _yield(epoch);
    // As it is now: what the person is asked about is what gets pressed.
    final v = _view = await _driver.read();
    _live(epoch);
    Box? box;
    Map judged = s;
    if (const {'press', 'set', 'click', 'point', 'scroll', 'drag'}.contains(what)) {
      box = _boxFor(s, v);
      final c = v['${s['ref'] ?? ''}'];
      if (c != null && !c.enabled && what != 'scroll') {
        throw HandsTrouble('"${c.name}" is disabled right now.');
      }
      // By x and y: what is listed there, else what the agent says is there.
      if (c == null && what == 'click') judged = {...s, 'ref': _under(v, box, s)};
    }
    var q = questionFor(judged, v);
    if (q == null && what == 'click' && '${judged['ref'] ?? ''}'.isEmpty) {
      final named = Control(ref: 'x', role: 'button', name: '${s['what'] ?? ''}');
      q = questionFor({
        ...s,
        'ref': 'x',
      }, WindowView(pid: v.pid, app: v.app, appId: v.appId, controls: [named]));
    }
    if (shutsAway(s, v) || (judged != s && shutsAway(judged, v))) {
      final last = _heardLately.firstOrNull ?? '';
      // Held back once. Said again after that, it is what they want: it once
      // refused "Close it" for as long as they asked (2026-12-16).
      final insisted = _heldShut != null && _heldShut != last && meansShut(last);
      if (!insisted && !_thisJob.any((l) => namesWindow(l, v))) {
        _heldShut = last;
        _declined = true;
        throw HandsTrouble(
          'Helmy held this back, not the app: it puts away a whole window, tab or app, and they did not name one. If something '
          'inside it is meant, like a panel or a card, move the pointer off it or press its own '
          'close button. If nothing like that is open, ask them in one line: "Close ${v.app}?"',
        );
      }
      _heldShut = null;
    }
    await _finished(epoch, weighty: q != null);
    if (q != null && _settings().handsAsks) await _permission(q, epoch);
    final pace = _settings().handsSpeed.pause;
    if (box != null) {
      aim = box;
      await _draw();
      if (pace > Duration.zero) await Future<void>.delayed(pace);
      await _yield(epoch);
    }
    _live(epoch);
    await _do(what, s, v, box);
    final did = _said(what, s, v);
    lines.add(HandsLine(.did, did));
    log?.add('step', {'text': lines.last.text});
    _talk.add('Did: ${lines.last.text}');
    notifyListeners();
  }

  /// What is listed under a point: anything there that needs a yes, else the
  /// smallest.
  String _under(WindowView v, Box at, Map s) {
    final on = [
      for (final c in v.controls)
        if (c.box case final b?)
          if (at.x >= b.x && at.y >= b.y && at.x <= b.x + b.w && at.y <= b.y + b.h) c,
    ]..sort((a, b) => (a.box!.w * a.box!.h).compareTo(b.box!.w * b.box!.h));
    return (on
                    .where((c) => questionFor({...s, 'ref': c.ref, 'ask': null}, v) != null)
                    .firstOrNull ??
                on.firstOrNull)
            ?.ref ??
        '';
  }

  /// What the person said last, newest first.
  /// What the person said for the job under way, latest first: back to the
  /// last answer that was not a question. "Close most of these tabs", asked
  /// "which to keep?", then "none": the tabs were named, two lines back
  /// (2026-12-16).
  Iterable<String> get _thisJob sync* {
    var said = 0;
    for (final l in lines.reversed) {
      if (l.who == HandsWho.you) {
        said++;
        yield l.text;
      } else if (l.who == HandsWho.agent && said > 0 && !l.text.trimRight().endsWith('?')) {
        return;
      }
    }
  }

  Iterable<String> get _heardLately =>
      lines.reversed.where((l) => l.who == HandsWho.you).take(2).map((l) => l.text);

  /// Waits while the person is talking: for what cannot be taken back always,
  /// and for the rest when they are going on with what they just said.
  Future<void> _finished(int epoch, {required bool weighty}) async {
    bool wait() => _talking && (weighty || _goesOn);
    if (!wait()) return;
    final before = _heardLately.firstOrNull;
    final end = DateTime.now().add(const Duration(seconds: 15));
    while (wait() && DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      _live(epoch);
    }
    if (wait() || _heardLately.firstOrNull != before) {
      throw HandsTrouble(
        'They were still talking. All they said: "${_heardLately.firstOrNull ?? ''}". Do this again '
        'only if it is still right.',
      );
    }
  }

  Future<void> _permission(String q, int epoch) async {
    question = q;
    log?.add('ask', {'text': q});
    final asked = _asked = Completer<bool>();
    _is(.asking);
    final yes = await asked.future;
    _live(epoch);
    if (!yes) {
      _declined = true;
      throw const HandsTrouble(
        'The person said no. Do not do it another way: ask what they want instead.',
        code: 'declined',
      );
    }
  }

  Future<void> _do(String what, Map s, WindowView v, Box? box) async {
    final ref = '${s['ref'] ?? ''}';
    double mid(double a, double size) => a + size / 2;
    List<String> strings(Object? l) => [for (final x in (l as List?) ?? const []) '$x'];
    switch (what) {
      case 'open':
        await _driver.open('${s['what'] ?? ''}'.trim());
        // An app takes a moment to show its window.
        await Future<void>.delayed(settle * 4);
      case 'press':
        if (ref.isEmpty) throw const HandsTrouble('press needs a ref.');
        await _driver.press(ref);
      case 'set':
        if (v[ref]?.secret ?? false) {
          throw const HandsTrouble('That is a password field: the person types it themselves.');
        }
        await _driver.set(ref, '${s['value'] ?? ''}');
      case 'type':
        if (ref.isNotEmpty) await _driver.focus(ref);
        await _driver.type('${s['text'] ?? ''}');
      case 'key':
        await _driver.key('${s['key'] ?? ''}', strings(s['mods']));
      case 'menu':
        await _driver.menu(strings(s['path']));
      case 'click':
        await _driver.click(
          mid(box!.x, box.w),
          mid(box.y, box.h),
          right: s['button'] == 'right',
          count: s['count'] is num ? (s['count'] as num).toInt().clamp(1, 3) : 1,
        );
      case 'point':
        await _driver.point(mid(box!.x, box.w), mid(box.y, box.h));
        // What opens or closes under it takes a moment.
        await Future<void>.delayed(settle * 4);
      case 'drag':
        final to = _boxFor({
          if (s['to_ref'] != null) 'ref': s['to_ref'],
          'x': s['to_x'],
          'y': s['to_y'],
        }, v);
        await _driver.drag(mid(box!.x, box.w), mid(box.y, box.h), mid(to.x, to.w), mid(to.y, to.h));
      case 'scroll':
        double n(String k) => s[k] is num ? (s[k] as num).toDouble() : 0;
        await _driver.scroll(
          mid(box!.x, box.w),
          mid(box.y, box.h),
          down: n('down'),
          across: n('across'),
        );
      default:
        throw HandsTrouble('No step called "$what".');
    }
  }

  /// What was done, for the person.
  String _said(String what, Map s, WindowView v) {
    final c = v['${s['ref'] ?? ''}'];
    final it = c == null
        ? '${s['what'] ?? ''}'
        : c.name.isEmpty
        ? 'the ${c.role}'
        : c.name;
    String short(String t) => t.length > 48 ? '${t.substring(0, 48)}…' : t;
    return short(switch (what) {
      'open' => 'Opened ${s['what']}',
      'press' => 'Pressed $it',
      'click' => it.isEmpty ? 'Clicked' : 'Clicked $it',
      'set' => 'Filled in $it',
      'type' => 'Typed "${s['text']}"',
      'key' => 'Pressed ${[...?(s['mods'] as List?), s['key']].join(' ')}',
      'menu' => 'Chose ${((s['path'] as List?) ?? const []).join(' > ')}',
      'drag' => 'Dragged $it',
      'scroll' => 'Scrolled',
      'point' => it.isEmpty ? 'Moved the pointer' : 'Pointed at $it',
      _ => what,
    });
  }

  Future<void> _wait(Map s, int epoch) async {
    final words = '${s['for'] ?? ''}'.toLowerCase();
    final ms = s['ms'] is num ? (s['ms'] as num).toInt().clamp(50, 15000) : 3000;
    if (words.isEmpty) {
      await Future<void>.delayed(Duration(milliseconds: ms));
      return _live(epoch);
    }
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (true) {
      final v = await _driver.read();
      _live(epoch);
      if (v.signature.toLowerCase().contains(words)) return;
      if (DateTime.now().isAfter(end)) {
        throw HandsTrouble('"${s['for']}" did not show in ${(ms / 1000).toStringAsFixed(1)} s.');
      }
      await Future<void>.delayed(settle * 2);
    }
  }

  /// How long a drawing stays: time to find it and read it.
  static Duration shownFor(Iterable<HandsMark> marks) =>
      Duration(milliseconds: 5000 + 60 * marks.fold(0, (n, m) => n + m.words.length));

  Timer? _fading, _watching;

  /// Drawings go by themselves: after [shownFor], or as soon as what they are
  /// about moves or goes.
  void _fade() {
    _fading?.cancel();
    _watching?.cancel();
    final passing = marks.where((m) => !m.keep);
    if (passing.isEmpty) return;
    _fading = Timer(shownFor(passing), () {
      marks.removeWhere((m) => !m.keep);
      unawaited(_draw());
    });
    final from = _view?.signature;
    var reading = false;
    _watching = Timer.periodic(const Duration(milliseconds: 600), (t) async {
      if (marks.isEmpty || !isOpen) return t.cancel();
      // While it works its own steps take them down.
      if (_inTurn || reading) return;
      reading = true;
      try {
        final v = await _driver.read();
        final had = marks.length;
        marks.removeWhere((m) {
          if (m.ref.isEmpty) return v.signature != from;
          final b = v[m.ref]?.box;
          return b == null || (b.x - m.box.x).abs() > 4 || (b.y - m.box.y).abs() > 4;
        });
        if (marks.length != had) unawaited(_draw());
      } on Object {
        // Not readable now: the timer takes them.
      }
      reading = false;
    });
  }

  /// Takes one drawing away, or all of them.
  void clear([HandsMark? mark]) {
    mark == null ? marks.clear() : marks.remove(mark);
    unawaited(_draw());
  }

  Future<void> _draw() {
    notifyListeners();
    return _screen.over(
      on: isOpen && (marks.isNotEmpty || aim != null),
      // Where each drawing's x is.
      solid: [for (final m in marks) (x: m.box.x - 24, y: m.box.y - 24, w: 24, h: 24)],
    );
  }

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _pause?.cancel();
    _silence?.cancel();
    _fading?.cancel();
    _watching?.cancel();
    _forget();
    unawaited(_end());
    unawaited(_driver.close());
    super.dispose();
  }
}
