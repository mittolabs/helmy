import 'dart:async';

import 'package:ashlar_icons/ashlar_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../data/repositories/hands_repository.dart';
import '../core/ashlar/button.dart';
import '../core/ashlar/input.dart';
import '../core/ashlar/pressable.dart';
import '../core/ashlar/spinner.dart';
import '../core/ashlar/theme.dart';

/// The bar Hands is told from: over every app, at the top of the screen. A
/// field and a microphone, what it last said or did, and the question a step
/// waits on. Everything it did is under the arrow.
class HandsBar extends StatefulWidget {
  const HandsBar({
    super.key,
    required this.hands,
    required this.onSize,
    required this.onDrag,
    required this.onFix,
    this.shortcut = '',
  });
  final HandsRepository hands;

  /// Its size, each time what is in it changes.
  final ValueChanged<Size> onSize;

  /// The bar is being dragged by its edge.
  final VoidCallback onDrag;

  /// Opens the system's pane for a permission (HandsLine.code).
  final ValueChanged<String> onFix;
  final String shortcut;

  static const width = 460.0;

  @override
  State<HandsBar> createState() => _HandsBarState();
}

class _HandsBarState extends State<HandsBar> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  final _card = GlobalKey();
  bool _open = false;
  Size? _told;

  HandsRepository get hands => widget.hands;

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send(String text) {
    if (text.trim().isEmpty) return;
    _text.clear();
    unawaited(hands.tell(text));
    _focus.requestFocus();
  }

  void _measure() {
    if (!mounted) return;
    final size = _card.currentContext?.size;
    if (size == null || size == _told) return;
    _told = size;
    widget.onSize(size);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: hands,
    builder: (context, _) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _measure();
        if (_open && _scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });
      final t = AshlarTheme.of(context);
      final c = t.colors;
      final last = hands.lines.lastOrNull;
      return CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyD, meta: true): () =>
              unawaited(hands.listen(on: !hands.listening)),
          const SingleActivator(LogicalKeyboardKey.keyW, meta: true): () =>
              unawaited(hands.close()),
        },
        child: OverflowBox(
          alignment: .topCenter,
          // Its own size, whatever the window is now: the window follows.
          minWidth: 0,
          maxWidth: double.infinity,
          minHeight: 0,
          maxHeight: double.infinity,
          child: NotificationListener<SizeChangedLayoutNotification>(
            onNotification: (_) {
              WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
              return false;
            },
            child: SizeChangedLayoutNotifier(
              child: Container(
                key: _card,
                width: HandsBar.width,
                // Room for its shadow, inside the window.
                padding: const .fromLTRB(10, 4, 10, 14),
                child: Container(
                  decoration: BoxDecoration(
                    color: c.popover,
                    borderRadius: .circular(16),
                    border: Border.all(color: c.border),
                    boxShadow: const [
                      BoxShadow(color: Color(0x33000000), blurRadius: 10, offset: Offset(0, 3)),
                    ],
                  ),
                  child: Column(
                    mainAxisSize: .min,
                    crossAxisAlignment: .stretch,
                    children: [
                      _top(t),
                      if (hands.state == .asking)
                        _Ask(hands: hands)
                      else if (hands.state == .paused)
                        _Paused(hands: hands)
                      else if (_open)
                        _all(t)
                      else if (hands.hearing.isNotEmpty)
                        _Said(text: hands.hearing, faint: true)
                      else if (last != null)
                        _Line(line: last, onFix: widget.onFix),
                      _foot(t),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _top(AshlarThemeData t) {
    final c = t.colors;
    return Padding(
      padding: const .fromLTRB(6, 6, 6, 2),
      child: Row(
        spacing: 2,
        children: [
          MouseRegion(
            cursor: SystemMouseCursors.grab,
            child: GestureDetector(
              behavior: .opaque,
              onPanStart: (_) => widget.onDrag(),
              child: Padding(
                padding: const .symmetric(horizontal: 4, vertical: 8),
                child: hands.state == .working
                    ? Spinner(size: 16, color: c.primary)
                    : AshlarIcon(AshlarIconsRoundedStroke.hand, size: 16, color: c.mutedForeground),
              ),
            ),
          ),
          Expanded(
            child: Input(
              controller: _text,
              focusNode: _focus,
              autofocus: true,
              decorated: false,
              placeholder: hands.listening
                  ? 'Listening. Say what you want done.'
                  : hands.busy
                  ? 'Change direction…'
                  : 'What should I do?',
              semanticLabel: 'Tell Hands what to do',
              onSubmitted: _send,
            ),
          ),
          if (hands.busy)
            Button(
              variant: .destructive,
              size: .sm,
              onPressed: hands.stop,
              leading: const AshlarIcon(AshlarIconsRoundedStroke.playerStop, size: 14),
              child: const Text('Stop'),
            ),
          Button(
            variant: hands.listening ? .primary : .ghost,
            size: .iconSm,
            semanticLabel: hands.listening ? 'Stop listening' : 'Talk',
            onPressed: () => unawaited(hands.listen(on: !hands.listening)),
            child: const AshlarIcon(AshlarIconsRoundedStroke.microphone, size: 16),
          ),
          Button(
            variant: .ghost,
            size: .iconSm,
            semanticLabel: 'Close',
            onPressed: () => unawaited(hands.close()),
            child: const AshlarIcon(AshlarIconsRoundedStroke.x, size: 16),
          ),
        ],
      ),
    );
  }

  Widget _all(AshlarThemeData t) => ConstrainedBox(
    constraints: const BoxConstraints(maxHeight: 260),
    child: ListView(
      controller: _scroll,
      shrinkWrap: true,
      padding: const .symmetric(vertical: 2),
      children: [
        for (final l in hands.lines) _Line(line: l, onFix: widget.onFix, whole: true),
        _Said(
          text: [
            hands.why ?? 'This model was chosen in Settings > Hands.',
            '⌘D turns the microphone on and off.',
            if (widget.shortcut.isNotEmpty) '${widget.shortcut} closes this.',
          ].join(' '),
          faint: true,
        ),
      ],
    ),
  );

  /// What answers, how much of the plan is used, and the rest of it.
  Widget _foot(AshlarThemeData t) {
    final small = t.text.xs.copyWith(color: t.colors.mutedForeground);
    final used = hands.used;
    return Padding(
      padding: const .fromLTRB(12, 2, 6, 6),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Text(
              [
                ?hands.model,
                if (used != null) '${(used * 100).round()}% of plan used',
                if (hands.state == .yours)
                  'Waiting while you use the mouse'
                else if (hands.busy)
                  'Esc twice stops it',
              ].join('  ·  '),
              maxLines: 1,
              overflow: .ellipsis,
              style: small,
            ),
          ),
          if (hands.marks.isNotEmpty)
            Button(
              variant: .ghost,
              size: .xs,
              onPressed: hands.clear,
              child: const Text('Clear drawings'),
            ),
          if (hands.lines.isNotEmpty)
            Button(
              variant: .ghost,
              size: .iconXs,
              semanticLabel: _open ? 'Show less' : 'Show everything it did',
              onPressed: () => setState(() => _open = !_open),
              child: AshlarIcon(
                _open ? AshlarIconsRoundedStroke.chevronUp : AshlarIconsRoundedStroke.chevronDown,
                size: 14,
              ),
            ),
        ],
      ),
    );
  }
}

class _Said extends StatelessWidget {
  const _Said({required this.text, this.faint = false, this.lines = 4});
  final String text;
  final bool faint;
  final int lines;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    return Padding(
      padding: const .fromLTRB(12, 2, 12, 4),
      child: Text(
        text,
        maxLines: lines,
        overflow: .ellipsis,
        style: t.text.sm.copyWith(color: faint ? t.colors.mutedForeground : t.colors.foreground),
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.line, required this.onFix, this.whole = false});
  final HandsLine line;
  final ValueChanged<String> onFix;
  final bool whole;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final c = t.colors;
    if (line.who != .trouble) {
      return _Said(
        text: line.who == .you ? 'You: ${line.text}' : line.text,
        faint: line.who != .agent,
        lines: whole ? 12 : 4,
      );
    }
    return Padding(
      padding: const .fromLTRB(12, 2, 8, 4),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Text(
              line.text,
              maxLines: whole ? 12 : 4,
              overflow: .ellipsis,
              style: t.text.sm.copyWith(color: c.destructive),
            ),
          ),
          if (line.code case final code?)
            Button(
              variant: .outline,
              size: .sm,
              onPressed: () => onFix(code),
              child: const Text('Allow'),
            ),
        ],
      ),
    );
  }
}

