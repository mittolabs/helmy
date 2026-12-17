import 'dart:async';

import '../../domain/models/chat_item.dart';
import '../../domain/models/engine.dart';
import '../../domain/usage_summary.dart';
import '../../domain/models/permission_rule.dart';
import '../../domain/models/session.dart';
import '../../utils/result.dart';
import '../services/engines/agent_engine.dart';
import '../services/engines/decider.dart';
import '../../domain/folder_move.dart';
import '../../domain/goal.dart';
import '../../domain/next_part.dart';
import '../../domain/routing.dart';
import '../services/engines/explainer.dart';
import '../services/engines/activity_summarizer.dart';
import '../../domain/activity_words.dart';
import '../services/shell_service.dart';
import '../../domain/problem.dart';
import '../../domain/model_names.dart';
import '../../utils/format.dart';
import '../services/engines/engine_registry.dart';
import '../services/engines/ollama/ollama_chat_engine.dart';
import '../services/engines/engine_router.dart';
import '../services/engines/handoff.dart';
import '../services/engines/needs.dart';
import '../../domain/models/work.dart';
import '../services/engines/usage_meter.dart';
import '../services/snapshots.dart';
import '../services/worktrees.dart';
import '../services/turn_log.dart';
import '../services/storage_service.dart';
import 'conversation_repository.dart';
import 'session_repository.dart';
import '../../utils/platform.dart';
import '../services/approvals.dart';
import '../services/learner.dart';
import 'lesson_repository.dart';
import '../services/skill_store.dart';
import '../services/git_identity.dart';
import '../../domain/models/workspaces.dart';

/// A message on its way: which engine has it, where its output starts, and
/// which engines already failed it.
class _Turn {
  new(this.text, this.start, {this.attachments = const [], Set<Capability> needs = const {}})
    : needs = {...needsOf(text), ...needs} {
    kind = kindOf(text, this.needs);
  }

  /// What kind of work it is, for the connection best at that.
  late final WorkKind? kind;
  final String text;
  final List<String> attachments;

  /// What it needs that only some engines have; a turn that needs something is
  /// a detour, and the session goes back to its own engine afterwards.
  final Set<Capability> needs;
  final int start;
  final startedAt = DateTime.now();

  /// When its route was decided, and when its first word or step came:
  /// the waits before an answer starts, kept in the turn log.
  DateTime? routedAt;
  DateTime? firstAt;
  final Set<String> tried = {};
  String? engineId;

  /// Its connection's usage as last read when it started there: what the
  /// answer used of the 5-hour window is the difference to the next reading.
  Usage? usageBefore;

  /// Begun by the agent itself, not by a message: it is never sent elsewhere.
  bool unasked = false;

  /// Started again on a fresh session after its connection's was gone: once.
  bool freshSession = false;

  /// Whether the model on this Mac has been asked about it yet.
  bool decided = false;

  /// The last failure on the way, and where: when no connection is left to
  /// try, this is the cause the user is told, not a vague "try later".
  String? lastError;

  /// Another connection took over because one reached its usage limit:
  /// said once the answer is in, so a change in voice has its reason.
  bool limitSwitched = false;
  String? lastEngine;

  /// In a held chat, the line that says it carried on elsewhere (or came
  /// back), naming both: said once the answer is in, in place of the line
  /// above.
  String? said;

  /// Why the connection answering was chosen, for the answer's label.
  String? why;
}

/// Routes every message to an engine and hands the conversation across when the
/// engine changes. Knows nothing about any one engine's protocol.
class ConversationRepositoryEngines extends ConversationRepository {
  new({
    required this._engines,
    required this._router,
    required this._meter,
    required this._storage,
    required this._sessions,
    bool Function(String engineId)? enabled,
    List<PermissionRule> Function()? rules,
    this._snapshots,
    this._decider,
    this._worktrees,
    this._log,
    this._lessons,
    bool Function(String repo)? ownCopies,
    bool Function()? sandbox,
    this._workspaces,
    GitIdentity? git,
    this.holdMargin = const Duration(seconds: 30),
  }) : _git = git ?? GitIdentity(),
       _ownCopies = ownCopies ?? ((_) => false),
       _sandbox = sandbox ?? (() => false),
       _enabled = enabled ?? ((_) => true),
       _rules = rules ?? (() => const []);

  /// Takes the folder's state before each message, when it is a git repository.
  final Snapshots? _snapshots;

  /// What each turn cost, measured (decision `0014`).
  final TurnLog? _log;

  /// What Helmy has learned working with the person, across projects.
  final LessonRepository? _lessons;
  late final _learner = Learner(_engines, _router, _enabled);

  /// When each chat was last read for lessons, and how far.
  final _learnedAt = <String, DateTime>{};
  final _learnedTo = <String, int>{};

  /// Reads what is new in [sessionId]'s conversation for lessons, at most
  /// every ten minutes; keeps what it finds and says so in the chat, with
  /// Undo (decided 2026-11-09: learn, and say so).
  Future<void> _learn(String sessionId) async {
    final lessons = _lessons;
    final session = _sessions.byId(sessionId);
    if (lessons == null || session == null || session.sideOf != null) return;
    final last = _learnedAt[sessionId];
    if (last != null && DateTime.now().difference(last) < const Duration(minutes: 10)) return;
    final c = of(sessionId);
    final from = _learnedTo[sessionId] ?? 0;
    final fresh = c.items.skip(from).toList();
    // What the person said, what came back, and what went wrong or was refused.
    final lines = <String>[
      for (final i in fresh)
        switch (i) {
          UserMessage(:final text, :final from) when !(from ?? '').startsWith('app:') =>
            'Person: ${text.trim()}',
          AssistantText(:final text) when text.trim().isNotEmpty =>
            'Assistant: ${text.trim().length > 600 ? '${text.trim().substring(0, 600)}…' : text.trim()}',
          PermissionPrompt(decision: .denied, :final toolName, :final input) =>
            'The person refused: $toolName ${input['command'] ?? input['file_path'] ?? ''}',
          TurnSummary(ok: false, :final error) => 'It failed: ${error ?? ''}',
          _ => '',
        },
    ].where((l) => l.isNotEmpty).toList();
    if (!lines.any((l) => l.startsWith('Person: '))) return;
    _learnedAt[sessionId] = DateTime.now();
    _learnedTo[sessionId] = c.items.length;
    final project = session.repo ?? session.cwd;
    final found = await _learner.learn(lines.join('\n'), known: lessons.forProject(project));
    for (final f in found) {
      final lesson = Lesson(
        id: '${DateTime.now().microsecondsSinceEpoch}-${found.indexOf(f)}',
        text: f.text,
        scope: f.everywhere ? everywhere : project,
        kind: f.kind,
        learnedAt: DateTime.now(),
        chatId: session.chatId,
        sessionId: sessionId,
      );
      await lessons.add(lesson);
      c.items.add(Learned(lesson.id, lesson.text));
    }
    if (found.isNotEmpty) {
      await _persist(sessionId);
      notifyListeners();
    }
  }

  @override
  Future<void> forgetLesson(String sessionId, Learned item) async {
    item.undone = true;
    await _lessons?.remove(item.lessonId);
    await _persist(sessionId);
    notifyListeners();
  }

  /// How long after a limit resets a held message goes: a reset is not
  /// always to the second.
  final Duration holdMargin;

  /// Messages held while every connection is at its limit, by session.
  final _held = <String, Timer>{};

  /// Runs `!command` in the user's shell.
  final ShellService _shellService = const ShellService();

  /// Explains a step's command in plain words.
  late final _explainer = CommandExplainer(_engines, _router, _enabled);
  late final _activity = ActivitySummarizer(_engines, _router, _meter, _enabled);

  @override
  Future<ActivitySummary?> describeActivities(
    String sessionId,
    List<ToolCall> calls, {
    String context = '',
  }) async {
    final summary = await _activity.describe(calls, context: context);
    if (summary == null || _disposed) return null;
    final items = of(sessionId).items;
    if (!calls.every(items.contains)) return null;
    for (final call in calls) {
      call.activityLabel = summary.steps[call.id];
      call.activityResultHash = call.result.hashCode;
    }
    calls.last
      ..activitySummary = summary.title
      ..activityIds = [for (final call in calls) call.id];
    await _persist(sessionId);
    return summary;
  }

  /// Gives a session its own working copy of a repository, where the
  /// project asks for that ([_ownCopies]).
  final Worktrees? _worktrees;
  final bool Function(String repo) _ownCopies;

  /// Whether commands run in the connections' own sandboxes (Settings).
  final bool Function() _sandbox;

  /// The person and their workspaces, read on every message (workspaces.dart);
  /// null or none set: every account is for everything, as before.
  final WorkspaceSetup Function()? _workspaces;
  final GitIdentity _git;

  /// The workspace [session] is in: chosen for it, for its project, known by its
  /// project's git email or owner, or the default. Null when there are none.
  @override
  Future<Workspace?> workspaceFor(Session session) async {
    final setup = _workspaces?.call();
    if (setup == null || setup.all.isEmpty) return null;
    final folder = session.repo ?? session.cwd;
    final git = await _git.of(folder);
    return workspaceOf(
      workspaces: setup.all,
      defaultId: setup.defaultId,
      chosenForChat: session.workspace,
      chosenForProject: setup.project(folder),
      folder: folder,
      email: git.email,
      owner: git.owner,
    );
  }

  /// [candidates] narrowed to what [session]'s workspace may use, in the person's
  /// order: the chat's own account while it has room, else the first of the
  /// workspace's with room that can do what the message needs; its borrowed
  /// workspaces' when none of its own has room; its own, out or not, when nothing
  /// it may use has room (the message then waits for a reset). Unchanged with no
  /// workspaces.
  Future<({List<EngineInfo> pool, Workspace? ws})> _forWorkspace(
    Session session,
    List<EngineInfo> candidates,
    Set<Capability> needs,
  ) async {
    final ws = await workspaceFor(session);
    if (ws == null) return (pool: candidates, ws: null);
    final setup = _workspaces!();
    final online = [
      for (final e in candidates)
        if (!e.localOnly) e.id,
    ];
    bool room(String id) => !_meter.isDown(id) && !_meter.nearlyOut(id);
    final ids = accountsFor(ws, setup.all, online, room);
    EngineInfo? info(String id) => candidates.where((e) => e.id == id).firstOrNull;
    if (ids.isEmpty) {
      final own = ws.accounts.isEmpty ? online : ws.accounts;
      final pool = [for (final id in own) ?info(id)];
      return (pool: pool.isEmpty ? candidates : pool, ws: ws);
    }
    final current = session.lastEngineId;
    if (current != null && ids.contains(current)) {
      return (pool: [for (final id in ids) ?info(id)], ws: ws);
    }
    final able = [
      for (final id in ids)
        if (info(id) case final e? when eligible([e], needs).isNotEmpty) e,
    ];
    return (pool: [able.isNotEmpty ? able.first : info(ids.first)!], ws: ws);
  }

