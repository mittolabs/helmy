import '../hands.dart';

import 'dart:convert';

import 'engine.dart';
import 'permission_rule.dart';
import 'project_action.dart';
import 'tool_server.dart';
import 'work.dart';
import 'workspaces.dart';

/// Where a new session starts: in no project (a folder of its own, until
/// one is chosen), where the last one was, or always in the same folder.
enum FolderMode { none, last, fixed }

/// How readily Helmy moves a session to an engine with more room.
enum Switching {
  rarely('Rarely', .30),
  balanced('Balanced', .15),
  eagerly('Eagerly', .05);

  const Switching(this.label, this.margin);
  final String label;

  /// How much more room another engine needs before a switch is worth a handoff.
  final double margin;
}

enum ThemeChoice { system, light, dark }

/// The colors Helmy is drawn in, light and dark alike: its own (pure black
/// when dark), or one of the warmer or cooler greys.
enum Palette {
  helmy('Helmy'),
  stone('Stone'),
  taupe('Taupe'),
  olive('Olive'),
  mauve('Mauve'),
  mist('Mist'),
  zinc('Zinc'),

  /// A VS Code theme the user brought in ([AppSettings.themeImport]).
  imported('Imported');

  const Palette(this.label);
  final String label;
}

/// A color for the main buttons and what is chosen; none keeps them grey.
enum AccentChoice { none, blue, teal, emerald, amber, orange, rose, violet }

/// What draws pages in Preview: the system's own web view, or a Chromium
/// browser on this computer (for Chrome's developer tools).
enum PreviewEngine { system, chromium }

/// How large text is, as a scale on the theme's sizes.
enum TextSize {
  small('Small', .92),
  medium('Medium', 1),
  large('Large', 1.12);

  const TextSize(this.label, this.scale);
  final String label;
  final double scale;
}

/// How a chat that finishes or needs you is told, when not on screen.
enum AlertStyle {
  both('A notification with a sound'),
  banner('A notification only'),
  sound('A sound only');

  const AlertStyle(this.label);
  final String label;
}

/// Where a search typed in the Preview panel's address goes.
enum SearchEngine {
  duckDuckGo('DuckDuckGo', 'https://duckduckgo.com/?q=%s'),
  google('Google', 'https://www.google.com/search?q=%s'),
  bing('Bing', 'https://www.bing.com/search?q=%s'),
  brave('Brave Search', 'https://search.brave.com/search?q=%s'),
  kagi('Kagi', 'https://kagi.com/search?q=%s'),
  ecosia('Ecosia', 'https://www.ecosia.org/search?q=%s');

  const SearchEngine(this.label, this.url);
  final String label;

  /// With %s where the words go.
  final String url;
}

/// How clock times read.
enum ClockFormat {
  system('As the system has it'),
  twelve('1:05 PM'),
  twentyFour('13:05');

  const ClockFormat(this.label);
  final String label;
}

/// How wide the conversation reads.
enum Width {
  narrow('Narrow', 640),
  medium('Medium', 720),
  wide('Wide', 920),
  full('Full', double.infinity);

  const Width(this.label, this.pixels);
  final String label;
  final double pixels;
}

/// Which sessions the sidebar lists, and how.
enum ShowSessions { active, archived, all }

enum GroupSessions { none, folder }

/// How recently a session must have been used to be listed.
enum Recency {
  all(null),
  today(Duration(days: 1)),
  week(Duration(days: 7)),
  month(Duration(days: 30));

  const Recency(this.within);
  final Duration? within;
}

enum SortSessions { recent, name }

/// The colors changes are shown in: people see colors differently.
enum DiffColors {
  greenRed('Green and red'),
  blueOrange('Blue and orange (for color blindness)'),
  none('Without color');

  const DiffColors(this.label);
  final String label;
}

/// What is set for one project (a git repository, by its top folder), over
/// the settings for everything. Null means "as everywhere else".
class const ProjectSettings({
  /// Each session on its own branch, in its own working copy (a git
  /// worktree), so sessions in one repository do not collide.
  final bool? ownCopies,

  /// What Helmy may do without asking, in sessions here.
  final PermissionLevel? level,

  /// Actions the user added, beside those found in the project's files.
  final List<ProjectAction> actions = const [],

  /// Whether the assistant may use its browser here; null as everywhere
  /// (it may).
  final bool? browser,

  /// An emoji the project goes by in the list; empty for none.
  final String icon = '',

  /// Pinned: its chats come first when the list is grouped by folder.
  final bool pinned = false,

  /// The workspace its chats are in, chosen by the person; null lets Helmy tell.
  final String? workspace,
}) {
  ProjectSettings copyWith({
    bool? ownCopies,
    PermissionLevel? level,
    List<ProjectAction>? actions,
    bool? browser,
    String? icon,
    bool? pinned,
    String? workspace,
    bool clearWorkspace = false,
  }) => ProjectSettings(
    ownCopies: ownCopies ?? this.ownCopies,
    level: level ?? this.level,
    actions: actions ?? this.actions,
    browser: browser ?? this.browser,
    icon: icon ?? this.icon,
    pinned: pinned ?? this.pinned,
    workspace: clearWorkspace ? null : workspace ?? this.workspace,
  );

  Map<String, Object?> toJson() => {
    'ownCopies': ?ownCopies,
    'workspace': ?workspace,
    'level': ?level?.id,
    if (actions.isNotEmpty) 'actions': [for (final a in actions) a.toJson()],
    'browser': ?browser,
    if (icon.isNotEmpty) 'icon': icon,
    if (pinned) 'pinned': true,
  };

  static ProjectSettings fromJson(Map<String, Object?> json) => ProjectSettings(
    ownCopies: json['ownCopies'] as bool?,
    level: json['level'] == null ? null : PermissionLevel.fromId(json['level'] as String?),
    actions: [
      for (final a in (json['actions'] as List?) ?? const [])
        if (a is Map) ProjectAction.fromJson(a.cast<String, Object?>()),
    ],
    browser: json['browser'] as bool?,
    icon: json['icon'] as String? ?? '',
    pinned: json['pinned'] as bool? ?? false,
    workspace: json['workspace'] as String?,
  );
}

