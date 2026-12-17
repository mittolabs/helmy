part of '../chat_screen.dart';

/// The strip under the message box: what this chat is, where it stands,
/// and whether the person is away. Its project (choose one, or none); then,
/// only while there is something to show, its branch, the lines it changed
/// and what waits for the person; then Away. The chat's files are in the
/// panel's +, and skills a / away.
class _Tray extends StatelessWidget {
  const _Tray({required this.vm, required this.session, required this.onWaiting});
  final ChatViewModel vm;
  final Session session;

  /// Goes to the first thing waiting for the person.
  final VoidCallback onWaiting;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final c = t.colors;
    final style = t.text.xs.copyWith(color: c.mutedForeground, height: 1);
    // Narrow (a phone's width), the buttons keep their icons and lose their words.
    return LayoutBuilder(
      builder: (context, box) {
        final words = box.maxWidth >= 380;
        final devWords = box.maxWidth >= 640;
        return Row(
          spacing: 2,
          children: [
            Flexible(
              child: Padding(
                padding: const .symmetric(horizontal: 6, vertical: 4),
                child: TourTarget(
                  stop: .folder,
                  child: _FolderButton(
                    vm: vm,
                    cwd: session.ownCopy ? session.repo! : session.cwd,
                    style: style,
                  ),
                ),
              ),
            ),
            // Before the first message: the folder itself, or a new worktree.
            if (vm.choosesCopy)
              Flexible(
                child: Tooltip(
                  message: vm.willCopy
                      ? 'The first message makes a worktree on a new branch, so other chats in '
                            'this repository are not disturbed. Press to work in the folder instead.'
                      : 'Works in the folder itself${vm.branch == null ? '' : ', on ${vm.branch}'}. '
                            'Press to work in a new worktree instead.',
                  child: _TrayButton(
                    icon: AshlarIconsRoundedStroke.gitBranch,
                    label: vm.willCopy ? 'New worktree' : (vm.branch ?? 'Local'),
                    words: words,
                    shrinks: true,
                    onPressed: () => vm.setNewCopy(!vm.willCopy),
                  ),
                ),
              )
            else if (vm.branch case final branch?)
              Flexible(
                child: Tooltip(
                  message: session.ownCopy
                      ? 'On $branch, its own branch, in its own copy: other threads here are '
                            'not disturbed'
                      : 'On $branch. Press for its pull request.',
                  child: _TrayButton(
                    icon: AshlarIconsRoundedStroke.gitBranch,
                    label: branch,
                    words: words,
                    shrinks: true,
                    onPressed: () => vm.show(.ship),
                  ),
                ),
              ),
            // The GitHub issues the chat took up, each a press from its page.
            for (final issue in session.issues.take(2))
              Tooltip(
                message: '#${issue.number}: ${issue.title}. Press to open it on GitHub.',
                child: _TrayButton(
                  icon: AshlarIconsRoundedStroke.circleDot,
                  label: '#${issue.number}',
                  words: words,
                  onPressed: () => vm.openIssue(issue),
                ),
              ),
            if (vm.changedLines case (:final added, :final removed)
                when added + removed > 0 || (vm.changedFiles ?? 0) > 0)
              Tooltip(
                message: 'What this chat changed. Press to review or undo.',
                child: added + removed > 0
                    ? _TrayButton(
                        label: '+$added −$removed',
                        semanticLabel: '$added lines added, $removed removed. Review changes',
                        mono: true,
                        onPressed: vm.showChanges,
                      )
                    // Only files whose lines are not counted (pictures, moves).
                    : _TrayButton(
                        icon: AshlarIconsRoundedStroke.fileDiff,
                        label: '${vm.changedFiles} changed',
                        words: words,
                        onPressed: vm.showChanges,
                      ),
              ),
            if (vm.waiting.length case final n when n > 0)
              Tooltip(
                message: n == 1
                    ? 'Something is waiting for your answer. Press to go to it.'
                    : '$n things are waiting for your answer. Press to go to the first.',
                child: _TrayButton(
                  icon: AshlarIconsRoundedStroke.messageCircleQuestionMark,
                  // Narrow, the count alone.
                  label: words ? '$n waiting' : '$n',
                  semanticLabel: '$n waiting for you. Go to it',
                  on: true,
                  onPressed: onWaiting,
                ),
              ),
            if (vm.goal != null)
              Flexible(
                child: _GoalChip(vm: vm, words: words),
              ),
            if (vm.agents.isNotEmpty)
              Flexible(
                child: _AgentsChip(vm: vm, words: words),
              ),
            Tooltip(
              // Only Helmy decides can decide for the person; the other modes
              // hold what they would ask until the person is back.
              message: switch ((vm.away, vm.approvals)) {
                (true, ApprovalMode.helmy) =>
                  "Away: I decide what I'd ask you, and keep what I still must ask "
                      'for when you are back. Press when you are back.',
                (true, _) =>
                  'Away: what would ask you is kept for when you are back, and the work '
                      'goes on without it. Press when you are back.',
                (false, ApprovalMode.helmy) =>
                  "Going away? I'll decide what I'd ask you and keep working.",
                (false, _) =>
                  'Going away? What would ask you is kept for when you are back, and the '
                      'work goes on.',
              },
              child: _TrayButton(
                icon: AshlarIconsRoundedStroke.moon,
                label: 'Away',
                words: words,
                on: vm.away,
                onPressed: () => unawaited(vm.setAway(!vm.away)),
              ),
            ),
            // Who approves, and the model (decision 0017: always shown). With
            // their words where the strip has room; where it has less, the
            // model as an icon, its menu holding the approvals too. Not at a
            // phone's width (the phone remote), where the folder, branch and
            // Away take the room.
            // Whose work this chat is: only with workspaces set up.
            if (words && vm.workspaces.isNotEmpty) _WorkspacePicker(vm: vm),
            if (devWords) ...[
              Flexible(child: _ApprovalsPicker(vm: vm, words: true)),
              Flexible(flex: 2, child: _ModelPicker(vm: vm, words: true)),
            ] else if (words)
              _ModelPicker(vm: vm, words: false),
          ],
        );
      },
    );
  }
}

