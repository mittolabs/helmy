import '../../core/key_bindings.dart';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../data/services/cli_locator.dart';
import '../../../data/services/connection_installer.dart';
import '../../../data/services/engines/acp/acp_registry.dart';
import '../../../data/services/engines/acp/acp_engine.dart';
import '../../../domain/models/work.dart';
import '../../../data/services/engines/engine_router.dart';

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../data/repositories/memory_repository.dart';
import '../../../data/repositories/settings_repository.dart';

import 'dart:io';

import '../../../data/services/chromium/chromium_service.dart';
import '../../../data/services/desktop_service.dart';
import '../../../data/services/engines/claude/claude_engine.dart';
import '../../../data/services/engines/codex/codex_engine.dart';
import '../../../data/services/engines/engine_registry.dart';
import '../../../data/services/engines/usage_meter.dart';
import '../../../domain/models/engine.dart';
import '../../../domain/models/memory.dart';
import '../../../domain/models/settings.dart';
import '../../../utils/command.dart';
import '../../../utils/result.dart';
import '../../../utils/platform.dart';
import '../../../data/services/connections_setup.dart';
import '../../../utils/format.dart';
import '../../../domain/models/session.dart';
import '../../../data/repositories/session_repository.dart';
import '../../../data/repositories/project_repository.dart';
import 'settings_index.dart';
import '../../core/file_actions.dart';
import '../../../domain/models/tool_server.dart';
import '../../../utils/paths.dart';

enum SettingsSection {
  general,
  you,
  appearance,
  preview,
  projects,
  agents,
  usage,
  skills,
  tools,
  learned,
  memory,
  data,
  storage,
  keyboard,
  phone,
  hands,
  vault,
  archive,
  about,
}

/// One engine as settings shows it: what it is, whether it can run, and what
/// it last said about its usage.
typedef AgentRow = ({
  EngineInfo info,
  bool enabled,
  // Turned off with its switch: listed, but no messages go to it.
  bool paused,
  String? problem,
  Usage? usage,
  DateTime? downUntil,
});

class SettingsViewModel extends ChangeNotifier {
  new({
    required this._settings,
    required this._engines,
    required this._meter,
    required this._memory,
  }) {
    _settings.addListener(notifyListeners);
    _meter.addListener(notifyListeners);
    save = Command1(_save);
    remove = Command0(_remove);
    _checkEngines();
    loadMemory();
  }

  final SettingsRepository _settings;
  final EngineRegistry _engines;
  final UsageMeter _meter;
  final MemoryRepository _memory;

  SettingsSection section = .general;

  void show(SettingsSection s) {
    section = s;
    query = '';
    target = null;
    notifyListeners();
  }

  /// What is typed in the search box. While it is not empty the list beside
  /// the page shows what matches, and the page follows the one picked.
  String query = '';

  /// The page names, for matching a search against them: set by the screen.
  String Function(SettingsSection) pageName = (s) => s.name;

  /// What matches [query], best first.
  List<SettingEntry> get results => searchSettings(query, pageName);

  /// Which result is picked: moved with ↑ and ↓.
  int picked = 0;

  /// The setting the page brings into view and lights up, and a count that
  /// changes each time it is asked for (the same one twice lights it twice).
  String? target;
  int targetTick = 0;

  /// Its control takes the keyboard when it comes into view: true once the
  /// search is done with, false while only looking through the results.
  bool focusTarget = false;

  void search(String q) {
    query = q;
    picked = 0;
    _follow(results.firstOrNull, focus: false);
  }

  /// Moves the pick by [by], the page following it.
  void move(int by) {
    final r = results;
    if (r.isEmpty) return;
    picked = (picked + by).clamp(0, r.length - 1);
    _follow(r[picked], focus: false);
  }

  /// Goes to [e] (else the picked result): the search is done with, the page
  /// shows it, lit, its control taking the keyboard.
  void choose([SettingEntry? e]) {
    final r = results;
    final to = e ?? (r.isEmpty ? null : r[picked.clamp(0, r.length - 1)]);
    if (to == null) return;
    query = '';
    _follow(to, focus: true);
  }

  void _follow(SettingEntry? e, {required bool focus}) {
    if (e != null) {
      section = e.section;
      target = e.title;
      targetTick++;
      focusTarget = focus;
    }
    notifyListeners();
  }

