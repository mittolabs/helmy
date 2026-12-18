part of '../settings_screen.dart';

/// Hands: the keys that open it, how fast it moves, what it runs on, and
/// what the person asks it to keep to.
class _HandsPage extends StatefulWidget {
  const _HandsPage({required this.vm});
  final SettingsViewModel vm;

  @override
  State<_HandsPage> createState() => _HandsPageState();
}

class _HandsPageState extends State<_HandsPage> {
  late final _note = TextEditingController(text: widget.vm.settings.handsNote);
  final _keys = FocusNode();
  bool _recording = false;
  late final Future<List<(String, EnginePin)>> _models = _load();

  @override
  void dispose() {
    _note.dispose();
    _keys.dispose();
    super.dispose();
  }

  /// Each connection it can run on, with the models it offers.
  Future<List<(String, EnginePin)>> _load() async {
    final engines = context.read<EngineRegistry>().engines;
    final s = widget.vm.settings;
    return [
      for (final e in engines)
        if (HandsRepository.runsOn(e.info.id) && s.uses(e.info.id) && !e.info.localOnly)
          for (final m in await e.models())
            (
              '${e.info.name} · ${m.name}',
              EnginePin(
                engineId: e.info.id,
                model: m.id,
                effort: leastEffort(m),
                fast: m.fast && e.info.id.startsWith('codex'),
              ),
            ),
    ];
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent e) {
    if (!_recording || e is! KeyDownEvent) return .ignored;
    final b = e.logicalKey == LogicalKeyboardKey.escape ? null : KeyBinding.of(e);
    if (b == null && e.logicalKey != LogicalKeyboardKey.escape) return .handled;
    if (b != null) widget.vm.update(widget.vm.settings.copyWith(handsKey: b.saved));
    setState(() => _recording = false);
    return .handled;
  }

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final vm = widget.vm, s = vm.settings;
    final mac = Desktop.current == Desktop.mac;
    final talkKey = context.read<HandsScreen?>()?.talkKey;
    return _Page(
      children: [
        const _Heading('Hands', first: true),
        _Row(
          title: 'Use this computer by talking',
          description:
              'Say or type what you want done in any app, and watch it happen. What '
              'you tell it to do, it does, without asking again. '
              '${talkKey == null ? 'Stop on its bar stops it.' : 'Moving the mouse makes it wait; Esc twice stops it.'}',
          control: Button(
            variant: .outline,
            size: .sm,
            leading: const AshlarIcon(AshlarIconsRoundedStroke.hand, size: 14),
            onPressed: () => unawaited(context.read<HandsRepository>().open()),
            child: const Text('Open'),
          ),
        ),
        _Row(
          title: 'Hands shortcut',
          description:
              'Opens it from any app, and closes it. Helmy\'s own window is minimized '
              'when it opens, so you can go on with what you were doing.',
          control: Focus(
            focusNode: _keys,
            onKeyEvent: _onKey,
            onFocusChange: (on) {
              if (!on && _recording) setState(() => _recording = false);
            },
            child: Button(
              variant: .outline,
              size: .sm,
              semanticLabel: 'Hands shortcut',
              onPressed: () {
                setState(() => _recording = true);
                _keys.requestFocus();
              },
              child: Text(
                _recording ? 'Press keys' : handsKeyOf(s.handsKey).label,
                style: t.text.xs.copyWith(fontFamily: 'monospace', fontFamilyFallback: monoFonts),
              ),
            ),
          ),
        ),
        _Row(
          title: 'Speed',
          description: 'How quickly its pointer moves and it presses. Slower is easier to follow.',
          control: _Choice<HandsSpeed>(
            value: s.handsSpeed,
            label: 'Speed',
            options: {for (final v in HandsSpeed.values) v: v.label},
            onChanged: (v) => vm.update(s.copyWith(handsSpeed: v)),
          ),
        ),
        _Row(
          title: 'Listen when it opens',
          description:
              'The microphone is on from the start. ${mac ? '⌘D' : 'Ctrl+D'} turns it off and on.',
          control: Switch(
            value: s.handsListens,
            semanticLabel: 'Listen when it opens',
            onChanged: (v) => vm.update(s.copyWith(handsListens: v)),
          ),
        ),
        _Row(
          title: 'Hold a key to talk',
          description: talkKey == null
              ? 'Off on this computer: the desktop gave Helmy no shortcut to hold, so it hears '
                    'everything said while it listens.'
              : 'Off, it hears everything said while it listens, hands off. On, it hears only '
                    'while you hold $talkKey, and knows it is you without your voice.',
          control: Switch(
            value: s.handsHoldToTalk && talkKey != null,
            semanticLabel: 'Hold a key to talk',
            onChanged: talkKey == null ? null : (v) => vm.update(s.copyWith(handsHoldToTalk: v)),
          ),
        ),
        const _VoiceRow(),
        _Row(
          title: 'Skip what is not for Hands',
          description:
              'Talking to someone else, thinking aloud, a video: the model on this computer '
              'judges each sentence, and what was not for Hands shows faintly with a way to send '
              'it. Needs Ollama with a model of 2 GB or more. It can set aside a real request, so it '
              'is off unless you turn it on.',
          control: Switch(
            value: s.handsSkipsAside,
            semanticLabel: 'Skip what is not for Hands',
            onChanged: (v) => vm.update(s.copyWith(handsSkipsAside: v)),
          ),
        ),
        _Row(
          title: 'Ask first',
          description:
              'Waits for a yes before it sends, pays or deletes, and past half your plan. Say yes '
              'or no, or press it.',
          control: Switch(
            value: s.handsAsks,
            semanticLabel: 'Ask first',
            onChanged: (v) => vm.update(s.copyWith(handsAsks: v)),
          ),
        ),
        _Row(
          title: 'Hands model',
          description:
              'Auto takes the quickest you have: Claude Code\'s small model, else Codex\'s. A '
              'larger one is slower at each step and better at long tasks. Takes effect the next '
              'time you open it.',
          control: SizedBox(
            width: 250,
            child: FutureBuilder(
              future: _models,
              builder: (context, got) {
                final pin = s.handsPin;
                final all = got.data ?? const <(String, EnginePin)>[];
                String key(EnginePin p) => '${p.engineId}/${p.model}';
                return Select<String>(
                  size: .sm,
                  value: pin == null ? '' : key(pin),
                  semanticLabel: 'Hands model',
                  options: [
                    const SelectOption('', 'Auto'),
                    if (pin != null && !all.any((m) => key(m.$2) == key(pin)))
                      SelectOption(key(pin), '${pin.engineId} · ${pin.model ?? 'default'}'),
                    for (final (name, p) in all) SelectOption(key(p), name),
                  ],
                  onChanged: (v) => vm.update(
                    s.copyWith(handsPin: () => all.where((m) => key(m.$2) == v).firstOrNull?.$2),
                  ),
                );
              },
            ),
          ),
        ),
        _Row(
          title: 'Hands instructions',
          description: 'What it should keep to, such as "Use Apple Mail for email".',
          control: SizedBox(
            width: 250,
            child: Input(
              controller: _note,
              placeholder: 'Use Apple Mail for email',
              maxLines: 4,
              semanticLabel: 'Hands instructions',
              onChanged: (v) => vm.update(vm.settings.copyWith(handsNote: v)),
            ),
          ),
        ),
        _Row(
          title: 'What is sent',
          description:
              'With each step, the text of the window in front and the titles of the other open '
              'windows go to the connection it runs on, and a picture of the whole screen when '
              'your words are about how it looks, when a step changed nothing it can read, or when '
              'it asks for one. The names of your apps and projects go once, so spoken names are read right. '
              'Nothing else leaves this computer. Speech is recognized on this computer'
              '${mac ? ' where macOS can, else by Apple' : ''}.',
          control: SizedBox.shrink(),
        ),
        const _Heading('History'),
        _Row(
          title: 'Keep Hands chats',
          description:
              'The last 50, on this computer only: what you said, what the model was sent and '
              'answered, each step, the text of the windows it used, and its pictures of your '
              'screen. Turned off, new chats leave nothing behind.',
          control: Switch(
            value: s.handsKeeps,
            semanticLabel: 'Keep Hands chats',
            onChanged: (v) => vm.update(s.copyWith(handsKeeps: v)),
          ),
        ),
        if (context.read<HandsRepository?>()?.log case final log?) _HandsHistory(log: log),
      ],
    );
  }
}