class _TrayButton extends StatelessWidget {
  const _TrayButton({
    this.icon,
    required this.label,
    required this.onPressed,
    this.words = true,
    this.on,
    this.mono = false,
    this.semanticLabel,
    this.shrinks = false,
  });

  /// Its label gives way, ending in an ellipsis, when the tray runs short:
  /// only for a button in a [Flexible].
  final bool shrinks;
  final IconData? icon;
  final String label;
  final bool words;
  final VoidCallback onPressed;

  /// The label in the code font: figures that line up.
  final bool mono;

  /// What a screen reader says, when [label] alone does not.
  final String? semanticLabel;

  /// A switch's state; null for a plain button.
  final bool? on;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final c = t.colors;
    final lit = on ?? false;
    Widget caption(Color ink) => Text(
      label,
      maxLines: 1,
      overflow: .ellipsis,
      style: t.text.xs.copyWith(
        color: ink,
        height: 1,
        fontFamily: mono ? 'monospace' : null,
        fontFamilyFallback: mono ? monoFonts : null,
      ),
    );
    return Semantics(
      toggled: on,
      child: Pressable(
        onPressed: onPressed,
        semanticLabel: semanticLabel ?? label,
        builder: (context, state) {
          final ink = state.hovered || lit ? c.foreground : c.mutedForeground;
          final text = caption(ink);
          return Container(
            padding: const .symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: lit
                  ? c.foreground.withValues(alpha: state.hovered ? .14 : .1)
                  : state.hovered
                  ? c.foreground.withValues(alpha: .06)
                  : null,
              borderRadius: .circular(t.radiusMd),
            ),
            child: Row(
              mainAxisSize: .min,
              spacing: 5,
              children: [
                if (icon case final icon?) AshlarIcon(icon, size: 13, color: ink),
                if (words || icon == null)
                  if (shrinks) Flexible(child: text) else text,
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The approvals picker, under the message box: who decides what the
/// chat's agent asks to do, and whether it plans first.
class _ApprovalsPicker extends StatelessWidget {
  const _ApprovalsPicker({required this.vm, required this.words});
  final ChatViewModel vm;
  final bool words;

  static IconData iconOf(ApprovalMode m) => switch (m) {
    .edits => AshlarIconsRoundedStroke.filePen,
    .helmy => AshlarIconsRoundedStroke.shieldCheck,
    .person => AshlarIconsRoundedStroke.userCheck,
    .all => AshlarIconsRoundedStroke.shieldOff,
  };

  /// Its menu's items, also shown inside the model picker's menu where
  /// the tray has no room for this one.
  static List<Widget> itemsFor(ChatViewModel vm) {
    final mode = vm.approvals;
    return [
      const MenuLabel(child: Text('Who decides')),
      for (final m in ApprovalMode.values)
        MenuItem(
          selected: mode == m,
          leading: AshlarIcon(iconOf(m), size: 16),
          onPressed: () => unawaited(vm.setApprovals(m)),
          child: Tooltip(message: m.description, child: Text(m.label)),
        ),
      const MenuSeparator(),
      MenuCheckboxItem(
        checked: vm.planFirst,
        onChanged: (on) => unawaited(vm.setPlanFirst(on)),
        child: const Tooltip(
          message: 'Only reads and plans; the work starts when you approve the plan',
          child: Text('Plan first'),
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final c = t.colors;
    final mode = vm.approvals;
    final label = [mode.label, if (vm.planFirst) 'Plan first'].join(' · ');
    return DropdownMenu(
      side: .top,
      items: itemsFor(vm),
      builder: (context, menu) => Tooltip(
        message: mode.description,
        child: Pressable(
          onPressed: menu.open,
          semanticLabel: 'Approvals: $label',
          builder: (context, state) => Container(
            padding: const .symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: state.hovered ? c.foreground.withValues(alpha: .06) : null,
              borderRadius: .circular(t.radiusMd),
            ),
            child: Row(
              mainAxisSize: .min,
              spacing: 5,
              children: [
                AshlarIcon(
                  iconOf(mode),
                  size: 13,
                  color: mode == .all ? c.destructive : c.mutedForeground,
                ),
                if (words)
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: .ellipsis,
                      style: t.text.xs.copyWith(
                        color: state.hovered ? c.foreground : c.mutedForeground,
                        height: 1,
                      ),
                    ),
                  ),
                if (words)
                  AshlarIcon(
                    AshlarIconsRoundedStroke.chevronDown,
                    size: 11,
                    color: c.mutedForeground,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The model picker, under the message box: Auto (Helmy routes), or a
/// connection and one of its models, with its effort and its faster tier.
/// The choice is the chat's, kept with it.
class _ModelPicker extends StatelessWidget {
  const _ModelPicker({required this.vm, required this.words});
  final ChatViewModel vm;
  final bool words;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final c = t.colors;
    final pin = vm.pin;
    return FutureBuilder(
      future: vm.pinChoices(),
      builder: (context, snap) {
        final choices = snap.data ?? const [];
        final connection = pin == null
            ? null
            : choices.where((x) => x.id == pin.engineId).firstOrNull;
        final model = pin?.model == null
            ? null
            : connection?.models.where((m) => m.id == pin!.model).firstOrNull;
        // On Auto, what it chose last, so the choice is never hidden.
        final auto = autoRoute(vm.lastRoute, vm.connectionName);
        final label = pin == null
            ? auto.label
            : [
                vm.connectionName(pin.engineId) ?? pin.engineId,
                if (pin.model case final id?) model?.name ?? modelLabel(id),
                ?pin.effort,
                if (pin.fast) 'Fast',
              ].join(' · ');
        return DropdownMenu(
          side: .top,
          items: [
            MenuItem(
              selected: pin == null,
              leading: const AshlarIcon(AshlarIconsRoundedStroke.sparkles, size: 16),
              onPressed: () => unawaited(vm.setPin(null)),
              child: const Tooltip(
                message: 'Routes each message by what it needs and how much room each connection has left; each answer says what it chose and why, on hover',
                child: Text('Auto'),
              ),
            ),
            const MenuSeparator(),
            if (snap.connectionState != .done)
              const MenuLabel(child: Text('Finding models...'))
            else if (choices.isEmpty)
              const MenuLabel(child: Text('No connection is set up'))
            else
              for (final x in choices)
                x.models.isEmpty
                    ? MenuItem(
                        selected: pin?.engineId == x.id,
                        leading: ConnectionLogo(x.id, brand: true),
                        onPressed: () => unawaited(vm.setPin(EnginePin(engineId: x.id))),
                        child: Text(x.name),
                      )
                    : MenuSub(
                        leading: ConnectionLogo(x.id, brand: true),
                        items: [
                          MenuItem(
                            selected: pin?.engineId == x.id && pin?.model == null,
                            onPressed: () => unawaited(vm.setPin(EnginePin(engineId: x.id))),
                            child: const Text('Its default'),
                          ),
                          for (final m in x.models)
                            MenuItem(
                              selected: pin?.engineId == x.id && pin?.model == m.id,
                              onPressed: () => unawaited(
                                vm.setPin(
                                  EnginePin(
                                    engineId: x.id,
                                    model: m.id,
                                    // Kept where the new model takes it.
                                    effort: m.efforts.contains(pin?.effort) ? pin?.effort : null,
                                    fast: m.fast && (pin?.fast ?? false),
                                  ),
                                ),
                              ),
                              child: Tooltip(
                                message: m.description.isEmpty ? m.name : m.description,
                                child: Text(m.name),
                              ),
                            ),
                        ],
                        child: Text(x.name),
                      ),
            if (!words) ...[
              const MenuSeparator(),
              MenuSub(
                leading: AshlarIcon(_ApprovalsPicker.iconOf(vm.approvals), size: 16),
                items: _ApprovalsPicker.itemsFor(vm),
                child: Text('Approvals: ${vm.approvals.label}'),
              ),
            ],
            if (pin != null && (model?.efforts.isNotEmpty ?? false)) ...[
              const MenuSeparator(),
              MenuSub(
                leading: const AshlarIcon(AshlarIconsRoundedStroke.brain, size: 16),
                items: [
                  MenuItem(
                    selected: pin.effort == null,
                    onPressed: () => unawaited(
                      vm.setPin(
                        EnginePin(engineId: pin.engineId, model: pin.model, fast: pin.fast),
                      ),
                    ),
                    child: Text(
                      model!.defaultEffort == null
                          ? 'Its default'
                          : 'Its default (${model.defaultEffort})',
                    ),
                  ),
                  for (final e in model.efforts)
                    MenuItem(
                      selected: pin.effort == e,
                      onPressed: () => unawaited(
                        vm.setPin(
                          EnginePin(
                            engineId: pin.engineId,
                            model: pin.model,
                            effort: e,
                            fast: pin.fast,
                          ),
                        ),
                      ),
                      child: Text(e),
                    ),
                ],
                child: Text('Effort: ${pin.effort ?? 'default'}'),
              ),
            ],
            if (pin != null && (model?.fast ?? false))
              MenuCheckboxItem(
                checked: pin.fast,
                onChanged: (on) => unawaited(
                  vm.setPin(
                    EnginePin(
                      engineId: pin.engineId,
                      model: pin.model,
                      effort: pin.effort,
                      fast: on,
                    ),
                  ),
                ),
                child: const Text('Fast (uses more of the plan)'),
              ),
            // The connections' own sessions under this chat, each id a press
            // from the clipboard (to resume or report one).
            if (vm.engineSessions.isNotEmpty) ...[
              const MenuSeparator(),
              const MenuLabel(child: Text("This chat's sessions")),
              for (final e in vm.engineSessions)
                MenuItem(
                  leading: ConnectionLogo(e.engineId, brand: true),
                  onPressed: () => unawaited(Clipboard.setData(ClipboardData(text: e.id))),
                  child: Tooltip(
                    message: 'Copy its id: ${e.id}',
                    child: Text(
                      '${vm.connectionName(e.engineId) ?? e.engineId} · '
                      '${e.id.length > 8 ? e.id.substring(0, 8) : e.id}',
                    ),
                  ),
                ),
            ],
          ],
          builder: (context, menu) => Tooltip(
            message: pin != null ? 'This chat is held to this connection and model' : auto.tooltip,
            child: Pressable(
              onPressed: menu.open,
              semanticLabel: 'Connection and model: $label',
              builder: (context, state) => Container(
                padding: const .symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: state.hovered ? c.foreground.withValues(alpha: .06) : null,
                  borderRadius: .circular(t.radiusMd),
                ),
                child: Row(
                  mainAxisSize: .min,
                  spacing: 5,
                  children: [
                    if (pin == null)
                      AshlarIcon(
                        AshlarIconsRoundedStroke.sparkles,
                        size: 13,
                        color: c.mutedForeground,
                      )
                    else
                      ConnectionLogo(pin.engineId, size: 13, brand: true),
                    if (words)
                      Flexible(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: .ellipsis,
                          style: t.text.xs.copyWith(
                            color: state.hovered ? c.foreground : c.mutedForeground,
                            height: 1,
                          ),
                        ),
                      ),
                    if (words)
                      AshlarIcon(
                        AshlarIconsRoundedStroke.chevronDown,
                        size: 11,
                        color: c.mutedForeground,
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// This chat's background agents: how many are working, need the person or
/// are done; pressed, each one, to open beside the conversation.
class _AgentsChip extends StatelessWidget {
  const _AgentsChip({required this.vm, required this.words});
  final ChatViewModel vm;
  final bool words;

  static String _say(AgentState s) => switch (s) {
    .working => 'working',
    .needsYou => 'needs you',
    .done => 'done',
    .stopped => 'stopped',
  };

  @override
  Widget build(BuildContext context) {
    final all = vm.agents;
    final states = {for (final a in all) a.id: vm.agentState(a.id)};
    final needs = states.values.where((s) => s == .needsYou).length;
    final working = states.values.where((s) => s == .working).length;
    final label = needs > 0
        ? '$needs needs you'
        : working > 0
        ? '$working working'
        : all.length == 1
        ? '1 agent'
        : '${all.length} agents';
    return DropdownMenu(
      side: .top,
      items: [
        const MenuLabel(child: Text('Background agents')),
        for (final a in all)
          MenuItem(
            leading: AshlarIcon(switch (states[a.id]!) {
              .working => AshlarIconsRoundedStroke.loader,
              .needsYou => AshlarIconsRoundedStroke.messageCircleQuestionMark,
              .done => AshlarIconsRoundedStroke.check,
              .stopped => AshlarIconsRoundedStroke.playerStop,
            }, size: 16),
            trailing: Text(_say(states[a.id]!)),
            onPressed: () => vm.openSide(a.id),
            child: Text(a.title, maxLines: 1, overflow: .ellipsis),
          ),
      ],
      builder: (context, menu) => Tooltip(
        message:
            'Background agents: work this chat handed off, going on beside it. Press to see them.',
        child: _TrayButton(
          icon: AshlarIconsRoundedStroke.bot,
          label: label,
          // Narrow, the icon alone; the count is in what is read out.
          words: words,
          semanticLabel: 'Background agents: $label',
          shrinks: true,
          on: needs > 0,
          onPressed: menu.open,
        ),
      ),
    );
  }
}

/// The chat's standing goal (`/goal`): what it is, and pause, resume or clear.
class _GoalChip extends StatelessWidget {
  const _GoalChip({required this.vm, required this.words});
  final ChatViewModel vm;
  final bool words;

  @override
  Widget build(BuildContext context) {
    final goal = vm.goal!;
    final paused = vm.goalPaused;
    return DropdownMenu(
      side: .top,
      items: [
        MenuLabel(child: Text(goal, maxLines: 3, overflow: .ellipsis)),
        MenuItem(
          leading: AshlarIcon(
            paused ? AshlarIconsRoundedStroke.playerPlay : AshlarIconsRoundedStroke.playerPause,
            size: 16,
          ),
          onPressed: () => unawaited(vm.setGoalPaused(!paused)),
          child: Text(paused ? 'Resume' : 'Pause'),
        ),
        MenuItem(
          leading: const AshlarIcon(AshlarIconsRoundedStroke.x, size: 16),
          onPressed: () => unawaited(vm.clearGoal()),
          child: const Text('Clear the goal'),
        ),
      ],
      builder: (context, menu) => Tooltip(
        message: paused
            ? 'Goal, paused: $goal'
            : 'Goal: $goal. I keep working toward it until it is met.',
        child: _TrayButton(
          icon: AshlarIconsRoundedStroke.flag,
          label: paused ? 'Goal paused' : 'Goal',
          words: words,
          shrinks: true,
          on: !paused,
          semanticLabel: paused ? 'Goal paused: $goal' : 'Goal: $goal',
          onPressed: menu.open,
        ),
      ),
    );
  }
}

/// Whose work this chat is (workspaces.dart): its project's, or chosen for it.
/// The accounts it uses come from that workspace, in the person's order.
class _WorkspacePicker extends StatelessWidget {
  const _WorkspacePicker({required this.vm});
  final ChatViewModel vm;

  static Color _hex(String c) =>
      Color(0xFF000000 | (int.tryParse(c.replaceFirst('#', ''), radix: 16) ?? 0xE2452C));

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final c = t.colors;
    final chosen = vm.session?.workspace;
    return FutureBuilder<Workspace?>(
      future: vm.workspace(),
      builder: (context, snap) {
        final w = snap.data;
        return DropdownMenu(
          side: .top,
          items: [
            const MenuLabel(child: Text('Whose work')),
            for (final x in vm.workspaces)
              MenuItem(
                selected: chosen == x.id,
                leading: Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(color: _hex(x.color), borderRadius: .circular(3)),
                ),
                onPressed: () => unawaited(vm.setWorkspace(x.id)),
                child: Text(x.name),
              ),
            const MenuSeparator(),
            MenuItem(
              selected: chosen == null,
              onPressed: () => unawaited(vm.setWorkspace(null)),
              child: const Text("As the project's"),
            ),
          ],
          builder: (context, menu) => Pressable(
            onPressed: menu.open,
            semanticLabel: 'Workspace: ${w?.name ?? 'none'}',
            builder: (context, state) => Container(
              padding: const .symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: state.hovered ? c.foreground.withValues(alpha: .06) : null,
                borderRadius: .circular(t.radiusMd),
              ),
              child: Row(
                mainAxisSize: .min,
                spacing: 5,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: w == null ? c.mutedForeground : _hex(w.color),
                      borderRadius: .circular(2.5),
                    ),
                  ),
                  Text(
                    w?.name ?? 'Workspace',
                    style: t.text.xs.copyWith(
                      color: state.hovered ? c.foreground : c.mutedForeground,
                      height: 1,
                    ),
                  ),
                  AshlarIcon(
                    AshlarIconsRoundedStroke.chevronDown,
                    size: 11,
                    color: c.mutedForeground,
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