  // General.

  AppSettings get settings => _settings.settings;
  Future<void> update(AppSettings s) => _settings.save(s);

  // Projects.

  /// The sessions, for the projects they work in; set where the page is made.
  SessionRepository? sessions;

  /// Every repository a session has worked in, and every one set before,
  /// by its top folder, sorted by name.
  /// Which repository a folder is in; set where the page is made.
  ProjectRepository? projectsOf;

  Future<List<String>> projects() async {
    final found = <String>{...settings.projects.keys};
    for (final s in sessions?.sessions ?? const <Session>[]) {
      if (s.repo case final repo?) {
        found.add(repo);
      } else if (await projectsOf?.repoOf(s.cwd) case final repo?) {
        found.add(repo);
      }
    }
    return found.toList()..sort((a, b) => folderName(a).compareTo(folderName(b)));
  }

  /// Sets [repo]'s own settings; null for a field leaves it as everywhere.
  Future<void> setProject(
    String repo, {
    bool? ownCopies,
    PermissionLevel? level,
    bool? browser,
    String? icon,
    bool? pinned,
    String? workspace,
    bool clearOwn = false,
    bool clearLevel = false,
    bool clearWorkspace = false,
  }) {
    final now = settings.project(repo);
    final next = ProjectSettings(
      ownCopies: clearOwn ? null : ownCopies ?? now.ownCopies,
      level: clearLevel ? null : level ?? now.level,
      actions: now.actions,
      browser: browser ?? now.browser,
      icon: icon ?? now.icon,
      pinned: pinned ?? now.pinned,
      // Kept: a change to anything else must not drop the project's workspace.
      workspace: clearWorkspace ? null : workspace ?? now.workspace,
    );
    return update(settings.copyWith(projects: {...settings.projects, repo: next}));
  }

  // Agents.

  final Map<String, String?> _problems = {};
  final Map<String, Set<Capability>> _connections = {};

  /// What [engineId] is connected to, once asked; null while asking.
  Set<Capability>? connectionsOf(String engineId) => _connections[engineId];
  bool checked = false;

  /// The models Ollama has, or null when it is not running.
  List<String>? localModels;

  Future<void> _checkEngines() async {
    localModels = await CodexEngine.ollamaModels();
    // Engines that can say their usage without a message are asked now.
    for (final e in _engines.engines) {
      unawaited(e.readUsage().then((u) => _meter.report(e.info.id, u)));
      unawaited(
        e.connected().then((set) {
          _connections[e.info.id] = set;
          notifyListeners();
        }),
      );
    }
    for (final e in _engines.engines) {
      _problems[e.info.id] = await e.unavailableReason();
    }
    unawaited(_readWho());
    checked = true;
    notifyListeners();
    unawaited(checkVersions());
    unawaited(checkSetup());
  }

  // Adding, fixing and removing connections, here rather than in a setup
  // page of their own.

  /// Where each kind stands ('claude', 'codex', 'ollama'): installed,
  /// signed in, running. Absent until checked.
  final setupStates = <String, SetupState>{};

  Future<void> checkSetup() async {
    final s = setup;
    if (s == null) return;
    for (final c in await s.check()) {
      setupStates[c.id] = c.state;
    }
    notifyListeners();
  }

  /// The connection being added or fixed now: a kind, or an engine id.
  String? working;

  /// What [working] is doing while it installs, and how far along it is;
  /// null when it is not installing.
  InstallStep? installing;

  /// The engines that are one connection to add or remove: both of Ollama's,
  /// or the one account.
  List<String> groupOf(String engineId) => ConnectionsSetup.kindOf(engineId) == 'ollama'
      ? [
          for (final e in _engines.engines)
            if (ConnectionsSetup.kindOf(e.info.id) == 'ollama') e.info.id,
        ]
      : [engineId];

  /// The connections Helmy uses, in the list's order.
  List<AgentRow> get used => [
    for (final a in agents)
      if (a.enabled) a,
  ];

  /// Connections that were removed, to add back: one entry per group, by
  /// the id of its first engine and the name to show.
  List<({String id, String name})> get addable {
    final out = <({String id, String name})>[];
    final seen = <String>{};
    for (final a in agents) {
      if (a.enabled) continue;
      final group = groupOf(a.info.id);
      if (!seen.add(group.first)) continue;
      out.add((
        id: a.info.id,
        name: ConnectionsSetup.kindOf(a.info.id) == 'ollama' ? 'Ollama' : a.info.name,
      ));
    }
    return out;
  }

