part of '../settings_screen.dart';

/// You, and your workspaces (the owner, 2026-12-16, board design/board/accounts):
/// your name; every address that is yours, each the main for a workspace or used
/// only to sign in, never written to; and each kind of your work with its main,
/// the accounts it uses in order, how its projects are known, and what it may
/// borrow from when its own accounts are out.
class _YouPage extends StatefulWidget {
  const _YouPage({required this.vm});
  final SettingsViewModel vm;

  @override
  State<_YouPage> createState() => _YouPageState();
}

class _YouPageState extends State<_YouPage> {
  late final _name = TextEditingController(text: widget.vm.settings.you.name);
  final _address = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    super.dispose();
  }

  SettingsViewModel get vm => widget.vm;

  void _addAddress() {
    final a = _address.text.trim();
    final s = vm.settings;
    if (!a.contains('@') || s.you.addresses.any((x) => x.toLowerCase() == a.toLowerCase())) return;
    vm.update(s.copyWith(you: s.you.copyWith(addresses: [...s.you.addresses, a])));
    _address.clear();
  }

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final s = vm.settings;
    final muted = t.text.xs.copyWith(color: t.colors.mutedForeground);
    String roleOf(String a) {
      final w = s.workspaces.where((w) => w.main.toLowerCase() == a.toLowerCase()).firstOrNull;
      return w == null ? 'Sign-in only' : 'Main for ${w.name}';
    }

    return _Page(
      children: [
        const _Heading('You', first: true),
        _Row(
          title: 'Your name',
          description: 'Every agent, and Hands, is told who it works for.',
          control: SizedBox(
            width: 250,
            child: Input(
              controller: _name,
              placeholder: 'Your name',
              semanticLabel: 'Your name',
              onChanged: (v) =>
                  vm.update(vm.settings.copyWith(you: vm.settings.you.copyWith(name: v))),
            ),
          ),
        ),
        _Row(
          title: 'Your addresses',
          description:
              'Every email that is yours. The main for a workspace is where anything for you in '
              'that work goes; the others are only for signing in, and nothing is ever sent to them.',
          control: SizedBox(
            width: 250,
            child: Input(
              controller: _address,
              placeholder: 'name@example.com',
              semanticLabel: 'Add an address',
              onSubmitted: (_) => _addAddress(),
            ),
          ),
        ),
        for (final a in s.you.addresses)
          Padding(
            padding: const .symmetric(vertical: 4),
            child: Row(
              spacing: 8,
              children: [
                Expanded(child: Text(a, style: t.text.sm)),
                Badge(
                  variant: roleOf(a).startsWith('Main') ? .primary : .outline,
                  child: Text(roleOf(a)),
                ),
                Button(
                  variant: .ghost,
                  size: .iconXs,
                  semanticLabel: 'Remove $a',
                  onPressed: () => vm.update(
                    s.copyWith(you: s.you.copyWith(addresses: [...s.you.addresses]..remove(a))),
                  ),
                  child: const AshlarIcon(AshlarIconsRoundedStroke.x, size: 12),
                ),
              ],
            ),
          ),
        const _Heading('Workspaces'),
        _Row(
          title: 'Workspaces',
          description:
              'Each kind of your work: its main email, the accounts it uses in order, how its '
              'projects are known, and what it may borrow from when its own accounts are out. '
              'With none, every account is used for everything.',
          control: Button(
            variant: .outline,
            size: .sm,
            leading: const AshlarIcon(AshlarIconsRoundedStroke.plus, size: 14),
            onPressed: () => unawaited(_edit(null)),
            child: const Text('Add a workspace'),
          ),
        ),
        for (final w in s.workspaces)
          Pressable(
            onPressed: () => unawaited(_edit(w)),
            semanticLabel: 'Edit ${w.name}',
            builder: (context, st) => Container(
              margin: const .symmetric(vertical: 4),
              padding: const .all(12),
              decoration: BoxDecoration(
                color: st.hovered ? t.colors.accent : t.colors.card,
                border: Border.all(color: t.colors.border),
                borderRadius: .circular(10),
              ),
              child: Row(
                spacing: 10,
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(color: _hex(w.color), borderRadius: .circular(3)),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Text(w.name, style: t.text.sm.copyWith(fontWeight: .w600)),
                        Text(
                          [
                            if (w.main.isNotEmpty) w.main,
                            w.accounts.isEmpty
                                ? 'any account'
                                : '${w.accounts.length} account${w.accounts.length == 1 ? '' : 's'}',
                            if (w.borrow.isNotEmpty)
                              'borrows from ${[for (final b in w.borrow) ?s.workspaces.where((x) => x.id == b).firstOrNull?.name].join(', ')}',
                          ].join('  ·  '),
                          style: muted,
                        ),
                      ],
                    ),
                  ),
                  AshlarIcon(
                    AshlarIconsRoundedStroke.chevronRight,
                    size: 14,
                    color: t.colors.mutedForeground,
                  ),
                ],
              ),
            ),
          ),
        if (s.workspaces.isNotEmpty)
          _Row(
            title: 'Default workspace',
            description: 'For chats whose project no workspace knows.',
            control: _Choice<String>(
              value: s.defaultWorkspace ?? s.workspaces.first.id,
              label: 'Default workspace',
              options: {for (final w in s.workspaces) w.id: w.name},
              onChanged: (v) => vm.update(s.copyWith(defaultWorkspace: v)),
            ),
          ),
      ],
    );
  }

  Future<void> _edit(Workspace? w) async {
    final engines = [
      for (final e in context.read<EngineRegistry>().engines)
        if (!e.info.localOnly) (id: e.info.id, name: e.info.name),
    ];
    final result = await showAshlarDialog<Workspace?>(
      context: context,
      builder: (_) => _WorkspaceEditor(
        workspace: w,
        others: [
          for (final x in vm.settings.workspaces)
            if (x.id != w?.id) x,
        ],
        engines: engines,
        addresses: vm.settings.you.addresses,
      ),
    );
    if (!mounted || result == null) return;
    final s = vm.settings;
    final all = [...s.workspaces];
    // An empty name is the editor's way of saying "remove".
    if (result.name.isEmpty) {
      all.removeWhere((x) => x.id == result.id);
      vm.update(
        s.copyWith(
          workspaces: [
            for (final x in all) x.copyWith(borrow: [...x.borrow]..remove(result.id)),
          ],
        ),
      );
      return;
    }
    final at = all.indexWhere((x) => x.id == result.id);
    at < 0 ? all.add(result) : all[at] = result;
    vm.update(s.copyWith(workspaces: all));
  }
}

