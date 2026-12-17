part of '../settings_screen.dart';

/// Hands knowing the person's voice: learned once from half a minute of
/// reading, then only that voice is acted on.
class _VoiceRow extends StatefulWidget {
  const _VoiceRow();

  @override
  State<_VoiceRow> createState() => _VoiceRowState();
}

class _VoiceRowState extends State<_VoiceRow> {
  Map<String, Object?> _about = const {};
  bool _recording = false, _learning = false;
  String? _trouble;
  int _seconds = 0;
  Timer? _tick;

  /// About thirty seconds read aloud, in plain words like the orders it will hear.
  static const passage =
      'Open my calendar and find a time on Thursday afternoon for the design review. '
      'Then go to my inbox, archive the newsletters from this week, and reply to the latest '
      'message from the team to say I will look at it before lunch. After that, open the '
      'browser, search for the release notes, and read me the first three changes. If '
      'something is unclear, ask me in one short line, and when you are done, tell me what '
      'you changed.';

  /// Missing where Hands is not (other systems, and tests of the page).
  HandsScreen? get _screen {
    try {
      return context.read<HandsScreen>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _tick?.cancel();
    if (_recording) unawaited(_screen?.voiceRecord(on: false));
    super.dispose();
  }

  Future<void> _load() async {
    final a = await _screen?.voice();
    if (a == null) return;
    if (mounted) setState(() => _about = a);
  }

  Future<void> _start() async {
    final screen = _screen;
    final why = screen == null
        ? 'Hands is not on this computer.'
        : await screen.voiceRecord(on: true);
    if (!mounted) return;
    setState(() {
      _trouble = why;
      _recording = why == null;
      _seconds = 0;
    });
    _tick?.cancel();
    if (why == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _seconds++);
      });
    }
  }

  Future<void> _stop() async {
    _tick?.cancel();
    setState(() {
      _recording = false;
      _learning = true;
    });
    final why = await _screen?.voiceRecord(on: false);
    await _load();
    if (mounted) {
      setState(() {
        _learning = false;
        _trouble = why;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final known = _about['known'] == true;
    final description = _recording
        ? 'Reading: $_seconds s. Read it at your usual pace, then press Done.'
        : _learning
        ? 'Learning your voice. The first time, its model is fetched (8 MB).'
        : _trouble ??
              (known
                  ? 'Hands acts only on your voice, '
                        'kept up to date as you talk. Other voices show faintly in the bar, with '
                        'a way to send them. It stays on this computer.'
                  : 'Read a short passage aloud once, and Hands acts only on your voice: not on '
                        'other people, calls or videos. It stays on this computer.');
    return Column(
      crossAxisAlignment: .stretch,
      children: [
        _Row(
          title: 'Your voice',
          description: description,
          control: Row(
            mainAxisSize: .min,
            spacing: 8,
            children: [
              if (_recording)
                Button(size: .sm, onPressed: () => unawaited(_stop()), child: const Text('Done'))
              else if (!_learning) ...[
                if (known)
                  Button(
                    variant: .ghost,
                    size: .sm,
                    onPressed: () async {
                      await _screen?.voiceForget();
                      await _load();
                    },
                    child: const Text('Forget'),
                  ),
                Button(
                  variant: .outline,
                  size: .sm,
                  onPressed: () => unawaited(_start()),
                  child: Text(known ? 'Learn again' : 'Learn my voice'),
                ),
              ],
            ],
          ),
        ),
        if (_recording)
          Padding(
            padding: const .fromLTRB(0, 4, 0, 12),
            child: Container(
              padding: const .all(16),
              decoration: BoxDecoration(
                border: Border.all(color: t.colors.border),
                borderRadius: .circular(t.radiusLg),
              ),
              child: Text(passage, style: t.text.base.copyWith(height: 1.6)),
            ),
          ),
      ],
    );
  }
}
