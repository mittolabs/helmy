import '../domain/models/settings.dart';
import '../data/services/engines/agent_engine.dart';

import 'package:flutter/widgets.dart';

import '../data/services/engines/acp/acp_engine.dart';

import 'dart:async';
import 'dart:io';

import '../data/repositories/hands_repository.dart';
import '../data/services/hands/hands_log.dart';
import '../data/services/hands/hands_screen.dart';
import '../data/services/hands/desktop/desktop_hands.dart';
import '../data/services/hands/desktop/desktop_hands_screen.dart';
import '../utils/format.dart';
import '../ui/core/key_bindings.dart';
import '../ui/hands/hands_windows.dart';
import '../data/services/mac/mac_actions.dart';
import '../data/services/mac/mac_control.dart';
import '../data/services/mac/mac_tools.dart';
import '../data/services/remote/screen_source.dart';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:provider/provider.dart';
import 'package:provider/single_child_widget.dart';

import '../data/repositories/attention_repository.dart';
import '../data/repositories/conversation_repository.dart';
import '../data/repositories/conversation_repository_engines.dart';
import '../data/repositories/memory_repository.dart';
import '../data/repositories/schedule_repository.dart';
import '../data/repositories/session_repository.dart';
import '../data/repositories/session_repository_local.dart';
import '../data/repositories/settings_repository.dart';
import '../data/services/cli_locator.dart';
import '../data/services/browser/browser_host.dart';
import '../data/services/browser/browser_tools.dart';
import '../data/services/chromium/chromium_service.dart';
import '../data/services/devices.dart';
import '../data/services/editors.dart';
import '../data/repositories/chat_repository.dart';
import '../data/repositories/chat_keeper.dart';
import '../data/services/cloud_writer.dart';
import '../data/services/remote/remote_host.dart';
import '../data/services/remote/remote_server.dart';
import '../data/services/local_writer.dart';
import '../data/services/chat_app_tools.dart';
import '../data/services/chat_apps.dart';
import '../data/services/agent_tools.dart';
import '../data/services/remote/remote_crypto.dart';
import '../data/services/chat_share.dart';
import '../data/services/history_import.dart';
import '../data/services/turn_log.dart';
import '../data/services/pull_requests.dart';
import '../data/services/window_snapshots.dart';
import '../data/services/sim_input.dart';
import '../data/services/engines/claude/claude_engine.dart';
import '../data/services/engines/codex/codex_engine.dart';
import '../data/services/engines/decider.dart';
import '../data/services/engines/engine_registry.dart';
import '../data/services/engines/ollama/ollama_chat_engine.dart';
import '../data/services/engines/engine_router.dart';
import '../data/services/engines/usage_meter.dart';
import '../data/services/chat_export.dart';
import '../data/services/desktop_service.dart';
import '../data/services/notify_service.dart';
import '../data/services/snapshots.dart';
import '../data/services/storage_service.dart';
import '../data/services/helmy_tools.dart';
import '../data/services/watch_service.dart';
import '../data/services/worktrees.dart';
import '../data/services/storage_cleanup.dart';
import '../data/repositories/restart_keeper.dart';
import '../data/services/connections_setup.dart';
import '../data/repositories/ship_repository.dart';
import '../data/services/shipping.dart';
import '../data/services/fixes.dart';
import '../ui/chat/widgets/player.dart' show PoppedOut;
import '../data/repositories/project_repository.dart';
import '../data/services/webhooks.dart';
import '../data/repositories/stash_repository.dart';
import '../data/repositories/lesson_repository.dart';
import '../data/services/hands/for_me.dart';
import '../data/services/learner.dart';
import '../data/services/approvals.dart';
import '../domain/models/chat_item.dart';
import '../data/services/helmy_run.dart';
import '../data/services/system_keychain.dart';
import '../data/services/vault.dart';
import '../data/services/work_awake.dart';
import '../data/services/vault_tools.dart';
import '../data/services/skill_store.dart';
import '../utils/paths.dart';

