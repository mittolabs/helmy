import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../data/services/mac/mac_control.dart';
import '../ui/chat/view_models/chat_view_model.dart';
import '../ui/chat/widgets/chat_screen.dart';
import '../ui/schedule/view_models/schedule_view_model.dart';
import '../ui/schedule/widgets/schedule_screen.dart';
import '../ui/pull_requests/pull_requests_screen.dart';
import '../data/repositories/chat_repository.dart';
import '../ui/pull_requests/pull_requests_view_model.dart';
import '../ui/settings/view_models/settings_view_model.dart';
import '../ui/settings/widgets/settings_screen.dart';
import '../data/repositories/ship_repository.dart';
import '../data/services/pull_requests.dart';
import '../ui/shell/view_models/sidebar_view_model.dart';
import '../ui/shell/widgets/empty_screen.dart';
import '../ui/shell/widgets/shell_screen.dart';
import '../ui/import/history_import_view_model.dart';
import '../ui/onboarding/view_models/onboarding_view_model.dart';
import '../ui/onboarding/widgets/onboarding_screen.dart';
import '../ui/core/windows.dart';
import '../data/services/engines/acp/free_agent.dart';
import '../ui/phone/computer_window.dart';

GoRouter router(String initialLocation) => GoRouter(
  initialLocation: initialLocation,
  routes: [
    ShellRoute(
      builder: (context, state, child) => _Kept(
        create: (context) => SidebarViewModel(
          attention: context.read(),
          sessions: context.read(),
          conversations: context.read(),
          settings: context.read(),
          projects: context.read(),
          fixes: context.read(),
          chats: context.read(),
          ship: context.read<ShipRepository>(),
          prs: context.read<PullRequests>(),
        ),
        builder: (vm) => ChangeNotifierProvider.value(
          value: vm,
          child: ShellScreen(
            viewModel: vm,
            selectedId: state.pathParameters['id'],
            inSchedule: state.uri.path == '/scheduled',
            inPullRequests: state.uri.path == '/pulls',
            child: child,
          ),
        ),
      ),
      routes: [
        GoRoute(path: '/', builder: (context, state) => const EmptyScreen()),
        GoRoute(
          path: '/scheduled',
          builder: (context, state) => _Kept(
            create: (context) =>
                ScheduleViewModel(schedules: context.read(), settings: context.read()),
            builder: (vm) => ScheduleScreen(viewModel: vm),
          ),
        ),
        // A chat's own page, from before a chat was one conversation: its
        // conversation now.
        GoRoute(
          path: '/c/:id',
          redirect: (context, state) {
            final id = state.pathParameters['id']!;
            final s = context.read<ChatRepository>().threadsOf(id).firstOrNull;
            return s == null ? '/' : '/s/${s.id}';
          },
        ),
        GoRoute(
          path: '/pulls',
          builder: (context, state) => _Kept(
            create: (context) => PullRequestsViewModel(
              prs: context.read(),
              sessions: context.read(),
              conversations: context.read(),
              settings: context.read(),
              desktop: context.read(),
            ),
            builder: (vm) => PullRequestsScreen(viewModel: vm),
          ),
        ),
        GoRoute(
          path: '/s/:id',
          builder: (context, state) => _KeptChat(
            key: ValueKey(state.uri.toString()),
            id: state.uri.toString(),
            create: (context) => ChatViewModel(
              attention: context.read(),
              settings: context.read(),
              sessionId: state.pathParameters['id']!,
              sessions: context.read(),
              conversations: context.read(),
              projects: context.read(),
              desktop: context.read(),
              watch: context.read(),
              fixes: context.read(),
              devices: context.read(),
              mac: Platform.isMacOS ? context.read<MacControl>() : null,
              chromium: context.read(),
              browser: context.read(),
              editors: context.read(),
              snaps: context.read(),
              chats: context.read(),
              share: context.read(),
            ),
            builder: (vm) => ChatScreen(viewModel: vm),
          ),
        ),
      ],
    ),
    // The first run, the whole window: no sidebar until Helmy is ready.
    // Another of the person's computers, opened over its pairing: the whole window.
    GoRoute(
      path: '/computer/:index',
      builder: (context, state) =>
          ComputerWindow(index: int.tryParse(state.pathParameters['index'] ?? '') ?? -1),
    ),
    GoRoute(
      path: '/welcome',
      builder: (context, state) => _Kept(
        create: (context) => OnboardingViewModel(
          installFree: installFreeAgent,
          installAgent: installAgent,
          setup: context.read(),
          settings: context.read(),
          engines: context.read(),
          import: HistoryImportViewModel(
            import: context.read(),
            sessions: context.read(),
            conversations: context.read(),
          ),
        ),
        builder: (vm) => OnboardingScreen(vm: vm),
      ),
    ),
    GoRoute(
      path: '/settings',
      // A sheet over the page it opened from, which stays behind it.
      pageBuilder: (context, state) => CustomTransitionPage(
        key: state.pageKey,
        opaque: false,
        barrierDismissible: true,
        barrierColor: const Color(0x99000000),
        transitionDuration: const Duration(milliseconds: 160),
        reverseTransitionDuration: const Duration(milliseconds: 120),
        transitionsBuilder: (context, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: ScaleTransition(
            scale: Tween(
              begin: .98,
              end: 1.0,
            ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOut)),
            child: child,
          ),
        ),
        child: _Kept(
          create: (context) =>
              SettingsViewModel(
                  settings: context.read(),
                  engines: context.read(),
                  meter: context.read(),
                  memory: context.read(),
                )
                ..desktop = context.read()
                ..chromium = context.read()
                ..setup = context.read()
                ..sessions = context.read()
                ..projectsOf = context.read()
                ..section =
                    SettingsSection.values.asNameMap()[state.uri.queryParameters['section']] ??
                    .general
                ..target = state.uri.queryParameters['at']
                ..targetTick = 1,
          // The app's chat list, which Settings opens over: its Archive.
          builder: (vm) => ChangeNotifierProvider<SidebarViewModel?>.value(
            value: SidebarViewModel.current,
            child: SettingsScreen(viewModel: vm),
          ),
          key: ValueKey(state.uri.toString()),
        ),
      ),
    ),
  ],
);