  /// The model on this Mac, asked what a message needs before it is routed.
  final Decider? _decider;

  /// Rules that answer an approval without asking, from settings.
  final List<PermissionRule> Function() _rules;

  /// Engines the user turned off in settings are never chosen.
  final bool Function(String engineId) _enabled;

  /// The connection and model [session] is held to; null on Auto.
  EnginePin? _pinOf(Session session) => session.pin;

  /// How each run was started (its pin), to start it afresh when that changes.
  final Map<String, EnginePin?> _launchedWith = {};

  /// The model Helmy chose when it carried a chat over to a connection, by
  /// `sessionId/engineId`: the same class as the one it left, kept for as
  /// long as the chat stays there.
  final Map<String, EnginePin> _carry = {};

  /// Held chats carried on elsewhere while their own connection has no room,
  /// by session: where to. Gone once the chat is back.
  final Map<String, String> _away = {};

  /// Sessions whose next message, sent from a limit's "Continue", may go to
  /// any connection with room (the model on this Mac included), held or not.
  final Set<String> _anywhereOnce = {};

  final EngineRegistry _engines;

  /// Helmy's own skills: in every /command list, and any connection can
  /// run one (SkillStore). Set once they are loaded.
  SkillStore? skills;
  final EngineRouter _router;
  final UsageMeter _meter;
  final StorageService _storage;
  final SessionRepository _sessions;

  final Map<String, Conversation> _conversations = {};

  /// Keyed `sessionId/engineId`.
  final Map<String, EngineRun> _runs = {};

  /// The versions an edited message is to hold, until `send` adds it.
  final Map<String, Branches> _branching = {};
  final Map<String, StreamSubscription<bool>> _subscriptions = {};
  final Map<String, _Turn> _turns = {};

  static String _key(String sessionId, String engineId) => '$sessionId/$engineId';

  @override
  Conversation of(String sessionId) => _conversations.putIfAbsent(sessionId, Conversation.new);

  @override
  bool get anyBusy => _conversations.values.any((c) => c.busy);

  @override
  Future<void> load(String sessionId) async {
    final c = of(sessionId);
    if (c.loaded) return;
    c.loaded = true;
    final raw = await _storage.read('transcripts/$sessionId.json');
    c.items.insertAll(
      0,
      ((raw as List?) ?? const []).whereType<Map>().map(
        (j) => ChatItem.fromJson(j.cast<String, Object?>()),
      ),
    );
    // A message held for room when Helmy last closed was never sent: said,
    // rather than leaving "goes by itself" standing.
    if (c.items.lastOrNull case Notice(fix: final fix) when fix == Fix.wait.link) {
      c.items.add(
        Notice(
          'Helmy closed while this message waited for room, so it was not sent.',
          fix: Fix.retry.link,
        ),
      );
    }
    // Read for a row in the list, it may arrive after the app has closed.
    if (!_disposed) notifyListeners();
  }

  @override
  Future<String> searchText(String sessionId) async {
    final c = _conversations[sessionId];
    final items = c != null && c.loaded
        ? c.items
        : [
            for (final j
                in ((await _storage.read('transcripts/$sessionId.json') as List?) ?? const [])
                    .whereType<Map>())
              ChatItem.fromJson(j.cast<String, Object?>()),
          ];
    return [
      for (final i in items)
        if (i is UserMessage) i.text else if (i is AssistantText) i.text,
    ].join(' ');
  }

  @override
  Future<Result<void>> send(
    Session session,
    String text, {
    List<String> attachments = const [],
    Set<Capability> needs = const {},
    String? from,
  }) async {
    final c = of(session.id);
    // The person's own word: parts and goal turns started by themselves count
    // again from none.
    if (from == null) {
      _parts.remove(session.id);
      _goalTurns.remove(session.id);
      _wrappedUp.remove(session.id);
    }
    // Written while the agent works: it waits, and goes when the turn ends.
    if (c.busy) {
      c.queue.add((text: text, attachments: attachments, needs: needs, from: from));
      notifyListeners();
      return const .ok(null);
    }
    // Back to a large conversation gone cold: compacted first, the message
    // waiting for it.
    if (from == null && coldAndLarge(session, DateTime.now())) {
      if (await compact(session) case Ok()) {
        c.queue.add((text: text, attachments: attachments, needs: needs, from: from));
        notifyListeners();
        return const .ok(null);
      }
    }
    // Busy from here, before anything is awaited: a message sent meanwhile waits.
    c.busy = true;
    notifyListeners();
    // What was said before, first: a chat sent to from elsewhere (a phone,
    // a schedule) before it was opened here would otherwise begin again,
    // and its saved conversation, read later, would come in twice.
    await load(session.id);
    // A session's first message, in a repository that gives each session its
    // own copy: the copy is made now, on a branch named from the message.
    String? copied;
    if (c.items.whereType<UserMessage>().isEmpty && !session.ownCopy && _worktrees != null) {
      final repo = await _worktrees.repoOf(session.cwd);
      if (repo != null && (session.newCopy ?? _ownCopies(repo))) {
        final made = await _worktrees.create(repo, text);
        if (made.path != null) {
          session = session.copyWith(cwd: made.path, repo: repo, branch: made.branch);
          await _sessions.save(session);
          copied =
              'Working on my own branch, ${made.branch}, in a copy of ${folderName(repo)}: '
              'other threads here are not disturbed.';
        } else {
          copied = "I couldn't make a separate copy, so I'm working in the folder itself.";
        }
      }
    }
    // The folder as it is before this message, and before the session's first.
    final checkpoint = await _snapshots?.take(session.cwd);
    if (checkpoint != null && session.baseline == null) {
      session = session.copyWith(baseline: checkpoint);
      await _sessions.save(session);
    }
    // A !command runs in the shell only when the person typed it, never when
    // another thread's agent sent it.
    if (from == null && text.startsWith('!') && text.trim().length > 1) {
      return _shell(session, text.substring(1).trim(), checkpoint);
    }
    c.items.add(
      UserMessage(text, attachments: attachments)
        ..from = from
        ..sentAt = DateTime.now()
        ..checkpoint = checkpoint
        ..branches = _branching.remove(session.id),
    );
    if (copied != null) c.items.add(Notice(copied));
    c.busy = true;
    notifyListeners();

    var updated = session.copyWith(updatedAt: DateTime.now());
    if (session.untitled) {
      final line = text.trim().split('\n').first;
      updated = updated.copyWith(title: line.length > 60 ? '${line.substring(0, 57)}...' : line);
    }
    await _sessions.save(updated);
    final turn = _turns[session.id] = _Turn(
      text,
      c.items.length,
      attachments: attachments,
      needs: needs,
    );
    await _dispatch(session.id, turn);
    await _persist(session.id);
    return const .ok(null);
  }

  /// Asks the model on this Mac what [turn] needs, before it is routed. Online,
  /// only when that model is already in memory (routing never loads one), and
  /// only for the services it needs, added to what the word rules found.
  /// Offline, also whether a plain answer will do; unless it is sure, the
  /// message needs tools. Commands and shell lines are not asked about.
  bool? _onlyThisMac;

  @override
  bool? get onlyThisMac => _onlyThisMac;

  /// Checks whether any connection online is on and reachable, and returns
  /// true when none is: only the model on this Mac can answer. Run at launch,
  /// when connections change, and before each message is routed.
  Future<bool> checkReach() async {
    var offline = true;
    for (final e in _engines.engines) {
      if (e.info.localOnly || !_enabled(e.info.id) || _meter.isDown(e.info.id)) continue;
      if (await e.unavailableReason() == null) {
        offline = false;
        break;
      }
    }
    // Asked as the app closes, it may come back after: nothing to tell.
    if (_onlyThisMac != offline && !_disposed) {
      _onlyThisMac = offline;
      notifyListeners();
    }
    return offline;
  }

  /// Routing read ahead, by thread: the words read while the person paused,
  /// and what was decided about them. Used only when exactly those words go.
  final _prepared = <String, ({String text, Future<Decision?> decision})>{};

  @override
  void prepare(String sessionId, String text) {
    final t = text.trim();
    final s = _sessions.byId(sessionId);
    // Nothing to read, a command, or held to one connection: nothing waits.
    if (_decider == null || t.isEmpty || t.startsWith('/') || (s != null && _pinOf(s) != null)) {
      _prepared.remove(sessionId);
      return;
    }
    if (_prepared[sessionId]?.text == t) return;
    // Ahead of time only with the model already in memory: never loaded for
    // words that may not be sent.
    _prepared[sessionId] = (
      text: t,
      decision: () async {
        final offline = await checkReach();
        return _decider.decide(
          t,
          route: offline,
          onlyIfLoaded: true,
          timeout: const Duration(seconds: 2),
        );
      }(),
    );
  }

  Future<void> _decide(_Turn turn, {String? sessionId}) async {
    turn.decided = true;
    final ahead = sessionId == null ? null : _prepared.remove(sessionId);
    if (turn.text.startsWith('/') || turn.attachments.isNotEmpty) {
      turn.needs.add(Capability.tools);
      return;
    }
    final offline = await checkReach();
    final matched = ahead != null && ahead.text == turn.text.trim();
    final read = matched ? await ahead.decision : null;
    // Online it was asked just as a send asks (only with the model in
    // memory), so its answer stands, none included. Offline a send may load
    // the model, so an empty read is asked again.
    final d = matched && (read != null || !offline)
        ? read
        : await _decider?.decide(
            turn.text,
            route: offline,
            onlyIfLoaded: !offline,
            timeout: offline ? const Duration(seconds: 30) : const Duration(seconds: 2),
          );
    if (d != null) turn.needs.addAll(d.services);
    if (d == null || !d.direct) turn.needs.add(Capability.tools);
  }