  /// Brings [kind] to ready on this computer: installs it if it is missing, then
  /// signs it in (or, for Ollama, starts it). Null when it is ready, else
  /// what stopped it, in Helmy's words.
  Future<String?> _ready(String kind) async {
    final s = setup;
    if (s == null) return "Helmy can't set connections up here.";
    await checkSetup();
    if (setupStates[kind] == .missing) {
      installing = (doing: 'Starting…', done: null);
      notifyListeners();
      final why = await s.install(
        kind,
        step: (step) {
          // Said when the words change: a megabyte at a time is plenty.
          if (step.doing == installing?.doing) return;
          installing = step;
          notifyListeners();
        },
      );
      installing = null;
      notifyListeners();
      if (why != null) return why;
      await checkSetup();
    }
    if (setupStates[kind] == .signedOut) {
      if (!await s.signIn(kind)) {
        return kind == 'ollama'
            ? "Ollama didn't start. Open it, then try again."
            : "Sign-in in the browser didn't finish. Try again when ready.";
      }
      await checkSetup();
    }
    return setupStates[kind] == .ready ? null : "It isn't ready yet. Try again in a moment.";
  }

  /// Adds back connection [engineId] (and the rest of its group), made ready
  /// first. Null when it was added, else why not.
  Future<String?> addConnection(String engineId) async {
    if (working != null) return null;
    working = engineId;
    notifyListeners();
    final kind = ConnectionsSetup.kindOf(engineId);
    // Another account of a kind is ready when its own sign-in is; only the
    // usual one is checked and fixed here.
    final why = kind == null || engineId.contains('-') && kind != 'ollama'
        ? null
        : await _ready(kind);
    if (why == null) {
      final off = {...settings.disabledEngines}..removeAll(groupOf(engineId));
      await update(settings.copyWith(disabledEngines: off));
      chosenAgent = engineId;
      await _checkEngines();
    }
    working = null;
    notifyListeners();
    return why;
  }

  /// What fixes [engineId]'s problem where it shows: 'Install', 'Sign in' or
  /// 'Start'; null when setup has nothing to fix.
  String? fixFor(String engineId) {
    final kind = ConnectionsSetup.kindOf(engineId);
    if (kind == null || engineId.contains('-') && kind != 'ollama') return null;
    return switch (setupStates[kind]) {
      .missing => 'Install',
      .signedOut => kind == 'ollama' ? 'Start' : 'Sign in',
      _ => null,
    };
  }

  /// Fixes [engineId] in place. Null when it worked, else why not.
  Future<String?> fixConnection(String engineId) async {
    final kind = ConnectionsSetup.kindOf(engineId);
    if (kind == null || working != null) return null;
    working = engineId;
    notifyListeners();
    final why = await _ready(kind);
    await _checkEngines();
    working = null;
    notifyListeners();
    return why;
  }

  /// Turns [engineId] on or off: off, no messages go to it, and nothing
  /// else changes (its sign-in, its install, its place in the list).
  Future<void> setPaused(String engineId, bool off) async {
    final paused = off
        ? {...settings.pausedEngines, engineId}
        : ({...settings.pausedEngines}..remove(engineId));
    await update(settings.copyWith(pausedEngines: paused));
  }

  /// Removes [engineId] from Helmy. An account Helmy added goes with its
  /// sign-in; any other stays installed and signed in on this Mac, so the
  /// tool still works outside Helmy, and can be added back.
  Future<void> removeConnection(String engineId) async {
    if (canRemove(engineId)) return removeAccount(engineId);
    final off = {...settings.disabledEngines, ...groupOf(engineId)};
    if (chosenAgent == engineId) chosenAgent = null;
    await update(settings.copyWith(disabledEngines: off));
  }

  // Versions: what is installed of each connection, and whether its maker
  // has a newer one.

  /// By kind ('claude', 'codex', 'ollama'): installed and newest, either
  /// null when it could not be found out. Absent until checked.
  final versions = <String, ({String? installed, String? latest})>{};

  /// The kinds being updated now.
  final updating = <String>{};

