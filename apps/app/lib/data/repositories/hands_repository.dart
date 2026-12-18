import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../domain/hands.dart';
import '../../domain/model_names.dart';
import '../../domain/models/chat_item.dart';
import '../../domain/models/engine.dart';
import '../../domain/models/settings.dart';
import '../../domain/models/workspaces.dart';
import '../services/hands/for_me.dart';
import '../services/learner.dart';
import 'lesson_repository.dart';
import '../../domain/spoken.dart';
import '../services/engines/agent_engine.dart';
import '../services/engines/engine_registry.dart';
import '../services/engines/usage_meter.dart';
import '../services/hands/desktop/desktop_hands_screen.dart';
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

/// [aside]: heard, and not taken as meant for Hands: shown faintly, and sent
/// if the person says it was.
enum HandsWho { you, agent, did, trouble, aside }

/// One line of what happened, shown in the bar.
class HandsLine {
  HandsLine(this.who, this.text, {this.code, this.why, this.voiceId, this.ack = false})
    : at = DateTime.now();

  /// What Helmy says he is doing the moment the person spoke ("Drawing a lion."): his, but not an answer.
  final bool ack;

  /// When it was added.
  final DateTime at;
  final HandsWho who;
  String text;

  /// Why it was set aside: "Not your voice", "Not for Hands".
  final String? why;

