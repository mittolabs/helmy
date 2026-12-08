import 'package:flutter/foundation.dart';

import '../../../data/repositories/attention_repository.dart';
import '../../../data/repositories/conversation_repository.dart';
import '../../../data/repositories/session_repository.dart';
import '../../../data/repositories/settings_repository.dart';
import '../../../domain/opens.dart';
import '../../../domain/models/session.dart';
import '../../../domain/models/settings.dart';
import '../../../utils/command.dart';
import '../../../utils/result.dart';
import '../../../utils/platform.dart';
import '../../../data/repositories/project_repository.dart';
import '../../../data/services/fixes.dart';
import '../../../domain/problem.dart';
import '../../../domain/models/chat_item.dart';
import '../../../domain/helmy_voice.dart';
import '../../../utils/diffs.dart';
import '../../../utils/format.dart';

import 'dart:async';
import 'dart:io';

import '../../../data/repositories/chat_repository.dart';
import '../../../data/repositories/ship_repository.dart';
import '../../../data/services/pull_requests.dart';
import '../../../data/services/engines/attachments.dart';
import '../../../domain/models/chat.dart';
import '../../../data/services/machine_load.dart';
import '../../../data/services/remote/remote_crypto.dart';
import '../../../data/services/remote/remote_link.dart';

enum SessionActivity { idle, working, needsYou, unread }

class SidebarViewModel extends ChangeNotifier {
  /// The app's chat list, for what opens over the app outside its shell
  /// (Settings, whose Archive lists the chats put away).
  static SidebarViewModel? current;

  new({
    required this._sessions,
    required this._conversations,
    required this._settings,
    this._attention,
    this._projects,
    this._chats,
    this._fixes,
    ShipRepository? ship,
    this._prs,
  }) : _ship = ship {
    current = this;
    _sessions.addListener(_checkGitHub);
    unawaited(_checkGitHub());
    // A chat whose pull request merged is done with, unless something in it
    // still goes on.
    _mergedSub = ship?.merged.listen((id) => unawaited(_onMerged(id)));
    _attention?.addListener(_onConversations);
    _chats?.addListener(notifyListeners);
    _sessions.addListener(notifyListeners);
    _settings.addListener(notifyListeners);
    _conversations.addListener(_onConversations);
    // Working copies and checkouts kept in order: now, then now and again.
    unawaited(_tidy());
    _tidyTimer = Timer.periodic(const Duration(minutes: 10), (_) {
      unawaited(_tidy());
      unawaited(settleIdle());
    });
    // Once the list has been read.
    _firstSettle = Timer(const Duration(seconds: 5), () => unawaited(settleIdle()));
    create = Command0(_create);
    delete = Command1(_delete);
  }

  final SessionRepository _sessions;
  final ConversationRepository _conversations;
  final SettingsRepository _settings;
  final AttentionRepository? _attention;
  final ProjectRepository? _projects;
  final Fixes? _fixes;

  /// Opens the system's own pane for allowing notifications.
  Future<void> allowNotifications() async => _fixes?.apply(Fix.allowNotifications);

  late final Command0<Session> create;

  /// A new session where [defaultFolder] says; in no project, a folder of
  /// its own that Helmy keeps, made once its id is known.
  Future<Result<Session>> _create() async {
    final root = scratchRoot;
    if (_settings.settings.folderMode == .none && root != null) {
      final made = await _sessions.create(cwd: homeDir, level: .ask);
      if (made case Ok(value: final s)) {
        final dir = Directory('$root/${s.id}');
        await dir.create(recursive: true);
        final moved = s.copyWith(cwd: dir.path);
        return switch (await _sessions.save(moved)) {
          Ok() => .ok(moved),
          Error(:final error) => .error(error),
        };
      }
      return made;
    }
    return _sessions.create(
      cwd: defaultFolder,
      level: await _projects?.levelFor(defaultFolder) ?? .ask,
    );
  }

  /// A new session in [cwd], at that project's permissions.
  Future<Result<Session>> createIn(String cwd) async =>
      _sessions.create(cwd: cwd, level: await _projects?.levelFor(cwd) ?? .ask);
  late final Command1<void, String> delete;

  final Map<String, SessionActivity> _activity = {};

  /// Every session but side chats, which show only beside their session.
  List<Session> get sessions => [
    for (final s in _sessions.sessions)
      if (s.sideOf == null) s,
  ];

  AppSettings get settings => _settings.settings;
  Future<void> updateSettings(AppSettings s) => _settings.save(s);