/// A phone paired with this Mac, by its own key; one not yet paired (its
/// code shown, not scanned) has no [pairedAt].
///
/// A code not yet used has a one-time [secret] and no [key]: the phone and
/// this computer agree on its key when it is used (see `PairingExchange`),
/// and the code is spent. One made before codes were single-use has its
/// [key] in the code, and no [secret].
class const PairedPhone({
  required final String id,
  required final String key,
  final String name = '',
  final DateTime? pairedAt,
  final DateTime? lastSeen,
  final String? secret,
  final DateTime? madeAt,
}) {
  PairedPhone copyWith({String? name, DateTime? pairedAt, DateTime? lastSeen}) => PairedPhone(
    id: id,
    key: key,
    name: name ?? this.name,
    pairedAt: pairedAt ?? this.pairedAt,
    lastSeen: lastSeen ?? this.lastSeen,
    secret: secret,
    madeAt: madeAt,
  );

  /// Its code used: paired, with the [key] agreed on, and the code spent.
  PairedPhone exchanged(String key, DateTime at) =>
      PairedPhone(id: id, key: key, name: name, pairedAt: at, lastSeen: at);

  Map<String, Object?> toJson() => {
    'id': id,
    'key': key,
    'name': name,
    'pairedAt': ?pairedAt?.toIso8601String(),
    'lastSeen': ?lastSeen?.toIso8601String(),
    'secret': ?secret,
    'madeAt': ?madeAt?.toIso8601String(),
  };

  static PairedPhone fromJson(Map<String, Object?> j) => PairedPhone(
    id: '${j['id']}',
    key: '${j['key']}',
    name: '${j['name'] ?? ''}',
    pairedAt: DateTime.tryParse('${j['pairedAt']}'),
    lastSeen: DateTime.tryParse('${j['lastSeen']}'),
    secret: j['secret'] as String?,
    madeAt: DateTime.tryParse('${j['madeAt']}'),
  );
}

/// A connection added in Settings: another Claude Code or Codex account,
/// signed in to a folder of its own (CLAUDE_CONFIG_DIR or CODEX_HOME), or an
/// agent that speaks the Agent Client Protocol (kind 'acp').
class const ConnectionAccount({
  /// The engine id: 'claude-work', 'codex-personal'.
  final String id = '',

  /// 'claude' or 'codex'.
  final String kind = 'claude',

  /// The name the user gave it.
  final String name = '',

  /// Where its sign-in lives.
  final String folder = '',

  /// Helmy made the folder (a browser sign-in, an agent it installed), so
  /// removing the account removes it; a folder the user pointed at is only
  /// forgotten.
  final bool made = false,

  /// For an agent ('acp'): the program and what it is started with.
  final String? command,
  final List<String> args = const [],

  /// For an agent from the ACP registry: its id there, and its icon.
  final String? agentId,
  final String? icon,

  /// For an agent: its program was chosen by hand, not found or downloaded.
  final bool chosen = false,
}) {
  /// The same account, started by [program] instead.
  ConnectionAccount withProgram(
    String program, {
    required bool chosen,
    String? folder,
    bool? made,
  }) => ConnectionAccount(
    id: id,
    kind: kind,
    name: name,
    folder: folder ?? this.folder,
    made: made ?? this.made,
    command: program,
    args: args,
    agentId: agentId,
    icon: icon,
    chosen: chosen,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind,
    'name': name,
    'folder': folder,
    'made': made,
    'command': ?command,
    if (args.isNotEmpty) 'args': args,
    'agentId': ?agentId,
    'icon': ?icon,
    if (chosen) 'chosen': true,
  };

  static ConnectionAccount fromJson(Map<String, Object?> json) => ConnectionAccount(
    id: json['id'] as String? ?? '',
    kind: json['kind'] as String? ?? 'claude',
    name: json['name'] as String? ?? '',
    folder: json['folder'] as String? ?? '',
    made: json['made'] as bool? ?? false,
    command: json['command'] as String?,
    args: [...((json['args'] as List?) ?? const []).map((a) => '$a')],
    agentId: json['agentId'] as String?,
    icon: json['icon'] as String?,
    chosen: json['chosen'] as bool? ?? false,
  );
}