/// Makes a page's view model once and disposes it with the page, since
/// go_router calls a route's builder again whenever it moves
/// (docs/engineering/flutter.md).
/// A chat's view model, held through HelmyWindows: the same one for its
/// page and any of its tabs in a window of their own, so a tab outlives the
/// page and the page, opened again, finds the tabs as they are. Without
/// HelmyWindows (tests), kept as any other.
class _KeptChat extends StatefulWidget {
  const _KeptChat({super.key, required this.id, required this.create, required this.builder});
  final String id;
  final ChatViewModel Function(BuildContext context) create;
  final Widget Function(ChatViewModel viewModel) builder;

  @override
  State<_KeptChat> createState() => _KeptChatState();
}

class _KeptChatState extends State<_KeptChat> {
  late final HelmyWindows? _windows = context.read<HelmyWindows?>();
  late final ChatViewModel viewModel =
      _windows?.holdChat(widget.id, () => widget.create(context)) ?? widget.create(context);

  @override
  void dispose() {
    final windows = _windows;
    if (windows == null) {
      viewModel.dispose();
    } else {
      windows.releaseChat(widget.id);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(viewModel);
}

class _Kept<T extends ChangeNotifier> extends StatefulWidget {
  const new({super.key, required this.create, required this.builder});
  final T Function(BuildContext context) create;
  final Widget Function(T viewModel) builder;

  @override
  State<_Kept<T>> createState() => _KeptState<T>();
}

class _KeptState<T extends ChangeNotifier> extends State<_Kept<T>> {
  late final T viewModel = widget.create(context);

  @override
  void dispose() {
    viewModel.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(viewModel);
}