  /// Sends [turn] to the engine the router picks, trying the next on failure.
  Future<void> _dispatch(String sessionId, _Turn turn) async {
    final c = of(sessionId);
    if (!turn.decided) {
      final held = _sessions.byId(sessionId);
      if (held != null && _pinOf(held) != null) {
        // Held to one connection: it goes there whatever the message needs,
        // so it waits on no model to read it first (up to 2 s).
        turn
          ..decided = true
          ..needs.add(Capability.tools);
      } else {
        await _decide(turn, sessionId: sessionId);
      }
    }
    turn.routedAt ??= DateTime.now();
    while (true) {
      final session = _sessions.byId(sessionId);
      if (session == null) return;
      final candidates = <EngineInfo>[];
      for (final e in _engines.engines) {
        final id = e.info.id;
        if (turn.tried.contains(id) || _meter.isDown(id) || !_enabled(id)) continue;
        if (await e.unavailableReason() != null) continue;
        // Connections are asked only when the message needs one.
        final needsService = turn.needs.any(
          (n) => n != Capability.imageGeneration && n != Capability.tools,
        );
        final connected = needsService ? await e.connected() : const <Capability>{};
        candidates.add(
          connected.isEmpty
              ? e.info
              : EngineInfo(
                  id: e.info.id,
                  name: e.info.name,
                  liveModeSwitch: e.info.liveModeSwitch,
                  localOnly: e.info.localOnly,
                  capabilities: {...e.info.capabilities, ...connected},
                ),
        );
      }
      // A /command goes to an engine that has it, when one does.
      final command = RegExp(r'^/([\w:.-]+)').firstMatch(turn.text)?.group(1);
      // Helmy's own skills, every connection has.
      if (command != null && !(skills?.names.contains(command) ?? false)) {
        final owners = <EngineInfo>[];
        for (final e in candidates) {
          final engine = _engines.byId(e.id)!;
          if ((await engine.commands(session.cwd)).any((c) => c.name == command)) owners.add(e);
        }
        if (owners.isNotEmpty) {
          candidates
            ..clear()
            ..addAll(owners);
        }
      }
      final ended = _lastTurnEnd[session.id];
      final pin = _pinOf(session);
      final anywhere = _anywhereOnce.remove(sessionId);
      String? id;
      // Held, but its connection is out or nearly out (or the person asked to
      // go on elsewhere): carried on with the closest model that has room.
      final out = pin != null && (_meter.isDown(pin.engineId) || anywhere);
      final gave = pin == null || !(out || _meter.nearlyOut(pin.engineId))
          ? null
          : await _giveWay(session, pin, turn, candidates, out: out, anywhere: anywhere);
      if (pin != null && gave != null) {
        id = gave.engineId;
        if (gave.model case final model?) {
          _carry[_key(sessionId, gave.engineId)] = EnginePin(engineId: gave.engineId, model: model);
        }
        if (_away[sessionId] != id) turn.said = gave.said;
        _away[sessionId] = id;
        turn.why = out
            ? 'carried on: the one you chose was at its limit'
            : 'carried on: the one you chose was nearly at its limit';
      } else if (pin != null) {
        // Held to one connection: there, or said why not.
        if (await _pinnedUnavailable(pin) case final why?) {
          c
            ..busy = false
            ..thinking = false;
          c.items.add(Notice(why, fix: Fix.chooseForMe.link));
          _turns.remove(sessionId);
          _persist(sessionId);
          notifyListeners();
          return;
        }
        id = turn.tried.contains(pin.engineId) ? null : pin.engineId;
        turn.why = 'chosen by you';
        // Back from carrying on elsewhere: said, once.
        if (id != null && _away.remove(sessionId) != null) {
          turn.said = '${_named(pin.engineId, pin.model)} has room again, so I went back to it.';
        }
      } else {
        // Nearly out or out, the chat keeps its class of model where it goes.
        final current = session.lastEngineId;
        final alike = current != null && (_meter.nearlyOut(current) || _meter.isDown(current))
            ? await _alike(session.id, current, null, candidates)
            : null;
        // Only what the chat's workspace may use, in the person's order.
        final here = await _forWorkspace(session, candidates, turn.needs);
        // A second opinion starts away from the chat's own connection, where
        // another can answer.
        final open = eligible(here.pool, turn.needs);
        final apart = [
          for (final e in open)
            if (e.id != session.avoid) e,
        ];
        id = _router.choose(
          candidates: apart.isEmpty ? open : apart,
          current: current == session.avoid ? null : current,
          needs: turn.needs,
          kind: turn.kind,
          // Its connection still holds it in cache: within minutes of its last turn.
          warm: ended != null && DateTime.now().difference(ended) < cacheLife,
          alike: alike?.keys.toSet(),
        );
        turn.why = here.ws == null || _router.why == null
            ? _router.why
            : '${_router.why}, for ${here.ws!.name}';
        // Off an account that ran out: said in the chat, once, where it went.
        if (here.ws != null &&
            id != null &&
            current != null &&
            id != current &&
            (_meter.isDown(current) || _meter.nearlyOut(current))) {
          final until = _meter.downUntil(current);
          final reported = until != null && _meter.usageOf(current)?.resetsAt == until;
          turn.said =
              '${_named(current, null)} ${reported ? 'is out until ${clockAt(until, null)}' : 'is at its usage limit'}, so I carried on with ${_named(id, null)}.';
        }
        final carried = id == null || id == current ? null : alike?[id];
        if (id != null && carried != null) {
          _carry[_key(sessionId, id)] = EnginePin(engineId: id, model: carried);
        }
      }
      if (id == null) {
        if (await _hold(sessionId, turn)) return;
        c
          ..busy = false
          ..thinking = false;
        if (turn.lastError != null) {
          // Every connection was tried: the last real cause, with its fix.
          c.items.add(
            TurnSummary(ok: false, error: turn.lastError)
              ..engineId = turn.lastEngine
              ..endedAt = DateTime.now(),
          );
        } else if (_engines.engines.isEmpty || turn.tried.isEmpty) {
          c.items.add(
            Notice(
              "I can't answer yet: nothing is set up for me to work with.",
              fix: Fix.setup.link,
            ),
          );
        } else {
          c.items.add(
            Notice(
              'Every connection I can use is busy or at its limit for this message.',
              fix: Fix.retry.link,
            ),
          );
        }
        _turns.remove(sessionId);
        notifyListeners();
        return;
      }
      turn
        ..engineId = id
        ..usageBefore = _meter.usageOf(id)
        ..tried.add(id);
      final run = await _runFor(session, id);
      if (run == null) {
        // It would not start: tried for this message, and not taken for
        // being out of room, which only a usage limit says.
        final why =
            "It couldn't start: ${_startErrors.remove(_key(session.id, id)) ?? 'no reason given'}";
        turn
          ..lastError = why
          ..lastEngine = id;
        _logFailure(session, id, why);
        continue;
      }
      final thread = session.threads[id] ?? const EngineThread();
      // Everything since this engine last took part, up to the new message.
      final from = thread.seen.clamp(0, turn.start - 1);
      final missed = c.items.sublist(from, turn.start - 1);
      run.send(
        '${handoff(missed, summary: session.summary)}'
        '${SkillStore.asked(turn.text, skills?.names ?? const {})}',
        attachments: turn.attachments,
      );
      return;
    }
  }

  /// When every connection that could answer is at its usage limit, the
  /// message waits rather than failing: the thread stays busy (what is sent
  /// after it waits its turn), and it goes by itself when the first limit
  /// lifts. The time said is the reset a connection reported, or, when none
  /// said, when Helmy tries again. False when something else stood in the way.
  Future<bool> _hold(String sessionId, _Turn turn) async {
    if (turn.unasked) return false;
    final limited = <(String, DateTime)>[];
    var usable = 0;
    for (final e in _engines.engines) {
      final id = e.info.id;
      if (!_enabled(id) || await e.unavailableReason() != null) continue;
      usable++;
      if (_meter.downUntil(id) case final until?) limited.add((id, until));
    }
    if (usable == 0 || limited.length < usable) return false;
    limited.sort((a, b) => a.$2.compareTo(b.$2));
    final (first, until) = limited.first;
    final reported = _meter.usageOf(first)?.resetsAt == until;
    final c = of(sessionId)
      ..busy = true
      ..thinking = false
      ..heldUntil = until;
    c.items.add(
      Notice(
        reported
            ? 'Every connection I can use is at its usage limit. This message waits here and '
                  'goes by itself ${atTime(until, null)}, when the first one has room again.'
            : "Every connection I can use is at its usage limit, and none said when it frees "
                  'up. This message waits here; I try it again ${atTime(until, null)}.',
        fix: Fix.wait.link,
      ),
    );
    _persist(sessionId);
    _held[sessionId]?.cancel();
    _held[sessionId] = Timer(until.difference(DateTime.now()) + holdMargin, () {
      _held.remove(sessionId);
      if (_disposed || c.heldUntil == null) return;
      c.heldUntil = null;
      turn
        ..tried.clear()
        ..lastError = null;
      notifyListeners();
      unawaited(_dispatch(sessionId, turn));
    });
    notifyListeners();
    return true;
  }

  /// Lets go of a held message: it stays in the conversation, unsent.
  bool _release(String sessionId) {
    final timer = _held.remove(sessionId);
    if (timer == null) return false;
    timer.cancel();
    final c = of(sessionId)
      ..heldUntil = null
      ..busy = false;
    c.items.add(Notice('Not sent: you stopped it while it waited for room.'));
    _turns.remove(sessionId);
    _persist(sessionId);
    notifyListeners();
    _next(sessionId);
    return true;
  }

  /// The connection a limit stopped [sessionId] at: the failed turn's, when
  /// the chat ends on one, else the one it is held to, else the one it was on.
  String? _stoppedAt(String sessionId) {
    final session = _sessions.byId(sessionId);
    final last = of(sessionId).items.lastOrNull;
    final failed = last is TurnSummary && !last.ok ? last.engineId : null;
    return failed ?? (session == null ? null : _pinOf(session)?.engineId) ?? session?.lastEngineId;
  }