Color _hex(String c) =>
    Color(0xFF000000 | (int.tryParse(c.replaceFirst('#', ''), radix: 16) ?? 0xE2452C));

/// One workspace, set up: its name and color, its main email, the accounts it
/// uses in order, how its projects are known, and what it may borrow from.
class _WorkspaceEditor extends StatefulWidget {
  const _WorkspaceEditor({
    required this.workspace,
    required this.others,
    required this.engines,
    required this.addresses,
  });
  final Workspace? workspace;
  final List<Workspace> others;
  final List<({String id, String name})> engines;
  final List<String> addresses;

  @override
  State<_WorkspaceEditor> createState() => _WorkspaceEditorState();
}

class _WorkspaceEditorState extends State<_WorkspaceEditor> {
  static const _colors = ['#E2452C', '#F5C451', '#7AA2FF', '#7EE0A1', '#C084FC', '#F472B6'];

  late final _w = widget.workspace;
  late final _name = TextEditingController(text: _w?.name ?? '');
  late final _domains = TextEditingController(text: _w?.emailDomains.join(', ') ?? '');
  late final _owners = TextEditingController(text: _w?.owners.join(', ') ?? '');
  late final _folders = TextEditingController(text: _w?.folders.join(', ') ?? '');
  late String _color = _w?.color ?? _colors[widget.others.length % _colors.length];
  late String _main = _w?.main ?? '';
  late final List<String> _accounts = [...?_w?.accounts];
  late final List<String> _borrow = [...?_w?.borrow];

  @override
  void dispose() {
    for (final c in [_name, _domains, _owners, _folders]) {
      c.dispose();
    }
    super.dispose();
  }

  static List<String> _list(String s) => [
    for (final x in s.split(RegExp(r'[,\s]+')))
      if (x.trim().isNotEmpty) x.trim(),
  ];