  /// The sessions the list shows, pinned first, in the order settings ask for.
  List<Session> get shown {
    final s = settings;
    final since = s.recency.within == null ? null : DateTime.now().subtract(s.recency.within!);
    final list = _sessions.sessions
        // Side chats show only beside their session.
        .where((x) => x.sideOf == null)
        // A new chat with nothing sent or written is not a chat yet: it
        // joins the list with its first message, or under Drafts with words.
        .where(
          (x) =>
              !x.blank || _conversations.of(x.id).busy || _conversations.of(x.id).items.isNotEmpty,
        )
        .where(
          (x) => switch (s.show) {
            // A snoozed session stays out until it is due, unless it wants you
            // or is working before then.
            .active => !x.archived && (!x.snoozed || _calling(x.id)),
            .archived => x.archived,
            .all => true,
          },
        )
        // Pinned sessions stay listed however old they are.
        .where((x) => since == null || x.pinned || x.updatedAt.isAfter(since))
        .toList();
    int byOrder(Session a, Session b) => switch (s.sort) {
      .recent => b.updatedAt.compareTo(a.updatedAt),
      .name => a.title.toLowerCase().compareTo(b.title.toLowerCase()),
    };
    list.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return byOrder(a, b);
    });
    return list;
  }

  /// [shown] in groups. First what wants you (an approval, or an answer you
  /// have not seen), then what is working, each only when there is any; then
  /// the rest, in one group or one per folder.
  List<({String? label, String? folder, List<Session> sessions})> get groups {
    // Settled chats are in their own section, at the bottom.
    final list = settings.show == .active ? shown.where((x) => !isSettled(x)).toList() : shown;
    // A chat is one row: all its threads go where its busiest one would.
    final ofChat = <String, List<Session>>{};
    for (final x in list) {
      (ofChat[_key(x)] ??= []).add(x);
    }
    SessionActivity chatActivity(Session x) => activityOfAll(ofChat[_key(x)]!);
    final wants = [
      for (final x in list)
        if (chatActivity(x) case SessionActivity.needsYou || SessionActivity.unread) x,
    ];
    final working = [
      for (final x in list)
        if (chatActivity(x) == SessionActivity.working) x,
    ];
    // New chats with words written and nothing sent yet: kept at the top,
    // to finish or delete.
    final drafts = [
      for (final x in list)
        if (x.untitled && x.hasDraft && chatActivity(x) == .idle) x,
    ];
    final rest = [
      for (final x in list)
        if (!wants.contains(x) && !working.contains(x) && !drafts.contains(x)) x,
    ];
    // What needs you first, then what is working: a chat just started stays
    // in sight, above however many older or imported chats there are.
    final out = <({String? label, String? folder, List<Session> sessions})>[
      if (drafts.isNotEmpty) (label: 'Drafts', folder: null, sessions: drafts),
      if (wants.isNotEmpty) (label: 'Needs you', folder: null, sessions: wants),
      if (working.isNotEmpty) (label: 'Working', folder: null, sessions: working),
    ];
    if (settings.group == .none) {
      if (rest.isNotEmpty || out.isEmpty) {
        out.add((label: out.isEmpty ? null : 'Everything else', folder: null, sessions: rest));
      }
      return out;
    }
    // A chat under the folder its latest thread works in.
    final byFolder = <String, List<Session>>{};
    final folderOf = <String, String>{};
    for (final x in rest) {
      final folder = folderOf.putIfAbsent(_key(x), () => x.cwd);
      byFolder.putIfAbsent(folder, () => []).add(x);
    }
    // Pinned projects' folders first, the rest as they come.
    final folders = byFolder.entries.toList();
    final pinned = [
      for (final e in folders)
        if (settings.projectAt(e.key).pinned) e,
    ];
    return [
      ...out,
      for (final e in [...pinned, ...folders.where((e) => !pinned.contains(e))])
        (label: null, folder: e.key, sessions: e.value),
    ];
  }

  /// Each chat in the order the list shows them, by the thread it opens
  /// to, for ⌘1 to ⌘9.
  List<Session> get inOrder => [
    for (final g in groups)
      for (final e in entriesOf(g.sessions)) e.threads.first,
  ];

  /// The chat [s] is in, as a key: its chat, or itself when it has none.
  static String _key(Session s) => s.chatId ?? s.id;

  bool isUnread(String id) => _attention?.isUnread(id) == true;

  /// Another session finished or needs you, while Helmy is in front.

  /// Helmy's notifications are on, but the system blocks them.
  bool get notificationsBlocked => _attention?.notificationsBlocked ?? false;

  /// Notifications off in Helmy, for someone who does not want them after all.
  Future<void> turnOffNotifications() => updateSettings(settings.copyWith(notify: false));

  /// Settles a finished session you do not need to open.
  void markRead(String id) => _attention?.markRead(id);

  /// The session last archived, for undo.
  Session? lastArchived;

  Future<void> undoArchive() async {
    final s = lastArchived;
    if (s == null) return;
    lastArchived = null;
    final now = _sessions.byId(s.id);
    if (now != null) await _sessions.save(now.copyWith(archived: false));
  }

  /// Every session with its conversation as text, for the search palette.
  /// Every chat with its words, the ones opened most lately first (as T3
  /// Code ranks its search); the list's order where none has been opened.
  Future<List<(Session, String)>> searchIndex() async {
    final now = DateTime.now();
    final ranked = [
      for (final (i, s) in sessions.indexed)
        (i: i, s: s, score: openScore(s.opens, s.openedAt, now)),
    ]..sort((a, b) => b.score == a.score ? a.i.compareTo(b.i) : b.score.compareTo(a.score));
    return [for (final r in ranked) (r.s, await _conversations.searchText(r.s.id))];
  }

  /// Wants you or is working: back in the list even while snoozed.
  bool _calling(String id) =>
      const {SessionActivity.needsYou, SessionActivity.working}.contains(activityOf(id));

  /// Out of the list until [until], then back as needing you.
  Future<void> snooze(Session s, DateTime until) {
    lastSnoozed = s;
    return _sessions.save(s.copyWith(snoozedUntil: until, pinned: false));
  }

  /// The session last snoozed, for undo.
  Session? lastSnoozed;

  Future<void> undoSnooze() async {
    final s = lastSnoozed;
    if (s == null) return;
    lastSnoozed = null;
    final now = _sessions.byId(s.id);
    if (now != null) await _sessions.save(now.copyWith(wake: true, pinned: s.pinned));
  }

  /// Back in the list now.
  Future<void> wake(Session s) => _sessions.save(s.copyWith(wake: true));

  /// When "until tomorrow" ends: 9 in the morning.
  /// When a chat set aside waiting is looked at again, from [from]: the
  /// snooze choices, said for waiting ("Until tomorrow"), tomorrow first,
  /// as it is the usual one.
  static List<(String, DateTime)> waitChoices([DateTime? from]) {
    final all = [
      for (final (label, at) in snoozeChoices(from))
        (
          label
              .replaceFirst('Snooze ', '')
              .replaceFirstMapped(RegExp('^.'), (m) => m[0]!.toUpperCase()),
          at,
        ),
    ];
    return [
      ...all.where((c) => c.$1 == 'Until tomorrow'),
      ...all.where((c) => c.$1 != 'Until tomorrow'),
    ];
  }

  /// The snooze choices from [now]: in an hour, in three, this evening
  /// while it is still ahead, tomorrow morning, and Monday morning.
  static List<(String, DateTime)> snoozeChoices([DateTime? from]) {
    final now = from ?? DateTime.now();
    final evening = DateTime(now.year, now.month, now.day, 18);
    final monday = DateTime(now.year, now.month, now.day + (8 - now.weekday), 9);
    return [
      ('Snooze for an hour', now.add(const Duration(hours: 1))),
      ('Snooze for 3 hours', now.add(const Duration(hours: 3))),
      if (evening.difference(now) > const Duration(hours: 1))
        ('Snooze until this evening', evening),
      ('Snooze until tomorrow', tomorrowMorning(now)),
      if (now.weekday < 5) ('Snooze until Monday', monday),
    ];
  }

  static DateTime tomorrowMorning([DateTime? from]) {
    final now = from ?? DateTime.now();
    return DateTime(now.year, now.month, now.day + 1, 9);
  }

  Future<void> setPinned(Session s, bool pinned) => _sessions.save(s.copyWith(pinned: pinned));

  Future<void> setArchived(Session s, bool archived) async {
    lastArchived = archived ? s : null;
    await _sessions.save(s.copyWith(archived: archived, pinned: archived ? false : null));
    // Archived, its copy can go (it comes back when the session is opened).
    if (archived && s.ownCopy) unawaited(_tidy());
  }

  Timer? _tidyTimer, _firstSettle;
  bool _tidying = false;

  Future<void> _tidy() async => tidyNow();

  /// Tidies threads' copies now: those archived, merged, of no thread, and
  /// (as set) of settled chats. What was done; empty when nothing was, or
  /// a tidy was already under way.
  Future<List<String>> tidyNow() async {
    final projects = _projects;
    if (projects == null || _tidying) return const [];
    _tidying = true;
    try {
      // Never a copy a session is working in right now.
      final working = {
        for (final s in _sessions.sessions)
          if (_conversations.of(s.id).busy) s.id,
      };
      final settled = {
        if (settings.tidySettled)
          for (final s in _sessions.sessions)
            if (s.chatId != null && (_chats?.byId(s.chatId!)?.settled ?? false)) s.id,
      };
      return await projects.tidy(_sessions.sessions, working: working, settled: settled);
    } on Object {
      // Tried again next time.
      return const [];
    } finally {
      _tidying = false;
    }
  }

  /// Where a new session starts, when in a project: the folder last worked
  /// in or the one set in settings, else home. It can be changed from the
  /// session itself, so nothing is asked up front.
  String get defaultFolder {
    final s = _settings.settings;
    final home = homeDir;
    if (s.folderMode == .fixed && s.fixedFolder != null) return s.fixedFolder!;
    return _sessions.sessions.firstOrNull?.cwd ?? home;
  }

  SessionActivity activityOf(String id) => _activity[id] ?? .idle;

  // The list is of chats (decision 0014): each row a chat, its threads
  // inside it, in the conversation.

  final ChatRepository? _chats;

  /// [sessions] (a section of the list, in its order) as chats: each once,
  /// where its first thread was, with its threads in that order (the one it
  /// opens to first).
  List<({Chat? chat, List<Session> threads})> entriesOf(List<Session> sessions) {
    final byChat = <String, List<Session>>{};
    for (final s in sessions) {
      (byChat[_key(s)] ??= []).add(s);
    }
    return [for (final e in byChat.entries) (chat: _chats?.byId(e.key), threads: e.value)];
  }

  /// What a chat's row is called: its title, else its latest thread's.
  String titleOf(({Chat? chat, List<Session> threads}) e) => e.chat?.title ?? e.threads.first.title;

  // What is done to a row is done to the chat: every thread in it.

  /// The threads of the chat [s] is in, side chats too; [s] alone when it is
  /// in none.
  List<Session> chatOf(Session s) => s.chatId == null
      ? [s]
      : [
          for (final x in _sessions.sessions)
            if (x.chatId == s.chatId) x,
        ];

  void markChatRead(List<Session> threads) {
    for (final t in threads) {
      markRead(t.id);
    }
  }

  /// Marks a chat unread again, to come back to.
  void markChatUnread(List<Session> threads) {
    if (threads.isNotEmpty) _attention?.markUnread(threads.first.id);
  }

  Future<void> setChatPinned(List<Session> threads, bool pinned) async {
    for (final t in threads) {
      await setPinned(_sessions.byId(t.id) ?? t, pinned);
    }
  }

  Future<void> snoozeChat(List<Session> threads, DateTime until) async {
    final was = [for (final t in threads) _sessions.byId(t.id) ?? t];
    for (final t in was) {
      await _sessions.save(t.copyWith(snoozedUntil: until, pinned: false));
    }
    _undo = () async {
      for (final t in was) {
        final now = _sessions.byId(t.id);
        if (now != null) await _sessions.save(now.copyWith(wake: true, pinned: t.pinned));
      }
    };
  }

  Future<void> wakeChat(List<Session> threads) async {
    for (final t in threads) {
      await wake(_sessions.byId(t.id) ?? t);
    }
  }

  Future<void> setChatArchived(List<Session> threads, bool archived) async {
    final was = [for (final t in threads) _sessions.byId(t.id) ?? t];
    for (final t in was) {
      await _sessions.save(t.copyWith(archived: archived, pinned: archived ? false : null));
    }
    _undo = !archived
        ? null
        : () async {
            for (final t in was) {
              final now = _sessions.byId(t.id);
              if (now != null) {
                await _sessions.save(now.copyWith(archived: false, pinned: t.pinned));
              }
            }
          };
    if (archived && was.any((t) => t.ownCopy)) unawaited(_tidy());
  }

  Future<void> deleteChat(List<Session> threads) async {
    for (final t in threads) {
      await delete.execute(t.id);
    }
  }

  /// Takes back the last archive, snooze or settle (⌘Z).
  Future<void> undo() async {
    final u = _undo;
    _undo = null;
    if (u != null) {
      await u();
    } else {
      await undoArchive();
    }
  }

  Future<void> Function()? _undo;

  // Several chats at once: ⌘-click picks one more, ⇧-click a run of them;
  // then what is done is done to all of them.

  /// The chats picked, by the key of their chat.
  final picked = <String>{};
  String? _lastPicked;

  bool get picking => picked.isNotEmpty;

  /// Picks [s]'s chat, or lets it go; with [range], every chat from the last
  /// one picked to it, in the list's order.
  void pick(Session s, {bool range = false}) {
    final key = _key(_sessions.byId(s.id) ?? s);
    if (range && _lastPicked != null) {
      final order = [for (final t in inOrder) _key(t)];
      final a = order.indexOf(_lastPicked!), b = order.indexOf(key);
      if (a >= 0 && b >= 0) {
        picked.addAll(order.sublist(a < b ? a : b, (a < b ? b : a) + 1));
        notifyListeners();
        return;
      }
    }
    if (!picked.remove(key)) picked.add(key);
    _lastPicked = key;
    notifyListeners();
  }

  void clearPicks() {
    picked.clear();
    _lastPicked = null;
    notifyListeners();
  }

  bool isPicked(Session s) => picked.contains(_key(_sessions.byId(s.id) ?? s));

  /// Every picked chat's threads (side chats too), chat by chat.
  List<List<Session>> get _pickedChats => [
    for (final key in picked)
      [
        for (final x in _sessions.sessions)
          if (_key(x) == key) x,
      ],
  ].where((c) => c.isNotEmpty).toList();

  /// Does [each] to every picked chat, keeping one undo that takes all of
  /// them back; then lets them go.
  Future<void> _forPicked(Future<void> Function(List<Session> chat) each) async {
    final undos = <Future<void> Function()>[];
    for (final chat in _pickedChats) {
      _undo = null;
      await each(chat);
      if (_undo case final u?) undos.add(u);
    }
    _undo = undos.isEmpty
        ? null
        : () async {
            for (final u in undos) {
              await u();
            }
          };
    clearPicks();
  }

  Future<void> markPickedDone() => _forPicked((c) async {
    if (!busyChat(c)) await settleChat(c);
  });

  Future<void> snoozePicked(DateTime until) => _forPicked((c) => snoozeChat(c, until));

  Future<void> archivePicked() => _forPicked((c) => setChatArchived(c, true));

  Future<void> deletePicked() => _forPicked(deleteChat);

  /// Has Helmy name the picked chats afresh (a name the person gave stays).
  Future<void> renamePicked(Future<void> Function(String threadId) describe) =>
      _forPicked((c) async {
        final first = c.where((t) => t.sideOf == null).firstOrNull;
        final chatId = first?.chatId;
        if (first == null || chatId == null) return;
        await _chats?.forgetNaming(chatId);
        await describe(first.id);
      });

  int get pickedCount => picked.length;

  // Settled (the list as an inbox): a chat nothing in waits on goes to the
  // bottom, until something new happens in it. By hand, when its pull
  // request merges, or after three days untouched.

  /// Whether the chat [s] is in is settled.
  bool isSettled(Session s) => s.chatId != null && (_chats?.byId(s.chatId!)?.settled ?? false);

  /// The settled chats, last worked in first: shown under Settled, in the
  /// list of what is active.
  List<({Chat? chat, List<Session> threads})> get settled {
    if (settings.show != .active) return const [];
    final list = shown.where(isSettled).toList()
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    return entriesOf(list);
  }

  /// Chats set aside, waiting on something outside them (or snoozed): out
  /// of the list but in sight, under Waiting, the soonest back first.
  List<({Chat? chat, List<Session> threads})> get waiting {
    if (settings.show != .active) return const [];
    final list =
        _sessions.sessions
            .where((x) => x.sideOf == null && !x.archived && x.snoozed && !_calling(x.id))
            .toList()
          ..sort((a, b) => a.snoozedUntil!.compareTo(b.snoozedUntil!));
    return entriesOf(list);
  }

  /// Waiting shown open.
  bool waitingOpen = false;

  void toggleWaiting() {
    waitingOpen = !waitingOpen;
    notifyListeners();
  }

  /// Sets the chat of [threads] aside, waiting on [reason], until [until].
  Future<void> waitChat(List<Session> threads, String reason, DateTime until) async {
    final was = [for (final t in threads) _sessions.byId(t.id) ?? t];
    for (final t in was) {
      await _sessions.save(
        t.copyWith(waitingOn: reason, waitOffer: '', snoozedUntil: until, pinned: false),
      );
    }
    _undo = () async {
      for (final t in was) {
        final now = _sessions.byId(t.id);
        if (now != null) {
          await _sessions.save(
            now.copyWith(
              wake: true,
              waitingOn: t.waitingOn ?? '',
              waitOffer: t.waitOffer ?? '',
              pinned: t.pinned,
            ),
          );
        }
      }
    };
    notifyListeners();
  }

  /// What a chat set aside waits on, and when it comes back, for its row:
  /// "Debby to say which project · back tomorrow at 9:00 AM".
  static String? waitingLine(Session s, {DateTime? now}) {
    final until = s.snoozedUntil;
    final at = now ?? DateTime.now();
    final back = until != null && until.isAfter(at) ? 'back ${whenSaid(until, now: at)}' : null;
    if (s.waiting) return [s.waitingOn!, ?back].join(' · ');
    return back == null ? null : 'Snoozed, $back';
  }

  /// Settled shown open, and all of it rather than the latest ten.
  bool settledOpen = false, settledAll = false;

  void toggleSettled() {
    settledOpen = !settledOpen;
    if (!settledOpen) settledAll = false;
    notifyListeners();
  }

  void showAllSettled() {
    settledAll = true;
    notifyListeners();
  }

  /// Something in the chat waits on you or is working: it cannot be settled.
  bool busyChat(List<Session> threads) =>
      const {SessionActivity.needsYou, SessionActivity.working}.contains(activityOfAll(threads));

  /// Settles the chat of [threads]: its threads read, the chat at the bottom.
  /// The person's other computers (Settings, Phone), by name, each with
  /// its pairing link.
  List<({String name, String link})> get computers => [
    for (final c in _settings.settings.computers)
      if (Pairing.parse(c) case final p?) (name: p.name, link: c),
  ];

  /// Moves [s] to the computer paired by [link]: its conversation becomes a
  /// new chat there, in the same project when that computer has it, and this
  /// one is marked done with a line saying where it went. Null when moved;
  /// otherwise what went wrong, in plain words.
  Future<String?> moveChat(Session s, String link, {RemoteLink Function(Pairing)? linkFor}) async {
    final p = Pairing.parse(link);
    if (p == null) {
      return "That computer's pairing no longer reads: pair it again in Settings, Phone.";
    }
    if (_conversations.of(s.id).busy) return 'It is still working: move it once it stops.';
    await _conversations.load(s.id);
    final items = [for (final i in _conversations.of(s.id).items) i.toJson()];
    final remote = await originOf(s.repo ?? s.cwd);
    final there = (linkFor ?? RemoteLink.new)(p);
    try {
      await there.connect().timeout(const Duration(seconds: 10));
      final moved = await there.moveChat(
        title: s.title,
        items: items,
        from: Platform.localHostname,
        cwd: s.repo ?? s.cwd,
        remote: remote,
      );
      if (moved == null) {
        return '${p.name} did not answer: is Helmy open there, with Phone on?';
      }
      _conversations.note(
        s.id,
        moved.found
            ? 'Moved to ${p.name}: carry on there, in the same project.'
            : 'Moved to ${p.name}, which does not have this project: it starts in the folder '
                  'it last worked in there.',
      );
      await settleChat([_sessions.byId(s.id) ?? s]);
      return null;
    } on Object {
      return '${p.name} could not be reached: is Helmy open there, with Phone on?';
    } finally {
      there.dispose();
    }
  }

  Future<void> settleChat(List<Session> threads) async {
    final chats = _chats;
    final chatId = threads.firstOrNull?.chatId;
    if (chats == null || chatId == null) return;
    markChatRead(threads);
    await chats.settle(chatId);
    _undo = () => chats.unsettle(chatId);
    notifyListeners();
  }

  Future<void> unsettleChat(List<Session> threads) async {
    final chatId = threads.firstOrNull?.chatId;
    if (chatId != null) await _chats?.unsettle(chatId);
    notifyListeners();
  }

  /// How long untouched before a chat settles by itself, as set.
  Duration get idleSettles => Duration(days: settings.settleDays);

  /// Settles every chat untouched for [idleSettles]: none waiting on you,
  /// working, pinned, snoozed, or (as set) with a pull request open. Only
  /// when settings let it.
  Future<void> settleIdle({DateTime? now}) async {
    final chats = _chats;
    if (chats == null || !settings.settleOnItsOwn) return;
    final at = now ?? DateTime.now();
    for (final c in chats.chats.toList()) {
      if (c.settled) continue;
      final threads = chats.threadsOf(c.id);
      if (threads.isEmpty || threads.every((t) => t.archived)) continue;
      if (threads.any((t) => t.pinned || t.snoozed || t.waiting)) continue;
      if (settings.keepWithPr && threads.any((t) => _ship?.stateOf(t.id)?.pr?.state == 'OPEN')) {
        continue;
      }
      if (activityOfAll(threads) != .idle) continue;
      if (at.difference(chats.lastTouched(c.id)) < idleSettles) continue;
      await chats.settle(c.id, at: at);
    }
  }

  Future<void> _onMerged(String sessionId) async {
    final chats = _chats;
    final s = _sessions.byId(sessionId);
    if (chats == null || s?.chatId == null || !settings.settleOnItsOwn) return;
    if (busyChat(chats.threadsOf(s!.chatId!))) return;
    await chats.settle(s.chatId!);
  }

  StreamSubscription<String>? _mergedSub;

  // Pull requests are for people whose chats work in GitHub repositories:
  // the list shows them only then (⌘K finds them always).

  final PullRequests? _prs;

  /// Some chat works in a repository on GitHub.
  bool showPullRequests = false;

  /// The folders last asked about, so the same ones are not asked again.
  String? _gitHubAsked;

  Future<void> _checkGitHub() async {
    final prs = _prs;
    if (prs == null) return;
    final folders = {
      for (final s in _sessions.sessions)
        if (!s.archived) s.repo ?? s.cwd,
    }.toList()..sort();
    final key = folders.join('\n');
    if (key == _gitHubAsked) return;
    _gitHubAsked = key;
    final show = await prs.anyOnGitHub(folders);
    if (_disposed || show == showPullRequests) return;
    showPullRequests = show;
    notifyListeners();
  }

  /// The busiest of [threads]: one that needs you, else one working, else
  /// one unread.
  SessionActivity activityOfAll(List<Session> threads) {
    final ids = {for (final t in threads) t.id};
    final all = [
      for (final t in threads) activityOf(t.id),
      // Its background agents: one waiting on the person, or working, shows.
      for (final s in _sessions.sessions)
        if (s.agent && ids.contains(s.sideOf))
          if (activityOf(s.id) case final a when a != .unread) a,
    ];
    for (final a in [SessionActivity.needsYou, SessionActivity.working, SessionActivity.unread]) {
      if (all.contains(a)) return a;
    }
    return .idle;
  }

  /// What a session's row says under its title: what it waits on, what it
  /// is doing, or how its last answer began; and the lines its changes
  /// added and removed. Read from its conversation, from disk the first
  /// time the row shows.
  ({String text, int added, int removed}) lineOf(Session s, {String about = ''}) {
    final c = _conversations.of(s.id);
    if (!c.loaded) {
      // Read, the row is drawn again with it.
      unawaited(
        _conversations.load(s.id).then((_) {
          if (!_disposed) notifyListeners();
        }),
      );
      return (text: '', added: 0, removed: 0);
    }
    var added = 0, removed = 0;
    final seen = <String>{};
    for (final i in c.items.reversed) {
      if (i is! ToolCall) continue;
      for (final d in diffsOf(i)) {
        // Each file once, at its latest change.
        if (!seen.add(d.path)) continue;
        added += d.added;
        removed += d.removed;
      }
    }
    String text;
    if (c.pendingPrompts > 0) {
      text = 'Waiting for your approval';
    } else if (c.heldUntil != null) {
      text = 'Waiting for room';
    } else if (s.hasDraft && !c.busy) {
      text = 'Draft: ${s.draft!.trim().split('\n').first}';
    } else if (c.busy) {
      final step = c.items.whereType<ToolCall>().where((t) => !t.done).lastOrNull;
      text = step == null ? 'Working' : 'Working: ${toolLabel(step.name)}';
    } else if (_inBackground(c)) {
      // The turn is over, but something it started still runs: said, so the
      // chat does not look finished while it is not.
      text = 'Running in the background';
    } else if (about.isNotEmpty) {
      // What Helmy says the chat is about, once nothing live is to say.
      text = about;
    } else {
      final last = c.items
          .whereType<AssistantText>()
          .where((a) => a.text.trim().isNotEmpty)
          .lastOrNull;
      text = last == null ? '' : _plain(last.text);
    }
    return (text: text, added: added, removed: removed);
  }

  /// What a chat's preview shows, read from what is on disk (no model is
  /// asked): its brief, its last exchanges, pictures, pages and files.
  final ShipRepository? _ship;

  /// Short facts about a chat, true now, shown as chips while its row is
  /// hovered: its topic, how many threads, its folder, its pull request,
  /// what was attached, and until when it sleeps.
  List<String> chipsOf(List<Session> threads, {DateTime? now}) {
    final latest = threads.first;
    final chat = latest.chatId == null ? null : _chats?.byId(latest.chatId!);
    final count = threads.where((x) => x.sideOf == null).length;
    final folders = {for (final x in threads) projectName(x.ownCopy ? x.repo! : x.cwd)};
    final pr = [for (final x in threads) _ship?.stateOf(x.id)?.pr].nonNulls.firstOrNull;
    var pictures = 0, files = 0;
    for (final x in threads) {
      for (final m in _conversations.of(x.id).items.whereType<UserMessage>()) {
        for (final a in m.attachments) {
          imageTypes.containsKey(a.split('.').last.toLowerCase()) ? pictures++ : files++;
        }
      }
    }
    final until = latest.snoozedUntil;
    final at = now ?? DateTime.now();
    String plural(int n, String one) => '$n $one${n == 1 ? '' : 's'}';
    return [
      if (chat?.topic case final topic? when topic.isNotEmpty) topic,
      if (count > 1) plural(count, 'thread'),
      ...folders.where((f) => f != 'No project'),
      if (pr != null)
        switch (pr.state) {
          'MERGED' => 'Merged',
          'CLOSED' => 'PR closed',
          _ => 'PR #${pr.number}',
        },
      if (pictures > 0) plural(pictures, 'picture'),
      if (files > 0) plural(files, 'file'),
      if (latest.waiting) 'Waiting on ${latest.waitingOn}',
      if (until != null && until.isAfter(at)) 'Back ${whenSaid(until, now: at)}',
    ];
  }

  ChatPreview previewOf(List<Session> threads) {
    final latest = threads.first;
    final items = _conversations.of(latest.id).items;
    final exchanges = <({String asked, String answered})>[];
    String? asked;
    for (final i in items) {
      if (i is UserMessage && i.text.trim().isNotEmpty) {
        asked = i.text.trim().split('\n').first;
      } else if (i is AssistantText && asked != null && i.text.trim().isNotEmpty) {
        exchanges.add((asked: asked, answered: _plain(i.text)));
        asked = null;
      }
    }
    final images = <String>[];
    final links = <String>{};
    final markdownImage = RegExp(r'!\[[^\]]*\]\(([^)\s]+)\)');
    final link = RegExp(r'https?://[^\s)>\]]+');
    for (final t in threads) {
      for (final i in _conversations.of(t.id).items) {
        if (i is ImageItem) images.add(i.path);
        if (i is UserMessage) {
          images.addAll(i.attachments.where(_isPicture));
        }
        if (i is AssistantText) {
          for (final m in markdownImage.allMatches(i.text)) {
            if (_isPicture(m[1]!)) images.add(m[1]!);
          }
          for (final m in link.allMatches(i.text)) {
            if (!_isPicture(m[0]!)) links.add(Uri.tryParse(m[0]!)?.host ?? m[0]!);
          }
        }
      }
    }
    final changes = lineOf(latest);
    return (
      folders: {for (final t in threads) tildePath(t.repo ?? t.cwd)}.toList(),
      exchanges: exchanges.reversed.take(2).toList().reversed.toList(),
      images: images.reversed.where((p) => !p.startsWith('http')).toSet().take(4).toList(),
      links: links.take(3).toList(),
      added: changes.added,
      removed: changes.removed,
    );
  }

  static bool _isPicture(String path) =>
      RegExp(r'\.(png|jpe?g|gif|webp|heic)$', caseSensitive: false).hasMatch(path);

  /// The first line of [markdown], as words: no marks, links or code.
  static String _plain(String markdown) {
    final line = markdown
        .split('\n')
        .map((l) => l.trim())
        .firstWhere(
          (l) => l.isNotEmpty && !l.startsWith('```') && !l.startsWith('|'),
          orElse: () => '',
        );
    return line
        .replaceAllMapped(RegExp(r'!?\[([^\]]*)\]\([^)]*\)'), (m) => m[1] ?? '')
        .replaceAll(RegExp(r'[*_`#>]+'), '')
        .replaceAll(RegExp(r'^\s*[-+]\s+'), '')
        .trim();
  }

  /// Whether a step of [c] still runs in the background, after its turn.
  static bool _inBackground(Conversation c) =>
      c.items.whereType<ToolCall>().any((t) => t.background?.status == .running);

  void _onConversations() {
    var changed = false;
    for (final s in _sessions.sessions) {
      final c = _conversations.of(s.id);
      final a = c.pendingPrompts > 0
          ? SessionActivity.needsYou
          : c.busy || _inBackground(c)
          ? SessionActivity.working
          : _attention?.isUnread(s.id) == true
          ? SessionActivity.unread
          : SessionActivity.idle;
      if (_activity[s.id] != a) {
        _activity[s.id] = a;
        changed = true;
        // Something new in a settled chat brings it back.
        if (a != .idle && isSettled(s)) unawaited(_chats!.unsettle(s.chatId!));
      }
    }
    // Stream deltas arrive many times a second; only repaint the list when a
    // status actually changes.
    if (changed) notifyListeners();
  }

  Future<Result<void>> _delete(String id) async {
    final session = _sessions.byId(id);
    await _conversations.forget(id);
    // Its own working copy goes with it, unless it holds uncommitted work;
    // its branch stays either way.
    if (session != null && session.ownCopy) {
      await _projects?.removeCopy(session.repo!, session.cwd);
    }
    return _sessions.delete(id);
  }

  bool _disposed = false;

  @override
  void dispose() {
    if (current == this) current = null;
    _disposed = true;
    _tidyTimer?.cancel();
    _firstSettle?.cancel();
    unawaited(_mergedSub?.cancel());
    _sessions.removeListener(notifyListeners);
    _settings.removeListener(notifyListeners);
    _conversations.removeListener(_onConversations);
    _attention?.removeListener(_onConversations);
    _chats?.removeListener(notifyListeners);
    _sessions.removeListener(_checkGitHub);
    super.dispose();
  }
}

/// What a chat's preview shows (see [SidebarViewModel.previewOf]).
typedef ChatPreview = ({
  List<String> folders,
  List<({String asked, String answered})> exchanges,
  List<String> images,
  List<String> links,
  int added,
  int removed,
});