  @override
  Future<LimitWay?> limitWay(String sessionId) async {
    final session = _sessions.byId(sessionId);
    if (session == null) return null;
    final stopped = _stoppedAt(sessionId);
    final now = DateTime.now();
    // Its reset only when it reported one: a guess is not a time to wait for.
    final reset = stopped == null ? null : _meter.usageOf(stopped)?.resetsAt;
    final waitUntil = reset != null && reset.isAfter(now) ? reset : null;
    final online = <EngineInfo>[], local = <EngineInfo>[];
    DateTime? firstFree;
    for (final e in _engines.engines) {
      final id = e.info.id;
      if (id == stopped || !_enabled(id) || await e.unavailableReason() != null) continue;
      if (_meter.downUntil(id) case final until?) {
        if (_meter.usageOf(id)?.resetsAt == until &&
            (firstFree == null || until.isBefore(firstFree))) {
          firstFree = until;
        }
        continue;
      }
      (e.info.localOnly ? local : online).add(e.info);
    }
    if (stopped != null && waitUntil != null) {
      if (firstFree == null || waitUntil.isBefore(firstFree)) firstFree = waitUntil;
    }
    final pin = _pinOf(session);
    String? carryOnWith;
    if (pin != null && online.isNotEmpty) {
      final turn = _Turn(_lastAsked(sessionId) ?? '', of(sessionId).items.length);
      final gave = await _giveWay(session, pin, turn, online, out: true);
      if (gave != null) carryOnWith = _named(gave.engineId, gave.model, modelName: gave.name);
    }
    return LimitWay(
      waitUntil: waitUntil,
      elsewhere: online.isNotEmpty,
      onThisMac: online.isEmpty && local.isNotEmpty,
      carryOnWith: carryOnWith,
      firstFree: online.isEmpty && local.isEmpty ? firstFree : null,
    );
  }

  String? _lastAsked(String sessionId) =>
      of(sessionId).items.reversed.whereType<UserMessage>().firstOrNull?.text;

  @override
  Future<Result<void>> continueElsewhere(Session session, int index, String text) async {
    // The one that stopped is out of room until it resets, whatever the
    // turn managed first.
    if (_stoppedAt(session.id) case final stopped? when !_meter.isDown(stopped)) {
      _meter.markDown(stopped);
    }
    _anywhereOnce.add(session.id);
    final sent = await rewind(session, index, text);
    if (sent is Error) _anywhereOnce.remove(session.id);
    return sent;
  }

  @override
  Future<Result<void>> retryAt(Session session, int index, String text, DateTime until) async {
    final c = of(session.id);
    if (c.busy) return .error(Exception('Still working on the last message.'));
    c
      ..busy = true
      ..thinking = false
      ..heldUntil = until;
    c.items.add(
      Notice(
        'This message goes again by itself ${atTime(until, null)}, when there is room.',
        fix: Fix.wait.link,
      ),
    );
    await _persist(session.id);
    _held[session.id]?.cancel();
    _held[session.id] = Timer(until.difference(DateTime.now()) + holdMargin, () {
      _held.remove(session.id);
      if (_disposed || c.heldUntil == null) return;
      c
        ..heldUntil = null
        ..busy = false;
      final s = _sessions.byId(session.id);
      if (s != null) unawaited(rewind(s, index, text));
    });
    notifyListeners();
    return const .ok(null);
  }

  /// Why the connection [pin] holds a chat to cannot answer now, in words
  /// that name it (the person chose it); null when it can.
  Future<String?> _pinnedUnavailable(EnginePin pin) async {
    final engine = _engines.byId(pin.engineId);
    final name =
        '${engine?.info.name ?? 'The connection'}${pin.model == null ? '' : ' (${pin.model})'}';
    final String? why;
    if (engine == null) {
      why = 'is no longer set up';
    } else if (!_enabled(pin.engineId)) {
      why = 'is turned off in Settings';
    } else if (await engine.unavailableReason() case final reason?) {
      why = "can't start: $reason";
    } else if (_meter.downUntil(pin.engineId) case final until?) {
      why = 'is at its usage limit until ${atTime(until, null)}';
    } else {
      why = null;
    }
    return why == null
        ? null
        : 'This chat is held to $name, which $why. Let Helmy choose, or pick another '
              'connection for this chat.';
  }

  /// A connection and model by name, as a held chat may say them:
  /// "Codex (GPT-6-Astra)".
  String _named(String engineId, String? model, {String? modelName}) {
    final name = _engines.byId(engineId)?.info.name ?? 'The connection';
    final label = modelName ?? (model == null ? null : modelLabel(model));
    return label == null ? name : '$name ($label)';
  }

  /// The model that last answered in [sessionId] on [engineId], as it said.
  String? _lastModel(String sessionId, String engineId) {
    for (final i in of(sessionId).items.reversed) {
      if (i is TurnSummary && i.engineId == engineId && i.model != null) return i.model;
    }
    return null;
  }

  /// The candidates other than [from] that can answer with a model of the
  /// class the chat was on there ([model], or the one it last answered with),
  /// each with that model: the same model on another account of the same
  /// connection, the closest of its class elsewhere. Null when the class is
  /// not known. The model on this Mac is never one of them.
  Future<Map<String, String?>?> _alike(
    String sessionId,
    String from,
    String? model,
    List<EngineInfo> candidates,
  ) async {
    final was = model ?? _lastModel(sessionId, from);
    if (was == null || (classOf(was) == null && candidates.every((e) => !_kin(e.id, from)))) {
      return null;
    }
    final alike = <String, String?>{};
    for (final e in candidates) {
      if (e.id == from || e.localOnly) continue;
      final offered = await _engines.byId(e.id)?.models() ?? const <ModelChoice>[];
      final m = closestModel(was, offered);
      if (m != null) {
        alike[e.id] = m.id;
      } else if (_kin(e.id, from) && offered.isEmpty) {
        // Another account of the same connection, offering no choice: its
        // default is the same as the one left.
        alike[e.id] = model;
      }
    }
    return alike;
  }

  static bool _kin(String a, String b) => HeadroomRouter.familyOf(a) == HeadroomRouter.familyOf(b);

  /// Where a chat held to [pin] carries on while the held connection is out
  /// ([out]) or nearly out: the router's choice among the others, keeping
  /// the held model's class. Out, anything with room will do when nothing of
  /// that class has it; nearly out, the chat stays where it is. [anywhere]
  /// (the person pressed "Continue") lets the model on this Mac answer too.
  /// Null when it stays, or nothing has room. Said in a line that names both,
  /// which a held chat may, since the person chose the hold.
  Future<({String engineId, String? model, String? name, String said})?> _giveWay(
    Session session,
    EnginePin pin,
    _Turn turn,
    List<EngineInfo> candidates, {
    required bool out,
    bool anywhere = false,
  }) async {
    final others = [
      for (final e in candidates)
        if (e.id != pin.engineId && (anywhere || !e.localOnly)) e,
    ];
    if (others.isEmpty) return null;
    final alike = await _alike(session.id, pin.engineId, pin.model, others) ?? {};
    final pool = [...others, if (!out) ...candidates.where((e) => e.id == pin.engineId)];
    final id = _router.choose(
      candidates: eligible(pool, turn.needs),
      current: pin.engineId,
      needs: turn.needs,
      kind: turn.kind,
      alike: alike.keys.toSet(),
    );
    if (id == null || id == pin.engineId) return null;
    final model = alike[id];
    String? modelName;
    if (model != null) {
      final offered = await _engines.byId(id)?.models() ?? const <ModelChoice>[];
      modelName = offered.where((m) => m.id == model).firstOrNull?.name;
    }
    final held = _named(pin.engineId, pin.model);
    final until = _meter.downUntil(pin.engineId);
    // A time only when the connection said it; a guess is not said as fact.
    final reported = until != null && _meter.usageOf(pin.engineId)?.resetsAt == until;
    final state = !out
        ? 'is nearly at its usage limit'
        : reported
        ? 'is out until ${clockAt(until, null)}'
        : 'is at its usage limit';
    return (
      engineId: id,
      model: model,
      name: modelName,
      said: '$held $state, so I carried on with ${_named(id, model, modelName: modelName)}.',
    );
  }

  /// Who the person is and where mail for them goes in this chat's work; '' when unset.
  Future<String> _aboutYou(Session session) async {
    final setup = _workspaces?.call();
    if (setup == null) return '';
    return aboutYou(setup.you, setup.all, await workspaceFor(session));
  }

  static String? _withYou(String about, String? lessons) => about.isEmpty
      ? lessons
      : lessons == null || lessons.isEmpty
      ? about
      : '$about\n\n$lessons';

  Future<EngineRun?> _runFor(Session session, String engineId) async {
    final key = _key(session.id, engineId);
    final pin = (_pinOf(session)?.engineId == engineId ? _pinOf(session) : null) ?? _carry[key];
    // Another model, effort or speed chosen since it started: started afresh,
    // picking up its own thread.
    if (_runs.containsKey(key) && '${_launchedWith[key]?.toJson()}' != '${pin?.toJson()}') {
      await _close(key);
    }
    final existing = _runs[key];
    if (existing != null) return existing;
    final engine = _engines.byId(engineId)!;
    final EngineRun run;
    try {
      run = await engine.start(
        EngineLaunch(
          cwd: session.cwd,
          // Every connection asks Helmy, which decides (Approvals); planning
          // stays read-only until the plan is approved.
          level: session.level == .readOnly ? PermissionLevel.readOnly : PermissionLevel.ask,
          resumeId: session.threads[engineId]?.resumeId,
          sessionId: session.id,
          sandbox: _sandbox(),
          moreFolders: session.moreFolders,
          lessons: _withYou(
            await _aboutYou(session),
            _lessons == null
                ? null
                : LessonRepository.asInstructions(_lessons.forProject(session.repo ?? session.cwd)),
          ),
          model: pin?.model,
          effort: pin?.effort,
          fast: pin?.fast ?? false,
        ),
        of(session.id).items,
      );
    } on Object catch (e) {
      _startErrors[key] = '$e';
      return null;
    }
    _runs[key] = run;
    _launchedWith[key] = pin;
    _subscriptions[key] = run.changes.listen(
      (ended) => _onChange(session.id, engineId, run, ended),
      onDone: () => _onExit(session.id, engineId, run),
    );
    return run;
  }

  /// Why each run that would not start did not, by `sessionId/engineId`,
  /// until the turn that asked reads it.
  final Map<String, String> _startErrors = {};

  /// Whether what a failed turn left says the connection is out of room:
  /// the only failure that sets it aside until its limit resets.
  bool _hitLimit(Conversation c, _Turn turn) => c.items
      .skip(turn.start)
      .any(
        (i) =>
            (i is TurnSummary && !i.ok && isUsageLimit(i.error ?? '')) ||
            (i is AssistantText && isUsageLimit(i.text)) ||
            (i is Notice && isUsageLimit(i.text)),
      );

  void _logFailure(Session session, String engineId, String error) => unawaited(
    _log?.failed(
      chat: session.chatId,
      thread: session.id,
      connection: engineId,
      error: error,
      limit: isUsageLimit(error),
    ),
  );

  /// A turn failed before doing anything: safe to give to another engine
  /// without repeating what it did.
  bool _failedClean(Conversation c, _Turn turn) {
    final output = c.items.skip(turn.start);
    final summary = output.whereType<TurnSummary>().lastOrNull;
    final limit = summary != null && !summary.ok && isUsageLimit(summary.error ?? '');
    final didSomething = output.any(
      (i) =>
          i is ToolCall ||
          (i is AssistantText && i.text.trim().isNotEmpty && !(limit && isUsageLimit(i.text))),
    );
    return (summary == null || !summary.ok) && !didSomething;
  }

