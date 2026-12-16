import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:provider/provider.dart';

import '../../data/repositories/hands_repository.dart';
import '../../data/repositories/settings_repository.dart';
import '../../data/services/desktop_service.dart';
import '../../data/services/hands/hands_screen.dart';
import '../core/ashlar/app.dart';
import '../core/ashlar/theme.dart';
import '../core/helmy_look.dart';
import '../core/key_bindings.dart';
import 'hands_bar.dart';
import 'hands_drawings.dart';

/// Hands' own keys, unless the person chose others.
KeyBinding handsKeyOf(String saved) =>
    (saved.isEmpty ? null : KeyBinding.parse(saved)) ??
    KeyBinding(key: KeyBinding.space, shift: true, alt: true);

/// The bar and the drawings, in the windows the desktop made for them
/// (Hands.swift), drawn by the one engine beside Helmy's other windows.
List<Widget> handsViews(BuildContext context, ({int? bar, int? over}) ids) {
  final views = WidgetsBinding.instance.platformDispatcher;
  return [
    if (ids.bar case final id? when views.view(id: id) != null)
      View(
        key: ValueKey('hands-bar-$id'),
        view: views.view(id: id)!,
        child: const _Clear(child: _Bar()),
      ),
    if (ids.over case final id? when views.view(id: id) != null)
      View(
        key: ValueKey('hands-over-$id'),
        view: views.view(id: id)!,
        child: const _Clear(child: _Over()),
      ),
  ];
}

/// Helmy's look with nothing behind it: the windows are see-through.
class _Clear extends StatelessWidget {
  const _Clear({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final look = helmyLook(context.watch<SettingsRepository>().settings);
    AshlarThemeData clear(AshlarThemeData t) =>
        t.copyWith(colors: t.colors.copyWith(background: const Color(0x00000000)));
    return AshlarApp(
      title: 'Hands',
      theme: clear(look.light),
      darkTheme: clear(look.dark),
      themeMode: look.mode,
      builder: look.builder,
      selectable: false,
      home: child,
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar();

  static const _panes = {
    'accessibility': 'Privacy_Accessibility',
    'record': 'Privacy_ScreenCapture',
    'microphone': 'Privacy_Microphone',
    'speech': 'Privacy_SpeechRecognition',
  };

  @override
  Widget build(BuildContext context) {
    final screen = context.read<HandsScreen>();
    return HandsBar(
      hands: context.read<HandsRepository>(),
      shortcut: handsKeyOf(context.watch<SettingsRepository>().settings.handsKey).label,
      onSize: (s) => unawaited(screen.size(s.width, s.height)),
      onDrag: () => unawaited(screen.drag()),
      onFix: (code) => unawaited(
        context.read<DesktopService>().open(
          'x-apple.systempreferences:com.apple.preference.security?${_panes[code] ?? ''}',
        ),
      ),
    );
  }
}

class _Over extends StatelessWidget {
  const _Over();

  @override
  Widget build(BuildContext context) => HandsDrawings(
    hands: context.read<HandsRepository>(),
    pace: context.watch<SettingsRepository>().settings.handsSpeed.pause,
  );
}