/// What is read from disk before the first frame, so the app opens where it was.
typedef Loaded = ({
  StorageService storage,
  SessionRepository sessions,
  SettingsRepository settings,
  UsageMeter meter,
  ChatRepository chats,
});

Future<Loaded> load() async {
  final storage = StorageService();
  final sessions = SessionRepositoryLocal(storage);
  final settings = SettingsRepositoryLocal(storage);
  final meter = UsageMeter(storage: storage);
  await (sessions.load(), settings.load(), meter.load()).wait;
  // Every thread in a chat (decision 0014): those from before chats get one.
  final chats = ChatRepository(storage, sessions);
  await chats.load();
  // Sessions started without a project each get a folder here.
  scratchRoot = '${(await getApplicationSupportDirectory()).path}/scratch';
  skillsRoot = '${(await getApplicationSupportDirectory()).path}/skills';
  return (storage: storage, sessions: sessions, settings: settings, meter: meter, chats: chats);
}

List<SingleChildWidget> providers(Loaded loaded) => [
  Provider.value(value: loaded.storage),
  ChangeNotifierProvider.value(value: loaded.settings),
  ChangeNotifierProvider.value(value: loaded.meter),
  ChangeNotifierProvider.value(value: loaded.chats),
  // Drafts put aside with ⌘S, to go on with in any chat.
  ChangeNotifierProvider(create: (context) => StashRepository(loaded.storage)..load()),
  // What Helmy has learned working with the person, across projects.
  ChangeNotifierProvider(create: (context) => LessonRepository(loaded.storage)..load()),
  // The vault: secrets in the system's own store (the Keychain, Credential
  // Manager, the login keyring), their names beside the settings.
  ChangeNotifierProvider(
    create: (context) {
      final root = scratchRoot;
      final support = root == null ? Directory.systemTemp.path : parentOf(root);
      final vault = Vault(
        indexFile: File('$support/vault.json'),
        keychain: Platform.isMacOS
            ? _DesktopKeychain(DesktopService())
            : SystemKeychain(os: Platform.operatingSystem),
      );
      unawaited(vault.load());
      // helmy run, in a terminal: the secrets for its folder.
      // Only in the app itself: a test must not answer for the Helmy on this computer.
      if (root != null) {
        unawaited(HelmyRunServer(vault).start());
        unawaited(HelmyRunCli.refresh());
      }
      return vault;
    },
  ),
  ChangeNotifierProvider(create: (_) => VaultRequests()),
  Provider(create: (_) => CliLocator(chosen: () => loaded.settings.settings.programs)),
  Provider(create: (context) => WatchService(context.read())),
  // Taps on iOS simulators through Helmy's resident helper: milliseconds.
  Provider(
    create: (context) {
      final locator = context.read<CliLocator>();
      return SimInput(
        helper: () async =>
            (await rootBundle.load('assets/helmy/bin/sim_input')).buffer.asUint8List(),
        appData: getApplicationSupportDirectory,
        axe: () => locator.find('axe'),
      );
    },
    dispose: (_, input) => input.dispose(),
  ),
  Provider(create: (context) => DeviceService(context.read(), input: context.read())),
  // Open pull requests across every project, through GitHub's command.
  Provider(create: (context) => PullRequests(context.read())),
  Provider(create: (context) => ChatShare(context.read())),
  // What each turn cost, measured (decision 0014), on this Mac only.
  Provider(create: (_) => TurnLog(appData: getApplicationSupportDirectory)),
  // Conversations from Claude Code and Codex on this Mac, to bring in.
  Provider(create: (_) => HistoryImport()),
  // Any app's window, snapshotted into the message being written.
  Provider(create: (_) => WindowSnapshots(appData: getApplicationSupportDirectory)),
  // Helmy's own leftovers, old and referred to by nothing: once a day.
  Provider(
    lazy: false,
    create: (context) {
      final cleanup = StorageCleanup(context.read(), appData: getApplicationSupportDirectory);
      unawaited(cleanup.runIfDue());
      return cleanup;
    },
  ),
  // The apps a project opens in, asked of macOS once.
  Provider(create: (context) => EditorService(locator: context.read())),
  // A Chromium browser for Preview, once asked for; ended with the app.
  Provider(
    // Any left running by a Helmy that was ended without stopping it goes now.
    create: (_) => ChromiumService(
      appData: getApplicationSupportDirectory,
      profile: () => loaded.settings.settings.browserProfile,
    )..cleanUpSoon(),
    dispose: (_, c) => unawaited(c.stop()),
    // Made at launch, so the cleaning happens then.
    lazy: false,
  ),
  // The page each session's agent works: its Preview panel's, or one in the
  // background.
  Provider(create: (context) => BrowserHost(chromium: context.read())),
  // An agent using this Mac's screen, mouse and keyboard, as the person allows.
  ChangeNotifierProvider(
    create: (context) =>
        MacControl(ChannelMacNative())
          ..show = (s) => context.read<BrowserHost>().showDevice(s, mac: true),
  ),
  // What Hands needs of the desktop beside reading and using windows.
  // The Mac's through Hands.swift; Windows' and Linux's in Dart.
  Provider<HandsScreen>(
    create: (_) => Platform.isMacOS ? ChannelHandsScreen(ChannelMacNative()) : DesktopHandsScreen(),
  ),
  // Helmy's own skills, one folder given to every connection.
  ChangeNotifierProvider(
    create: (_) => SkillStore(skillsRoot ?? '${Directory.systemTemp.path}/helmy-skills')..load(),
  ),
  // Helmy's own tools (watching a video), served to every connection, with
  // its skills and the tool servers added to it.
  Provider(
    lazy: false,
    create: (context) =>
        HelmyTools(
            context.read(),
            context.read<DeviceService>(),
            BrowserTools(context.read<BrowserHost>()),
            context.read<BrowserHost>().showDevice,
          )
          ..skills = context.read<SkillStore>()
          ..servers = () => loaded.settings.settings.toolServers,
    dispose: (_, tools) => unawaited(tools.close()),
  ),
  // Threads' own copies, made as Settings says.
  Provider(
    create: (_) => Worktrees(
      rules: () {
        final s = loaded.settings.settings;
        return CopyRules(
          prefix: s.copyPrefix,
          semantic: s.copySemantic,
          fromRemote: s.copyFromRemote,
          folder: s.copyFolder,
        );
      },
    ),
  ),
  // Add an engine here and the router starts using it. The order breaks ties
  // before any engine has reported its usage.
  Provider(
    create: (context) => EngineRegistry(
      [
        // The usual Claude Code and Codex accounts, and those added in
        // Settings, each with its own limits. Folders are never gone looking
        // for: an account is used only once the user adds it.
        ClaudeEngine(context.read(), tools: context.read()),
        CodexEngine(context.read(), tools: context.read()),
        for (final a in loaded.settings.settings.accounts) _account(context, a),
        // A model on this Mac, for when nothing online can answer: directly for a
        // message that needs no tools, through Codex's agent for one that does.
        OllamaChatEngine(model: () => loaded.settings.settings.ollamaModel),
        CodexEngine.local(
          context.read(),
          model: () => loaded.settings.settings.ollamaModel,
          tools: context.read(),
        ),
      ],
      // Another account, added in Settings: Claude Code's or Codex's.
      account: (a) => _account(context, a),
    ),
  ),
  Provider<EngineRouter>(
    create: (context) => HeadroomRouter(
      context.read(),
      margin: () => loaded.settings.settings.switching.margin,
      bestAt: (kind) => loaded.settings.settings.bestFor(kind),
    ),
  ),
  // Hands: told by voice or typing, an agent using this computer's apps.
  // Not lazy: its shortcut works from launch.
  ChangeNotifierProvider(
    lazy: false,
    create: (context) {
      final hands = HandsRepository(
        engines: context.read(),
        meter: context.read(),
        settings: () => loaded.settings.settings,
        // HELMY_HANDS_PID keeps it to one app, for trying it while developing.
        forMe: ForMe(model: () => loaded.settings.settings.ollamaModel),
        lessons: context.read(),
        learner: Learner(context.read(), context.read(), (id) => loaded.settings.settings.uses(id)),
        driver: handsDriver(only: int.tryParse(Platform.environment['HELMY_HANDS_PID'] ?? '')),
        screen: context.read(),
        cwd: () => Directory.systemTemp.path,
        log: switch (scratchRoot) {
          final root? => HandsLog(Directory('${Directory(root).parent.path}/hands')),
          null => null,
        },
        names: () => [
          ...{
            ...appNames(),
            for (final s in loaded.sessions.sessions)
              if (!isScratch(s.cwd)) ...[
                folderName(s.repo ?? s.cwd),
                // The folder it is kept in is often a company's or a client's.
                folderName(File(s.repo ?? s.cwd).parent.path),
              ],
          }.take(160),
        ],
      );
      // Every desktop has Hands; a phone or the web does not.
      if (!Platform.isMacOS && !Platform.isWindows && !Platform.isLinux) return hands;
      unawaited(findApps());
      context.read<HelmyTools>().hands = hands.call;
      var keys = '';
      void listen() {
        final b = handsKeyOf(loaded.settings.settings.handsKey);
        if (b.saved == keys) return;
        keys = b.saved;
        final code = shortcutCode(b.key == KeyBinding.space ? 'space' : b.key.keyLabel);
        unawaited(
          context.read<HandsScreen>().listenForKeys(
            code == null
                ? null
                : (key: code, mods: [if (b.command) 'cmd', if (b.shift) 'shift', if (b.alt) 'alt']),
          ),
        );
      }

      listen();
      loaded.settings.addListener(listen);
      // HELMY_HANDS opens it once Helmy is up, and tells it each of these
      // (a|b) in turn, for looking at it while developing.
      if (Platform.environment['HELMY_HANDS'] case final say?) {
        Timer(const Duration(seconds: 6), () async {
          await hands.open();
          for (final s in say.split('|')) {
            await hands.tell(s);
            while (hands.busy || hands.state == .paused) {
              hands.goOn();
              await Future<void>.delayed(const Duration(milliseconds: 200));
            }
            await Future<void>.delayed(const Duration(seconds: 3));
          }
        });
      }
      return hands;
    },
  ),
  Provider<MemoryRepository>(create: (context) => MemoryRepositoryEngines(context.read())),
  ChangeNotifierProvider<SessionRepository>.value(value: loaded.sessions),
  ChangeNotifierProvider<ConversationRepository>(
    create: (context) {
      final repo = ConversationRepositoryEngines(
        engines: context.read(),
        router: context.read(),
        meter: context.read(),
        storage: context.read(),
        sessions: context.read(),
        enabled: (id) => loaded.settings.settings.uses(id),
        rules: () => loaded.settings.settings.rules,
        snapshots: Snapshots(),
        worktrees: context.read<Worktrees>(),
        log: context.read(),
        lessons: context.read<LessonRepository>(),
        ownCopies: (repo) => loaded.settings.settings.ownCopiesIn(repo),
        sandbox: () => loaded.settings.settings.sandboxCommands,
        decider: Decider(model: () => loaded.settings.settings.ollamaModel),
        workspaces: () {
          final s = loaded.settings.settings;
          return (
            you: s.you,
            all: s.workspaces,
            defaultId: s.defaultWorkspace,
            project: (folder) => s.projectAt(folder).workspace,
          );
        },
      )..skills = context.read<SkillStore>();
      // Known from launch, and again whenever connections are turned on or off.
      unawaited(repo.checkReach());
      loaded.settings.addListener(() => unawaited(repo.checkReach()));
      return repo;
    },
  ),
  // Games and things to use, made by agents in chats.
  Provider(
    create: (context) => ChatAppsLocal(
      appData: getApplicationSupportDirectory,
      sessions: context.read(),
      conversations: context.read(),
    ),
    dispose: (_, a) => a.dispose(),
  ),
  Provider<ChatApps>(create: (context) => context.read<ChatAppsLocal>()),
  // The rest of a session's chat, for its agent (decision 0014).
  Provider(
    lazy: false,
    create: (context) {
      final tools = context.read<HelmyTools>();
      final sessions = context.read<SessionRepository>();
      tools.devicesAllowed = () => loaded.settings.settings.agentDevices;
      if (Platform.isMacOS) tools.mac = MacTools(MacActions(), control: context.read<MacControl>());
      tools.browserAllowed = (id) {
        final s = id == null ? null : sessions.byId(id);
        return s == null || loaded.settings.settings.browserIn(s.repo ?? s.cwd);
      };
      tools.apps = ChatAppTools(context.read<ChatAppsLocal>());
      tools.vault = VaultTools(
        context.read<Vault>(),
        context.read<VaultRequests>(),
        projectOf: (id) {
          final s = sessions.byId(id);
          return s == null ? null : s.repo ?? s.cwd;
        },
        cwdOf: (id) => sessions.byId(id)?.cwd,
        check: (id, command) async {
          final s = sessions.byId(id);
          if (s == null) return (stop: 'No chat to run it in.', ask: null);
          final p = PermissionPrompt(
            requestId: 'vault',
            toolName: 'Bash',
            input: {'command': command},
            suggestions: const [],
          );
          if (Approvals.offLimits(p) case final why?) return (stop: why, ask: null);
          if (Approvals.mustAsk(p, s.cwd) case final q?) return (stop: null, ask: q);
          if (Approvals.atOnce(p, s.cwd) != null) return (stop: null, ask: null);
          final asked = [
            for (final m
                in context.read<ConversationRepository>().of(id).items.whereType<UserMessage>())
              if (Approvals.byThePerson(m)) m.text.trim(),
          ];
          final j = await Approvals(
            context.read(),
            context.read(),
            (e) => loaded.settings.settings.uses(e),
            meter: loaded.meter,
            log: context.read(),
          ).judge(p, asked: asked, folder: s.cwd, thread: id, chat: s.chatId);
          return switch (j.verdict) {
            Verdict.allow => (stop: null, ask: null),
            Verdict.block => (stop: j.why, ask: null),
            Verdict.ask => (stop: null, ask: j.why),
          };
        },
      );
      return tools.agents = AgentTools(
        sessions: context.read(),
        conversations: context.read(),
        computers: () => [
          for (final link in loaded.settings.settings.computers) ?Pairing.parse(link),
        ],
      );
    },
  ),
  // This computer kept from sleeping while a chat works.
  ChangeNotifierProvider(
    lazy: false,
    create: (context) {
      final awake = WorkAwake(
        context.read<ConversationRepository>(),
        enabled: () => loaded.settings.settings.awakeWhileWorking,
      );
      loaded.settings.addListener(awake.check);
      return awake;
    },
  ),
  // Events from outside, into the threads given an address.
  Provider(
    lazy: false,
    create: (context) => Webhooks(
      sessions: context.read(),
      conversations: context.read(),
      signing: (id) => loaded.settings.settings.hookSigning[id],
    )..start(),
    dispose: (_, w) => unawaited(w.stop()),
  ),
  // Chats kept current as threads go quiet, on the model on this Mac.
  Provider(create: (_) => LocalWriter(model: () => loaded.settings.settings.ollamaModel)),
  Provider(
    lazy: false,
    create: (context) => ChatKeeper(
      sessions: context.read(),
      conversations: context.read(),
      chats: context.read(),
      writer: context.read(),
      log: context.read(),
      // Where this Mac has no model: the cheapest in the cloud.
      cloud: CloudWriter(context.read(), context.read(), (id) => loaded.settings.settings.uses(id)),
      naming: () => loaded.settings.settings.namingNote,
    ),
    dispose: (_, k) => k.dispose(),
  ),
  Provider(create: (_) => NotifyService()),
  Provider(create: (context) => ChatExport(context.read(), context.read())),
  // Chats at work when Helmy closed, carried on now; then kept track of.
  Provider(
    lazy: false,
    create: (context) {
      final keeper = RestartKeeper(
        context.read(),
        context.read(),
        context.read(),
        enabled: () => loaded.settings.settings.carryOnAfterRestart,
      );
      unawaited(keeper.start());
      return keeper;
    },
    dispose: (_, k) => k.dispose(),
  ),
  Provider(create: (_) => DesktopService()),
  // A video popped out to a corner of the window: one for the app.
  ChangeNotifierProvider(create: (_) => PoppedOut()),
  // Getting the connections ready: after what it uses.
  Provider(create: (context) => ConnectionsSetup(context.read(), context.read())),
  Provider(
    create: (context) => Fixes(context.read(), context.read(), context.read<DeviceService>()),
  ),
  Provider<ProjectRepository>(
    create: (context) => ProjectRepositoryGit(context.read(), worktrees: context.read<Worktrees>()),
  ),
  // Not lazy: tasks run on time whether or not their page was opened.
  ChangeNotifierProvider<ScheduleRepository>(
    lazy: false,
    create: (context) => ScheduleRepositoryLocal(
      storage: context.read(),
      sessions: context.read(),
      conversations: context.read(),
      worktrees: context.read<Worktrees>(),
    )..start(),
  ),
  // Not lazy: it has to be listening before anything finishes.
  ChangeNotifierProvider<AttentionRepository>(
    lazy: false,
    create: (context) => AttentionRepositoryLocal(
      conversations: context.read(),
      sessions: context.read(),
      settings: context.read(),
      notify: context.read(),
    ),
  ),
  // Not lazy either: watched checks are followed from launch.
  ChangeNotifierProvider<ShipRepository>(
    lazy: false,
    create: (context) => ShipRepositoryGit(
      shipping: Shipping(context.read()),
      sessions: context.read(),
      conversations: context.read(),
      notify: context.read(),
    ),
  ),
  // A paired phone reaching Helmy here, while settings let it.
  ChangeNotifierProvider<RemoteHost>(
    lazy: false,
    create: (context) => RemoteHost(
      RemoteServer(
        sessions: context.read(),
        conversations: context.read(),
        chats: context.read(),
        apps: context.read<ChatAppsLocal>(),
        screen: Platform.isMacOS ? MacScreen() : null,
        // The page a phone's browser opens; a build made without it has none.
        page: () async {
          try {
            final b = await rootBundle.load('assets/remote/helmy-remote.bin');
            return b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes);
          } on Object {
            return null;
          }
        },
      )..screenAllowed = () => loaded.settings.settings.remoteScreen,
      context.read<SettingsRepository>(),
    ),
  ),
];

/// The engine for an account added in Settings.
AgentEngine _account(BuildContext context, ConnectionAccount a) => a.kind == 'acp'
    ? AcpEngine(
        context.read(),
        id: a.id,
        name: a.name,
        command: a.command ?? '',
        args: a.args,
        profile: profileFor(a.agentId ?? ''),
        tools: context.read(),
      )
    : a.kind == 'claude'
    ? ClaudeEngine(
        context.read(),
        id: a.id,
        name: a.name,
        configDir: a.folder,
        tools: context.read(),
      )
    : CodexEngine(context.read(), id: a.id, name: a.name, home: a.folder, tools: context.read());

/// The vault's values in the login Keychain, through Helmy's own Mac code.
class _DesktopKeychain implements VaultKeychain {
  _DesktopKeychain(this._desktop);
  final DesktopService _desktop;

  @override
  Future<bool> set(String account, String value) => _desktop.vaultSet(account, value);

  @override
  Future<String?> get(String account) => _desktop.vaultGet(account);

  @override
  Future<bool> delete(String account) => _desktop.vaultDelete(account);
}