  void _onChange(String sessionId, String engineId, EngineRun run, bool ended) {
    final c = of(sessionId);
    if (_turns[sessionId] case final t? when t.firstAt == null) {
      if (c.items
          .skip(t.start)
          .any((i) => i is ToolCall || (i is AssistantText && i.text.trim().isNotEmpty))) {
        t.firstAt = DateTime.now();
      }
    }
    if (run.status.startedByItself) {
      run.status.startedByItself = false;
      // A turn the agent began itself, after background work ended: the
      // session works on it like any other, and what you send waits.
      if (_turns[sessionId] == null) {
        _turns[sessionId] = _Turn('', c.items.length)
          ..engineId = engineId
          ..unasked = true;
        c.busy = true;
      }
    }
    c.thinking = run.status.thinking;
    c.context = run.status.context ?? c.context;
    c.tokens = run.status.tokens;
    _judgeApprovals(sessionId, run);
    _meter.report(engineId, run.status.usage);
    final turn = _turns[sessionId];
    if (ended && turn != null && turn.engineId == engineId) {
      // What the turn taught, read in the background.
      unawaited(_learn(sessionId));
      if (!turn.unasked && _failedClean(c, turn)) {
        final askedForTools = c.items
            .skip(turn.start)
            .whereType<TurnSummary>()
            .any((t) => t.error == needsToolsError);
        // Take back what the failure left and let another engine have the message.
        final failed = c.items.skip(turn.start).whereType<TurnSummary>().lastOrNull;
        // Its session there is gone: the same connection again, on a fresh
        // session handed the conversation. Nothing ran, so nothing is done twice.
        if (failed?.error == sessionGoneError && !turn.freshSession) {
          turn.freshSession = true;
          c.items.removeRange(turn.start, c.items.length);
          if (_sessions.byId(sessionId) case final s?) {
            _sessions.save(s.copyWith(threads: {...s.threads}..remove(engineId)));
          }
          turn.tried.remove(engineId);
          unawaited(_close(_key(sessionId, engineId)).then((_) => _dispatch(sessionId, turn)));
          notifyListeners();
          return;
        }
        if (failed?.error case final error? when error != needsToolsError) {
          turn
            ..lastError = error
            ..lastEngine = engineId;
          if (isUsageLimit(error)) turn.limitSwitched = true;
        }
        final limited = _hitLimit(c, turn);
        if (!askedForTools && _sessions.byId(sessionId) != null) {
          _logFailure(
            _sessions.byId(sessionId)!,
            engineId,
            failed?.error ?? run.exitDetail ?? 'no reason given',
          );
        }
        c.items.removeRange(turn.start, c.items.length);
        if (askedForTools) {
          turn.needs.add(Capability.tools);
        } else if (limited) {
          // Out of room: left alone until its limit resets.
          _meter.markDown(engineId);
        }
        unawaited(_dispatch(sessionId, turn));
        notifyListeners();
        return;
      }
      // Which connection it ended on, for a fix that needs it (signing in).
      final summary = c.items.skip(turn.start).whereType<TurnSummary>().lastOrNull;
      summary?.engineId = engineId;
      // Stopped partway at its limit: out of room all the same, so the next
      // message (or "Continue") goes elsewhere. Only the turn's own failure
      // says so; an answer that talks about limits does not.
      if (summary != null && !summary.ok && isUsageLimit(summary.error ?? '')) {
        if (!_meter.isDown(engineId)) _meter.markDown(engineId);
      }
      _finish(sessionId, engineId, run);
    }
    notifyListeners();
  }

  /// How long a provider keeps a thread in its cache, about: minutes, not
  /// hours (decision `0014`). Past it, a thread is read afresh wherever it
  /// goes, so moving it costs no more than staying.
  static const cacheLife = Duration(minutes: 5);

  /// When each thread's last turn ended, while Helmy has been open.
  final _lastTurnEnd = <String, DateTime>{};

  void _finish(String sessionId, String engineId, EngineRun run) {
    _lastTurnEnd[sessionId] = DateTime.now();
    final c = of(sessionId)
      ..busy = false
      ..thinking = false;
    final turn = _turns.remove(sessionId);
    for (final p in c.items.whereType<PermissionPrompt>()) {
      if (p.decision == .pending) p.decision = .cancelled;
    }
    final session = _sessions.byId(sessionId);
    // What answered, and why: on the answer, shown on hover.
    if (turn != null) {
      final summary = c.items.skip(turn.start).whereType<TurnSummary>().lastOrNull;
      final pin = session == null ? null : _pinOf(session);
      summary
        ?..engineId = engineId
        ..model = run.status.model
        ..effort = pin?.engineId == engineId ? pin?.effort : null
        ..why = turn.why
        ..windowShare = windowShare(turn.usageBefore, _meter.usageOf(engineId));
    }
    if (turn != null && (turn.said != null || turn.limitSwitched)) {
      // Before the turn's summary, so the turn still reads as done.
      final end = c.items.lastIndexWhere((i) => i is TurnSummary);
      c.items.insert(
        end < turn.start ? c.items.length : end,
        Notice(
          turn.said ??
              'One of my connections reached its usage limit, so another answered this. '
                  'Nothing for you to do.',
        ),
      );
    }
    final moveTo = turn == null ? null : _takeFolderMove(c, turn.start, session?.cwd);
    final next = turn == null || turn.unasked ? null : _takeNextPart(c, turn);
    if (session != null) {
      final thread = EngineThread(resumeId: run.status.resumeId, seen: c.items.length);
      // A detour for a capability leaves the session on its own engine, which
      // hears what happened through the handoff next time.
      final detour =
          turn != null &&
          (turn.needs.any((n) => n != Capability.tools) || turn.unasked) &&
          session.lastEngineId != null;
      final kept = detour
          ? session.withThread(engineId, thread)
          : session.withThread(engineId, thread).copyWith(lastEngineId: engineId);
      // How large the conversation is now, kept for when it is next written in.
      final saved = run.status.context == null
          ? kept
          : kept.copyWith(size: run.status.context!.used);
      // Measured, not assumed: where it ran and what it cost.
      if (turn != null) {
        final moved = session.lastEngineId != null && session.lastEngineId != engineId;
        final needed = [
          for (final n in turn.needs)
            if (n != Capability.tools) n.name,
        ];
        unawaited(
          _log?.turn(
            chat: session.chatId,
            thread: session.id,
            connection: engineId,
            moved: moved,
            why: detour
                ? 'needed ${needed.join(', ')}'
                : moved
                ? 'moved from ${session.lastEngineId}'
                : null,
            tokens: run.status.tokens,
            took: DateTime.now().difference(turn.startedAt),
            routed: turn.routedAt?.difference(turn.startedAt),
            first: turn.firstAt?.difference(turn.startedAt),
            from: turn.start,
            to: c.items.length,
          ),
        );
      }
      if (moveTo != null) {
        // Another folder: every connection starts afresh there, handed the
        // conversation so far, as after a switch between them.
        // Before the turn's summary, so the turn still reads as done, not stopped.
        final end = c.items.lastIndexWhere((i) => i is TurnSummary);
        c.items.insert(
          end < 0 ? c.items.length : end,
          Notice('Now working in ${tildePath(moveTo)}'),
        );
        _sessions.save(saved.copyWith(cwd: moveTo, threads: const {}, rebase: true));
        _persist(sessionId);
        unawaited(stop(sessionId).then((_) => _next(sessionId)));
        return;
      }
      if (next != null) {
        // Unattended work the person asked for (Away, or a standing goal)
        // goes on by itself; otherwise the next part is offered (0017).
        if (saved.away || (saved.goal != null && !saved.goalPaused)) {
          _startNextPart(sessionId, saved, next);
          return;
        }
        _offer(
          c,
          Notice(
            'Part done. The next part can start fresh from where this one left off, which '
            'keeps long work quick.',
            fix: Fix.nextPart.link,
            details: next,
          ),
        );
      } else if (turn != null &&
          !turn.unasked &&
          turn.text != '/compact' &&
          (c.context?.used ?? 0) >= wrapUpAt &&
          _wrappedUp.add(sessionId)) {
        // Grown long: compacting is offered, once for each message of the
        // person's, never sent into the turn (0017).
        _offer(
          c,
          Notice(
            'This chat is long, and every step reads all of it again. Compacting it into a '
            'summary keeps the next steps quick and cheaper.',
            fix: Fix.compact.link,
          ),
        );
      }
      if (turn != null && !turn.unasked && _goalGoesOn(sessionId, saved, turn)) return;
      _sessions.save(saved);
    }
    _persist(sessionId);
    _next(sessionId);
  }

  /// Tokens of conversation past which it is compacted when the person comes
  /// back to it cold. Each step of a turn reads all of it again, so a large
  /// one costs on every step.
  static const compactAt = 150000;

  /// How long a connection keeps a conversation in its prompt cache: an hour
  /// on a subscription (Claude's writes say so). Within it, reading the
  /// conversation again costs a tenth; past it, it costs in full.
  static const promptCacheLife = Duration(hours: 1);

  /// Back to a large conversation its connection no longer holds in cache:
  /// the next message would read all of it afresh at every step, so it is
  /// compacted first (as T3 Code does by default, "when you return"). A
  /// conversation still in cache is left as it is: reading it is cheap, and a
  /// compaction would cost a read of its own.
  bool coldAndLarge(Session session, DateTime now) {
    final used = of(session.id).context?.used ?? session.size ?? 0;
    final last = _lastTurnEnd[session.id] ?? session.updatedAt;
    return used >= compactAt && now.difference(last) >= promptCacheLife;
  }

  /// Tokens of conversation past which, during a turn, the agent is asked to
  /// end the part it is on: the next part starts fresh from its note, which
  /// costs nothing more than the answer it was writing.
  static const wrapUpAt = 120000;

  /// Sessions offered compacting since the person last wrote: offered
  /// again only after they write.
  final _wrappedUp = <String>{};

  /// Puts [offer] in the chat, before the turn's summary, so the turn still
  /// reads as done.
  void _offer(Conversation c, Notice offer) {
    final end = c.items.lastIndexWhere((i) => i is TurnSummary);
    c.items.insert(end < 0 ? c.items.length : end, offer);
  }

