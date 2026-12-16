import '../../core/key_bindings.dart';
import '../../core/ashlar/hover_card.dart';

import 'dart:io';
import 'dart:async';
import 'dart:ui' show AppExitType;

import 'package:ashlar_icons/ashlar_icons.dart';
import 'package:flutter/services.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../routing/settings_route.dart';

import '../../../data/repositories/chat_keeper.dart';
import '../../../domain/chat_icons.dart';
import '../../core/tinted_icon.dart';
import '../../../domain/models/chat.dart';
import '../../../domain/models/session.dart';
import '../../../utils/format.dart';
import '../../../domain/models/settings.dart';
import '../../../data/repositories/settings_repository.dart';
import '../../core/ashlar/button.dart';
import '../../core/ashlar/context_menu.dart';
import '../../core/ashlar/dropdown_menu.dart';
import '../../core/ashlar/pressable.dart';
import '../../core/ashlar/sidebar.dart';
import '../../core/helmy_dialog.dart';
import '../../core/ashlar/spinner.dart';
import '../../core/ashlar/theme.dart';
import '../../core/ashlar/toast.dart';
import '../../../routing/nav_history.dart';
import '../../core/ashlar/tooltip.dart';
import '../view_models/sidebar_view_model.dart';
import 'command_palette.dart';
import 'new_session.dart';
import 'tour.dart';
import '../../core/window_layout.dart';
import '../../../utils/platform.dart';
import '../../chat/widgets/player.dart';
import '../../../data/repositories/hands_repository.dart';
import '../../hands/hands_windows.dart';

/// The sessions down the side, the open one beside them.
class ShellScreen extends StatelessWidget {
  const new({
    super.key,
    required this.viewModel,
    required this.selectedId,
    required this.child,
    this.inSchedule = false,
    this.inPullRequests = false,
  });

  final bool inSchedule;
  final bool inPullRequests;