  /// The kinds of connection there are here, in the list's order.
  List<String> get kinds =>
      {for (final e in _engines.engines) ?ConnectionsSetup.kindOf(e.info.id)}.toList();

  /// Kinds with a newer version than the one installed.
  List<String> get outdated => [
    for (final k in kinds)
      if (versions[k] case (installed: final i?, latest: final l?)
          when ConnectionsSetup.newer(l, i))
        k,
  ];

  /// Counts each reading of a kind's version and each update: a check that
  /// was asked before an update and answers after it would put back the old
  /// version, so only the latest of them writes (seen as "Update all" leaving
  /// a connection listed as behind, 2026-11-05).
  final _versionReads = <String, int>{};

  Future<void> checkVersions() async {
    final s = setup;
    if (s == null) return;
    await Future.wait([
      for (final k in kinds)
        () async {
          final read = _versionReads[k] = (_versionReads[k] ?? 0) + 1;
          final (i, l) = await (s.installedVersion(k), s.latestVersion(k)).wait;
          if (_versionReads[k] != read) return;
          versions[k] = (installed: i, latest: l);
          notifyListeners();
        }(),
    ]);
  }

  /// Updates [kind]; false when the update did not run or failed.
  Future<bool> updateConnection(String kind) async {
    final s = setup;
    if (s == null || !updating.add(kind)) return false;
    notifyListeners();
    final ok = await s.update(kind);
    // Any check still on its way read the version from before this update.
    final read = _versionReads[kind] = (_versionReads[kind] ?? 0) + 1;
    final now = await s.installedVersion(kind);
    if (_versionReads[kind] == read) {
      versions[kind] = (installed: now, latest: versions[kind]?.latest);
    }
    updating.remove(kind);
    notifyListeners();
    return ok;
  }

  /// Updates every connection with a newer version; how many did.
  Future<int> updateAll() async {
    var n = 0;
    for (final k in outdated) {
      if (await updateConnection(k)) n++;
    }
    return n;
  }

  List<AgentRow> get agents => [
    for (final e in _engines.engines)
      (
        info: e.info,
        enabled: !settings.disabledEngines.contains(e.info.id),
        paused: settings.pausedEngines.contains(e.info.id),
        problem: _problems[e.info.id],
        usage: _meter.usageOf(e.info.id),
        downUntil: _meter.downUntil(e.info.id),
      ),
  ];

  /// The connection whose details show beside the list.
  String? chosenAgent;

  AgentRow? get chosen {
    final all = used;
    return all.where((a) => a.info.id == chosenAgent).firstOrNull ?? all.firstOrNull;
  }

  void chooseAgent(String engineId) {
    chosenAgent = engineId;
    notifyListeners();
  }

  // Skills and tools: what each engine can run, and the servers it reaches.

  /// Per engine, once asked: its skills and commands, and its MCP servers.
  final Map<String, ({List<SlashCommand> commands, List<({String name, String status})> servers})>
  tools = {};
  bool toolsLoaded = false;

  Future<void> loadTools() async {
    final home = homeDir;
    for (final e in _engines.engines) {
      if (e.info.localOnly) continue;
      final both = await (e.commands(home), e.servers()).wait;
      tools[e.info.id] = (commands: both.$1, servers: both.$2);
      notifyListeners();
    }
    toolsLoaded = true;
    notifyListeners();
  }

  /// The accounts and services the connections reach, as one list: each
  /// once, by its own name (not the connection's way of naming it), at its
  /// best status. Helmy's own server and those added to Helmy are not here.
  List<({String name, String status})> get accounts {
    const rank = {'connected': 0, 'pending': 1, 'needs-auth': 2, 'failed': 3};
    final added = {for (final t in settings.toolServers) t.name};
    final best = <String, String>{};
    for (final t in tools.values) {
      for (final s in t.servers) {
        final name = s.name.replaceFirst(RegExp(r'^claude\.ai\s+'), '');
        if (name == 'helmy' || added.contains(s.name)) continue;
        final now = best[name];
        if (now == null || (rank[s.status] ?? 9) < (rank[now] ?? 9)) best[name] = s.status;
      }
    }
    final names = best.keys.toList()..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return [for (final n in names) (name: n, status: best[n]!)];
  }