  @override
  Future<void> startNextPart(String sessionId) async {
    final c = of(sessionId);
    final at = c.items.lastIndexWhere((i) => i is Notice && i.fix == Fix.nextPart.link);
    final session = _sessions.byId(sessionId);
    if (at < 0 || session == null || c.busy) return;
    final note = (c.items[at] as Notice).details ?? '';
    // Taken: the offer becomes a plain line, and the next part starts.
    c.items[at] = Notice('Part done.');
    _startNextPart(sessionId, session, note);
  }

  /// What a session is told when the person asks it to carry on after Helmy
  /// closed mid-work.
  static const carryOnNote =
      'Helmy closed while you were working on this. Carry on from where you stopped; '
      'check what was already done before doing it again.';

  @override
  Future<void> offerCarryOn(String sessionId) async {
    await load(sessionId);
    final c = of(sessionId);
    c.items.add(
      Notice(
        'Helmy closed while this chat was working. It can carry on from where it stopped.',
        fix: Fix.carryOn.link,
      ),
    );
    await _persist(sessionId);
    if (!_disposed) notifyListeners();
  }

  @override
  Future<void> carryOnAfterRestart(String sessionId) async {
    final c = of(sessionId);
    final at = c.items.lastIndexWhere((i) => i is Notice && i.fix == Fix.carryOn.link);
    final session = _sessions.byId(sessionId);
    if (at < 0 || session == null || c.busy) return;
    c.items[at] = Notice('Helmy closed while this chat was working.');
    await send(session, carryOnNote, from: 'Helmy, after a restart, as you asked');
  }

  /// Parts Helmy started by itself in a row, by session, since the person
  /// last wrote: past [partsInARow], it waits for them.
  final _parts = <String, int>{};

  /// How many parts go on by themselves before the person has a say.
  static const partsInARow = 20;

  /// The note this turn's answer ends a part with, taken out of the answer;
  /// null when it ends none, or the next part should not start by itself
  /// (the turn failed, the person has written, or [partsInARow] went by).
  String? _takeNextPart(Conversation c, _Turn turn) {
    String? note;
    for (final a in c.items.skip(turn.start).whereType<AssistantText>()) {
      final n = nextPartIn(a.text);
      if (n == null) continue;
      note = n;
      a.text = withoutNextPart(a.text);
    }
    if (note == null) return null;
    final ended = c.items.skip(turn.start).whereType<TurnSummary>().lastOrNull;
    if (ended != null && !ended.ok) return null;
    if (c.queue.isNotEmpty) return null;
    return note;
  }

  /// Goal turns Helmy started by itself in a row, by session, since the person
  /// last wrote: past [partsInARow], it waits for them.
  final _goalTurns = <String, int>{};

  /// A turn of a chat with a goal has ended: the goal is met (said, and
  /// dropped), or Helmy asks the agent to keep going. True when it took the
  /// turn's end in hand.
  bool _goalGoesOn(String sessionId, Session saved, _Turn turn) {
    final goal = saved.goal;
    if (goal == null) return false;
    final c = of(sessionId);
    var met = false;
    for (final a in c.items.skip(turn.start).whereType<AssistantText>()) {
      if (goalMetIn(a.text)) {
        met = true;
        a.text = withoutGoalMarker(a.text);
      }
    }
    if (met) {
      _goalTurns.remove(sessionId);
      _sessions.save(saved.copyWith(clearGoal: true));
      c.items.add(Notice('Goal met: $goal'));
      _persist(sessionId);
      notifyListeners();
      _next(sessionId);
      return true;
    }
    if (saved.goalPaused || turn.text == '/compact') return false;
    final ended = c.items.skip(turn.start).whereType<TurnSummary>().lastOrNull;
    // Stopped for the person: a failed turn, their stop, something waiting
    // on them, or a message of theirs to come.
    if (ended == null ||
        !ended.ok ||
        c.stoppedByYou ||
        c.pendingPrompts > 0 ||
        c.queue.isNotEmpty) {
      return false;
    }
    final done = (_goalTurns[sessionId] ?? 0) + 1;
    if (done > partsInARow) {
      _goalTurns.remove(sessionId);
      c.items.add(
        Notice(
          'I worked toward the goal for $partsInARow turns in a row. Say carry on and I will '
          'keep going.',
        ),
      );
      _sessions.save(saved);
      _persist(sessionId);
      notifyListeners();
      _next(sessionId);
      return true;
    }
    _goalTurns[sessionId] = done;
    _sessions.save(saved);
    _persist(sessionId);
    unawaited(send(saved, goalNext(goal), from: goalFrom));
    return true;
  }

  /// Starts the next part of long work from [note], in a fresh context: every
  /// connection's thread starts over, having seen the whole conversation, so
  /// nothing of it is handed over again. The note is all the next part reads.
  void _startNextPart(String sessionId, Session session, String note) {
    final c = of(sessionId);
    final done = (_parts[sessionId] ?? 0) + 1;
    final fresh = session.copyWith(
      threads: {
        for (final id in {...session.threads.keys, ?session.lastEngineId})
          id: EngineThread(seen: c.items.length),
      },
    );
    _sessions.save(fresh);
    if (done > partsInARow) {
      // Many parts gone by with nobody looking: the person decides on more.
      _parts.remove(sessionId);
      c.items.add(
        Notice(
          'I worked through $partsInARow parts in a row. Say carry on and I will start '
          'the next.',
        ),
      );
      _persist(sessionId);
      notifyListeners();
      return;
    }
    _parts[sessionId] = done;
    final end = c.items.lastIndexWhere((i) => i is TurnSummary);
    c.items.insert(
      end < 0 ? c.items.length : end,
      Notice('Part done. The next part starts from a short note, which keeps long work quick.'),
    );
    _persist(sessionId);
    unawaited(
      stop(sessionId).then(
        (_) => send(
          fresh,
          'Carry on with the next part of the work. Where things stand, as you left it at '
          'the end of the part before:\n\n$note'
          '${fresh.goal == null || fresh.goalPaused ? '' : '\n\nThe standing goal of this work: ${fresh.goal}'}',
          from: nextPartFrom,
        ),
      ),
    );
  }

  /// The folder this turn's answer moves the session to, its line taken out
  /// of the answer; null when it names none, names where the session already
  /// is, or names a folder that is not there.
  String? _takeFolderMove(Conversation c, int start, String? cwd) {
    String? named;
    for (final a in c.items.skip(start).whereType<AssistantText>()) {
      final to = folderMoveIn(a.text);
      if (to == null) continue;
      named = to;
      a.text = withoutFolderLines(a.text);
    }
    if (named == null) return null;
    return resolveFolderMove(named, cwd: cwd, home: homeDir);
  }

  /// Sends the next message that waited for this turn, if any.
  void _next(String sessionId) {
    // Disposed, it starts nothing: a turn that ends afterwards (a command
    // still running) does not send what was queued behind it.
    if (_disposed) return;
    final c = of(sessionId);
    final session = _sessions.byId(sessionId);
    if (c.busy || c.queue.isEmpty || session == null) return;
    final q = c.queue.removeAt(0);
    unawaited(send(session, q.text, attachments: q.attachments, needs: q.needs, from: q.from));
  }

  late final _approvals = Approvals(_engines, _router, _enabled, meter: _meter, log: _log);

  /// Helmy's blocks in a session: in a row, and in all. Past a few, the
  /// person is asked rather than the agent stopped again.
  final _blocks = <String, ({int inRow, int total})>{};

  /// Decides each approval a connection asks for, without asking the person
  /// (`Approvals`): rules kept from before first; then what only looks or
  /// changes the chat's folder, at once; the rest judged against what the
  /// person asked. Only what cannot be undone, or leaves the Mac, is put to
  /// them, as a question. Their own questions and plans stay theirs.
  void _judgeApprovals(String sessionId, EngineRun run) {
    final c = of(sessionId);
    final session = _sessions.byId(sessionId);
    if (session == null) return;
    final rules = _rules();
    for (final p in c.items.whereType<PermissionPrompt>()) {
      if (p.decision != .pending || p.judged) continue;
      p.judged = true;
      if (p.toolName == 'ExitPlanMode') continue;
      // The agent's own question: the person's to answer, but the work does
      // not stand still for it while they are away or slow to.
      if (p.isQuestion) {
        _holdFor(sessionId, run, p, away: session.away);
        continue;
      }
      // Said yes to while it waited for them: the same step goes through.
      if (_granted[sessionId]?.remove(heldSignature(p)) ?? false) {
        try {
          run.answer(p, .allow);
          p.decision = .allowed;
        } on Object {
          p.decision = .cancelled;
        }
        continue;
      }
      if (rules.any((r) => r.allows(p))) {
        run.answer(p, .allow);
        p.decision = .allowedByRule;
        continue;
      }
      final call = p.toolUseId == null
          ? null
          : c.items.whereType<ToolCall>().where((t) => t.id == p.toolUseId).lastOrNull;
      final folder = session.cwd;
      // Secrets are the vault's: never read, and never asked about, so no
      // number of tries turns this into a question.
      if (Approvals.offLimits(p) case final why?) {
        try {
          run.answer(p, .deny, why: why);
          p
            ..decision = .blockedByHelmy
            ..why = 'It would have read secrets, which stay in the vault.';
        } on Object {
          p.decision = .cancelled;
        }
        continue;
      }
      // The chat's choice: everything goes ahead; reading and the folder's
      // edits do and the rest is the person's; only reading does; or Helmy
      // judges.
      switch (session.approvals) {
        case .all:
          _settleApproval(sessionId, run, p, (
            verdict: Verdict.allow,
            why: 'This chat allows everything.',
          ));
          continue;
        case .edits:
          // What no wording should get past the person still asks first.
          final now = Approvals.mustAsk(p, folder) == null
              ? Approvals.atOnce(p, folder, call: call)
              : null;
          _settleApproval(
            sessionId,
            run,
            p,
            now != null && now.verdict == Verdict.allow
                ? now
                // The card leads with what it wants to do, in plain words (the owner,
                // 2026-12-17: a card that names no purpose cannot be acted on): the
                // agent's own, else one asked for below. Not the chat's mode, shown
                // under the message box (2026-12-16: four cards all read the same).
                : (verdict: Verdict.ask, why: Approvals.saidFor(p, call: call) ?? ''),
          );
          if (p.needsAnswer && (p.why ?? '').isEmpty) unawaited(_sayWhatItWants(sessionId, p));
          continue;
        case .person:
          final now = Approvals.atOnce(p, folder, call: call);
          final edits = const {'Edit', 'Write', 'MultiEdit', 'NotebookEdit'}.contains(p.toolName);
          _settleApproval(
            sessionId,
            run,
            p,
            now != null && !edits
                ? now
                : (verdict: Verdict.ask, why: 'This chat asks you first: allow it?'),
          );
          continue;
        case .helmy:
      }
      // What no wording should get past the person, first: prompt
      // injection's aims (secrets, downloaded code, persistence, an agent's
      // own permissions).
      if (Approvals.mustAsk(p, folder) case final question?) {
        _settleApproval(sessionId, run, p, (verdict: Verdict.ask, why: question));
        continue;
      }
      if (Approvals.atOnce(p, folder, call: call) case final now?) {
        _settleApproval(sessionId, run, p, now);
        continue;
      }
      p.decision = .checking;
      final asked = [
        // The person's own words: not a chat app's turns, which a page
        // could have written.
        for (final m in c.items.whereType<UserMessage>())
          if (Approvals.byThePerson(m)) m.text.trim(),
      ];
      unawaited(
        _approvals
            .judge(
              p,
              asked: asked,
              folder: folder,
              away: session.away,
              thread: sessionId,
              chat: session.chatId,
            )
            .then((j) => _settleApproval(sessionId, run, p, j)),
      );
    }
  }