/// The chats kept, newest first.
class _HandsHistory extends StatelessWidget {
  const _HandsHistory({required this.log});
  final HandsLog log;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: log,
    builder: (context, _) {
      final t = AshlarTheme.of(context);
      final chats = log.chats();
      if (chats.isEmpty) {
        return Padding(
          padding: const .only(top: 12, left: 18),
          child: Text(
            'No Hands chats kept yet.',
            style: t.text.sm.copyWith(color: t.colors.mutedForeground),
          ),
        );
      }
      return Padding(
        padding: const .only(top: 12),
        child: Column(
          crossAxisAlignment: .stretch,
          spacing: 8,
          children: [
            Row(
              spacing: 8,
              mainAxisAlignment: .end,
              children: [
                Button(
                  variant: .outline,
                  size: .sm,
                  onPressed: () => unawaited(context.read<DesktopService>().reveal(log.root.path)),
                  child: const Text('Show files'),
                ),
                Button(
                  variant: .outline,
                  size: .sm,
                  onPressed: () async {
                    final sure = await confirm(
                      context,
                      title: 'Delete every Hands chat?',
                      body: 'Their transcripts and pictures are removed from this computer.',
                      action: 'Delete',
                      destructive: true,
                    );
                    if (sure) log.clear();
                  },
                  child: const Text('Delete all'),
                ),
              ],
            ),
            Container(
              decoration: BoxDecoration(
                color: t.colors.card,
                border: Border.all(color: t.colors.border),
                borderRadius: .circular(t.radiusLg),
              ),
              child: Column(
                crossAxisAlignment: .stretch,
                children: [
                  for (final (i, chat) in chats.indexed) ...[
                    if (i > 0) Container(height: 1, color: t.colors.border),
                    _HandsChatRow(log: log, chat: chat),
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}

String _handsWhen(DateTime at) {
  String two(int n) => '$n'.padLeft(2, '0');
  final h = at.hour % 12 == 0 ? 12 : at.hour % 12;
  return '${at.year}-${two(at.month)}-${two(at.day)}, $h:${two(at.minute)} ${at.hour < 12 ? 'AM' : 'PM'}';
}

class _HandsChatRow extends StatelessWidget {
  const _HandsChatRow({required this.log, required this.chat});
  final HandsLog log;
  final HandsChat chat;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final m = chat.took.inMinutes, sec = chat.took.inSeconds % 60;
    return Padding(
      padding: const .fromLTRB(18, 10, 10, 10),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              spacing: 2,
              children: [
                Text(chat.title, maxLines: 1, overflow: .ellipsis, style: t.text.sm),
                Text(
                  [
                    _handsWhen(chat.at),
                    m > 0 ? '$m min $sec s' : '$sec s',
                    chat.asked == 1 ? '1 order' : '${chat.asked} orders',
                    if (chat.model.isNotEmpty) chat.model,
                  ].join('  ·  '),
                  maxLines: 1,
                  overflow: .ellipsis,
                  style: t.text.xs.copyWith(color: t.colors.mutedForeground),
                ),
              ],
            ),
          ),
          Button(
            variant: .outline,
            size: .sm,
            semanticLabel: 'Read ${chat.title}',
            onPressed: () => unawaited(
              showAshlarDialog<void>(
                context: context,
                builder: (_) => _HandsTranscript(log: log, chat: chat),
              ),
            ),
            child: const Text('Read'),
          ),
          Button(
            variant: .ghost,
            size: .iconSm,
            semanticLabel: 'Delete ${chat.title}',
            onPressed: () => log.remove(chat.id),
            child: const AshlarIcon(AshlarIconsRoundedStroke.trash, size: 14),
          ),
        ],
      ),
    );
  }
}

/// One chat, from its opening to its closing: the talk, or everything.
class _HandsTranscript extends StatefulWidget {
  const _HandsTranscript({required this.log, required this.chat});
  final HandsLog log;
  final HandsChat chat;

  @override
  State<_HandsTranscript> createState() => _HandsTranscriptState();
}

class _HandsTranscriptState extends State<_HandsTranscript> {
  late final _events = widget.log.read(widget.chat.id);
  final _whole = <HandsEvent>{};
  bool _all = true;
  bool _copied = false;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final shown = [
      for (final e in _events)
        if (_all || e.isTalk) e,
    ];
    return HelmyDialog(
      title: widget.chat.title.length > 90
          ? '${widget.chat.title.substring(0, 90)}…'
          : widget.chat.title,
      body: '${_handsWhen(widget.chat.at)}  ·  ${widget.chat.model}',
      maxWidth: 900,
      content: Column(
        crossAxisAlignment: .stretch,
        spacing: 12,
        children: [
          Row(
            spacing: 8,
            children: [
              Switch(
                value: _all,
                size: .sm,
                semanticLabel: 'Show everything',
                onChanged: (v) => setState(() => _all = v),
              ),
              Text('Show what the model was sent and answered', style: t.text.sm),
            ],
          ),
          SizedBox(
            height: (MediaQuery.sizeOf(context).height - 330).clamp(160, 620).toDouble(),
            child: ListView.builder(
              itemCount: shown.length,
              itemBuilder: (context, i) => _event(context, t, shown[i]),
            ),
          ),
        ],
      ),
      actions: [
        Button(
          variant: .outline,
          onPressed: () => unawaited(
            context.read<DesktopService>().reveal(widget.log.folder(widget.chat.id).path),
          ),
          child: const Text('Show files'),
        ),
        Button(
          variant: .outline,
          onPressed: () async {
            await Clipboard.setData(ClipboardData(text: widget.log.transcript(widget.chat.id)));
            if (mounted) setState(() => _copied = true);
          },
          child: Text(_copied ? 'Copied' : 'Copy transcript'),
        ),
        Button(onPressed: () => Navigator.pop(context), child: const Text('Close')),
      ],
    );
  }

  Widget _event(BuildContext context, AshlarThemeData t, HandsEvent e) {
    final c = t.colors;
    final open = _whole.contains(e);
    final small = t.text.xs.copyWith(color: c.mutedForeground);
    // The instructions are long: they count as text to open.
    final notes = HandsEvent(
      at: e.at,
      kind: e.kind,
      fields: {...e.fields}..remove('instructions'),
    ).notes;
    final words = [
      e.text,
      if (e.fields['instructions'] case final String s) s,
    ].where((s) => s.isNotEmpty).join('\n\n');
    final long = words.length > 400 || '\n'.allMatches(words).length > 5;
    final bad = e.kind == 'trouble' || e.fields['error'] != null && e.fields['error'] != false;
    return Padding(
      padding: const .only(bottom: 12, right: 12),
      child: Row(
        crossAxisAlignment: .start,
        spacing: 12,
        children: [
          SizedBox(
            width: 52,
            child: Text(
              HandsLog.since(_events.first.at, e.at),
              softWrap: false,
              textAlign: .end,
              style: small.copyWith(height: 1.6),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: .start,
              spacing: 3,
              children: [
                Text.rich(
                  TextSpan(
                    children: [
                      TextSpan(
                        text: e.label,
                        style: t.text.sm.copyWith(
                          fontWeight: .w600,
                          color: bad ? c.destructive : c.foreground,
                        ),
                      ),
                      if (notes.isNotEmpty) TextSpan(text: '   $notes', style: small),
                    ],
                  ),
                ),
                if (words.isNotEmpty)
                  Text(
                    words,
                    maxLines: open ? null : 6,
                    overflow: open ? null : .ellipsis,
                    style: e.isTalk
                        ? t.text.sm
                        : small.copyWith(fontFamily: 'monospace', fontFamilyFallback: monoFonts),
                  ),
                if (long)
                  Button(
                    variant: .ghost,
                    size: .xs,
                    onPressed: () => setState(() => open ? _whole.remove(e) : _whole.add(e)),
                    child: Text(open ? 'Show less' : 'Show all of it'),
                  ),
                if (e.picture case final path?)
                  Semantics(
                    label: 'Picture of the screen: open it',
                    button: true,
                    child: GestureDetector(
                      onTap: () => unawaited(context.read<DesktopService>().open(path)),
                      child: ClipRRect(
                        borderRadius: .circular(6),
                        child: Image.file(
                          File(path),
                          width: 420,
                          cacheWidth: 840,
                          errorBuilder: (_, _, _) => Text('The picture is gone.', style: small),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