  /// Skills and commands the connections bring, as one list, each once:
  /// [own] (Helmy's own skills' names) left out.
  List<SlashCommand> skillsFound(Set<String> own) {
    final seen = <String>{...own};
    final all = [
      for (final t in tools.values)
        for (final c in t.commands)
          if (!c.name.startsWith('helmy:') && seen.add(c.name)) c,
    ];
    return all..sort((a, b) => a.name.compareTo(b.name));
  }

  /// Adds a tool server to Helmy, or replaces the one of its name.
  Future<void> addToolServer(ToolServer server) => update(
    settings.copyWith(
      toolServers: [...settings.toolServers.where((t) => t.name != server.name), server],
    ),
  );

  Future<void> removeToolServer(String name) => update(
    settings.copyWith(toolServers: [...settings.toolServers.where((t) => t.name != name)]),
  );

  // Preview: what draws its pages, and which Chromium browser.

  /// Chromium browsers on this computer; set where the page is made.
  ChromiumService? chromium;

  /// Signs connections in, and adds and removes their accounts.
  ConnectionsSetup? setup;

  /// The kind of account being added ('claude', 'codex') while its
  /// browser sign-in waits.
  String? adding;

  /// The kind of connection [engineId] is an account of, where another
  /// account can be added: 'claude', 'codex', or null.
  static String? kindOf(String engineId) => switch (engineId) {
    'claude' || 'codex' => engineId,
    _ when engineId.startsWith('claude-') => 'claude',
    _ when engineId.startsWith('codex-') => 'codex',
    _ => null,
  };

  /// The kinds of connection here, for "best at": 'claude' to "Claude
  /// Code", one entry for every account of it.
  Map<String, String> get families => {
    for (final e in _engines.engines)
      if (!e.info.localOnly) HeadroomRouter.familyOf(e.info.id): e.info.name.split(' (').first,
  };

  /// An agent's icon, as the registry listed it.
  String? iconOf(String engineId) =>
      settings.accounts.where((a) => a.id == engineId).firstOrNull?.icon;

  /// Sets [command]'s keys; null puts back Helmy's own.
  Future<void> setKey(AppCommand command, KeyBinding? keys) {
    final next = {...settings.keys};
    if (keys == null || keys == command.standard) {
      next.remove(command.name);
    } else {
      next[command.name] = keys.saved;
    }
    return update(settings.copyWith(keys: next));
  }

  /// The other command [keys] already belong to, if any.
  AppCommand? keyTakenBy(AppCommand command, KeyBinding keys) => AppCommand.values
      .where((c) => c != command && bindingOf(c, settings.keys) == keys)
      .firstOrNull;

  /// Whether "Best at" is unfolded.
  bool bestAtOpen = false;

  void toggleBestAt() {
    bestAtOpen = !bestAtOpen;
    notifyListeners();
  }

  /// Sets the kind of connection best at [kind]; null for any.
  Future<void> setBestAt(WorkKind kind, String? family) {
    final next = {...settings.bestAt};
    final mine = family ?? 'any';
    if (mine == (defaultBestAt[kind] ?? 'any')) {
      next.remove(kind.name);
    } else {
      next[kind.name] = mine;
    }
    return update(settings.copyWith(bestAt: next));
  }

  Set<String> get _taken => {for (final e in _engines.engines) e.info.id};

  /// Signs a new account of [kind] in through the browser, under [name];
  /// false when sign-in did not finish or was stopped. Used from the next
  /// message on.
  Future<bool> addAccount(String kind, String name, {bool shareHistory = false}) async {
    final s = setup;
    if (s == null || adding != null) return false;
    adding = kind;
    notifyListeners();
    final made = await s.addAccount(kind, name, taken: _taken, shareHistory: shareHistory);
    if (made != null) await _keep(made);
    adding = null;
    notifyListeners();
    return made != null;
  }

  /// Stops a browser sign-in that is waiting.
  void cancelAdding() => setup?.cancelSignIn();

  /// Who each Claude Code and Codex account is signed in as, by engine id:
  /// what "Ready" rests on, shown with it.
  final who = <String, String>{};