  /// Puts what the command [p] asks about will do, in one plain sentence, on its
  /// card, when the agent gave no words of its own.
  Future<void> _sayWhatItWants(String sessionId, PermissionPrompt p) async {
    final command = PermissionRule.plainCommand('${p.input['command'] ?? ''}');
    if (command.trim().isEmpty) return;
    final said = await _explainer.gist(command);
    if (said == null || !p.needsAnswer || (p.why ?? '').isNotEmpty) return;
    p.why = said;
    await _persist(sessionId);
    notifyListeners();
  }

  void _settleApproval(String sessionId, EngineRun run, PermissionPrompt p, Judgment j) {
    // Answered or ended meanwhile: nothing left to decide.
    if (p.decision != .pending && p.decision != .checking) return;
    var verdict = j.verdict;
    var why = j.why;
    final blocks = _blocks[sessionId] ?? (inRow: 0, total: 0);
    if (verdict == .block) {
      if (blocks.inRow >= 2 || blocks.total >= 19) {
        // Stopped again and again: the person decides.
        verdict = .ask;
        why = 'I keep stopping this: ${why.isEmpty ? 'it looks unsafe' : why} Let it go ahead?';
      }
      _blocks[sessionId] = (inRow: blocks.inRow + 1, total: blocks.total + 1);
    } else if (verdict == .allow) {
      _blocks[sessionId] = (inRow: 0, total: blocks.total);
    }
    // Put to the person with nothing to add, the reason is empty, not missing: settled,
    // and the card says what is asked ('' is not shown).
    p.why = why.isEmpty && verdict != .ask ? null : why;
    try {
      switch (verdict) {
        case .allow:
          run.answer(p, .allow);
          p.decision = .allowedByHelmy;
        case .block:
          run.answer(
            p,
            .deny,
            why:
                "Helmy didn't allow this: $why Find a safer way to do what the person asked, "
                "or ask them; don't try to get round this.",
          );
          p.decision = .blockedByHelmy;
        case .ask:
          p.decision = .pending;
          _holdFor(sessionId, run, p, away: _sessions.byId(sessionId)?.away ?? false);
      }
    } on Object {
      // The run that asked has ended.
      p.decision = .cancelled;
    }
    notifyListeners();
  }

  /// How long a question waits for the person before the agent is told to
  /// carry on without it. The question stays, for them to answer later.
  static const answerWait = Duration(minutes: 2);

  /// Questions waiting out [answerWait].
  final _answerWaits = <PermissionPrompt, Timer>{};

  /// Steps the person said yes to after they were held: each lets the same
  /// step through once, when the agent takes it again.
  final _granted = <String, Set<String>>{};

  /// Leaves [p] to the person for [answerWait] (not at all when they are
  /// [away]), then tells the agent to carry on without it.
  void _holdFor(String sessionId, EngineRun run, PermissionPrompt p, {required bool away}) {
    if (away) return _holdForPerson(sessionId, run, p);
    _answerWaits[p]?.cancel();
    _answerWaits[p] = Timer(answerWait, () {
      _answerWaits.remove(p);
      if (!_disposed) _holdForPerson(sessionId, run, p);
    });
  }

  /// Holds [p] for the person and tells the agent to carry on without it:
  /// one question never stops all the work.
  void _holdForPerson(String sessionId, EngineRun run, PermissionPrompt p) {
    _answerWaits.remove(p)?.cancel();
    if (p.decision != .pending) return;
    try {
      if (p.isQuestion) {
        for (final q in p.questions) {
          p.answers['${q['question'] ?? ''}'] = heldQuestionNote;
        }
        run.answerQuestion(p);
        p.answers.clear();
      } else {
        run.answer(p, .deny, why: heldStepNote(p.why));
      }
      p
        ..decision = .waiting
        ..held = true;
    } on Object {
      // The run that asked has ended.
      p.decision = .cancelled;
    }
    unawaited(_persist(sessionId));
    notifyListeners();
  }

  @override
  void carryOn(String sessionId) {
    final run = _active(sessionId);
    if (run == null) return;
    for (final p in [...of(sessionId).items.whereType<PermissionPrompt>()]) {
      if (p.decision == .pending && p.toolName != 'ExitPlanMode') _holdForPerson(sessionId, run, p);
    }
  }

  /// What the agent is told of a step held for the person.
  static String heldStepNote(String? question) =>
      'Helmy is keeping this for the person to decide'
      '${(question ?? '').isEmpty ? '' : ' ("$question")'}, and they are not here now. '
      "Don't wait for them, and don't find a way round it: carry on with everything that "
      "doesn't depend on it, and when you finish, say what is still waiting on them. If they "
      "say go ahead, you'll be told, and this same step will then go through.";

  /// What the agent is given for each of its questions held for the person.
  static const heldQuestionNote =
      "Not answered yet: the person isn't here. Choose what you would recommend, say what you "
      "chose and why, and carry on. Their own answer comes later; if it differs, you'll be told.";

  /// What identifies a held step when the agent takes it again: the tool
  /// and what it acts on, not the words describing it.
  static String heldSignature(PermissionPrompt p) {
    final keys = p.input.keys.where((k) => !const {'description', 'timeout'}.contains(k)).toList()
      ..sort();
    return [p.toolName, for (final k in keys) '$k=${p.input[k]}'].join('\n');
  }

  /// The person answered a held step: the agent hears it, and on a yes, the
  /// same step goes through when it takes it again.
  void _answerHeld(String sessionId, PermissionPrompt p, {required bool yes}) {
    p.decision = yes ? .allowed : .denied;
    if (yes) (_granted[sessionId] ??= {}).add(heldSignature(p));
    final what = (p.why ?? '').isNotEmpty ? p.why! : heldWhat(p);
    unawaited(
      _tell(
        sessionId,
        yes
            ? 'Yes to what you held for me: "$what" Go ahead and do it now.'
            : 'No to what you held for me: "$what" Don\'t do it; finish without it, or find '
                  "another way that doesn't need it.",
      ),
    );
    notifyListeners();
  }

  /// A held step in a few words, when Helmy put no question to it.
  static String heldWhat(PermissionPrompt p) {
    final command = PermissionRule.plainCommand('${p.input['command'] ?? ''}');
    if (command.isNotEmpty) return 'Run $command';
    final path = p.input['file_path'] ?? p.input['notebook_path'] ?? p.input['path'];
    if (path is String && path.isNotEmpty) return 'Change $path';
    return p.toolName;
  }

  /// The person's late answer, to the agent: at its next step when it is
  /// working, as the next message when it is not.
  Future<void> _tell(String sessionId, String text) async {
    final session = _sessions.byId(sessionId);
    if (session == null) return;
    await send(session, text, from: heldFrom);
    final c = of(sessionId);
    if (c.busy && c.queue.isNotEmpty && c.queue.last.text == text) {
      steer(sessionId, c.queue.length - 1);
    }
  }

  /// Where a late answer came from, as its message says.
  static const heldFrom = 'your answer to what Helmy held for you';

  /// `!command`: run in the session's folder by Helmy itself, no agent.
  /// It goes in the conversation, so the next agent hears what ran and what
  /// it printed.
  Future<Result<void>> _shell(Session session, String command, Snapshot? checkpoint) async {
    final c = of(session.id);
    final call = ToolCall(
      id: 'you-${DateTime.now().microsecondsSinceEpoch}',
      name: 'Bash',
      input: {'command': command, 'by': 'you'},
    );
    c.items
      ..add(
        UserMessage('!$command')
          ..sentAt = DateTime.now()
          ..checkpoint = checkpoint
          ..branches = _branching.remove(session.id),
      )
      ..add(call);
    c.busy = true;
    notifyListeners();
    final ran = await _shellService.run(command, session.cwd);
    call
      ..result = ran.output
      ..isError = ran.failed;
    c.busy = false;
    await _persist(session.id);
    notifyListeners();
    _next(session.id);
    return const .ok(null);
  }

  @override
  Future<List<({String id, String name, List<ModelChoice> models})>> connectionModels() async => [
    for (final e in _engines.engines)
      if (_enabled(e.info.id) && await e.unavailableReason() == null)
        (id: e.info.id, name: e.info.name, models: await e.models()),
  ];

  @override
  bool ownCopiesIn(String repo) => _ownCopies(repo);

  /// `/clear`: a fresh session in the same chat.
  static const clearCommand = SlashCommand(
    name: 'clear',
    description: 'Start a fresh session in this chat; what is above stays here to read',
  );

  @override
  Future<void> clear(String sessionId) async {
    final session = _sessions.byId(sessionId);
    final c = of(sessionId);
    if (session == null || c.busy) return;
    await stop(sessionId);
    c.items.add(
      Notice('Cleared. The next message starts a fresh session; what is above is not sent.'),
    );
    // Every connection starts a new thread that has seen all of it, so none
    // of it is handed over again.
    await _sessions.save(
      session.copyWith(
        threads: {
          for (final id in {...session.threads.keys, ?session.lastEngineId})
            id: EngineThread(seen: c.items.length),
        },
      ),
    );
    _wrappedUp.remove(sessionId);
    await _persist(sessionId);
    if (!_disposed) notifyListeners();
  }

  @override
  String? connectionName(String engineId) => _engines.byId(engineId)?.info.name;

