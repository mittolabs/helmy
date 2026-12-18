import 'settings_view_model.dart';

/// One thing Settings can be searched for: a setting, or a part of a page.
/// [title] is the row's or heading's title as the page draws it, which is
/// how the page finds it to scroll to; [keywords] are other words people
/// use for it.
typedef SettingEntry = ({String title, SettingsSection section, String keywords});

/// Everything in Settings, page by page, in the pages' order.
const List<SettingEntry> settingsIndex = [
  // General.
  (
    title: 'Chat notifications',
    section: .general,
    keywords: 'notifications alerts badge sound done finished approval',
  ),
  (title: 'Alert style', section: .general, keywords: 'notification sound banner alert quiet'),
  (
    title: 'Confirm before quitting',
    section: .general,
    keywords: 'quit confirm close command q twice hold',
  ),
  (
    title: 'Device control',
    section: .general,
    keywords: 'simulator emulator phone device panel tap apps computer use',
  ),
  (
    title: 'Sandbox commands',
    section: .general,
    keywords: 'sandbox seatbelt bubblewrap commands bash safe approvals',
  ),
  (
    title: 'Resume chats after restart',
    section: .general,
    keywords: 'resume restart crash update continue',
  ),
  (
    title: 'Keep running in the background',
    section: .general,
    keywords: 'background quit close window dock keep running',
  ),
  (
    title: 'Send with',
    section: .general,
    keywords: 'enter return shift new line keyboard send shortcut',
  ),
  (
    title: 'Worktree for each thread',
    section: .general,
    keywords: 'worktree branch copy git parallel',
  ),
  (
    title: 'Update default branches automatically',
    section: .general,
    keywords: 'pull fetch main git update automatically',
  ),
  (title: 'Send error reports', section: .general, keywords: 'crash bugs diagnostics privacy'),
  (
    title: 'Expand steps by default',
    section: .general,
    keywords: 'tools commands expanded collapsed details',
  ),
  (title: 'Open at login', section: .general, keywords: 'startup launch boot start automatically'),
  (title: 'Ask before deleting a chat', section: .general, keywords: 'confirm confirmation delete'),
  (title: 'Keep chats with an open pull request', section: .general, keywords: 'pr settle done'),
  (
    title: 'Messages sent while working',
    section: .general,
    keywords: 'queue steer follow up redirect interrupt',
  ),
  (
    title: 'Format as you type',
    section: .general,
    keywords: 'markdown rich text bold italic composer',
  ),
  (title: 'Chat titles', section: .general, keywords: 'names titles naming instructions'),
  (
    title: 'Mark inactive chats done',
    section: .general,
    keywords: 'settle settled done inactive automatically archive',
  ),
  (
    title: 'Default folder for new chats',
    section: .general,
    keywords: 'folder new chat project directory where',
  ),
  (
    title: 'Screenshots with both Shift keys',
    section: .general,
    keywords: 'screenshot capture window shortcut snap',
  ),
  (title: 'When a screenshot is taken', section: .general, keywords: 'screenshot sound flash test'),
  (
    title: 'Stay awake while working',
    section: .general,
    keywords: 'sleep caffeinate awake power energy keep running laptop',
  ),
  // You and your workspaces.
  (title: 'Your name', section: .you, keywords: 'me profile who'),
  (title: 'Your addresses', section: .you, keywords: 'email mail main sign in accounts'),
  (
    title: 'Workspaces',
    section: .you,
    keywords: 'work personal company client accounts route borrow',
  ),
  (title: 'Default workspace', section: .you, keywords: 'work personal fallback'),
  (title: 'Workspace', section: .projects, keywords: 'project work personal company accounts'),
  // Hands.
  (
    title: 'Use this computer by talking',
    section: .hands,
    keywords: 'hands computer use voice talk speak control screen mouse skydive',
  ),
  (title: 'Hands shortcut', section: .hands, keywords: 'keys hotkey open anywhere'),
  (title: 'Speed', section: .hands, keywords: 'fast slow deliberate cursor pointer'),
  (title: 'Your voice', section: .hands, keywords: 'voice speaker only me recognize learn enroll'),
  (
    title: 'Skip what is not for Hands',
    section: .hands,
    keywords: 'side remarks talking others ignore ollama local model',
  ),
  (
    title: 'Hold a key to talk',
    section: .hands,
    keywords: 'push to talk hold key option ctrl hands free microphone',
  ),
  (title: 'Listen when it opens', section: .hands, keywords: 'microphone voice audio talk start'),
  (title: 'Ask first', section: .hands, keywords: 'approve permission confirm yes voice'),
  (
    title: 'Keep Hands chats',
    section: .hands,
    keywords: 'history transcript log audit record privacy delete',
  ),
  (title: 'Hands model', section: .hands, keywords: 'haiku sonnet codex auto quickest'),
  (title: 'Hands instructions', section: .hands, keywords: 'custom instructions prefer'),
  (
    title: 'What is sent',
    section: .hands,
    keywords: 'privacy hands window titles picture speech data',
  ),
  // Appearance.
  (title: 'Theme', section: .appearance, keywords: 'dark light mode system color scheme'),
  (title: 'Chat list: time', section: .appearance, keywords: 'sidebar chat list row time'),
  (
    title: 'Chat list: status line',
    section: .appearance,
    keywords: 'sidebar chat list row status line',
  ),
  (title: 'Chat list: changes', section: .appearance, keywords: 'sidebar chat list row changes'),
  (title: 'Colors', section: .appearance, keywords: 'palette theme stone mist colours'),
  (
    title: 'Import VS Code theme',
    section: .appearance,
    keywords: 'import vscode theme json colors dracula nord',
  ),
  (title: 'Accent', section: .appearance, keywords: 'color highlight buttons blue rose'),
  (title: 'Interface font', section: .appearance, keywords: 'font family typeface type'),
  (title: 'Code font', section: .appearance, keywords: 'monospace mono font code terminal'),
  (title: 'Message font', section: .appearance, keywords: 'prompt composer typing font'),
  (title: 'Contrast', section: .appearance, keywords: 'contrast borders accessibility readable'),
  (title: 'Time format', section: .appearance, keywords: 'clock 24 hour 12 hour am pm time'),
  (title: 'Text size', section: .appearance, keywords: 'font bigger smaller zoom scale'),
  (title: 'Chat width', section: .appearance, keywords: 'chat width wide layout column'),
  (title: 'Wrap long code blocks', section: .appearance, keywords: 'word wrap lines code'),
  (title: 'Diff colors', section: .appearance, keywords: 'diff red green blue orange colorblind'),
  (
    title: 'Unified diff',
    section: .appearance,
    keywords: 'diff split stacked unified side by side',
  ),
  (
    title: "Each file's change open",
    section: .appearance,
    keywords: 'diff expanded collapsed files',
  ),
  (title: 'Icon and pin', section: .projects, keywords: 'project emoji icon pin first'),
  (title: 'Branch names', section: .projects, keywords: 'worktree branch prefix semantic feat fix'),
  (title: 'Worktree base', section: .projects, keywords: 'worktree remote origin base'),
  (title: 'Worktree location', section: .projects, keywords: 'worktree folder location path'),
  (
    title: 'Remove worktrees of finished chats',
    section: .projects,
    keywords: 'worktree cleanup delete remove clean',
  ),
  (
    title: 'Commits and pull requests',
    section: .projects,
    keywords: 'commit message conventional style writing pr template',
  ),
  (title: 'Ignore whitespace', section: .appearance, keywords: 'whitespace diff ignore'),
  // Preview panel.
  (title: 'Browser engine', section: .preview, keywords: 'browser webkit chromium preview engine'),
  (title: 'Zoom', section: .preview, keywords: 'preview zoom scale size page'),
  (
    title: 'Page appearance',
    section: .preview,
    keywords: 'preview dark light appearance color scheme',
  ),
  (
    title: 'Search engine',
    section: .preview,
    keywords: 'search engine google duckduckgo bing brave kagi',
  ),
  (title: 'Open links in', section: .preview, keywords: 'links browser preview open target'),
  (
    title: 'Profile',
    section: .preview,
    keywords: 'browser profile sign in cookies accounts work personal',
  ),
  (title: 'Chromium browser', section: .preview, keywords: 'chrome edge brave arc browser'),
  // Connections.
  (
    title: 'Connections',
    section: .agents,
    keywords: 'claude code codex ollama accounts sign in update version',
  ),
  // Usage.
  (title: 'Usage limits', section: .usage, keywords: 'usage limits quota room left reset'),
  (
    title: 'Switch connections at limits',
    section: .usage,
    keywords: 'routing switching limits usage headroom',
  ),
  (
    title: 'Strengths',
    section: .agents,
    keywords: 'advanced code writing research pictures quick questions which connection strengths',
  ),
  (
    title: 'Local model',
    section: .agents,
    keywords: 'ollama offline model on this computer mac pc llm',
  ),
  (title: 'Routing', section: .agents, keywords: 'routing switching which connection limits'),
  (title: 'Ollama model', section: .agents, keywords: 'local model offline llm'),
  // Skills.
  (title: 'Helmy\'s skills', section: .skills, keywords: 'skills commands slash skill.md new add'),
  // Tools.
  (
    title: 'Accounts',
    section: .tools,
    keywords: 'gmail calendar slack notion drive integrations connectors sign in',
  ),
  (title: 'Add MCP server', section: .tools, keywords: 'mcp server tools plugins integrations'),
  // What Helmy learned, and memory files.
  (title: 'Memory', section: .learned, keywords: 'lessons learned corrections habits forget'),
  (
    title: 'Instructions',
    section: .memory,
    keywords: 'remember notes instructions claude.md agents.md',
  ),
  // Storage.
  (
    title: 'Storage locations',
    section: .storage,
    keywords: 'storage disk space folders cache clear',
  ),
  (
    title: 'Running processes',
    section: .storage,
    keywords: 'processes diagnostics cpu memory stop kill logs',
  ),
  // Data.
  (title: 'Export chats', section: .data, keywords: 'export markdown backup history'),
  (title: 'Export all chats', section: .data, keywords: 'export markdown backup save'),
  (title: 'Import chats', section: .data, keywords: 'import history claude codex'),
  (
    title: 'Clean up old files',
    section: .data,
    keywords: 'tidy cleanup delete pasted pictures screenshots old leftovers',
  ),
  // Keyboard.
  (title: 'Shortcuts', section: .keyboard, keywords: 'keyboard keybindings hotkeys keys'),
  // Projects.
  (title: 'Projects', section: .projects, keywords: 'repositories folders actions scripts'),
  // Phone.
  (
    title: 'Use Helmy from your phone',
    section: .phone,
    keywords: 'remote mobile iphone android pair qr',
  ),
  (
    title: 'Screen sharing',
    section: .phone,
    keywords: 'screen share remote control see use computer from phone',
  ),
  (
    title: 'From anywhere',
    section: .phone,
    keywords: 'helmy connect relay away internet https tailscale remote access outside',
  ),
  (title: 'Pair a phone', section: .phone, keywords: 'qr code pairing key'),
  (title: 'Paired phones', section: .phone, keywords: 'unpair revoke remove phone devices'),
  (
    title: 'Other computers',
    section: .phone,
    keywords: 'background agents another computer mac pc windows linux pair chrome extension link',
  ),
  (
    title: 'Keys and passwords',
    section: .vault,
    keywords: 'vault secrets api keys passwords tokens keychain env',
  ),
  (title: 'HashiCorp Vault', section: .vault, keywords: 'hashicorp vault secrets server token'),
  (title: 'In a terminal', section: .vault, keywords: 'helmy run terminal command secrets'),
  (title: 'helmy run', section: .vault, keywords: 'helmy run command secrets terminal npm'),
  // Archive.
  (
    title: 'Archived chats',
    section: .archive,
    keywords: 'archive unarchive restore deleted old hidden',
  ),
  // About.
  (title: 'Helmy', section: .about, keywords: 'about version update release'),
  (title: 'Privacy', section: .about, keywords: 'privacy data sent telemetry policy'),
  (title: 'Licenses', section: .about, keywords: 'open source licenses credits'),
];

/// The entries that match [query], best first: every word must appear in the
/// title, the page's name or the keywords; a title that matches outranks one
/// matched by its keywords.
List<SettingEntry> searchSettings(String query, String Function(SettingsSection) pageName) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return const [];
  final words = q.split(RegExp(r'\s+'));
  final out = <(SettingEntry, int, int)>[];
  for (final (i, e) in settingsIndex.indexed) {
    final title = e.title.toLowerCase();
    final all = '$title ${pageName(e.section).toLowerCase()} ${e.keywords}';
    if (!words.every(all.contains)) continue;
    final rank = title == q
        ? 5
        : title.startsWith(q)
        ? 4
        : title.contains(q)
        ? 3
        : words.every(title.contains)
        ? 2
        : 1;
    out.add((e, rank, i));
  }
  out.sort((a, b) => b.$2 != a.$2 ? b.$2.compareTo(a.$2) : a.$3.compareTo(b.$3));
  return [for (final (e, _, _) in out) e];
}