  Future<void> _readWho() async {
    final s = setup;
    if (s == null) return;
    for (final e in _engines.engines) {
      final id = e.info.id;
      final kind = ConnectionsSetup.kindOf(id);
      if (kind != 'claude' && kind != 'codex') continue;
      final folder = settings.accounts.where((a) => a.id == id).firstOrNull?.folder;
      // Another account outside settings has no folder known here.
      if (folder == null && id.contains('-')) continue;
      final name = await s.signedInAs(kind!, folder);
      if (name == null) {
        who.remove(id);
      } else {
        who[id] = name;
      }
    }
    notifyListeners();
  }

  /// Signed-in account folders on this Mac that Helmy does not use yet
  /// (~/.claude-work, ~/.codex-work): offered when adding, never added
  /// without asking.
  Future<List<({String kind, String name, String folder, String who})>> foundAccounts() async {
    final s = setup;
    if (s == null || homeDir.isEmpty) return const [];
    final used = {for (final a in settings.accounts) a.folder};
    final out = <({String kind, String name, String folder, String who})>[];
    final shape = RegExp(r'^\.(claude|codex)-([A-Za-z0-9_-]+)$');
    final List<FileSystemEntity> entries;
    try {
      entries = Directory(homeDir).listSync();
    } on FileSystemException {
      return const [];
    }
    for (final d in entries.whereType<Directory>()) {
      final m = shape.firstMatch(baseName(d.path));
      if (m == null || used.contains(d.path)) continue;
      final kind = m[1]!;
      final who = await s.signedInAs(kind, d.path);
      if (who == null) continue;
      final word = m[2]!.replaceAll(RegExp('[-_]+'), ' ');
      out.add((
        kind: kind,
        name: '${word[0].toUpperCase()}${word.substring(1)}',
        folder: d.path,
        who: who,
      ));
    }
    return out;
  }

  /// Who is signed in to the [kind] account in [folder]; null when nobody.
  Future<String?> signedInAs(String kind, String folder) async =>
      await setup?.signedInAs(kind, _expand(folder));

  /// Adds the [kind] account already signed in to [folder], under [name].
  Future<void> addFolder(String kind, String name, String folder) async {
    var id = '$kind-${ConnectionsSetup.slugOf(name)}';
    for (var n = 2; _taken.contains(id); n++) {
      id = '$kind-${ConnectionsSetup.slugOf(name)}-$n';
    }
    await _keep(ConnectionAccount(id: id, kind: kind, name: name, folder: _expand(folder)));
  }

  static String _expand(String folder) {
    final f = folder.trim();
    return expandHome(f, homeDir);
  }

  Future<void> _keep(ConnectionAccount a) async {
    await update(settings.copyWith(accounts: [...settings.accounts, a]));
    _engines.add(a);
    chosenAgent = a.id;
    await _checkEngines();
  }

  // Agents that speak the Agent Client Protocol.

  /// The ACP registry; set where the page is made.
  AcpRegistry registry = AcpRegistry();

  /// Where agents Helmy installs are kept.
  Future<String> Function() agentsRoot = () async =>
      p.join((await getApplicationSupportDirectory()).path, 'agents');

  /// The registry's agents that run here, those already added left out;
  /// null when it could not be reached.
  Future<List<AcpListing>?> listings() async {
    final all = await registry.list();
    if (all == null) return null;
    final have = {for (final a in settings.accounts) ?a.agentId};
    return [
      for (final l in all)
        if (l.runsHere && !have.contains(l.id)) l,
    ];
  }

  /// Installs [listing] and adds it, under [name]. Then checks it starts;
  /// what that found, for the dialog to act on.
  Future<AcpAdded> addAgent(AcpListing listing, {String? name}) async {
    final root = await agentsRoot();
    final launch = await AcpRegistry.install(listing, root: root, locator: CliLocator());
    final a = ConnectionAccount(
      id: _agentId(listing.id),
      kind: 'acp',
      name: name?.trim().isNotEmpty ?? false ? name!.trim() : listing.name,
      // Downloaded into Helmy's own folder: Helmy's to remove with it.
      folder: p.isWithin(root, launch.command) ? p.join(root, listing.id) : '',
      made: p.isWithin(root, launch.command),
      command: launch.command,
      args: launch.args,
      agentId: listing.id,
      icon: listing.icon,
    );
    await _keep(a);
    return (account: a, check: await checkAgent(a.id));
  }