  @override
  Future<List<SlashCommand>> commands(Session session) async {
    // Helmy's own, which no connection is sent.
    final seen = <String>{'clear'};
    final all = <SlashCommand>[
      clearCommand,
      for (final k in skills?.skills ?? const <Skill>[])
        if (seen.add(k.name)) SlashCommand(name: k.name, description: k.description),
    ];
    for (final e in _engines.engines) {
      if (!_enabled(e.info.id)) continue;
      for (final c in await e.commands(session.cwd)) {
        if (seen.add(c.name)) all.add(c);
      }
    }
    all.sort((a, b) => a.name.compareTo(b.name));
    return all;
  }

  /// Sends a waiting message now. While a turn is under way it joins that
  /// turn, and the agent takes it in at its next step without losing its
  /// place; where the agent cannot, or the message needs a service it may not
  /// have, the turn is stopped and the message sent next.
  @override
  void steer(String sessionId, int index) {
    final c = of(sessionId);
    if (index < 0 || index >= c.queue.length) return;
    final q = c.queue[index];
    if (!c.busy) {
      c.queue.insert(0, c.queue.removeAt(index));
      notifyListeners();
      _next(sessionId);
      return;
    }
    unawaited(_steer(sessionId, q));
  }

  Future<void> _steer(String sessionId, Queued q) async {
    final c = of(sessionId);
    final run = _active(sessionId);
    final plain = q.needs.every((n) => n == Capability.tools);
    if (run != null && plain && await run.steer(q.text, attachments: q.attachments)) {
      c.queue.remove(q);
      c.items.add(UserMessage(q.text, attachments: q.attachments)..sentAt = DateTime.now());
      await _persist(sessionId);
      // Closed while it was written: nobody is left to tell.
      if (!_disposed) notifyListeners();
      return;
    }
    if (_disposed || !c.queue.remove(q)) return;
    c.queue.insert(0, q);
    notifyListeners();
    if (c.busy) {
      interrupt(sessionId);
    } else {
      _next(sessionId);
    }
  }

  @override
  void unqueue(String sessionId, int index) {
    final q = of(sessionId).queue;
    if (index >= 0 && index < q.length) q.removeAt(index);
    notifyListeners();
  }

  @override
  Future<Result<void>> compact(Session session) async {
    final c = of(session.id);
    final engineId = session.lastEngineId;
    if (c.busy) return .error(Exception('Still working'));
    if (engineId == null) return .error(Exception('Nothing to compact yet'));
    final run = await _runFor(session, engineId);
    if (run == null) return .error(Exception("I couldn't start on this"));
    c.items.add(Notice('Compacting the conversation to free up context'));
    c.busy = true;
    _turns[session.id] = _Turn('/compact', c.items.length)..engineId = engineId;
    notifyListeners();
    run.compact();
    return const .ok(null);
  }

  void _onExit(String sessionId, String engineId, EngineRun run) {
    final key = _key(sessionId, engineId);
    if (_runs[key] != run) return;
    _runs.remove(key);
    _subscriptions.remove(key);
    final c = of(sessionId);
    final turn = _turns[sessionId];
    if (turn == null || turn.engineId != engineId) return;
    c.thinking = false;
    for (final p in c.items.whereType<PermissionPrompt>()) {
      if (p.decision == .pending) p.decision = .cancelled;
    }
    if (!turn.unasked && _failedClean(c, turn)) {
      final limited = _hitLimit(c, turn);
      final error =
          c.items.skip(turn.start).whereType<TurnSummary>().lastOrNull?.error ??
          run.exitDetail ??
          'it stopped without saying why';
      turn
        ..lastError = error
        ..lastEngine = engineId;
      if (_sessions.byId(sessionId) case final session?) _logFailure(session, engineId, error);
      c.items.removeRange(turn.start, c.items.length);
      if (limited) _meter.markDown(engineId);
      unawaited(_dispatch(sessionId, turn));
    } else {
      // It had started working; running it again elsewhere could do things twice.
      c.items.add(Notice('I stopped partway through. Send the message again to go on.'));
      c.busy = false;
      _turns.remove(sessionId);
      _persist(sessionId);
      _next(sessionId);
    }
    notifyListeners();
  }

  EngineRun? _active(String sessionId) {
    final id = _turns[sessionId]?.engineId;
    return id == null ? null : _runs[_key(sessionId, id)];
  }

  @override
  Future<Result<void>> rewind(Session session, int index, String text) async {
    final c = of(session.id);
    if (c.busy) return .error(Exception('Still working on the last message.'));
    if (index < 0 || index >= c.items.length || c.items[index] is! UserMessage) {
      return .error(Exception('No message of yours at $index'));
    }
    // The engines' own threads hold what is being taken back and cannot be cut,
    // so each starts afresh and is handed the conversation up to here.
    await stop(session.id);
    final attachments = (c.items[index] as UserMessage).attachments;
    // What came after stays, as a version of its own to go back to.
    _branching[session.id] = branchAt(c.items, index);
    final fresh = session.copyWith(threads: const {});
    await _sessions.save(fresh);
    await _persist(session.id);
    notifyListeners();
    return send(_sessions.byId(session.id) ?? fresh, text, attachments: attachments);
  }

  @override
  Future<Result<void>> showBranch(Session session, int index, int to) async {
    final c = of(session.id);
    if (c.busy) return .error(Exception('Still working on the last message.'));
    if (!switchBranch(c.items, index, to)) return .error(Exception('No such version'));
    // The engines' threads hold the version left behind: each starts afresh
    // and is handed this one when next asked.
    await stop(session.id);
    await _sessions.save(session.copyWith(threads: const {}));
    await _persist(session.id);
    notifyListeners();
    return const .ok(null);
  }

  @override
  void interrupt(String sessionId) {
    of(sessionId).stoppedByYou = of(sessionId).busy;
    if (_release(sessionId)) return;
    _active(sessionId)?.interrupt();
  }

  @override
  void answerPermission(String sessionId, PermissionPrompt prompt, PermissionAnswer answer) {
    if (prompt.decision == .waiting) return _answerHeld(sessionId, prompt, yes: answer != .deny);
    _answerWaits.remove(prompt)?.cancel();
    final run = _active(sessionId);
    if (run == null || prompt.decision != .pending) return;
    run.answer(prompt, answer);
    prompt.decision = switch (answer) {
      .allow => .allowed,
      .allowForSession => .allowedAlways,
      .deny => .denied,
    };
    notifyListeners();
  }

  @override
  void answerQuestion(String sessionId, PermissionPrompt prompt) {
    if (prompt.decision == .waiting) {
      prompt.decision = .allowed;
      final answers = [for (final e in prompt.answers.entries) '- ${e.key} ${e.value}'];
      unawaited(
        _tell(
          sessionId,
          'My answers to what you asked earlier:\n${answers.join('\n')}\n'
          'Where they differ from what you chose, change course to match.',
        ),
      );
      notifyListeners();
      return;
    }
    _answerWaits.remove(prompt)?.cancel();
    final run = _active(sessionId);
    if (run == null || prompt.decision != .pending) return;
    run.answerQuestion(prompt);
    prompt.decision = .allowed;
    notifyListeners();
  }

  @override
  Future<void> setLevel(String sessionId, PermissionLevel level) async {
    for (final e in _engines.engines) {
      final key = _key(sessionId, e.info.id);
      final run = _runs[key];
      if (run == null) continue;
      if (e.info.liveModeSwitch) {
        run.setLevel(level == .readOnly ? PermissionLevel.readOnly : PermissionLevel.ask);
      } else {
        // Takes the level at launch: the next message starts it again.
        await _close(key);
      }
    }
  }

  Future<void> _close(String key) async {
    final run = _runs.remove(key);
    await _subscriptions.remove(key)?.cancel();
    await run?.close();
  }

  @override
  Future<Result<String>> explain(String sessionId, ToolCall call) async {
    final command = PermissionRule.plainCommand('${call.input['command'] ?? ''}');
    if (command.trim().isEmpty) return .error(Exception('No command to explain'));
    final answer = await _explainer.explain(command);
    if (answer == null) {
      return .error(
        Exception(
          "I couldn't explain this right now. Check your connection, or set up a model on ${Desktop.current.thisComputer} in Settings.",
        ),
      );
    }
    call.explanation = answer;
    await _persist(sessionId);
    notifyListeners();
    return .ok(answer);
  }

  @override
  void stopTask(String sessionId, String taskId) {
    for (final e in _engines.engines) {
      _runs[_key(sessionId, e.info.id)]?.stopTask(taskId);
    }
  }

  @override
  Future<void> stop(String sessionId) async {
    _turns.remove(sessionId);
    // Closing the agents ends what they left running.
    void mark(Iterable<ToolCall> calls) {
      for (final call in calls) {
        if (call.background?.status == .running) call.background!.status = .stopped;
        mark(call.children);
      }
    }

    mark(of(sessionId).items.whereType<ToolCall>());
    of(sessionId)
      ..busy = false
      ..thinking = false;
    notifyListeners();
    for (final key in _runs.keys.where((k) => k.startsWith('$sessionId/')).toList()) {
      await _close(key);
    }
  }

  @override
  Future<void> forget(String sessionId) async {
    await stop(sessionId);
    _conversations.remove(sessionId);
  }

  @override
  Future<void> copy(String from, String to, {required int upTo, required String note}) async {
    await load(from);
    final source = of(from).items;
    final target = of(to)
      ..loaded = true
      ..items.clear();
    // Copies, not the same items: the two conversations go their own ways.
    for (final i in source.take((upTo + 1).clamp(0, source.length))) {
      target.items.add(ChatItem.fromJson(i.toJson()));
    }
    target.items.add(Notice(note));
    await _persist(to);
    if (!_disposed) notifyListeners();
  }

  @override
  Future<void> adopt(String to, List<ChatItem> items, {required String note}) async {
    of(to)
      ..loaded = true
      ..items.clear()
      ..items.addAll(items)
      ..items.add(Notice(note));
    await _persist(to);
    if (!_disposed) notifyListeners();
  }

  Future<void> _persist(String sessionId) => _storage.write(
    'transcripts/$sessionId.json',
    of(sessionId).items.map((i) => i.toJson()).toList(),
  );

  bool _disposed = false;

  /// Nothing reaches listeners once disposed: work that ends afterwards
  /// (a command, a process's last words) still finishes, unheard.
  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    for (final t in [..._held.values, ..._answerWaits.values]) {
      t.cancel();
    }
    // Processes outlive this object by a moment; nothing they say may reach it.
    for (final s in _subscriptions.values) {
      unawaited(s.cancel());
    }
    for (final r in _runs.values) {
      unawaited(r.close());
    }
    super.dispose();
  }
}