/// A step that waits for a yes, said or pressed. No key answers it by accident: Return is for
/// the field.
class _Ask extends StatelessWidget {
  const _Ask({required this.hands});
  final HandsRepository hands;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    return Padding(
      padding: const .fromLTRB(12, 4, 8, 4),
      child: Row(
        spacing: 6,
        children: [
          Expanded(
            child: Text(
              hands.question ?? '',
              maxLines: 4,
              overflow: .ellipsis,
              style: t.text.sm.copyWith(fontWeight: .w600),
            ),
          ),
          Button(
            variant: .outline,
            size: .sm,
            onPressed: () => hands.answer(false),
            child: const Text('No'),
          ),
          Button(size: .sm, onPressed: () => hands.answer(true), child: const Text('Yes')),
        ],
      ),
    );
  }
}

class _Paused extends StatelessWidget {
  const _Paused({required this.hands});
  final HandsRepository hands;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    return Padding(
      padding: const .fromLTRB(12, 4, 8, 4),
      child: Row(
        spacing: 6,
        children: [
          Expanded(
            child: Text(
              '${((hands.used ?? 0) * 100).round()}% of your plan is used. Hands uses the same '
              'allowance as your chats.',
              style: t.text.sm,
            ),
          ),
          Button(size: .sm, onPressed: hands.goOn, child: const Text('Go on')),
        ],
      ),
    );
  }
}

/// Its x, on a drawing.
class HandsX extends StatelessWidget {
  const HandsX({super.key, required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final c = AshlarTheme.of(context).colors;
    return Pressable(
      onPressed: onPressed,
      semanticLabel: 'Take this drawing away',
      builder: (context, _) => Container(
        width: 20,
        height: 20,
        decoration: BoxDecoration(
          color: c.popover,
          shape: .circle,
          border: Border.all(color: c.border),
        ),
        alignment: .center,
        child: AshlarIcon(AshlarIconsRoundedStroke.x, size: 12, color: c.foreground),
      ),
    );
  }
}