  /// Adds an agent started by a command of the user's own: "my-agent --acp".
  Future<AcpAdded> addCommand(String name, String commandLine) async {
    // Quoted words stay whole: a Windows path with spaces is one.
    final words = commandWords(commandLine);
    final a = ConnectionAccount(
      id: _agentId(ConnectionsSetup.slugOf(name)),
      kind: 'acp',
      name: name.trim(),
      command: words.first,
      args: words.skip(1).toList(),
    );
    await _keep(a);
    return (account: a, check: await checkAgent(a.id));
  }

  /// Starts agent [engineId] with the program the person picked: that one,
  /// or, when it is the agent's desktop app, the command-line program
  /// inside. Null when it is used, else why not, and nothing changes.
  Future<String?> chooseAgentProgram(String engineId, String picked) async {
    final a = settings.accounts.where((a) => a.id == engineId && a.kind == 'acp').firstOrNull;
    if (a == null) return null;
    final program = programIn(picked, a.agentId ?? '');
    if (!await answersIn(program, a.args)) {
      final desktop = desktopApps[a.agentId];
      return a.args.isEmpty
          ? "That program isn't there any more. Choose it again."
          : "That isn't a program ${a.name} can work in for Helmy: it doesn't have the "
                "'${a.args.first}' mode. Choose its command-line program"
                "${desktop == null ? '' : ', or the ${desktop.app} app itself, which carries one'}.";
    }
    await _replace(a.withProgram(program, chosen: true));
    return null;
  }

  /// Lets Helmy find agent [engineId]'s program again, as when it was added:
  /// one installed on this computer, else its own download. Null when it
  /// did, else why not.
  Future<String?> findAgentAgain(String engineId) async {
    final a = settings.accounts.where((a) => a.id == engineId && a.kind == 'acp').firstOrNull;
    if (a == null) return null;
    final listing = (await registry.list())?.where((l) => l.id == a.agentId).firstOrNull;
    if (listing == null) {
      return "The list of agents (cdn.agentclientprotocol.com) didn't answer. Check the "
          'internet connection and try again.';
    }
    final root = await agentsRoot();
    try {
      final launch = await AcpRegistry.install(listing, root: root, locator: CliLocator());
      final own = p.isWithin(root, launch.command);
      await _replace(
        a.withProgram(
          launch.command,
          chosen: false,
          folder: own ? p.join(root, listing.id) : a.folder,
          made: own || a.made,
        ),
      );
      return null;
    } on AcpInstallTrouble catch (e) {
      return e.message;
    }
  }

  /// Puts [a] in its place: saved, and the engine made again from it.
  Future<void> _replace(ConnectionAccount a) async {
    await update(
      settings.copyWith(accounts: [for (final x in settings.accounts) x.id == a.id ? a : x]),
    );
    _engines.remove(a.id);
    _engines.add(a);
    await _checkEngines();
  }

  String _agentId(String base) {
    var id = 'acp.$base';
    for (var n = 2; _taken.contains(id); n++) {
      id = 'acp.$base-$n';
    }
    return id;
  }

  /// Whether agent [engineId] starts a session, and if not, why.
  Future<AcpCheck?> checkAgent(String engineId) async {
    final e = _engines.byId(engineId);
    return e is AcpEngine ? await e.check() : null;
  }

  /// Signs agent [engineId] in by [method], one its check gave.
  Future<bool> signInAgent(String engineId, Map<String, Object?> method) async {
    final e = _engines.byId(engineId);
    return e is AcpEngine && await e.signIn(method);
  }

  /// Whether [engineId] is an account added in Settings, so it can go.
  bool canRemove(String engineId) => settings.accounts.any((a) => a.id == engineId);

  /// Whether Helmy made [engineId]'s folder, so removing it removes that.
  bool madeByHelmy(String engineId) => settings.accounts.any((a) => a.id == engineId && a.made);

  /// Removes account [engineId]: Helmy stops using it, and a folder Helmy
  /// made for it goes with its sign-in. A folder the user pointed at stays.
  Future<void> removeAccount(String engineId) async {
    final a = settings.accounts.where((a) => a.id == engineId).firstOrNull;
    if (a == null) return;
    if (a.made && a.kind == 'acp') {
      final dir = Directory(a.folder);
      if (a.folder.isNotEmpty && dir.existsSync()) await dir.delete(recursive: true);
    } else if (a.made) {
      await setup?.removeAccount(a.folder);
    }
    await update(settings.copyWith(accounts: [...settings.accounts]..remove(a)));
    _engines.remove(engineId);
    if (chosenAgent == engineId) chosenAgent = null;
    notifyListeners();
  }

