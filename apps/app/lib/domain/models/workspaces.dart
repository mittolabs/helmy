/// The person, and the kinds of work they do, each with its own accounts (the
/// owner, 2026-12-16, board design/board/accounts: "think about it in a
/// scalable way, not for me only").
///
/// One person signs in with many accounts and works for more than one place:
/// a company, their own products, themselves. A [Workspace] is one of those:
/// its main email (where anything for the person goes, in that work), the AI
/// accounts it uses in order, how its projects are known, and what it may
/// borrow from when its own accounts are out. Every address of the person's
/// is either the main for a workspace or used only to sign in, and nothing is
/// ever sent to one used only to sign in.
library;

/// What the chats read of the person's setup, on every message (settings).
typedef WorkspaceSetup = ({
  You you,
  List<Workspace> all,
  String? defaultId,
  String? Function(String folder) project,
});

/// The person Helmy works for.
class const You({
  /// What they are called.
  final String name = '',

  /// Every email address that is theirs: the mains of their workspaces and
  /// those they only sign in with.
  final List<String> addresses = const [],
}) {
  bool get isEmpty => name.trim().isEmpty && addresses.isEmpty;

  You copyWith({String? name, List<String>? addresses}) =>
      You(name: name ?? this.name, addresses: addresses ?? this.addresses);

  Map<String, Object?> toJson() => {
    if (name.isNotEmpty) 'name': name,
    if (addresses.isNotEmpty) 'addresses': addresses,
  };

  static You fromJson(Object? json) {
    if (json is! Map) return const You();
    return You(
      name: json['name'] as String? ?? '',
      addresses: [...((json['addresses'] as List?) ?? const []).whereType<String>()],
    );
  }
}

/// One kind of the person's work.
class const Workspace({
  required final String id,
  required final String name,

  /// #RRGGBB, to tell it apart at a glance.
  final String color = '#E2452C',

  /// Where anything for the person goes, in this work. Empty: none set.
  final String main = '',

  /// The connections (engine ids) it uses, first first. Empty: any.
  final List<String> accounts = const [],

  /// Its projects are known by these: the end of a git email ("work.example.com"),
  /// a repository's owner ("mittolabs"), or a folder they sit in.
  final List<String> emailDomains = const [],
  final List<String> owners = const [],
  final List<String> folders = const [],

  /// The workspaces whose accounts it may use when all of its own are out, first first.
  final List<String> borrow = const [],
}) {
  Workspace copyWith({
    String? name,
    String? color,
    String? main,
    List<String>? accounts,
    List<String>? emailDomains,
    List<String>? owners,
    List<String>? folders,
    List<String>? borrow,
  }) => Workspace(
    id: id,
    name: name ?? this.name,
    color: color ?? this.color,
    main: main ?? this.main,
    accounts: accounts ?? this.accounts,
    emailDomains: emailDomains ?? this.emailDomains,
    owners: owners ?? this.owners,
    folders: folders ?? this.folders,
    borrow: borrow ?? this.borrow,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'color': color,
    if (main.isNotEmpty) 'main': main,
    if (accounts.isNotEmpty) 'accounts': accounts,
    if (emailDomains.isNotEmpty) 'emailDomains': emailDomains,
    if (owners.isNotEmpty) 'owners': owners,
    if (folders.isNotEmpty) 'folders': folders,
    if (borrow.isNotEmpty) 'borrow': borrow,
  };

  static Workspace? fromJson(Object? json) {
    if (json is! Map || json['id'] is! String) return null;
    List<String> list(String k) => [...((json[k] as List?) ?? const []).whereType<String>()];
    return Workspace(
      id: json['id'] as String,
      name: json['name'] as String? ?? '',
      color: json['color'] as String? ?? '#E2452C',
      main: json['main'] as String? ?? '',
      accounts: list('accounts'),
      emailDomains: list('emailDomains'),
      owners: list('owners'),
      folders: list('folders'),
      borrow: list('borrow'),
    );
  }

  /// Whether a project at [folder], whose git email is [email] and whose
  /// repository belongs to [owner], is this workspace's work.
  bool knows({required String folder, String? email, String? owner}) {
    final e = email?.toLowerCase() ?? '';
    final o = owner?.toLowerCase() ?? '';
    return folders.any((f) => folder == f || folder.startsWith(f.endsWith('/') ? f : '$f/')) ||
        (e.isNotEmpty &&
            emailDomains.any((d) {
              final dom = d.toLowerCase().replaceFirst(RegExp(r'^@'), '');
              return e.endsWith('@$dom') || e.endsWith('.$dom');
            })) ||
        (o.isNotEmpty && owners.any((w) => w.toLowerCase() == o));
  }
}

/// The workspace a chat is in: the one chosen for the chat, else the one chosen
/// for its project, else the first whose rules know the project, else the default.
/// Null when the person has none.
Workspace? workspaceOf({
  required List<Workspace> workspaces,
  String? defaultId,
  String? chosenForChat,
  String? chosenForProject,
  required String folder,
  String? email,
  String? owner,
}) {
  if (workspaces.isEmpty) return null;
  Workspace? byId(String? id) =>
      id == null ? null : workspaces.where((w) => w.id == id).firstOrNull;
  return byId(chosenForChat) ??
      byId(chosenForProject) ??
      workspaces.where((w) => w.knows(folder: folder, email: email, owner: owner)).firstOrNull ??
      byId(defaultId) ??
      workspaces.first;
}

/// The accounts a message in [ws] may go to, in the person's order: its own
/// that [hasRoom], then, when none of its own has, those of the workspaces it
/// borrows from. Empty when none of them has room. [all] are the connections
/// set up; a workspace with no accounts listed uses any of them.
List<String> accountsFor(
  Workspace ws,
  List<Workspace> workspaces,
  List<String> all,
  bool Function(String) hasRoom,
) {
  List<String> own(Workspace w) => [
    for (final id in (w.accounts.isEmpty ? all : w.accounts))
      if (all.contains(id)) id,
  ];
  final mine = [
    for (final id in own(ws))
      if (hasRoom(id)) id,
  ];
  if (mine.isNotEmpty) return mine;
  for (final b in ws.borrow) {
    final w = workspaces.where((x) => x.id == b).firstOrNull;
    if (w == null) continue;
    final theirs = [
      for (final id in own(w))
        if (hasRoom(id)) id,
    ];
    if (theirs.isNotEmpty) return theirs;
  }
  return const [];
}

/// What every agent is told about the person: who they are, where mail for them
/// goes in this work, and the addresses never to write to. Empty when nothing is set.
String aboutYou(You you, List<Workspace> workspaces, Workspace? here) {
  final mains = {
    for (final w in workspaces)
      if (w.main.isNotEmpty) w.main.toLowerCase(),
  };
  final signInOnly = [
    for (final a in you.addresses)
      if (!mains.contains(a.toLowerCase())) a,
  ];
  final lines = [
    if (you.name.trim().isNotEmpty) 'The person you work for is ${you.name.trim()}.',
    if (here != null && here.main.isNotEmpty)
      'This is ${here.name} work: their email here is ${here.main}. Anything sent to them for this work goes there.',
    if (workspaces.where((w) => w != here && w.main.isNotEmpty).isNotEmpty)
      'Their other emails: ${[for (final w in workspaces)
        if (w != here && w.main.isNotEmpty) '${w.main} (${w.name})'].join(', ')}.',
    if (signInOnly.isNotEmpty)
      'Never send anything to ${signInOnly.join(', ')}: they are only for signing in.',
  ];
  return lines.join('\n');
}