  final SidebarViewModel viewModel;
  final String? selectedId;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    return ListenableBuilder(
      listenable: viewModel,
      builder: (context, child) => Tour(
        due: viewModel.settings.tourDue,
        onSeen: () => viewModel.updateSettings(viewModel.settings.copyWith(tourDue: false)),
        child: child!,
      ),
      child: Listener(
        // A mouse's own back and forward buttons, as in a browser.
        onPointerDown: (e) {
          if (e.buttons & kBackMouseButton != 0) NavHistory.current?.back();
          if (e.buttons & kForwardMouseButton != 0) NavHistory.current?.forward();
        },
        child: CallbackShortcuts(
          // Keys reach here from wherever focus is in the window.
          bindings: {
            bindingOf(.search, viewModel.settings.keys).activator: () =>
                showPalette(context, viewModel),
            bindingOf(.newChat, viewModel.settings.keys).activator: () =>
                newSession(context, viewModel),
            bindingOf(.settings, viewModel.settings.keys).activator: () =>
                openSettings(GoRouter.of(context)),
            // ⌘1 to ⌘9: the sessions in the order the list shows them.
            for (final (i, key) in const [
              LogicalKeyboardKey.digit1,
              LogicalKeyboardKey.digit2,
              LogicalKeyboardKey.digit3,
              LogicalKeyboardKey.digit4,
              LogicalKeyboardKey.digit5,
              LogicalKeyboardKey.digit6,
              LogicalKeyboardKey.digit7,
              LogicalKeyboardKey.digit8,
              LogicalKeyboardKey.digit9,
            ].indexed)
              Desktop.current.shortcut(key): () {
                final list = viewModel.inOrder;
                if (i < list.length) context.go('/s/${list[i].id}');
              },
            // Back and forward through where you have been.
            bindingOf(.back, viewModel.settings.keys).activator: () => NavHistory.current?.back(),
            bindingOf(.forward, viewModel.settings.keys).activator: () =>
                NavHistory.current?.forward(),
            // ⌘+ and ⌘- make everything larger or smaller, a step of Text size
            // at a time; ⌘0 puts it back.
            for (final (key, shift) in const [
              (LogicalKeyboardKey.equal, false),
              (LogicalKeyboardKey.equal, true),
              (LogicalKeyboardKey.add, true),
              (LogicalKeyboardKey.numpadAdd, false),
            ])
              Desktop.current.shortcut(key, shift: shift): () => _zoom(viewModel, 1),
            for (final key in const [LogicalKeyboardKey.minus, LogicalKeyboardKey.numpadSubtract])
              Desktop.current.shortcut(key): () => _zoom(viewModel, -1),
            Desktop.current.shortcut(LogicalKeyboardKey.digit0): () => _zoom(viewModel, 0),
            // Undo the last archive, snooze or settle (a text field's own undo
            // comes first).
            Desktop.current.shortcut(LogicalKeyboardKey.keyZ): viewModel.undo,
            // Esc lets picked chats go.
            const SingleActivator(LogicalKeyboardKey.escape): () {
              if (viewModel.picking) viewModel.clearPicks();
            },
            // A Mac's menu quits with ⌘Q; elsewhere Ctrl+Q is the app's to give.
            if (!Desktop.current.commandIsMeta)
              Desktop.current.shortcut(LogicalKeyboardKey.keyQ): () =>
                  ServicesBinding.instance.exitApplication(AppExitType.required),
          },
          child: ListenableBuilder(
            listenable: viewModel,
            builder: (context, _) => _SidebarWidth(
              saved: viewModel.settings.sidebarWidth,
              beside:
                  viewModel.settings.sidebarOpen &&
                  MediaQuery.sizeOf(context).width >= narrowWindow,
              onSave: (w) => viewModel.updateSettings(viewModel.settings.copyWith(sidebarWidth: w)),
              builder: (width) => SidebarLayout(
                rail: false,
                toggleKeys: [bindingOf(.sidebar, viewModel.settings.keys).activator],
                // Hides off the side; its button or its keys (⌘B unless changed) bring it back.
                collapse: .offcanvas,
                narrow: narrowWindow,
                open: viewModel.settings.sidebarOpen,
                onOpenChanged: (open) =>
                    viewModel.updateSettings(viewModel.settings.copyWith(sidebarOpen: open)),
                width: width,
                header: TitleBar(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(start: 8, end: 2),
                    child: Column(
                      crossAxisAlignment: .stretch,
                      children: [
                        // On the window buttons' line, after them: going back
                        // and forward, and hiding the sidebar.
                        SizedBox(
                          // The sidebar's header starts 8 below the window's top:
                          // a row as tall as its buttons, moved onto the line.
                          height: 32,
                          child: Transform.translate(
                            offset: const Offset(0, titleLine - 8 - 16),
                            child: Row(
                              children: [
                                const Spacer(),
                                const _BackForward(),
                                Tooltip(
                                  message: 'Hide sidebar (${Desktop.current.keys('⌘B')})',
                                  child: const SidebarTrigger(size: .iconSm),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            Image.asset(
                              t.brightness == .dark
                                  ? 'assets/helmy/head-dark.png'
                                  : 'assets/helmy/head-light.png',
                              width: 22,
                              height: 22,
                              semanticLabel: 'Helmy',
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text('Helmy', style: t.text.base.copyWith(fontWeight: .w600)),
                            ),
                            Tooltip(
                              message: 'Search (${Desktop.current.keys('⌘K')})',
                              child: Button(
                                variant: .ghost,
                                size: .iconSm,
                                semanticLabel: 'Search',
                                onPressed: () => showPalette(context, viewModel),
                                child: const AshlarIcon(AshlarIconsRoundedStroke.search, size: 16),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                footer: Padding(
                  padding: const .fromLTRB(0, 4, 0, 8),
                  child: Column(
                    mainAxisSize: .min,
                    crossAxisAlignment: .stretch,
                    children: [
                      if (viewModel.notificationsBlocked)
                        _NotificationsBlocked(viewModel: viewModel),
                      if (Desktop.current == Desktop.mac)
                        _NavRow(
                          icon: AshlarIconsRoundedStroke.handClick,
                          label: 'Hands',
                          shortcut: handsKeyOf(viewModel.settings.handsKey).label,
                          onPressed: () => unawaited(context.read<HandsRepository>().open()),
                        ),
                      _NavRow(
                        icon: AshlarIconsRoundedStroke.settings,
                        label: 'Settings',
                        shortcut: Desktop.current.keys('⌘,'),
                        onPressed: () => openSettings(GoRouter.of(context)),
                      ),
                    ],
                  ),
                ),
                groups: [
                  // What you do, as labelled rows, the way other chat apps lay it out.
                  SidebarGroup.custom(
                    Column(
                      crossAxisAlignment: .stretch,
                      spacing: 2,
                      children: [
                        _NavRow(
                          icon: AshlarIconsRoundedStroke.squarePen,
                          label: 'New chat',
                          shortcut: Desktop.current.keys('⌘N'),
                          onPressed: () => newSession(context, viewModel),
                        ),
                        TourTarget(
                          stop: .scheduled,
                          child: _NavRow(
                            icon: AshlarIconsRoundedStroke.clock,
                            label: 'Scheduled',
                            selected: inSchedule,
                            onPressed: () => context.go('/scheduled'),
                          ),
                        ),
                        // Only where pull requests mean something (or while open).
                        if (viewModel.showPullRequests || inPullRequests)
                          _NavRow(
                            icon: AshlarIconsRoundedStroke.gitPullRequest,
                            label: 'Pull requests',
                            selected: inPullRequests,
                            onPressed: () => context.go('/pulls'),
                          ),
                      ],
                    ),
                  ),
                  SidebarGroup.custom(
                    Column(
                      crossAxisAlignment: .stretch,
                      children: [
                        // The list's heading, with how it is shown at its end.
                        Padding(
                          padding: const .fromLTRB(10, 4, 0, 4),
                          child: viewModel.picking
                              ? _PickedBar(viewModel: viewModel)
                              : Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        switch (viewModel.settings.show) {
                                          .active => 'Chats',
                                          .archived => 'Archived',
                                          .all => 'All chats',
                                        },
                                        style: t.text.xs.copyWith(
                                          color: t.colors.mutedForeground,
                                          fontWeight: .w500,
                                        ),
                                      ),
                                    ),
                                    _ListMenu(viewModel: viewModel),
                                  ],
                                ),
                        ),
                        viewModel.shown.isEmpty
                            ? Padding(
                                padding: const .symmetric(horizontal: 10, vertical: 4),
                                child: Text(
                                  'Nothing yet.',
                                  style: t.text.sm.copyWith(color: t.colors.mutedForeground),
                                ),
                              )
                            : Column(
                                spacing: 2,
                                crossAxisAlignment: .stretch,
                                children: [
                                  for (final g in viewModel.groups) ...[
                                    if (g.label case final label?)
                                      Padding(
                                        padding: const .fromLTRB(10, 10, 10, 2),
                                        child: Text(
                                          label,
                                          style: t.text.xs.copyWith(
                                            color: t.colors.mutedForeground,
                                            fontWeight: .w600,
                                          ),
                                        ),
                                      ),
                                    if (g.folder != null)
                                      Padding(
                                        padding: const .fromLTRB(10, 10, 10, 2),
                                        child: Text(
                                          [
                                            if (viewModel.settings.projectAt(g.folder!) case final p
                                                when p.icon.isNotEmpty)
                                              p.icon,
                                            tildePath(g.folder!),
                                            if (viewModel.settings.projectAt(g.folder!).pinned)
                                              '·  pinned',
                                          ].join(' '),
                                          maxLines: 1,
                                          overflow: .ellipsis,
                                          style: t.text.xs.copyWith(
                                            color: t.colors.mutedForeground,
                                          ),
                                        ),
                                      ),
                                    for (final e in viewModel.entriesOf(g.sessions))
                                      _chatEntry(context, e),
                                  ],
                                  // What waits on something outside it: out of the
                                  // list, in sight, back on its own.
                                  if (viewModel.waiting case final waiting when waiting.isNotEmpty)
                                    _SettledSection(
                                      label: 'Waiting',
                                      count: waiting.length,
                                      open: viewModel.waitingOpen,
                                      more: 0,
                                      onToggle: viewModel.toggleWaiting,
                                      onMore: () {},
                                      rows: [for (final e in waiting) _chatEntry(context, e)],
                                    ),
                                  // What nothing waits on, out of the way.
                                  if (viewModel.settled case final done when done.isNotEmpty)
                                    _SettledSection(
                                      count: done.length,
                                      open: viewModel.settledOpen,
                                      more: viewModel.settledAll ? 0 : done.length - 10,
                                      onToggle: viewModel.toggleSettled,
                                      onMore: viewModel.showAllSettled,
                                      rows: [
                                        for (final e in viewModel.settledAll ? done : done.take(10))
                                          _chatEntry(context, e, compact: true),
                                      ],
                                    ),
                                ],
                              ),
                      ],
                    ),
                  ),
                ],
                // Hidden, its button sits beside the window's own buttons, over the page.
                // (The view model's settings, as this screen is given no provider.)
                // A video popped out of a conversation plays over the page's corner,
                // whatever page is showing.
                child:
                    viewModel.settings.sidebarOpen &&
                        MediaQuery.sizeOf(context).width >= narrowWindow
                    ? Stack(children: [child, const CornerPlayer()])
                    : Stack(
                        children: [
                          child,
                          const CornerPlayer(),
                          // In line with the window's buttons, just after them,
                          // as a Mac app's sidebar button sits.
                          // (At the edge in full screen, where the window's buttons hide.)
                          ListenableBuilder(
                            listenable: windowFullScreen,
                            builder: (context, button) => PositionedDirectional(
                              start: titleRowStart + titleControlsGap,
                              // Measured 2 points high at titleLine - 16 over the
                              // page, against the window's buttons.
                              top: titleLine - 14,
                              child: button!,
                            ),
                            // Showing the sidebar, then back and forward, as
                            // they sit in the sidebar when it shows, with room
                            // between them.
                            child: Row(
                              mainAxisSize: .min,
                              spacing: titleControlsSpacing,
                              children: [
                                Tooltip(
                                  message: 'Show sidebar (${Desktop.current.keys('⌘B')})',
                                  child: Builder(
                                    builder: (context) => Button(
                                      variant: .ghost,
                                      size: .iconSm,
                                      semanticLabel: 'Show sidebar',
                                      onPressed: () => SidebarLayout.of(context).toggle(),
                                      // The title's size, so the two read as one line.
                                      child: const AshlarIcon(
                                        AshlarIconsRoundedStroke.panelLeft,
                                        size: 16,
                                      ),
                                    ),
                                  ),
                                ),
                                if (titleArrowsShown(context))
                                  const _BackForward(spacing: titleControlsSpacing),
                              ],
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// One chat's row, with what can be done with it on a right click: done
  /// to the whole chat, every thread in it.
  Widget _chatEntry(
    BuildContext context,
    ({Chat? chat, List<Session> threads}) e, {
    bool compact = false,
  }) {
    final first = e.threads.first;
    final all = viewModel.chatOf(first);
    final title = viewModel.titleOf(e);
    final pinned = e.threads.any((t) => t.pinned);
    final snoozed = e.threads.every((t) => t.snoozed);
    final archived = e.threads.every((t) => t.archived);
    final settled = e.chat?.settled ?? false;
    final canSettle = e.chat != null && !settled && !viewModel.busyChat(all);
    Future<void> settle() async {
      await viewModel.settleChat(all);
      if (!context.mounted) return;
      showToast(
        context,
        title: 'Marked "$title" as done',
        action: Button(
          size: .sm,
          variant: .outline,
          onPressed: viewModel.undo,
          child: Text('Undo (${Desktop.current.keys('⌘Z')})'),
        ),
      );
    }

    return ContextMenu(
      items: [
        if (canSettle)
          MenuItem(
            leading: const AshlarIcon(AshlarIconsRoundedStroke.circleCheck, size: 16),
            onPressed: settle,
            child: const Text('Mark as done'),
          ),
        if (settled)
          MenuItem(
            leading: const AshlarIcon(AshlarIconsRoundedStroke.cornerUpLeft, size: 16),
            onPressed: () => viewModel.unsettleChat(all),
            child: const Text('Not done'),
          ),
        if (e.threads.any((t) => viewModel.isUnread(t.id)))
          MenuItem(
            leading: const AshlarIcon(AshlarIconsRoundedStroke.check, size: 16),
            onPressed: () => viewModel.markChatRead(all),
            child: const Text('Mark as read'),
          )
        else
          MenuItem(
            leading: const AshlarIcon(AshlarIconsRoundedStroke.circleDot, size: 16),
            onPressed: () => viewModel.markChatUnread(all),
            child: const Text('Mark as unread'),
          ),
        MenuItem(
          leading: const AshlarIcon(AshlarIconsRoundedStroke.pin, size: 16),
          onPressed: () => viewModel.setChatPinned(all, !pinned),
          child: Text(pinned ? 'Unpin' : 'Pin'),
        ),
        if (snoozed)
          MenuItem(
            leading: const AshlarIcon(AshlarIconsRoundedStroke.clock, size: 16),
            onPressed: () => viewModel.wakeChat(all),
            child: Text(first.waiting ? 'Back now' : 'Wake now'),
          )
        else ...[
          MenuItem(
            leading: const AshlarIcon(AshlarIconsRoundedStroke.hourglass, size: 16),
            onPressed: () => _waitFor(context, title, all),
            child: const Text('Waiting on...'),
          ),
          for (final (label, until) in SidebarViewModel.snoozeChoices())
            MenuItem(
              leading: const AshlarIcon(AshlarIconsRoundedStroke.clock, size: 16),
              onPressed: () async {
                await viewModel.snoozeChat(all, until);
                if (!context.mounted) return;
                showToast(
                  context,
                  title: 'Snoozed "$title" until ${whenSaid(until)}',
                  action: Button(
                    size: .sm,
                    variant: .outline,
                    onPressed: viewModel.undo,
                    child: Text('Undo (${Desktop.current.keys('⌘Z')})'),
                  ),
                );
              },
              child: Text(label),
            ),
        ],
        MenuItem(
          leading: const AshlarIcon(AshlarIconsRoundedStroke.archive, size: 16),
          onPressed: () async {
            await viewModel.setChatArchived(all, !archived);
            if (archived || !context.mounted) return;
            showToast(
              context,
              title: 'Archived "$title"',
              action: Button(
                size: .sm,
                variant: .outline,
                onPressed: viewModel.undo,
                child: Text('Undo (${Desktop.current.keys('⌘Z')})'),
              ),
            );
          },
          child: Text(archived ? 'Unarchive' : 'Archive'),
        ),
        // To another of the person's computers: one thread at a time.
        if (all.length == 1)
          for (final c in viewModel.computers)
            MenuItem(
              leading: const AshlarIcon(AshlarIconsRoundedStroke.arrowUpRight, size: 16),
              onPressed: () async {
                final trouble = await viewModel.moveChat(first, c.link);
                if (!context.mounted) return;
                showToast(context, title: trouble ?? 'Moved "$title" to ${c.name}');
              },
              child: Text('Move to ${c.name}'),
            ),
        const MenuSeparator(),
        MenuItem(
          destructive: true,
          leading: const AshlarIcon(AshlarIconsRoundedStroke.trash, size: 16),
          onPressed: () => _deleteChat(context, title, all),
          child: const Text('Delete'),
        ),
      ],
      child: compact
          ? _SettledRow(
              chat: e.chat,
              title: title,
              threads: e.threads,
              selected: all.any((t) => t.id == selectedId),
              onOpen: () => context.go('/s/${first.id}'),
            )
          // Rested on: a preview of it, beside the list.
          : HoverCard(
              openDelay: const Duration(milliseconds: 800),
              side: .right,
              align: .start,
              width: 320,
              content: (context) => _ChatPreviewCard(
                title: title,
                chat: e.chat,
                preview: viewModel.previewOf(e.threads),
              ),
              child: _ChatRow(
                onSettle: canSettle ? settle : null,
                title: title,
                threads: e.threads,
                activity: viewModel.activityOfAll(e.threads),
                chat: e.chat,
                chips: viewModel.chipsOf(e.threads),
                // Set aside: what it waits on, and when it is back.
                line: switch (SidebarViewModel.waitingLine(first)) {
                  final waits? => (text: waits, added: 0, removed: 0),
                  null => viewModel.lineOf(first, about: e.chat?.description ?? ''),
                },
                selected: viewModel.picking
                    ? viewModel.isPicked(first)
                    : all.any((t) => t.id == selectedId),
                onOpen: () => _openOrPick(context, first),
                onDelete: () => _deleteChat(context, title, all),
              ),
            ),
    );
  }

  /// Asks what the chat waits on, outside it, and sets it aside until
  /// tomorrow morning (or as soon as something is written in it).
  Future<void> _waitFor(BuildContext context, String title, List<Session> all) async {
    final reason = await askText(
      context,
      title: 'Waiting on what?',
      body:
          'Who or what "$title" waits on, outside it. It goes under Waiting and comes back '
          'tomorrow morning, or as soon as you write in it.',
      initial: all.map((t) => t.waitOffer).nonNulls.firstOrNull ?? '',
      action: 'Set aside',
      icon: AshlarIconsRoundedStroke.hourglass,
    );
    if (reason == null || reason.trim().isEmpty || !context.mounted) return;
    final until = SidebarViewModel.tomorrowMorning();
    await viewModel.waitChat(all, reason.trim(), until);
    if (!context.mounted) return;
    showToast(
      context,
      title: 'Set aside until ${whenSaid(until)}',
      action: Button(
        size: .sm,
        variant: .outline,
        onPressed: viewModel.undo,
        child: Text('Undo (${Desktop.current.keys('⌘Z')})'),
      ),
    );
  }

  /// A click opens the chat; ⌘-click picks it too, ⇧-click a run up to it.
  /// While some are picked, a plain click picks as well.
  void _openOrPick(BuildContext context, Session first) {
    final keys = HardwareKeyboard.instance;
    if (keys.isShiftPressed) return viewModel.pick(first, range: true);
    if (Desktop.current.commandHeld || viewModel.picking) return viewModel.pick(first);
    context.go('/s/${first.id}');
  }

  Future<void> _deleteChat(BuildContext context, String title, List<Session> all) async {
    final threads = all.where((t) => t.sideOf == null).length;
    final ok =
        !viewModel.settings.confirmDelete ||
        await confirm(
          context,
          title: 'Delete this chat?',
          body: threads > 1
              ? '"$title" and its $threads threads leave Helmy. Files in their folders stay as they are.'
              : '"$title" is deleted. Files in the folder stay as they are.',
          action: 'Delete',
          destructive: true,
        );
    if (!ok) return;
    await viewModel.deleteChat(all);
    if (context.mounted && all.any((t) => t.id == selectedId)) context.go('/');
  }
}

/// A step of Text size: [step] up or down, or back to Medium at 0. Kept like
/// any setting, so Settings shows it.
void _zoom(SidebarViewModel vm, int step) {
  const sizes = TextSize.values;
  final now = vm.settings.textSize;
  final next = step == 0 ? TextSize.medium : sizes[(now.index + step).clamp(0, sizes.length - 1)];
  if (next != now) unawaited(vm.updateSettings(vm.settings.copyWith(textSize: next)));
}

/// What the list shows and how: active, archived or all; grouped by folder or
/// not; newest first or by name.
class _ListMenu extends StatelessWidget {
  const new({required this.viewModel});
  final SidebarViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final s = viewModel.settings;

    /// One setting: its name, its value faint at the end, its choices a level in.
    Widget setting<T>(String name, T value, Map<T, String> choices, AppSettings Function(T) next) =>
        MenuSub(
          items: [
            MenuRadioGroup<T>(
              value: value,
              onChanged: (v) => viewModel.updateSettings(next(v)),
              children: [
                for (final e in choices.entries) MenuRadioItem(value: e.key, child: Text(e.value)),
              ],
            ),
          ],
          child: Row(
            children: [
              Expanded(child: Text(name)),
              Text(choices[value]!, style: t.text.sm.copyWith(color: t.colors.mutedForeground)),
            ],
          ),
        );

    return DropdownMenu(
      align: .end,
      width: 240,
      items: [
        setting<ShowSessions>('Show', s.show, const {
          ShowSessions.active: 'Active',
          ShowSessions.archived: 'Archived',
          ShowSessions.all: 'All',
        }, (v) => s.copyWith(show: v)),
        setting<Recency>('Last activity', s.recency, const {
          Recency.all: 'All',
          Recency.today: 'Today',
          Recency.week: 'Last 7 days',
          Recency.month: 'Last 30 days',
        }, (v) => s.copyWith(recency: v)),
        const MenuSeparator(),
        setting<GroupSessions>('Group by', s.group, const {
          GroupSessions.none: 'None',
          GroupSessions.folder: 'Folder',
        }, (v) => s.copyWith(group: v)),
        setting<SortSessions>('Sort by', s.sort, const {
          SortSessions.recent: 'Last activity',
          SortSessions.name: 'Name',
        }, (v) => s.copyWith(sort: v)),
      ],
      builder: (context, menu) => Tooltip(
        message: 'Show, group and sort',
        child: Button(
          variant: .ghost,
          size: .iconSm,
          semanticLabel: 'Show, group and sort chats',
          onPressed: menu.open,
          child: const AshlarIcon(AshlarIconsRoundedStroke.listFilter, size: 16),
        ),
      ),
    );
  }
}

/// An action in the sidebar: its icon, its name, and its shortcut faint at the end.
class _NavRow extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.shortcut,
    this.selected = false,
  });
  final IconData icon;
  final String label;
  final String? shortcut;
  final bool selected;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final c = t.colors;
    return Pressable(
      onPressed: onPressed,
      selected: selected,
      semanticLabel: label,
      builder: (context, state) => Container(
        padding: const .symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected
              ? c.sidebarAccent
              : state.hovered
              ? c.sidebarAccent.withValues(alpha: .5)
              : null,
          borderRadius: .circular(t.radiusMd),
        ),
        child: Row(
          spacing: 10,
          children: [
            AshlarIcon(icon, size: 16, color: c.sidebarForeground),
            Expanded(
              child: Text(label, style: t.text.sm.copyWith(color: c.sidebarForeground)),
            ),
            if (shortcut != null && state.hovered)
              Text(shortcut!, style: t.text.xs.copyWith(color: c.mutedForeground)),
          ],
        ),
      ),
    );
  }
}

/// A chat's row: where it works and when, its title, and what it waits on
/// or how its latest thread last answered.
/// The settings a chat row reads: the defaults where there are none (a test).
AppSettings _shownIn(BuildContext context) {
  try {
    return context.watch<SettingsRepository>().settings;
  } on ProviderNotFoundException {
    return const AppSettings();
  }
}

class _ChatRow extends StatefulWidget {
  const new({
    required this.title,
    required this.threads,
    required this.activity,
    required this.line,
    required this.selected,
    required this.onOpen,
    required this.onDelete,
    this.onSettle,
    this.chat,
    this.chips = const [],
  });

  /// Short facts shown while hovered: the topic first.
  final List<String> chips;

  final String title;

  /// The chat: its topic and icon; null where there are no chats.
  final Chat? chat;

  /// Settles the chat; null when something in it still goes on.
  final VoidCallback? onSettle;

  /// Its threads in the list, the one it opens to first.
  final List<Session> threads;
  final SessionActivity activity;
  final ({String text, int added, int removed}) line;
  final bool selected;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  State<_ChatRow> createState() => _ChatRowState();
}

class _ChatRowState extends State<_ChatRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final c = t.colors;
    final s = widget.threads.first;
    final muted = t.text.xs.copyWith(color: c.mutedForeground);
    final line = widget.line;
    // What the person chose each row to show (Settings, Appearance).
    final shows = _shownIn(context);
    final places = {for (final x in widget.threads) projectName(x.ownCopy ? x.repo! : x.cwd)};
    final count = widget.threads.where((x) => x.sideOf == null).length;
    final title = widget.title;
    final topic = widget.chat?.topic ?? '';
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Pressable(
        onPressed: widget.onOpen,
        semanticLabel: [
          title,
          'in ${places.join(', ')}',
          if (count > 1) '$count threads',
          switch (widget.activity) {
            .working => 'working',
            .needsYou => 'needs you',
            .unread => 'finished while you were away',
            .idle => '',
          },
          line.text,
        ].where((x) => x.isNotEmpty).join(', '),
        selected: widget.selected,
        builder: (context, state) => AnimatedContainer(
          duration: t.duration,
          padding: const .fromLTRB(10, 8, 10, 9),
          decoration: BoxDecoration(
            color: widget.selected
                ? c.sidebarAccent
                : state.hovered
                ? c.sidebarAccent.withValues(alpha: .5)
                : c.sidebarAccent.withValues(alpha: 0),
            borderRadius: .circular(t.radiusMd),
            boxShadow: [if (state.focused) BoxShadow(color: c.sidebarRing, spreadRadius: 2)],
          ),
          child: Column(
            crossAxisAlignment: .stretch,
            spacing: 3,
            children: [
              // Its title, and when; or done and delete, under the mouse.
              Row(
                spacing: 6,
                children: [
                  if (widget.activity != .idle) _Activity(activity: widget.activity),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: t.text.sm.copyWith(
                        color: c.sidebarForeground,
                        fontWeight: widget.selected || widget.activity == .unread ? .w600 : .w500,
                      ),
                    ),
                  ),
                  if (widget.threads.any((x) => x.pinned))
                    AshlarIcon(AshlarIconsRoundedStroke.pin, size: 11, color: c.mutedForeground),
                  if (_hovered && (widget.activity == .idle || widget.activity == .unread)) ...[
                    if (widget.onSettle case final onSettle?)
                      SizedBox(
                        height: 16,
                        child: Tooltip(
                          message: 'Mark as done',
                          child: Button(
                            variant: .ghost,
                            size: .iconXs,
                            semanticLabel: 'Mark $title as done',
                            onPressed: onSettle,
                            child: const AshlarIcon(AshlarIconsRoundedStroke.circleCheck, size: 13),
                          ),
                        ),
                      ),
                    SizedBox(
                      height: 16,
                      child: Button(
                        variant: .ghost,
                        size: .iconXs,
                        semanticLabel: 'Delete $title',
                        onPressed: widget.onDelete,
                        child: const AshlarIcon(AshlarIconsRoundedStroke.x, size: 13),
                      ),
                    ),
                  ] else if (shows.rowTime)
                    Text(ago(s.updatedAt), style: muted),
                ],
              ),
              // What it waits on or does, or how it answered; and its changes.
              if ((shows.rowLine && (line.text.isNotEmpty || s.branch != null)) ||
                  (shows.rowChanges && line.added + line.removed > 0))
                Row(
                  spacing: 8,
                  children: [
                    Expanded(
                      child: Text(
                        !shows.rowLine ? '' : (line.text.isNotEmpty ? line.text : (s.branch ?? '')),
                        maxLines: 1,
                        overflow: .ellipsis,
                        style: muted.copyWith(
                          color: widget.activity == .needsYou ? c.foreground : c.mutedForeground,
                        ),
                      ),
                    ),
                    if (shows.rowChanges && line.added + line.removed > 0)
                      Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '+${line.added}',
                              style: const TextStyle(color: Color(0xFF3FB950)),
                            ),
                            const TextSpan(text: ' '),
                            TextSpan(
                              text: '−${line.removed}',
                              style: const TextStyle(color: Color(0xFFF85149)),
                            ),
                          ],
                        ),
                        style: muted.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                      ),
                  ],
                ),
              // The rest, small, while hovered: what it is about and has.
              // It slides open rather than jumping the rows below.
              AnimatedSize(
                duration: t.duration,
                curve: Curves.easeOutCubic,
                alignment: .topCenter,
                child: !(_hovered && widget.chips.isNotEmpty)
                    ? const SizedBox(width: double.infinity)
                    : Padding(
                        padding: const .only(top: 3),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            for (final (i, chip) in widget.chips.indexed)
                              _Chip(
                                label: chip,
                                icon: i == 0 && topic.isNotEmpty
                                    ? chatIconOf(widget.chat?.icon)
                                    : null,
                              ),
                          ],
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What a chat is doing, before its title: a spinner while it works, a dot
/// when it needs you (filled) or finished while you were away.
class _Activity extends StatelessWidget {
  const _Activity({required this.activity});
  final SessionActivity activity;

  @override
  Widget build(BuildContext context) {
    final c = AshlarTheme.of(context).colors;
    if (activity == .working) return const Spinner(size: 11, semanticLabel: 'Working');
    return Container(
      width: 7,
      height: 7,
      decoration: BoxDecoration(
        color: activity == .needsYou ? c.primary : c.foreground,
        shape: BoxShape.circle,
      ),
    );
  }
}

/// A small grey fact about a chat.
class _Chip extends StatelessWidget {
  const _Chip({required this.label, this.icon});
  final String label;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final c = t.colors;
    return Container(
      padding: const .symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: c.foreground.withValues(alpha: .06),
        borderRadius: .circular(5),
      ),
      child: Row(
        mainAxisSize: .min,
        spacing: 3,
        children: [
          if (icon != null) AshlarIcon(icon!, size: 10, color: c.mutedForeground),
          Text(
            label,
            style: t.text.xs.copyWith(fontSize: 10.5, color: c.mutedForeground, height: 1.4),
          ),
        ],
      ),
    );
  }
}

/// A project's badge: its initials on a color of its own, the same for the
/// same folder everywhere. Working, it spins; needing you, or finished while
/// you were away, it carries a dot.
class _ProjectBadge extends StatelessWidget {
  const _ProjectBadge({required this.name, required this.activity, this.icon});
  final String name;
  final SessionActivity activity;

  /// Drawn instead of the initials: a chat's icon, in its topic's color.
  final IconData? icon;

  String get _initials {
    final words = name.split(RegExp(r'[\s_\-.]+')).where((w) => w.isNotEmpty).toList();
    if (words.isEmpty) return '?';
    if (words.length == 1) {
      return words.first.substring(0, words.first.length.clamp(1, 2)).toUpperCase();
    }
    return (words[0][0] + words[1][0]).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final c = t.colors;
    final dark = t.brightness == Brightness.dark;
    final hue = hueOf(name);
    final ink = tintInk(hue, dark: dark);
    final fill = tintFill(hue, dark: dark);
    return SizedBox.square(
      dimension: 18,
      child: Stack(
        clipBehavior: .none,
        children: [
          Positioned.fill(
            child: activity == .working
                ? Padding(
                    padding: const .all(2),
                    child: Spinner(size: 14, semanticLabel: 'Working'),
                  )
                : Container(
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: name == 'No project' ? c.muted : fill,
                      borderRadius: .circular(4),
                    ),
                    // No project: a plain mark rather than initials, which
                    // would read as a project's.
                    child: name == 'No project'
                        ? AshlarIcon(
                            icon ?? AshlarIconsRoundedStroke.messageCircle,
                            size: icon == null ? 11 : 12,
                            color: c.mutedForeground,
                          )
                        : icon != null
                        ? AshlarIcon(icon!, size: 12, color: ink)
                        : Text(
                            _initials,
                            style: TextStyle(
                              fontSize: 8.5,
                              fontWeight: FontWeight.w700,
                              color: ink,
                              height: 1,
                              letterSpacing: .2,
                            ),
                          ),
                  ),
          ),
          if (activity == .needsYou || activity == .unread)
            Positioned(
              right: -2,
              top: -2,
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: activity == .needsYou ? c.primary : c.foreground,
                  shape: BoxShape.circle,
                  border: Border.all(color: c.sidebar, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Notifications are on in Helmy, but the system blocks them: said where it
/// shows, with the way to allow them, or to stop asking.
class _NotificationsBlocked extends StatelessWidget {
  const _NotificationsBlocked({required this.viewModel});
  final SidebarViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    return Container(
      margin: const .only(bottom: 8),
      padding: const .all(10),
      decoration: BoxDecoration(
        border: Border.all(color: t.colors.border),
        borderRadius: .circular(t.radiusMd),
      ),
      child: Column(
        crossAxisAlignment: .start,
        spacing: 8,
        children: [
          Text(
            "Notifications are blocked for Helmy, so I can't tell you when work finishes "
            'or needs you.',
            style: t.text.xs,
          ),
          Row(
            spacing: 6,
            children: [
              Button(
                variant: .outline,
                size: .xs,
                onPressed: viewModel.allowNotifications,
                child: const Text('Allow'),
              ),
              Button(
                variant: .ghost,
                size: .xs,
                onPressed: viewModel.turnOffNotifications,
                child: const Text("I don't want them"),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// The sidebar at the width last dragged to: its edge, while it sits beside
/// the page, drags it wider or narrower, and the width is kept when let go.
class _SidebarWidth extends StatefulWidget {
  const _SidebarWidth({
    required this.saved,
    required this.beside,
    required this.onSave,
    required this.builder,
  });
  final double saved;
  final bool beside;
  final ValueChanged<double> onSave;
  final Widget Function(double width) builder;

  static const min = 220.0, max = 480.0;

  @override
  State<_SidebarWidth> createState() => _SidebarWidthState();
}

class _SidebarWidthState extends State<_SidebarWidth> {
  double? _dragging;

  @override
  Widget build(BuildContext context) {
    final c = AshlarTheme.of(context).colors;
    final width = (_dragging ?? widget.saved).clamp(_SidebarWidth.min, _SidebarWidth.max);
    return Stack(
      children: [
        widget.builder(width),
        if (widget.beside)
          Positioned(
            // On the page's side of the edge, clear of the sidebar's own scrollbar.
            left: width - 2,
            top: 0,
            bottom: 0,
            width: 10,
            child: Semantics(
              label: 'Sidebar width',
              child: MouseRegion(
                cursor: SystemMouseCursors.resizeColumn,
                // Lit only while dragged, as the panel's edge is.
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  // Follows the pointer from where it was pressed.
                  dragStartBehavior: DragStartBehavior.down,
                  onHorizontalDragUpdate: (d) =>
                      setState(() => _dragging = (_dragging ?? width) + d.delta.dx),
                  onHorizontalDragEnd: (_) {
                    // The width now, not as of the last frame.
                    widget.onSave(
                      (_dragging ?? widget.saved).clamp(_SidebarWidth.min, _SidebarWidth.max),
                    );
                    setState(() => _dragging = null);
                  },
                  // Double-click: back to its usual width.
                  onDoubleTap: () => widget.onSave(272),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      width: 2,
                      color: _dragging != null
                          ? c.foreground.withValues(alpha: .3)
                          : const Color(0x00000000),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Back and forward through where you have been, as a browser's: by these,
/// by ⌘[ and ⌘], and by a mouse's own back and forward buttons.
class _BackForward extends StatelessWidget {
  const _BackForward({this.spacing = 0});

  /// Room between the two: some over the page, where the sidebar is hidden.
  final double spacing;

  @override
  Widget build(BuildContext context) {
    final history = NavHistory.current;
    if (history == null) return const SizedBox.shrink();
    Widget arrow(String label, String keys, IconData icon, bool can, VoidCallback go) => Tooltip(
      message: '$label (${Desktop.current.keys(keys)})',
      child: Button(
        variant: .ghost,
        size: .iconSm,
        semanticLabel: label,
        onPressed: can ? go : null,
        // 16, as every icon on the title line.
        child: AshlarIcon(icon, size: 16),
      ),
    );
    return ListenableBuilder(
      listenable: history,
      builder: (context, _) => Row(
        spacing: spacing,
        mainAxisSize: .min,
        children: [
          arrow('Back', '⌘[', AshlarIconsRoundedStroke.arrowLeft, history.canBack, history.back),
          arrow(
            'Forward',
            '⌘]',
            AshlarIconsRoundedStroke.arrowRight,
            history.canForward,
            history.forward,
          ),
        ],
      ),
    );
  }
}

/// The settled chats, at the bottom of the list: a line with how many,
/// opened to compact rows, the latest ten and then the rest on asking.
class _SettledSection extends StatelessWidget {
  const _SettledSection({
    this.label = 'Done',
    required this.count,
    required this.open,
    required this.more,
    required this.onToggle,
    required this.onMore,
    required this.rows,
  });

  /// What the section holds: Done, or Waiting.
  final String label;
  final int count;
  final bool open;

  /// How many more there are than shown.
  final int more;
  final VoidCallback onToggle, onMore;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final c = t.colors;
    final style = t.text.xs.copyWith(color: c.mutedForeground, fontWeight: .w500);
    return Padding(
      padding: const .only(top: 14),
      child: Column(
        crossAxisAlignment: .stretch,
        spacing: 1,
        children: [
          Pressable(
            onPressed: onToggle,
            semanticLabel: open
                ? 'Hide ${label.toLowerCase()} chats'
                : 'Show $count ${label.toLowerCase()} chats',
            builder: (context, state) => Container(
              padding: const .fromLTRB(10, 6, 8, 6),
              decoration: BoxDecoration(
                color: state.hovered ? c.sidebarAccent.withValues(alpha: .5) : null,
                borderRadius: .circular(t.radiusMd),
              ),
              child: Row(
                spacing: 6,
                children: [
                  Expanded(child: Text(label, style: style)),
                  Text('$count', style: style),
                  AshlarIcon(
                    open
                        ? AshlarIconsRoundedStroke.chevronDown
                        : AshlarIconsRoundedStroke.chevronRight,
                    size: 13,
                    color: c.mutedForeground,
                  ),
                ],
              ),
            ),
          ),
          if (open) ...[
            ...rows,
            if (more > 0)
              Pressable(
                onPressed: onMore,
                semanticLabel: 'Show $more more',
                builder: (context, state) => Container(
                  padding: const .fromLTRB(10, 7, 10, 7),
                  decoration: BoxDecoration(
                    color: state.hovered ? c.sidebarAccent.withValues(alpha: .5) : null,
                    borderRadius: .circular(t.radiusMd),
                  ),
                  child: Row(
                    spacing: 8,
                    children: [
                      AshlarIcon(
                        AshlarIconsRoundedStroke.chevronDown,
                        size: 13,
                        color: c.mutedForeground,
                      ),
                      Text(
                        'Show $more more',
                        style: t.text.sm.copyWith(color: c.sidebarForeground),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

/// A settled chat: its project's badge, quiet; its title; how long ago.
class _SettledRow extends StatelessWidget {
  const _SettledRow({
    this.chat,
    required this.title,
    required this.threads,
    required this.selected,
    required this.onOpen,
  });

  final Chat? chat;
  final String title;
  final List<Session> threads;
  final bool selected;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final c = t.colors;
    final s = threads.first;
    return Pressable(
      onPressed: onOpen,
      selected: selected,
      semanticLabel: '$title, done',
      builder: (context, state) => Container(
        padding: const .fromLTRB(10, 7, 10, 7),
        decoration: BoxDecoration(
          color: selected
              ? c.sidebarAccent
              : state.hovered
              ? c.sidebarAccent.withValues(alpha: .5)
              : null,
          borderRadius: .circular(t.radiusMd),
        ),
        child: Row(
          spacing: 8,
          children: [
            Opacity(
              opacity: .55,
              child: _ProjectBadge(
                name: chat?.topic.isNotEmpty ?? false ? chat!.topic : 'No project',
                activity: .idle,
                icon: chatIconOf(chat?.icon),
              ),
            ),
            Expanded(
              child: Text(
                title,
                maxLines: 1,
                overflow: .ellipsis,
                style: t.text.sm.copyWith(color: c.mutedForeground),
              ),
            ),
            Text(ago(s.updatedAt), style: t.text.xs.copyWith(color: c.mutedForeground)),
          ],
        ),
      ),
    );
  }
}

/// A chat's preview, after resting on its row: where it works, what it has
/// come to, its last exchanges, its pictures, pages and changes. Read from
/// what is on disk; nothing is asked of a model.
class _ChatPreviewCard extends StatelessWidget {
  const _ChatPreviewCard({required this.title, required this.chat, required this.preview});

  final String title;
  final Chat? chat;
  final ChatPreview preview;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final c = t.colors;
    final muted = t.text.xs.copyWith(color: c.mutedForeground);
    final p = preview;
    Widget heading(String text) => Padding(
      padding: const .only(top: 4),
      child: Text(text, style: muted.copyWith(fontWeight: .w600)),
    );
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      spacing: 6,
      children: [
        Row(
          spacing: 8,
          children: [
            AshlarIcon(chatIconOf(chat?.icon), size: 16, color: c.foreground),
            Expanded(
              child: Text(
                [
                  if (chat?.topic.isNotEmpty ?? false) chat!.topic,
                  p.folders.map(pathEnd).join(', '),
                ].join(' · '),
                maxLines: 1,
                overflow: .ellipsis,
                style: muted,
              ),
            ),
          ],
        ),
        Text(title, style: t.text.sm.copyWith(fontWeight: .w600)),
        if (chat?.description.isNotEmpty ?? false)
          Text(chat!.description, style: t.text.sm.copyWith(color: c.mutedForeground)),
        if (p.exchanges.isNotEmpty) ...[
          heading('Lately'),
          for (final x in p.exchanges) ...[
            Text(
              x.asked,
              maxLines: 1,
              overflow: .ellipsis,
              style: t.text.xs.copyWith(fontWeight: .w500),
            ),
            Text(x.answered, maxLines: 2, overflow: .ellipsis, style: muted),
          ],
        ],
        if (p.images.isNotEmpty)
          Padding(
            padding: const .only(top: 4),
            child: Row(
              spacing: 6,
              children: [
                for (final path in p.images)
                  ClipRRect(
                    borderRadius: .circular(t.radiusMd),
                    child: Image.file(
                      File(path),
                      width: 60,
                      height: 60,
                      fit: .cover,
                      cacheWidth: 120,
                      // Gone from disk: not shown.
                      errorBuilder: (_, _, _) => const SizedBox.shrink(),
                    ),
                  ),
              ],
            ),
          ),
        if (p.links.isNotEmpty || p.added + p.removed > 0)
          Padding(
            padding: const .only(top: 4),
            child: Text(
              [
                if (p.links.isNotEmpty) p.links.join(', '),
                if (p.added + p.removed > 0) '+${p.added} −${p.removed} in files',
              ].join(' · '),
              maxLines: 2,
              overflow: .ellipsis,
              style: muted,
            ),
          ),
      ],
    );
  }
}

/// What can be done to the chats picked, in place of the list's heading.
class _PickedBar extends StatelessWidget {
  const _PickedBar({required this.viewModel});
  final SidebarViewModel viewModel;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final n = viewModel.pickedCount;
    Widget act(IconData icon, String label, VoidCallback onPressed) => Tooltip(
      message: label,
      child: Button(
        variant: .ghost,
        size: .iconSm,
        semanticLabel: label,
        onPressed: onPressed,
        child: AshlarIcon(icon, size: 15),
      ),
    );
    ChatKeeper? keeper;
    try {
      keeper = context.read<ChatKeeper>();
    } on ProviderNotFoundException {
      keeper = null;
    }
    return Row(
      children: [
        Expanded(
          child: Text(
            '$n ${n == 1 ? 'chat' : 'chats'} picked',
            style: t.text.xs.copyWith(color: t.colors.foreground, fontWeight: .w600),
          ),
        ),
        act(AshlarIconsRoundedStroke.circleCheck, 'Mark as done', viewModel.markPickedDone),
        act(
          AshlarIconsRoundedStroke.clock,
          'Snooze until tomorrow',
          () => viewModel.snoozePicked(SidebarViewModel.tomorrowMorning()),
        ),
        act(AshlarIconsRoundedStroke.archive, 'Archive', viewModel.archivePicked),
        if (keeper case final k?)
          act(
            AshlarIconsRoundedStroke.sparkles,
            'Name again',
            () => viewModel.renamePicked(k.describe),
          ),
        act(AshlarIconsRoundedStroke.trash, 'Delete', () async {
          final ok = await confirm(
            context,
            title: 'Delete $n ${n == 1 ? 'chat' : 'chats'}?',
            body: 'They are deleted. Files in their folders stay as they are.',
            action: 'Delete',
            destructive: true,
          );
          if (ok) await viewModel.deletePicked();
        }),
        act(AshlarIconsRoundedStroke.x, 'Stop picking', viewModel.clearPicks),
      ],
    );
  }
}