  /// The Chromium-based browsers installed, once asked.
  Future<List<ChromiumBrowser>> chromiumBrowsers() async => await chromium?.installed() ?? const [];

  // Data and storage: where things are, how big, and clearing them out.

  /// A place on disk Helmy or an agent keeps things, with its size.
  List<({String label, String path, int? bytes, String note})> places = const [];
  bool? openAtLogin;
  DesktopService? _desktop;

  /// Opening and showing files, for what this page saves.
  FileActions get fileActions => _Files(_desktop);

  set desktop(DesktopService d) {
    _desktop = d;
    d.openAtLogin().then((v) {
      openAtLogin = v;
      notifyListeners();
    });
  }

  /// Fonts installed here, for Appearance; null until read.
  ({List<String> all, List<String> fixed})? fonts;

  Future<void> loadFonts() async {
    if (fonts != null) return;
    fonts = await _desktop?.fontFamilies();
    notifyListeners();
  }

  Future<void> setOpenAtLogin(bool on) async {
    openAtLogin = await _desktop?.openAtLogin(on);
    notifyListeners();
  }

  Future<void> loadPlaces(String supportDir) async {
    final home = homeDir;
    final d = _desktop;
    if (d == null) return;
    final list = [
      (label: 'Helmy', path: supportDir, note: 'Chats and settings'),
      (
        label: 'Pasted pictures',
        path: '${Directory.systemTemp.path}/helmy-pasted',
        note: 'Pictures pasted into messages',
      ),
      for (final e in _engines.engines)
        if (e is ClaudeEngine)
          (
            label: e.info.name,
            path: '${e.configDir ?? '$home/.claude'}/projects',
            note: "Claude Code's own copy of each conversation",
          ),
      (
        label: 'Codex',
        path: '$home/.codex/sessions',
        note: "Codex's own copy of each conversation",
      ),
    ];
    places = [
      for (final p in list)
        (label: p.label, path: p.path, note: p.note, bytes: await d.sizeOf(p.path)),
    ];
    notifyListeners();
  }

  void reveal(String path) => _desktop?.reveal(path);

  // Memory.

  List<MemoryFile> files = const [];
  List<MemoryNote> notes = const [];
  MemoryFile? selected;
  String? original;
  bool loadingMemory = true;

  late final Command1<void, String> save;
  late final Command0<void> remove;

  bool exists(MemoryFile f) => _memory.exists(f);

  Future<void> loadMemory() async {
    loadingMemory = true;
    notifyListeners();
    files = await _memory.files();
    notes = await _memory.notes();
    loadingMemory = false;
    notifyListeners();
  }

  /// Back to the list of files, on a window too narrow to show both.
  void closeFile() {
    selected = null;
    original = null;
    notifyListeners();
  }

  Future<void> open(MemoryFile file) async {
    selected = file;
    original = null;
    notifyListeners();
    final text = await _memory.read(file);
    if (selected != file) return;
    original = switch (text) {
      Ok(:final value) => value,
      Error() => '',
    };
    notifyListeners();
  }

  Future<Result<void>> _save(String text) async {
    final file = selected;
    if (file == null) return .error(Exception('No file open'));
    final result = await _memory.write(file, text);
    if (result is Ok) original = text;
    notifyListeners();
    return result;
  }

  Future<Result<void>> _remove() async {
    final file = selected;
    if (file == null) return .error(Exception('No file open'));
    final result = await _memory.delete(file);
    if (result is Ok) {
      selected = null;
      original = null;
      await loadMemory();
    }
    return result;
  }

  @override
  void dispose() {
    _disposed = true;
    _settings.removeListener(notifyListeners);
    _meter.removeListener(notifyListeners);
    super.dispose();
  }

  // Checks and loads started on opening can answer after Settings closed.
  bool _disposed = false;

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }
}

class _Files implements FileActions {
  _Files(this._desktop);
  final DesktopService? _desktop;

  @override
  Future<void> open(String where) async => _desktop?.open(where);

  @override
  Future<void> reveal(String path) async => _desktop?.reveal(path);
}