/// Everything the user can set, kept in one file.
class const AppSettings({
  final PermissionLevel defaultLevel = .ask,
  final FolderMode folderMode = .none,
  final String? fixedFolder,
  final Set<String> disabledEngines = const {},
  // Turned off with their switch: still listed, no messages go to them.
  final Set<String> pausedEngines = const {},
  // The first-run tour, owed once the first run ends.
  final bool tourDue = false,

  /// Fonts chosen in Appearance, by family; null is the system's own.
  final String? interfaceFont,
  final String? codeFont,
  final String? promptFont,

  /// How much firmer borders and quiet text are: 0 as designed, up to 1.
  final double contrast = 0,

  /// How a notification comes, and whether one shows inside Helmy when it
  /// is in front.
  final AlertStyle alertStyle = .both,

  /// While chats work, ⌘Q quits on a second press, not the first.
  final bool quitTwice = true,

  /// Days untouched before a chat settles by itself.
  final int settleDays = 3,

  /// A chat with an open pull request is not done: it does not settle.
  final bool keepWithPr = true,

  /// What the user wants of chats' names, added to how Helmy names them.
  final String namingNote = '',

  /// How commits and pull requests are written: 'repository' (its own
  /// way), 'conventional', or 'custom' with [commitNote].
  final String commitStyle = 'repository',
  final String commitNote = '',

  /// Changes always in one column, rather than side by side where there is
  /// room; and each file's change open from the start.
  final bool diffStacked = false,
  final bool diffFilesOpen = false,

  /// Threads' own copies: branch names by kind of change (fix/, feat/) or
  /// after [copyPrefix]; started from the remote's default branch or from
  /// the checkout; kept in [copyFolder] (null: ~/.helmy/worktrees); and
  /// tidied away once their chat settles.
  final bool copySemantic = true,
  final String copyPrefix = 'helmy/',
  final bool copyFromRemote = false,
  final String? copyFolder,
  final bool tidySettled = false,

  /// The Chromium preview's profiles beyond the first, by name, and the one
  /// pages open in ('' for the first). Each keeps its own sign-ins.
  final List<String> browserProfiles = const [],
  final String browserProfile = '',

  /// The Preview panel as it starts: its zoom and the light or dark pages
  /// see ('system', 'light', 'dark'); where searches go; and whether links
  /// in answers open there rather than in the browser.
  final double previewZoom = 1,
  final String previewAppearance = 'system',
  final SearchEngine searchEngine = .duckDuckGo,
  final bool linksInHelmy = false,

  /// Another shortcut that takes a snapshot, beside both Shift keys, as
  /// `KeyBinding.saved` writes it; empty for none.
  final String snapshotKey = '',

  /// Hands: the keys that open it from any app, as `KeyBinding.saved` writes
  /// them (empty for Helmy's own); how fast it moves; what the person
  /// asks it to keep to; and the connection and model it runs on, null for
  /// the quickest here.
  final String handsKey = '',
  final HandsSpeed handsSpeed = .balanced,

  /// Whether Hands waits for a yes before it sends, pays or deletes, and past
  /// half the plan. Off: being told is the yes.
  final bool handsAsks = false,

  /// Whether Hands listens as soon as it opens.
  final bool handsListens = true,

  /// Whether Hands hears only while the talk key is held. Off (the owner's
  /// default, 2026-12-18): it hears everything said while it listens, hands off.
  final bool handsHoldToTalk = false,

  /// Whether what the model on this computer judges was not meant for Hands
  /// is set aside, not sent.
  ///
  /// Off by default: on, it set aside real requests twice (2026-12-16).
  final bool handsSkipsAside = false,

  /// Whether Hands chats are kept on this computer, to be read back.
  final bool handsKeeps = true,
  final String handsNote = '',
  final EnginePin? handsPin,

  /// A snapshot taken: a sound ('Pop', 'Tink', or '' for none) and a flash.
  final String snapshotSound = 'Pop',
  final bool snapshotFlash = true,

  /// Chats at work when Helmy closed carry on when it opens again.
  final bool carryOnAfterRestart = false,

  /// Commands run fenced in to the chat's folders, by the connection's own
  /// sandbox, and go ahead without asking.
  final bool sandboxCommands = false,

  /// What each row in the chat list shows besides its title: when it last
  /// changed, what it waits on or did, and the lines it changed.
  final bool rowTime = true,
  final bool rowLine = true,
  final bool rowChanges = true,

  /// A VS Code theme brought in, as `importedThemeToJson` writes it.
  final Map<String, Object?>? themeImport,

  /// Programs pointed at by hand, by name ('claude', 'codex'), for when
  /// Helmy cannot find them.
  final Map<String, String> programs = const {},

  /// Names given to connections, by engine id ('claude': 'Personal'): shown
  /// as "Claude Code (Personal)" in Settings, to tell accounts apart.
  final Map<String, String> connectionNames = const {},

  /// Whether the assistant may use the simulators, emulators and phones in
  /// the Device panel.
  final bool agentDevices = true,

  /// Secrets webhook senders sign events with, by thread: where one is set,
  /// unsigned events are turned away.
  final Map<String, String> hookSigning = const {},

  /// Keys the user chose for commands, by command name, as
  /// `KeyBinding.saved` writes them; the rest keep Helmy's own.
  final Map<String, String> keys = const {},

  /// Markdown in the message box shown as it is typed: bold, italic, code.
  final bool formatAsYouType = true,

  /// A message sent while a chat works redirects it at once, rather than
  /// waiting its turn; ⇧⌘Enter does the other.
  final bool steerByDefault = false,

  final ClockFormat clock = .system,

  /// Accounts added beside the usual Claude Code and Codex ones.
  final List<ConnectionAccount> accounts = const [],

  /// Tool servers added to Helmy, given to every connection.
  final List<ToolServer> toolServers = const [],

  /// Phones paired by their own keys, and the one whose code is showing.
  final List<PairedPhone> phones = const [],

  /// The person's other computers with Helmy, paired by the link each one's
  /// Settings > Phone gives: where a background agent can work too.
  final List<String> computers = const [],

  /// The user's choice of which kind of connection is best at a kind of
  /// work, by the kind's name: 'claude', 'codex', or 'any'. Kinds not here
  /// keep Mittolabs's choice ([defaultBestAt]).
  final Map<String, String> bestAt = const {},
  final Switching switching = .balanced,
  final bool notify = true,
  final ThemeChoice theme = .system,

  /// The colors, light and dark alike.
  final Palette palette = .helmy,

  /// A color for the main buttons and what is chosen.
  final AccentChoice accent = .none,
  final TextSize textSize = .medium,
  final Width width = .medium,
  final ShowSessions show = .active,
  final GroupSessions group = .none,
  final SortSessions sort = .recent,
  final bool sidebarOpen = true,

  /// How wide the sidebar is, as last dragged.
  final double sidebarWidth = 272,
  final List<PermissionRule> rules = const [],
  final String? ollamaModel,
  final bool wrapCode = false,
  final Recency recency = .all,

  /// Closing the window hides it and sessions keep working, until Quit.
  final bool keepRunning = true,

  /// Send with Enter (Shift+Enter for a new line), or with ⌘Enter.
  final bool sendWithEnter = true,

  /// Steps start open to show what went in and came out.
  final bool stepsOpen = false,

  /// Ask before a chat is deleted.
  final bool confirmDelete = true,

  /// A paired phone can reach Helmy here.
  final bool remoteOn = false,

  /// A paired phone may see and use this computer's screen, with a mark on
  /// it while one does.
  final bool remoteScreen = true,

  /// The key phones pair with (see `Pairing`); empty before the first.
  final String remoteKey = '',

  /// A paired phone reaches Helmy from anywhere, through the relay at
  /// helmy.ke (Helmy Connect), as well as on the same network. What goes
  /// through it is sealed with the phone's key, which the relay never has.
  final bool remoteAnywhere = true,

  /// This computer does not go to sleep while a chat is working (its
  /// screen may still turn off).
  final bool awakeWhileWorking = true,

  /// This computer's own key on the relay (an Ed25519 seed, base64url):
  /// its id there is made from it. Empty before the first time.
  final String relayKey = '',

  /// A chat settles by itself when its pull request merges, or after three
  /// days untouched.
  final bool settleOnItsOwn = true,

  /// Each session in a git repository on its own branch, in its own working
  /// copy, unless the project says otherwise.
  final bool ownCopies = false,

  /// Per project, by the repository's top folder.
  final Map<String, ProjectSettings> projects = const {},

  /// The person Helmy works for: their name and every address that is theirs.
  final You you = const You(),

  /// The kinds of work they do, each with its own accounts (workspaces.dart).
  final List<Workspace> workspaces = const [],

  /// The workspace a chat is in when nothing says otherwise.
  final String? defaultWorkspace,

  /// Send reports of Helmy's own errors and crashes to Mittolabs, with no
  /// conversation, file or path in them.
  final bool sendErrors = true,

  /// First-run setup has been finished or skipped.
  final bool setupDone = false,

  /// What draws pages in Preview.
  final PreviewEngine previewWith = .system,

  /// The Chromium browser Preview uses, by its program; null lets Helmy pick
  /// one of those installed.
  final String? chromiumBrowser,

  /// The app projects open in, by bundle id, as last chosen; null lets
  /// Helmy pick the editor used most recently.
  final String? editor,

  /// Each project's default branch brought up to date when its checkout is
  /// on it with nothing of its own (fast-forward only).
  final bool keepDefaultCurrent = true,

  /// The colors changes are shown in.
  final DiffColors diffColors = .greenRed,

  /// Changes only in spaces and tabs shown as unchanged.
  final bool diffHideSpace = false,

  /// Both Shift keys, in any app, snapshot the window in front into the
  /// message being written. Off until turned on: macOS must allow it.
  final bool snapshotKeys = false,
}) {
  /// The settings for the project at [repo] (a repository's top folder).
  /// The kind of connection best at [kind]: the user's choice, else
  /// Mittolabs's; null for any.
  String? bestFor(WorkKind kind) => switch (bestAt[kind.name]) {
    'any' => null,
    final String family => family,
    null => defaultBestAt[kind],
  };

  ProjectSettings project(String repo) => projects[repo] ?? const ProjectSettings();

  /// The project [folder] is in, by its settings: the one whose folder holds
  /// it; empty settings when none does.
  ProjectSettings projectAt(String folder) {
    for (final e in projects.entries) {
      if (folder == e.key || folder.startsWith('${e.key}/')) return e.value;
    }
    return const ProjectSettings();
  }

  /// Whether the assistant may use its browser in [folder]: no where a
  /// project it is in says so.
  bool browserIn(String folder) {
    for (final e in projects.entries) {
      if ((folder == e.key || folder.startsWith('${e.key}/')) && e.value.browser == false) {
        return false;
      }
    }
    return true;
  }

  /// Whether sessions in [repo] each get their own working copy.
  /// Whether messages may go to [engineId]: neither removed nor turned off.
  bool uses(String engineId) =>
      !disabledEngines.contains(engineId) && !pausedEngines.contains(engineId);

  bool ownCopiesIn(String repo) => project(repo).ownCopies ?? ownCopies;

  AppSettings copyWith({
    PermissionLevel? defaultLevel,
    FolderMode? folderMode,
    String? fixedFolder,
    Set<String>? disabledEngines,
    Set<String>? pausedEngines,
    bool? tourDue,
    List<ConnectionAccount>? accounts,
    List<ToolServer>? toolServers,
    List<PairedPhone>? phones,
    List<String>? computers,
    String? interfaceFont,
    String? codeFont,
    String? promptFont,
    double? contrast,
    AlertStyle? alertStyle,
    bool? quitTwice,
    int? settleDays,
    bool? keepWithPr,
    String? namingNote,
    bool? steerByDefault,
    bool? formatAsYouType,
    Map<String, String>? keys,
    String? commitStyle,
    Map<String, String>? hookSigning,
    Map<String, String>? programs,
    Map<String, String>? connectionNames,
    bool? agentDevices,
    Map<String, Object?>? themeImport,
    bool? carryOnAfterRestart,
    bool? sandboxCommands,
    bool? rowTime,
    bool? rowLine,
    bool? rowChanges,
    String? snapshotSound,
    String? snapshotKey,
    String? handsKey,
    HandsSpeed? handsSpeed,
    bool? handsAsks,
    bool? handsKeeps,
    bool? handsListens,
    bool? handsHoldToTalk,
    bool? handsSkipsAside,
    String? handsNote,
    EnginePin? Function()? handsPin,
    bool? snapshotFlash,
    double? previewZoom,
    List<String>? browserProfiles,
    String? browserProfile,
    String? previewAppearance,
    SearchEngine? searchEngine,
    bool? linksInHelmy,
    bool? copySemantic,
    String? copyPrefix,
    bool? copyFromRemote,
    String? copyFolder,
    bool? tidySettled,
    String? commitNote,
    bool? diffStacked,
    bool? diffFilesOpen,
    ClockFormat? clock,
    Map<String, String>? bestAt,
    Switching? switching,
    bool? notify,
    ThemeChoice? theme,
    Palette? palette,
    AccentChoice? accent,
    TextSize? textSize,
    Width? width,
    ShowSessions? show,
    GroupSessions? group,
    SortSessions? sort,
    bool? sidebarOpen,
    double? sidebarWidth,
    List<PermissionRule>? rules,
    String? ollamaModel,
    bool? wrapCode,
    Recency? recency,
    bool? keepRunning,
    bool? sendWithEnter,
    bool? stepsOpen,
    PreviewEngine? previewWith,
    String? chromiumBrowser,
    String? editor,
    bool? keepDefaultCurrent,
    DiffColors? diffColors,
    bool? diffHideSpace,
    bool? snapshotKeys,
    bool? confirmDelete,
    bool? remoteOn,
    bool? remoteScreen,
    String? remoteKey,
    bool? remoteAnywhere,
    bool? awakeWhileWorking,
    String? relayKey,
    bool? settleOnItsOwn,
    bool? ownCopies,
    Map<String, ProjectSettings>? projects,
    You? you,
    List<Workspace>? workspaces,
    String? defaultWorkspace,
    bool? sendErrors,
    bool? setupDone,
  }) => AppSettings(
    defaultLevel: defaultLevel ?? this.defaultLevel,
    folderMode: folderMode ?? this.folderMode,
    fixedFolder: fixedFolder ?? this.fixedFolder,
    disabledEngines: disabledEngines ?? this.disabledEngines,
    pausedEngines: pausedEngines ?? this.pausedEngines,
    tourDue: tourDue ?? this.tourDue,
    accounts: accounts ?? this.accounts,
    toolServers: toolServers ?? this.toolServers,
    phones: phones ?? this.phones,
    computers: computers ?? this.computers,
    interfaceFont: interfaceFont == '' ? null : interfaceFont ?? this.interfaceFont,
    codeFont: codeFont == '' ? null : codeFont ?? this.codeFont,
    promptFont: promptFont == '' ? null : promptFont ?? this.promptFont,
    contrast: contrast ?? this.contrast,
    alertStyle: alertStyle ?? this.alertStyle,
    quitTwice: quitTwice ?? this.quitTwice,
    settleDays: settleDays ?? this.settleDays,
    keepWithPr: keepWithPr ?? this.keepWithPr,
    namingNote: namingNote ?? this.namingNote,
    steerByDefault: steerByDefault ?? this.steerByDefault,
    formatAsYouType: formatAsYouType ?? this.formatAsYouType,
    keys: keys ?? this.keys,
    commitStyle: commitStyle ?? this.commitStyle,
    hookSigning: hookSigning ?? this.hookSigning,
    programs: programs ?? this.programs,
    connectionNames: connectionNames ?? this.connectionNames,
    agentDevices: agentDevices ?? this.agentDevices,
    themeImport: themeImport ?? this.themeImport,
    carryOnAfterRestart: carryOnAfterRestart ?? this.carryOnAfterRestart,
    sandboxCommands: sandboxCommands ?? this.sandboxCommands,
    rowTime: rowTime ?? this.rowTime,
    rowLine: rowLine ?? this.rowLine,
    rowChanges: rowChanges ?? this.rowChanges,
    snapshotSound: snapshotSound ?? this.snapshotSound,
    snapshotKey: snapshotKey ?? this.snapshotKey,
    handsKey: handsKey ?? this.handsKey,
    handsSpeed: handsSpeed ?? this.handsSpeed,
    handsAsks: handsAsks ?? this.handsAsks,
    handsKeeps: handsKeeps ?? this.handsKeeps,
    handsListens: handsListens ?? this.handsListens,
    handsHoldToTalk: handsHoldToTalk ?? this.handsHoldToTalk,
    handsSkipsAside: handsSkipsAside ?? this.handsSkipsAside,
    handsNote: handsNote ?? this.handsNote,
    handsPin: handsPin == null ? this.handsPin : handsPin(),
    snapshotFlash: snapshotFlash ?? this.snapshotFlash,
    previewZoom: previewZoom ?? this.previewZoom,
    browserProfiles: browserProfiles ?? this.browserProfiles,
    browserProfile: browserProfile ?? this.browserProfile,
    previewAppearance: previewAppearance ?? this.previewAppearance,
    searchEngine: searchEngine ?? this.searchEngine,
    linksInHelmy: linksInHelmy ?? this.linksInHelmy,
    copySemantic: copySemantic ?? this.copySemantic,
    copyPrefix: copyPrefix ?? this.copyPrefix,
    copyFromRemote: copyFromRemote ?? this.copyFromRemote,
    copyFolder: copyFolder == '' ? null : copyFolder ?? this.copyFolder,
    tidySettled: tidySettled ?? this.tidySettled,
    commitNote: commitNote ?? this.commitNote,
    diffStacked: diffStacked ?? this.diffStacked,
    diffFilesOpen: diffFilesOpen ?? this.diffFilesOpen,
    clock: clock ?? this.clock,
    bestAt: bestAt ?? this.bestAt,
    switching: switching ?? this.switching,
    notify: notify ?? this.notify,
    theme: theme ?? this.theme,
    palette: palette ?? this.palette,
    accent: accent ?? this.accent,
    textSize: textSize ?? this.textSize,
    width: width ?? this.width,
    show: show ?? this.show,
    group: group ?? this.group,
    sort: sort ?? this.sort,
    sidebarOpen: sidebarOpen ?? this.sidebarOpen,
    sidebarWidth: sidebarWidth ?? this.sidebarWidth,
    rules: rules ?? this.rules,
    ollamaModel: ollamaModel ?? this.ollamaModel,
    wrapCode: wrapCode ?? this.wrapCode,
    recency: recency ?? this.recency,
    keepRunning: keepRunning ?? this.keepRunning,
    sendWithEnter: sendWithEnter ?? this.sendWithEnter,
    stepsOpen: stepsOpen ?? this.stepsOpen,
    previewWith: previewWith ?? this.previewWith,
    chromiumBrowser: chromiumBrowser ?? this.chromiumBrowser,
    editor: editor ?? this.editor,
    keepDefaultCurrent: keepDefaultCurrent ?? this.keepDefaultCurrent,
    diffColors: diffColors ?? this.diffColors,
    diffHideSpace: diffHideSpace ?? this.diffHideSpace,
    snapshotKeys: snapshotKeys ?? this.snapshotKeys,
    confirmDelete: confirmDelete ?? this.confirmDelete,
    remoteOn: remoteOn ?? this.remoteOn,
    remoteScreen: remoteScreen ?? this.remoteScreen,
    remoteKey: remoteKey ?? this.remoteKey,
    remoteAnywhere: remoteAnywhere ?? this.remoteAnywhere,
    awakeWhileWorking: awakeWhileWorking ?? this.awakeWhileWorking,
    relayKey: relayKey ?? this.relayKey,
    settleOnItsOwn: settleOnItsOwn ?? this.settleOnItsOwn,
    ownCopies: ownCopies ?? this.ownCopies,
    projects: projects ?? this.projects,
    you: you ?? this.you,
    workspaces: workspaces ?? this.workspaces,
    defaultWorkspace: defaultWorkspace ?? this.defaultWorkspace,
    sendErrors: sendErrors ?? this.sendErrors,
    setupDone: setupDone ?? this.setupDone,
  );

  Map<String, Object?> toJson() => {
    'defaultLevel': defaultLevel.id,
    'folderMode': folderMode.name,
    'fixedFolder': fixedFolder,
    'disabledEngines': disabledEngines.toList(),
    'pausedEngines': pausedEngines.toList(),
    'tourDue': tourDue,
    if (accounts.isNotEmpty) 'accounts': [for (final a in accounts) a.toJson()],
    if (toolServers.isNotEmpty) 'toolServers': [for (final t in toolServers) t.toJson()],
    if (phones.isNotEmpty) 'phones': [for (final p in phones) p.toJson()],
    if (computers.isNotEmpty) 'computers': computers,
    'bestAt': bestAt,
    'interfaceFont': interfaceFont,
    'codeFont': codeFont,
    'promptFont': promptFont,
    'contrast': contrast,
    'alertStyle': alertStyle.name,
    'quitTwice': quitTwice,
    'settleDays': settleDays,
    'keepWithPr': keepWithPr,
    'namingNote': namingNote,
    'steerByDefault': steerByDefault,
    'formatAsYouType': formatAsYouType,
    'keys': keys,
    'commitStyle': commitStyle,
    'hookSigning': hookSigning,
    'programs': programs,
    'connectionNames': connectionNames,
    'agentDevices': agentDevices,
    'themeImport': themeImport,
    'carryOnAfterRestart': carryOnAfterRestart,
    'sandboxCommands': sandboxCommands,
    'rowTime': rowTime,
    'rowLine': rowLine,
    'rowChanges': rowChanges,
    'snapshotSound': snapshotSound,
    'snapshotKey': snapshotKey,
    'handsKey': handsKey,
    'handsSpeed': handsSpeed.name,
    'handsAsks': handsAsks,
    'handsKeeps': handsKeeps,
    'handsListens': handsListens,
    'handsHoldToTalk': handsHoldToTalk,
    'handsSkipsAside': handsSkipsAside,
    'handsNote': handsNote,
    'handsPin': handsPin?.toJson(),
    'snapshotFlash': snapshotFlash,
    'previewZoom': previewZoom,
    'browserProfiles': browserProfiles,
    'browserProfile': browserProfile,
    'previewAppearance': previewAppearance,
    'searchEngine': searchEngine.name,
    'linksInHelmy': linksInHelmy,
    'copySemantic': copySemantic,
    'copyPrefix': copyPrefix,
    'copyFromRemote': copyFromRemote,
    'copyFolder': copyFolder,
    'tidySettled': tidySettled,
    'commitNote': commitNote,
    'diffStacked': diffStacked,
    'diffFilesOpen': diffFilesOpen,
    'clock': clock.name,
    'switching': switching.name,
    'notify': notify,
    'theme': theme.name,
    'palette': palette.name,
    'accent': accent.name,
    'textSize': textSize.name,
    'width': width.name,
    'show': show.name,
    'group': group.name,
    'sort': sort.name,
    'sidebarOpen': sidebarOpen,
    'sidebarWidth': sidebarWidth,
    'rules': [for (final r in rules) r.toJson()],
    'ollamaModel': ollamaModel,
    'wrapCode': wrapCode,
    'recency': recency.name,
    'keepRunning': keepRunning,
    'sendWithEnter': sendWithEnter,
    'stepsOpen': stepsOpen,
    'previewWith': previewWith.name,
    'chromiumBrowser': chromiumBrowser,
    'editor': editor,
    'keepDefaultCurrent': keepDefaultCurrent,
    'diffColors': diffColors.name,
    'diffHideSpace': diffHideSpace,
    'snapshotKeys': snapshotKeys,
    'confirmDelete': confirmDelete,
    'remoteOn': remoteOn,
    'remoteScreen': remoteScreen,
    'remoteKey': remoteKey,
    if (!remoteAnywhere) 'remoteAnywhere': false,
    if (!awakeWhileWorking) 'awakeWhileWorking': false,
    if (relayKey.isNotEmpty) 'relayKey': relayKey,
    'settleOnItsOwn': settleOnItsOwn,
    'ownCopies': ownCopies,
    'projects': {for (final e in projects.entries) e.key: e.value.toJson()},
    if (!you.isEmpty) 'you': you.toJson(),
    if (workspaces.isNotEmpty) 'workspaces': [for (final w in workspaces) w.toJson()],
    'defaultWorkspace': ?defaultWorkspace,
    'sendErrors': sendErrors,
    'setupDone': setupDone,
  };

  static AppSettings fromJson(Map<String, Object?> json) => AppSettings(
    defaultLevel: PermissionLevel.fromId(json['defaultLevel'] as String?),
    folderMode: FolderMode.values.asNameMap()[json['folderMode']] ?? .none,
    fixedFolder: json['fixedFolder'] as String?,
    disabledEngines: {...((json['disabledEngines'] as List?) ?? const []).whereType<String>()},
    pausedEngines: {...((json['pausedEngines'] as List?) ?? const []).whereType<String>()},
    tourDue: json['tourDue'] as bool? ?? false,
    interfaceFont: json['interfaceFont'] as String?,
    codeFont: json['codeFont'] as String?,
    promptFont: json['promptFont'] as String?,
    contrast: (json['contrast'] as num?)?.toDouble() ?? 0,
    alertStyle: AlertStyle.values.asNameMap()[json['alertStyle']] ?? .both,
    quitTwice: json['quitTwice'] as bool? ?? true,
    settleDays: (json['settleDays'] as num?)?.toInt() ?? 3,
    keepWithPr: json['keepWithPr'] as bool? ?? true,
    namingNote: json['namingNote'] as String? ?? '',
    steerByDefault: json['steerByDefault'] as bool? ?? false,
    formatAsYouType: json['formatAsYouType'] as bool? ?? true,
    keys: {for (final e in ((json['keys'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}'},
    commitStyle: json['commitStyle'] as String? ?? 'repository',
    hookSigning: {
      for (final e in ((json['hookSigning'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}',
    },
    programs: {
      for (final e in ((json['programs'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}',
    },
    connectionNames: {
      for (final e in ((json['connectionNames'] as Map?) ?? const {}).entries)
        '${e.key}': '${e.value}',
    },
    agentDevices: json['agentDevices'] as bool? ?? true,
    themeImport: (json['themeImport'] as Map?)?.cast<String, Object?>(),
    carryOnAfterRestart: json['carryOnAfterRestart'] as bool? ?? false,
    sandboxCommands: json['sandboxCommands'] as bool? ?? false,
    rowTime: json['rowTime'] as bool? ?? true,
    rowLine: json['rowLine'] as bool? ?? true,
    rowChanges: json['rowChanges'] as bool? ?? true,
    snapshotSound: json['snapshotSound'] as String? ?? 'Pop',
    snapshotKey: json['snapshotKey'] as String? ?? '',
    handsKey: json['handsKey'] as String? ?? '',
    handsSpeed: HandsSpeed.values.asNameMap()[json['handsSpeed']] ?? .balanced,
    handsAsks: json['handsAsks'] == true,
    handsKeeps: json['handsKeeps'] != false,
    handsListens: json['handsListens'] != false,
    handsHoldToTalk: json['handsHoldToTalk'] == true,
    handsSkipsAside: json['handsSkipsAside'] == true,
    handsNote: json['handsNote'] as String? ?? '',
    handsPin: json['handsPin'] is Map
        ? EnginePin.fromJson((json['handsPin']! as Map).cast())
        : null,
    snapshotFlash: json['snapshotFlash'] as bool? ?? true,
    previewZoom: (json['previewZoom'] as num?)?.toDouble() ?? 1,
    browserProfiles: [...((json['browserProfiles'] as List?) ?? const []).map((p) => '$p')],
    browserProfile: json['browserProfile'] as String? ?? '',
    previewAppearance: json['previewAppearance'] as String? ?? 'system',
    searchEngine: SearchEngine.values.asNameMap()[json['searchEngine']] ?? .duckDuckGo,
    linksInHelmy: json['linksInHelmy'] as bool? ?? false,
    copySemantic: json['copySemantic'] as bool? ?? true,
    copyPrefix: json['copyPrefix'] as String? ?? 'helmy/',
    copyFromRemote: json['copyFromRemote'] as bool? ?? false,
    copyFolder: json['copyFolder'] as String?,
    tidySettled: json['tidySettled'] as bool? ?? false,
    commitNote: json['commitNote'] as String? ?? '',
    diffStacked: json['diffStacked'] as bool? ?? false,
    diffFilesOpen: json['diffFilesOpen'] as bool? ?? false,
    clock: ClockFormat.values.asNameMap()[json['clock']] ?? .system,
    bestAt: {
      for (final e in ((json['bestAt'] as Map?) ?? const {}).entries) '${e.key}': '${e.value}',
    },
    phones: [
      for (final p in (json['phones'] as List?) ?? const [])
        if (p is Map) PairedPhone.fromJson(p.cast<String, Object?>()),
    ],
    computers: [
      for (final c in (json['computers'] as List?) ?? const [])
        if (c is String) c,
    ],
    accounts: [
      for (final a in (json['accounts'] as List?) ?? const [])
        if (a is Map) ConnectionAccount.fromJson(a.cast<String, Object?>()),
    ],
    toolServers: [
      for (final t in (json['toolServers'] as List?) ?? const []) ?ToolServer.fromJson(t),
    ],
    switching: Switching.values.asNameMap()[json['switching']] ?? .balanced,
    notify: json['notify'] as bool? ?? true,
    theme: ThemeChoice.values.asNameMap()[json['theme']] ?? .system,
    palette: Palette.values.asNameMap()[json['palette']] ?? .helmy,
    accent: AccentChoice.values.asNameMap()[json['accent']] ?? .none,
    textSize: TextSize.values.asNameMap()[json['textSize']] ?? .medium,
    width: Width.values.asNameMap()[json['width']] ?? .medium,
    show: ShowSessions.values.asNameMap()[json['show']] ?? .active,
    group: GroupSessions.values.asNameMap()[json['group']] ?? .none,
    sort: SortSessions.values.asNameMap()[json['sort']] ?? .recent,
    sidebarOpen: json['sidebarOpen'] as bool? ?? true,
    sidebarWidth: (json['sidebarWidth'] as num?)?.toDouble() ?? 272,
    rules: [
      for (final r in (json['rules'] as List? ?? const []).whereType<Map>())
        PermissionRule.fromJson(r.cast()),
    ],
    ollamaModel: json['ollamaModel'] as String?,
    wrapCode: json['wrapCode'] as bool? ?? false,
    recency: Recency.values.asNameMap()[json['recency']] ?? .all,
    keepRunning: json['keepRunning'] as bool? ?? true,
    sendWithEnter: json['sendWithEnter'] as bool? ?? true,
    stepsOpen: json['stepsOpen'] as bool? ?? false,
    previewWith: PreviewEngine.values.asNameMap()[json['previewWith']] ?? .system,
    chromiumBrowser: json['chromiumBrowser'] as String?,
    editor: json['editor'] as String?,
    keepDefaultCurrent: json['keepDefaultCurrent'] as bool? ?? true,
    diffColors: DiffColors.values.asNameMap()[json['diffColors']] ?? .greenRed,
    diffHideSpace: json['diffHideSpace'] as bool? ?? false,
    snapshotKeys: json['snapshotKeys'] as bool? ?? false,
    confirmDelete: json['confirmDelete'] as bool? ?? true,
    remoteOn: json['remoteOn'] as bool? ?? false,
    remoteScreen: json['remoteScreen'] as bool? ?? true,
    remoteKey: json['remoteKey'] as String? ?? '',
    remoteAnywhere: json['remoteAnywhere'] as bool? ?? true,
    awakeWhileWorking: json['awakeWhileWorking'] as bool? ?? true,
    relayKey: json['relayKey'] as String? ?? '',
    settleOnItsOwn: json['settleOnItsOwn'] as bool? ?? true,
    ownCopies: json['ownCopies'] as bool? ?? false,
    projects: {
      for (final e in ((json['projects'] as Map?) ?? const {}).entries)
        '${e.key}': ProjectSettings.fromJson((e.value as Map).cast()),
    },
    you: You.fromJson(json['you']),
    workspaces: [for (final w in (json['workspaces'] as List?) ?? const []) ?Workspace.fromJson(w)],
    defaultWorkspace: json['defaultWorkspace'] as String?,
    sendErrors: json['sendErrors'] as bool? ?? true,
    // Someone who used Helmy before setup existed has set it up already.
    setupDone: json['setupDone'] as bool? ?? json.containsKey('disabledEngines'),
  );
}

/// The settings a person chooses, by the names Settings shows them under,
/// with the fields each covers. What restoring the defaults puts back; not
/// connections, projects, rules or the window's layout, which are what was
/// set up rather than chosen.
const restorableSettings = <String, List<String>>{
  'Theme': ['theme'],
  'Text size': ['textSize'],
  'Chat width': ['width'],
  'Wrap long code blocks': ['wrapCode'],
  'Diff colors': ['diffColors'],
  'Ignore whitespace': ['diffHideSpace'],
  'Screenshots with both Shift keys': ['snapshotKeys'],
  'Chat notifications': ['notify'],
  'Keep running in the background': ['keepRunning'],
  'Send with': ['sendWithEnter'],
  'Worktree for each thread': ['ownCopies'],
  'Update default branches automatically': ['keepDefaultCurrent'],
  'Send error reports': ['sendErrors'],
  'Expand steps by default': ['stepsOpen'],
  'Ask before deleting a chat': ['confirmDelete'],
  'Mark inactive chats done': ['settleOnItsOwn', 'settleDays'],
  'Keep chats with an open pull request': ['keepWithPr'],
  'Chat titles': ['namingNote'],
  'Messages sent while working': ['steerByDefault'],
  'Developer mode': ['developer'],
  'Format as you type': ['formatAsYouType'],
  'Shortcuts': ['keys'],
  'Commits and pull requests': ['commitStyle', 'commitNote'],
  'Branch names': ['copySemantic', 'copyPrefix'],
  'Zoom': ['previewZoom'],
  'Device control': ['agentDevices'],
  'Resume chats after restart': ['carryOnAfterRestart'],
  'Sandbox commands': ['sandboxCommands'],
  'Hands shortcut': ['handsKey'],
  'Speed': ['handsSpeed'],
  'Ask first': ['handsAsks'],
  'Keep Hands chats': ['handsKeeps'],
  'Listen when it opens': ['handsListens'],
  'Hold a key to talk': ['handsHoldToTalk'],
  'Skip what is not for Hands': ['handsSkipsAside'],
  'Your voice': [],
  'Your name': [],
  'Your addresses': [],
  'Workspaces': [],
  'Default workspace': [],
  'Workspace': [],
  'Hands model': ['handsPin'],
  'Hands instructions': ['handsNote'],
  'Chat list: time': ['rowTime'],
  'Chat list: status line': ['rowLine'],
  'Chat list: changes': ['rowChanges'],
  'When a screenshot is taken': ['snapshotSound', 'snapshotFlash'],
  'Page appearance': ['previewAppearance'],
  'Search engine': ['searchEngine'],
  'Open links in': ['linksInHelmy'],
  'Worktree base': ['copyFromRemote'],
  'Worktree location': ['copyFolder'],
  'Remove worktrees of finished chats': ['tidySettled'],
  'Unified diff': ['diffStacked'],
  "Each file's change open": ['diffFilesOpen'],
  'Use Helmy from your phone': ['remoteOn'],
  'Screen sharing': ['remoteScreen'],
  'From anywhere': ['remoteAnywhere'],
  'Stay awake while working': ['awakeWhileWorking'],
  'Default folder for new chats': ['folderMode', 'fixedFolder'],
  'Move to an agent with more room': ['switching'],
  'Browser engine': ['previewWith'],
  'Chromium browser': ['chromiumBrowser'],
  'Editor projects open in': ['editor'],
  'Chat list': ['show', 'group', 'sort', 'recency'],
  'Strengths': ['bestAt'],
  'Interface font': ['interfaceFont'],
  'Code font': ['codeFont'],
  'Message font': ['promptFont'],
  'Contrast': ['contrast'],
  'Time format': ['clock'],
  'Alert style': ['alertStyle'],
  'Confirm before quitting': ['quitTwice'],
};

/// The names of the settings in [s] that differ from Helmy's own, in the
/// order Settings shows them.
List<String> changedSettings(AppSettings s) {
  final now = s.toJson();
  final defaults = const AppSettings().toJson();
  return [
    for (final MapEntry(key: label, value: fields) in restorableSettings.entries)
      if (fields.any((f) => jsonEncode(now[f]) != jsonEncode(defaults[f]))) label,
  ];
}

/// [s] with the settings named in [labels] (all that changed when null) as
/// Helmy has them, everything else kept.
AppSettings withDefaults(AppSettings s, [Iterable<String>? labels]) {
  final json = s.toJson();
  final defaults = const AppSettings().toJson();
  for (final label in labels ?? changedSettings(s)) {
    for (final f in restorableSettings[label] ?? const <String>[]) {
      json[f] = defaults[f];
    }
  }
  return AppSettings.fromJson(jsonDecode(jsonEncode(json)) as Map<String, Object?>);
}