  /// The sentence's id in the voice check, to learn from if it was theirs.
  final int? voiceId;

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
    this._forMe,
    this.quiet = const Duration(milliseconds: 900),
    this.settle = const Duration(milliseconds: 60),
    this.patience = const Duration(seconds: 45),
    this.freshAfter = const Duration(minutes: 2),
  }) {
    _subs.addAll([
      _screen.keys.listen((k) {
        switch (k) {
          case .open:
            unawaited(isOpen ? close() : open());
          case .stop:
            if (busy) stop();
          case .esc:
            if (tool != null) pick(null);
        }
      }),
      _screen.person.listen((_) => _personAt = DateTime.now()),
      _screen.heard.listen(_onHeard),
      _screen.speaking.listen(_onVoice),
      _screen.talk.listen(_onTalk),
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
  final ForMe? _forMe;
  final Learner? _learner;
  StreamSubscription<bool>? _changes;
  final _items = <ChatItem>[];
  bool _inTurn = false;

  /// Bumped by Stop and by closing: a step from before does nothing.
  int _epoch = 0;

  WindowView? _view;

  /// The last picture's size against the screen's, for its x and y.
  ({double x, double y, double dx, double dy})? _scale;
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
        _trouble(allowUse, 'accessibility');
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
    _keyHeld = false;
    _letGo = null;
    await listen(on: false);
    state = .off;
    lines.clear();
    marks.clear();
    ink.clear();
    tool = null;
    _inkGoes?.cancel();
    aim = null;
    _view = null;
    _scale = null;
    _held = null;
    _heldShut = null;
    _decides = false;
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

  /// When its last turn ended.
  DateTime? _turnEndedAt;

  /// A new thread for a new job: after a while with nothing asked, or once
  /// the thread holds many pictures. Every turn carries the whole thread, so
  /// a long one costs more at each step. What was said lately goes along, so
  /// "the next one" still means something. Empty when the thread goes on.
  Future<String> _freshen() async {
    final at = _turnEndedAt;
    if (_run == null || _inTurn || at == null) return '';
    final idle = DateTime.now().difference(at) > freshAfter;
    if (!idle && _shots < 20) return '';
    final lately = _talk.reversed.skip(1).take(8).toList().reversed.toList();
    log?.add('fresh', {'text': idle ? 'Nothing asked for two minutes' : '$_shots pictures in it'});
    await _end();
    if (lately.isEmpty) return '';
    return 'A new conversation, to keep it short. Lately, for reference:\n${lately.join('\n')}\n\nNow:\n';
  }

  Future<void> _end() async {
    final run = _run;
    _shots = 0;
    _turnEndedAt = null;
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
        // Its middle model: on one job three times each (2026-12-16), the small
        // one left four of twenty mails and said all were done every time;
        // the middle one did all twenty every time, 8 s slower.
        pin: EnginePin(engineId: e.info.id, model: 'sonnet', effort: 'low'),
        why: 'Auto: Claude Code\'s middle model, which finished whole jobs where the small one did not',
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
        you: () {
          final s = _settings();
          final here = s.workspaces.where((w) => w.id == s.defaultWorkspace).firstOrNull;
          return aboutYou(s.you, s.workspaces, here ?? s.workspaces.firstOrNull);
        }(),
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
      _turnEndedAt = DateTime.now();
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
          _pushes < 3 &&
          (end?.ok ?? false) &&
          gaveUp != null &&
          lines.lastOrNull == gaveUp &&
          (saysBlind(gaveUp.text) || saysUnfinished(gaveUp.text) || _unchecked(gaveUp.text));
      _stopped = false;
      _forget();
      if (again) {
        _pushes++;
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

  /// What to allow so Hands can use other apps, as this desktop says it.
  static String get allowUse => Platform.isLinux
      ? 'Turn on assistive technologies, so Helmy can use other apps (in GNOME: Settings, '
            'Accessibility; or run gsettings set org.gnome.desktop.interface '
            'toolkit-accessibility true), then open the apps again.'
      : 'Allow Accessibility for Helmy, so it can use other apps.';

  /// What to allow so Hands can see the screen.
  static String get allowPictures => Platform.isLinux
      ? 'Allow Helmy to take screenshots, so it can see pictures of the screen (your desktop '
            'asks, or Settings, Apps, Helmy).'
      : 'Allow Screen Recording for Helmy, so it can see pictures of the screen.';

  void _trouble(String text, String? code) {
    log?.add('trouble', {'text': text, 'code': code});
    lines.add(HandsLine(.trouble, text, code: code));
    notifyListeners();
  }

  /// The bar moves off what is about to be used: its own bar sat over
  /// Gmail's search box, and three clicks on it were refused as Helmy's own
  /// window (2026-12-16).
  Future<void> _outOfTheWay(Box box) async {
    final bar = await _screen.barBox();
    if (bar == null) return;
    final x = box.x + box.w / 2, y = box.y + box.h / 2;
    const m = 8.0;
    if (x < bar.x - m || x > bar.x + bar.w + m || y < bar.y - m || y > bar.y + bar.h + m) return;
    final screen = await _screen.screenSize();
    final to = x < (screen?.width ?? 1440) / 2 ? 'right' : 'left';
    log?.add('aside', {'text': 'The bar moved $to, off what is used'});
    await _screen.aside(to);
    // It slides there.
    await Future<void>.delayed(const Duration(milliseconds: 260));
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
      // Kept short: only what was said lately is needed, for a new thread.
      if (_talk.length > 40) _talk.removeRange(0, _talk.length - 20);
      _learnedTo = _talk.length;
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
    // Only a greeting, or his name: he answers it himself, at once, with no turn spent.
    if (whole == null && !busy) {
      if (greetingBack(said) case final back?) {
        log?.add('you', {'text': said, 'spoken': spoken, 'greeting': true});
        lines
          ..add(HandsLine(.you, said))
          ..add(HandsLine(.agent, back));
        return notifyListeners();
      }
    }
    log?.add('you', {'text': said, 'spoken': spoken, 'goes on': whole != null});
    final last = _talk.lastIndexWhere((l) => l.startsWith('Person: '));
    if (whole != null && last >= _learnedTo) {
      _talk[last] = 'Person: $whole';
    } else {
      _talk.add('Person: $said');
    }
    // Their line, under what he said he would do, if he said it.
    final ack = lines.lastOrNull?.ack ?? false;
    final open = ack ? lines.elementAtOrNull(lines.length - 2) : lines.lastOrNull;
    if (whole != null && open?.who == HandsWho.you) {
      open!.text = whole;
      if (ack) {
        if (acknowledge(whole) case final a?) {
          lines.last.text = a;
        } else {
          lines.removeLast();
        }
      }
    } else {
      lines.add(HandsLine(.you, said));
      // Heard: he says what he is doing at once, here, before the agent has thought.
      if (acknowledge(said) case final a?) lines.add(HandsLine(.agent, a, ack: true));
    }
    _pushes = 0;
    _checked = _scrolled = false;
    _stepsAtTell = _steps;
    if (meansDecide(whole ?? said)) _decides = true;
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
    final recap = await _freshen();
    final run = await _started();
    if (run == null || epoch != _epoch) return;
    final heard = '$recap${spoken ? '[spoken] ' : ''}';
    final mark = whole != null ? '[goes on] ' : '';
    final eyes = meansLook(whole ?? said) || ink.any((i) => !i.sent);
    if (!_inTurn) _declined = false;
    var (here, seen) = await (_look(), eyes ? _glance() : Future.value(null)).wait;
    // A window with next to nothing in its text is all picture.
    if (seen == null && !eyes && (_view?.controls.length ?? 9) < 4) seen = await _glance();
    if (epoch != _epoch) return;
    // What was set aside a moment ago goes along: "it is for you" once had
    // nothing to act on (2026-12-16).
    final aside = [
      for (final l in lines)
        if (l.who == .aside && DateTime.now().difference(l.at) < const Duration(minutes: 1)) l.text,
    ];
    final asideNote = aside.isEmpty
        ? ''
        : '(Just before, Helmy set aside as not meant for you: "${aside.join(' ')}". If this message says '
              'it was for you, act on it.)\n';
    final inkNote = _inkNote();
    final message =
        '$heard$asideNote$inkNote$mark${whole ?? said}\n\n$here${seen == null ? '' : '\n\n${seen.words}'}';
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
  int _pushes = 0;

  /// It said a whole job was done without having scrolled, and was asked to
  /// check: once for each thing it is told.
  bool _checked = false, _scrolled = false;

  /// Whether [answer] says all of something is done, unchecked: in a long
  /// list, what was below the fold was left out (2026-12-16).
  bool _unchecked(String answer) =>
      !_checked && !_scrolled && _steps - _stepsAtTell >= 3 && saysAllDone(answer);

  /// Steps done before the thing being done was told.
  int _stepsAtTell = 0;

  /// The person told it to decide for itself, in this session.
  bool _decides = false;

  /// The person was shown how to allow pictures, once while it is open.
  bool _askedToSee = false;
  final _files = <File>[];

  /// Of the window in front and a little around it, for what hangs off it;
  /// of the whole screen when [whole], or when no window is known.
  Future<({Uint8List jpeg, String words})> _shoot({bool whole = false}) async {
    // One after the other: waited for together, a refusal comes out as
    // another kind of error, and the person is never shown how to allow it
    // (2026-12-16).
    final bar = await _screen.barBox();
    const m = 60.0;
    final w = whole ? null : _view?.box;
    final p = await _screen.picture(
      box: w == null ? null : (x: w.x - m, y: w.y - m, w: w.w + 2 * m, h: w.h + 2 * m),
    );
    final of = p.of ?? (x: 0.0, y: 0.0, w: p.width, h: p.height);
    final s = _scale = (x: of.w / p.shot.width, y: of.h / p.shot.height, dx: of.x, dy: of.y);
    _shots++;
    _lastShot = (jpeg: p.shot.jpeg, at: DateTime.now(), steps: _steps);
    final inside =
        bar != null &&
        bar.x >= of.x &&
        bar.y >= of.y &&
        bar.x + bar.w <= of.x + of.w &&
        bar.y + bar.h <= of.y + of.h;
    return (
      jpeg: p.shot.jpeg,
      words:
          'The picture is ${p.of == null ? 'the whole screen' : 'the window in front and a little around it (look with whole true for all the screen)'}, '
          '${p.shot.width} by ${p.shot.height}: give x and y in it.'
          '${!inside ? '' : ' Your own bar, left out of it, is at x ${((bar.x - of.x) / s.x).round()}, '
                    'y ${((bar.y - of.y) / s.y).round()}, ${(bar.w / s.x).round()} by ${(bar.h / s.y).round()}.'}',
    );
  }

  /// Pictures in the agent's thread, which it carries along at every turn.
  int _shots = 0;

  /// Steps done, so a picture is known to be the latest.
  int _steps = 0;
  ({Uint8List jpeg, DateTime at, int steps})? _lastShot;

  /// Whether the last picture is still how it looks: just sent, and nothing
  /// done since. The agent asked again for each one it was given, and the
  /// pictures alone took 15% of a plan in five minutes (2026-12-16).
  bool get _fresh {
    final l = _lastShot;
    return l != null &&
        l.steps == _steps &&
        DateTime.now().difference(l.at) < const Duration(seconds: 20);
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
    _trouble(allowPictures, 'record');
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
    final asks = saysBlind(gaveUp.text);
    final check = !asks && !saysUnfinished(gaveUp.text) && _unchecked(gaveUp.text);
    _checked = true;
    // Only a question about what is there needs eyes; going on needs none.
    final seen = asks && !_decides ? await _glance() : null;
    if (epoch != _epoch || run == null || _inTurn) return;
    lines.remove(gaveUp);
    _saidItem = null;
    _inTurn = true;
    const from = 'This is from Helmy, not the person. They did not see that answer. ';
    final message = check
        ? '${from}Before saying all of it is done, check: scroll to the end of what you worked '
              'through, and do whatever was left. Then answer in one line, with the true count.'
        : !asks
        ? '${from}Do what you said you would, now, and the rest of the job after it, without stopping '
              'to report. Answer once, in one line, when it is all done.'
        : _decides
        ? '${from}They told you to make the decisions yourself. Choose what a sensible person would, '
              'do it, and the rest of the job, and say in one line at the end what you chose.'
        : '${from}You stopped before trying all you could. Work out what they meant, find what you '
              'need on the screen, decide what a sensible person would, do it, and answer again as if '
              'for the first time. If it is already done, only say so. Ask again in one line only if '
              'it cannot be found, or getting it wrong would send, pay or delete the wrong thing.'
              '${seen == null ? '' : '\n\n${seen.words}'}';
    log?.add('sent', {'text': message, 'answer held back': true}, seen?.jpeg);
    run.send(message, attachments: [?seen?.file]);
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

  /// How long with nothing asked before the next job gets a new thread.
  final Duration freshAfter;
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

  /// Whether it hears only while the talk key is held: as set, where a held key can be heard.
  bool get _holdToTalk => _settings().handsHoldToTalk && _screen.talkKey != null;

  /// The talk key is held now; [_letGo]: when it was let go, till what was said ends.
  bool _keyHeld = false;
  DateTime? _letGo;

  /// Whether what is heard now counts: always, unless it waits for the talk key.
  bool get _mayHear =>
      !_holdToTalk ||
      _keyHeld ||
      (_letGo != null && DateTime.now().difference(_letGo!) < const Duration(seconds: 3));

  /// What the bar says while it listens and nothing has been said.
  String get listeningLine => _holdToTalk ? 'Hold ${_screen.talkKey} and talk.' : "I'm listening.";

  void _onTalk(bool on) {
    if (!isOpen || !_holdToTalk || on == _keyHeld) return;
    _keyHeld = on;
    log?.add('talk', {'text': on ? 'Held' : 'Let go'});
    if (on) {
      _letGo = null;
      if (!listening) unawaited(listen(on: true));
      return;
    }
    _letGo = DateTime.now();
    unawaited(_screen.settle());
    // Words come about a second after the voice: the last of them end then.
    Timer(const Duration(milliseconds: 900), () {
      if (!_keyHeld && _letGo != null && hearing.isNotEmpty) unawaited(_screen.settle());
    });
  }

  void _began(Duration soon) {
    if (_talking || _whole.isEmpty) return;
    _goesOn = DateTime.now().difference(_endedAt) < soon;
  }

  /// The person's voice is coming in now: their orb moves with it.
  bool get speaking => _voice;

  void _onVoice(bool on) {
    if (!listening || (on && !_mayHear)) return;
    if (on) _began(const Duration(milliseconds: 1200));
    if (_voice != on) notifyListeners();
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
    if (!_mayHear) {
      // Not while the talk key is up: words in the room are not for Hands.
      if (hearing.isNotEmpty || _voice) {
        hearing = '';
        _voice = false;
        notifyListeners();
      }
      return;
    }
    if (heard.last && !_keyHeld) _letGo = null;
    final h = (text: withHelmy(heard.text), last: heard.last);
    final v = h.last ? _screen.lastVoice : null;
    if (h.last) {
      log?.add('heard', {
        'text': h.text,
        if (h.text != heard.text) 'recognized as': heard.text,
        if (v?.score case final s?) 'voice': double.parse(s.toStringAsFixed(2)),
      });
    }
    // Someone else, or a voice from a speaker: not the person's to act on. Stop is anyone's.
    // Held, the talk key says whose it is.
    if (h.last && !_holdToTalk && !_theirs(v) && !meansStop(h.text)) {
      hearing = '';
      _voice = false;
      if (h.text.contains(RegExp(r'[\p{L}\p{N}]', unicode: true))) {
        _aside(h.text, 'Not your voice', voiceId: v?.id);
        _decline(h.text);
      }
      return notifyListeners();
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
    unawaited(_ifForHands(h.text, whole: whole, voiceId: v?.id));
  }

  /// At or above, the voice is the person's (VoicePrint.sameAt).
  static const sameVoice = .3;

  /// Under this much speech a low score is not sure: the person's own short sentences often
  /// score low, while no other voice measured scored high (VoicePrint.check, 2026-12-16).
  static const sureAfter = 1.5;

  /// How long the last voice that was told apart counts for the next, unsure, one.
  static const sameSpeakerFor = Duration(seconds: 15);

  /// The last voice told apart for sure: whether it was the person's, and when.
  ({bool theirs, DateTime at})? _lastSpeaker;

  /// Whether the sentence just ended was the person's. A high score is theirs at any length;
  /// a low one only counts once there was enough speech to be sure. Unsure (short and low,
  /// or too short to score), it is whoever was last told apart, if that was a moment ago:
  /// a sister's "And a cat." right after her "Continue drawing." is hers (2026-12-16).
  bool _theirs(HandsVoice? v) {
    final score = v?.score;
    final now = DateTime.now();
    bool? sure;
    if (score != null && score >= sameVoice) sure = true;
    if (score != null && score < sameVoice && v!.seconds >= sureAfter) sure = false;
    if (sure != null) {
      _lastSpeaker = (theirs: sure, at: now);
      return sure;
    }
    final last = _lastSpeaker;
    if (last != null && now.difference(last.at) < sameSpeakerFor) {
      // Still that voice: it counts on.
      _lastSpeaker = (theirs: last.theirs, at: now);
      return last.theirs;
    }
    return true;
  }

  DateTime _declinedAt = DateTime(0);

  /// Another voice asking it to do something gets a polite no in its line, once in a while:
  /// said aside only, the same words looked like it simply had not heard (2026-12-16).
  void _decline(String said) {
    if (!soundsLikeARequest(said)) return;
    final now = DateTime.now();
    if (now.difference(_declinedAt) < const Duration(seconds: 20)) return;
    _declinedAt = now;
    log?.add('declined', {'text': said});
    lines.add(HandsLine(.agent, 'Sorry, I only take requests from the person I know.'));
  }

  /// Told on, unless the model on this computer is sure it was not meant for
  /// Hands. An answer to its question always is.
  Future<void> _ifForHands(String said, {String? whole, int? voiceId}) async {
    final last = lines
        .lastWhere((l) => l.who == .agent && !l.ack, orElse: () => HandsLine(.agent, ''))
        .text;
    final asked = last.trimRight().endsWith('?') || _inTurn;
    if (_settings().handsSkipsAside && !asked && whole == null && !_holdToTalk) {
      final epoch = _epoch;
      final before = lines
          .lastWhere((l) => l.who == .you || l.who == .aside, orElse: () => HandsLine(.you, ''))
          .text;
      final mine = await _forMe?.check(said, last: last, before: before);
      if (epoch != _epoch || !isOpen) return;
      if (mine == false) {
        _whole = '';
        return _aside(said, 'Not for Hands', voiceId: voiceId);
      }
    }
    await tell(said, whole: whole, spoken: true);
  }

  void _aside(String said, String why, {int? voiceId}) {
    log?.add('aside', {'text': said, 'why': why});
    lines.add(HandsLine(.aside, said, why: why, voiceId: voiceId));
    notifyListeners();
  }

  /// It was meant for Hands after all: sent, and learned from.
  Future<void> sendAside(HandsLine line) async {
    if (!lines.remove(line)) return;
    log?.add('aside sent', {'text': line.text, 'why': line.why});
    // It was their voice: what comes next, unsure, is theirs too.
    if (line.why == 'Not your voice') _lastSpeaker = (theirs: true, at: DateTime.now());
    if (line.voiceId case final id?) unawaited(_screen.voiceConfirm(id));
    await tell(line.text, spoken: true);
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
        final whole = args['whole'] == true;
        if (_fresh && !whole) {
          return says(
            '${v.text}\n\nThe last picture you were given is how it looks now: nothing was done since. '
            'Act on it.',
          );
        }
        final last = _lastShot?.jpeg;
        final p = await _shoot(whole: whole);
        if (!whole && last != null && listEquals(last, p.jpeg)) {
          return says('${v.text}\n\nThe screen looks exactly as in the last picture.');
        }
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
      _trouble(allowPictures, 'record');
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
    return (x: s.dx + x * s.x, y: s.dy + y * s.y);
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
    final sc = _scale!;
    final far = s['w'] is num && s['h'] is num
        ? (x: (s['w'] as num) * sc.x, y: (s['h'] as num) * sc.y)
        : (x: 0.0, y: 0.0);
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
            kind: const {'circle', 'box', 'arrow', 'note', 'highlight'}.contains(s['kind'])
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
        // Where nothing can be drawn over other apps (Windows, Linux), the pointer itself shows it.
        if (_screen is DesktopHandsScreen) {
          final b = marks.last.box;
          await _driver.point(b.x + b.w / 2, b.y + b.h / 2);
        }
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
    if (box != null) await _outOfTheWay(box);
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
    _steps++;
    if (what == 'scroll' ||
        (what == 'key' &&
            const {
              'end',
              'pagedown',
              'page_down',
              'space',
            }.contains('${s['key']}'.toLowerCase()))) {
      _scrolled = true;
    }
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
      } else if (l.who == HandsWho.agent &&
          !l.ack &&
          said > 0 &&
          !l.text.trimRight().endsWith('?')) {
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
      on: isOpen && (marks.isNotEmpty || aim != null || ink.isNotEmpty || tool != null),
      // Where each drawing's x is; all of the screen while the person draws.
      solid: [
        for (final m in marks) markX(m.box),
        if (tool != null) (x: 0, y: 0, w: 100000, h: 100000),
      ],
    );
  }

  // The person's own pen.

  /// What the person's marker draws now, or null when it is put down.
  HandsTool? tool;

  /// The marker's color, #RRGGBB.
  String color = handsColors.first;

  /// Picks the marker's color.
  void paintWith(String c) {
    color = c;
    notifyListeners();
  }

  /// What the person drew, in points on the screen.
  final ink = <HandsInk>[];
  Timer? _inkGoes;

  /// Takes up a tool, or puts it down (null).
  void pick(HandsTool? t) {
    tool = tool == t ? null : t;
    unawaited(_draw());
  }

  /// A stroke the person drew.
  void drew(List<({double x, double y})> points) {
    if (points.length < 2 || tool == null) return;
    if (tool == .erase) {
      // The rubber takes away what it passes over.
      ink.removeWhere((i) => _inkBox(i).inflate(12).anyOf(points));
      return unawaited(_draw());
    }
    ink.add(HandsInk(points, kind: tool!, color: color));
    log?.add('drew', {'kind': tool!.name, 'box': '${_box(ink.last)}'});
    unawaited(_draw());
  }

  /// Takes away what the person drew.
  void rubOut() {
    ink.clear();
    unawaited(_draw());
  }

  static _Area _inkBox(HandsInk i) => _Area(_box(i));

  static Box _box(HandsInk i) {
    final xs = i.points.map((p) => p.x), ys = i.points.map((p) => p.y);
    final x = xs.reduce(math.min), y = ys.reduce(math.min);
    return (x: x, y: y, w: xs.reduce(math.max) - x, h: ys.reduce(math.max) - y);
  }

  /// Where the person drew since the last message, said to the agent: its pictures leave
  /// Hands' own windows out, so it cannot see the ink itself. The ink stays a moment, then goes.
  String _inkNote() {
    final fresh = [
      for (final i in ink)
        if (!i.sent) i,
    ];
    if (fresh.isEmpty) return '';
    for (final i in fresh) {
      i.sent = true;
    }
    _inkGoes?.cancel();
    _inkGoes = Timer(const Duration(seconds: 12), rubOut);
    String where(HandsInk i) {
      final b = _box(i);
      return '${i.kind.said} x ${b.x.round()}, y ${b.y.round()}, '
          '${b.w.round()} by ${b.h.round()}';
    }

    return '(The person drew on the screen to show you what they mean, in screen points like the '
        'controls\' boxes: ${fresh.map(where).join('; ')}. "This", "these" and "here" mean what they marked.)\n';
  }

  /// Says the person's last words again.
  Future<void> again() async {
    final last = lines.lastWhere((l) => l.who == .you, orElse: () => HandsLine(.you, ''));
    if (last.text.isNotEmpty) await tell(last.text);
  }

  /// The person's last words, as they meant them: what was heard was wrong.
  Future<void> fix(String meant) async {
    final said = meant.trim();
    if (said.isEmpty) return;
    final last = lines.lastWhere((l) => l.who == .you, orElse: () => HandsLine(.you, ''));
    if (last.text == said) return;
    log?.add('fixed', {'heard': last.text, 'meant': said});
    await tell('Correction, I meant: $said');
  }

  @override
  void dispose() {
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    _pause?.cancel();
    _silence?.cancel();
    _inkGoes?.cancel();
    _fading?.cancel();
    _watching?.cancel();
    _forget();
    unawaited(_end());
    unawaited(_driver.close());
    super.dispose();
  }
}

/// A drawing's box, grown, and whether points fall in it.
extension type const _Area(Box b) {
  _Area inflate(double by) => _Area((x: b.x - by, y: b.y - by, w: b.w + by * 2, h: b.h + by * 2));
  bool anyOf(List<({double x, double y})> points) =>
      points.any((p) => p.x >= b.x && p.x <= b.x + b.w && p.y >= b.y && p.y <= b.y + b.h);
}