  Workspace _built() => Workspace(
    id: _w?.id ?? 'ws${DateTime.now().microsecondsSinceEpoch}',
    name: _name.text.trim(),
    color: _color,
    main: _main,
    accounts: _accounts,
    emailDomains: _list(_domains.text),
    owners: _list(_owners.text),
    folders: _list(_folders.text),
    borrow: _borrow,
  );

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final label = t.text.sm.copyWith(fontWeight: .w500);
    final muted = t.text.xs.copyWith(color: t.colors.mutedForeground, height: 1.4);
    Widget field(String title, String hint, TextEditingController c, String placeholder) => Column(
      crossAxisAlignment: .stretch,
      spacing: 4,
      children: [
        Text(title, style: label),
        Input(controller: c, placeholder: placeholder, semanticLabel: title),
        Text(hint, style: muted),
      ],
    );
    final used = [for (final id in _accounts) ?widget.engines.where((e) => e.id == id).firstOrNull];
    final unused = [
      for (final e in widget.engines)
        if (!_accounts.contains(e.id)) e,
    ];
    return CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => Navigator.pop(context)},
      child: HelmyDialog(
        title: _w == null ? 'Add a workspace' : _w.name,
        icon: AshlarIconsRoundedStroke.briefcase,
        body: 'One kind of your work, with its own accounts and its own email.',
        content: ListenableBuilder(
          listenable: _name,
          builder: (context, _) => Column(
            crossAxisAlignment: .stretch,
            mainAxisSize: .min,
            spacing: 14,
            children: [
              field('Name', 'Mittolabs, a client, Personal.', _name, 'Name'),
              Row(
                spacing: 8,
                children: [
                  for (final c in _colors)
                    Pressable(
                      onPressed: () => setState(() => _color = c),
                      semanticLabel: 'Color $c',
                      builder: (context, _) => Container(
                        width: 20,
                        height: 20,
                        decoration: BoxDecoration(
                          color: _hex(c),
                          shape: .circle,
                          border: Border.all(
                            color: _color == c ? t.colors.foreground : const Color(0x00000000),
                            width: 2,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              Column(
                crossAxisAlignment: .stretch,
                spacing: 4,
                children: [
                  Text('Main email', style: label),
                  if (widget.addresses.isEmpty)
                    Text('Add your addresses on the You page first.', style: muted)
                  else
                    _Choice<String>(
                      value: _main,
                      label: 'Main email',
                      options: {'': 'None', for (final a in widget.addresses) a: a},
                      onChanged: (v) => setState(() => _main = v),
                    ),
                  Text('Where anything for you in this work goes.', style: muted),
                ],
              ),
              Column(
                crossAxisAlignment: .stretch,
                spacing: 4,
                children: [
                  Text('Uses, in order', style: label),
                  for (final (i, e) in used.indexed)
                    Row(
                      spacing: 4,
                      children: [
                        Text('${i + 1}.', style: muted),
                        Expanded(child: Text(e.name, style: t.text.sm)),
                        Button(
                          variant: .ghost,
                          size: .iconXs,
                          semanticLabel: 'Earlier',
                          onPressed: i == 0
                              ? null
                              : () => setState(() {
                                  _accounts
                                    ..remove(e.id)
                                    ..insert(i - 1, e.id);
                                }),
                          child: const AshlarIcon(AshlarIconsRoundedStroke.chevronUp, size: 12),
                        ),
                        Button(
                          variant: .ghost,
                          size: .iconXs,
                          semanticLabel: 'Not used',
                          onPressed: () => setState(() => _accounts.remove(e.id)),
                          child: const AshlarIcon(AshlarIconsRoundedStroke.x, size: 12),
                        ),
                      ],
                    ),
                  if (unused.isNotEmpty)
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final e in unused)
                          Button(
                            variant: .outline,
                            size: .xs,
                            leading: const AshlarIcon(AshlarIconsRoundedStroke.plus, size: 12),
                            onPressed: () => setState(() => _accounts.add(e.id)),
                            child: Text(e.name),
                          ),
                      ],
                    ),
                  Text(
                    _accounts.isEmpty
                        ? 'None chosen: any account. The first with room answers; an account can serve several workspaces.'
                        : 'The first with room answers; an account can serve several workspaces.',
                    style: muted,
                  ),
                ],
              ),
              field(
                'Known by email',
                'Projects whose git email ends with one of these.',
                _domains,
                'mittolabs.com',
              ),
              field(
                'Known by owner',
                'Projects whose repository belongs to one of these.',
                _owners,
                'mittolabs',
              ),
              field('Known by folder', 'Projects inside one of these.', _folders, '~/Work'),
              if (widget.others.isNotEmpty)
                Column(
                  crossAxisAlignment: .stretch,
                  spacing: 4,
                  children: [
                    Text('When its accounts are out, borrow from', style: label),
                    for (final o in widget.others)
                      Row(
                        children: [
                          Expanded(child: Text(o.name, style: t.text.sm)),
                          Switch(
                            value: _borrow.contains(o.id),
                            semanticLabel: 'Borrow from ${o.name}',
                            onChanged: (v) =>
                                setState(() => v ? _borrow.add(o.id) : _borrow.remove(o.id)),
                          ),
                        ],
                      ),
                    Text('Off: it waits for its own accounts to reset.', style: muted),
                  ],
                ),
            ],
          ),
        ),
        actions: [
          if (_w != null)
            Button(
              variant: .ghost,
              onPressed: () => Navigator.pop(context, _w.copyWith(name: '')),
              child: const Text('Remove'),
            ),
          Button(
            variant: .outline,
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          Button(
            onPressed: _name.text.trim().isEmpty ? null : () => Navigator.pop(context, _built()),
            child: Text(_w == null ? 'Add' : 'Save'),
          ),
        ],
      ),
    );
  }
}
