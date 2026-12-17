import 'package:helmy/utils/picture.dart';

import 'dart:convert';
import 'dart:async';

import '../../../domain/helmy_voice.dart';
import '../../../domain/activity_words.dart';
import '../../../domain/folder_move.dart';
import '../../../domain/goal.dart';
import '../../../domain/next_part.dart';
import '../../../domain/work_fold.dart';

import 'dart:io';

import 'package:ashlar_icons/ashlar_icons.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/gestures.dart' show kDoubleTapSlop, kDoubleTapTimeout;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/foundation.dart' show kIsWeb, listEquals;
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../../domain/models/chat_item.dart';
import '../../../utils/diffs.dart';
import '../../../utils/format.dart';
import '../../core/ashlar/plan.dart';
import '../../../data/repositories/settings_repository.dart';
import '../../../data/services/chat_apps.dart';
import '../../../data/services/engines/attachments.dart';
import '../../core/ashlar/dialog.dart';
import '../../core/ashlar/dropdown_menu.dart';
import '../../core/ashlar/attachment.dart';
import '../../core/ashlar/bubble.dart';
import '../../core/ashlar/button.dart';
import '../../core/ashlar/collapsible.dart';
import '../../core/ashlar/markdown.dart';
import '../../core/ashlar/message.dart';
import '../../core/ashlar/pressable.dart';
import '../../core/ashlar/questionnaire.dart';
import '../../core/ashlar/spinner.dart';
import '../../core/ashlar/theme.dart';
import '../../core/ashlar/toast.dart';
import '../../core/ashlar/tooltip.dart';
import '../../core/helmy_dialog.dart';
import '../../core/markdown_preview.dart';
import '../../../domain/models/permission_rule.dart';
import 'step_input.dart';
import '../../../utils/result.dart';
import '../view_models/chat_view_model.dart';
import 'problem_card.dart';
import 'saved_toast.dart';
import '../../../domain/problem.dart';
import '../../../domain/model_names.dart';
import '../../core/connection_logo.dart';
import '../../../utils/platform.dart';
import 'diff_view.dart';
import 'file_popup.dart';
import '../../../utils/paths.dart';

part 'rows/answer.dart';
part 'rows/approvals.dart';
part 'rows/background.dart';
part 'rows/image.dart';
part 'rows/steps.dart';
part 'rows/tasks.dart';
part 'rows/user.dart';

typedef ChatRow = ({Object id, bool anchor, Widget child});

/// The conversation as rows. A tool's approval is drawn on the tool's own step,
/// so an approval with a step to go on gets no row of its own.
/// [stepsOpen]: the person's setting to see steps open, which opens each
/// answer's folded work too.
List<ChatRow> buildRows(ChatViewModel vm, {bool stepsOpen = false}) {
  final items = vm.items;
  final promptsByTool = {
    for (final p in items.whereType<PermissionPrompt>())
      if (p.toolUseId != null && !p.isQuestion) p.toolUseId!: p,
  };
  final toolIds = {for (final c in items.whereType<ToolCall>()) c.id};
  final rows = <ChatRow>[];
  final lastAsk = vm.lastAsk;
  int? ask;
  // Steps in a row, held back so two or more fold into one line.
  final run = <(int, ToolCall, PermissionPrompt?)>[];
  // Steps waiting for the person, in a row: one card for all of them, where the first was.
  final asks = <(ToolCall, PermissionPrompt)>[];
  int? asksAt, asksId;
  void flushAsks() {
    if (asks.isEmpty) return;
    final card = asks.length == 1
        ? _Step(asks.single.$1, asks.single.$2, vm)
        : _Asks([...asks], vm);
    rows.insert(asksAt!.clamp(0, rows.length), (id: asksId!, anchor: false, child: card));
    asks.clear();
    asksAt = null;
  }

  void waits(int i, ToolCall call, PermissionPrompt p) {
    if (asks.isEmpty) {
      asksAt = rows.length;
      asksId = i;
    }
    asks.add((call, p));
  }

  void flush() {
    if (run.length == 1) {
      final (i, call, p) = run.single;
      rows.add((id: i, anchor: false, child: _Step(call, p, vm)));
    } else if (run.length > 1) {
      rows.add((id: 'g${run.first.$1}', anchor: false, child: _StepGroup([...run], vm)));
    }
    run.clear();
  }

  // Each finished answer's work, folded into one line above its last words.
  final folds = workFolds(items);
  var foldedUntil = -1;

  // In a turn a chat app began (a move in a game): it plays out in the app,
  // so only what needs the person shows here.
  var inApp = false;
  for (final (i, item) in items.indexed) {
    // A side chat shows from where it began; what came before it knows.
    if (i < vm.firstShown) continue;
    if (folds[i] case final fold? when !inApp) {
      flush();
      // The setting says how it starts; a press turns it the other way.
      final open = stepsOpen != vm.openWork.contains(i);
      rows.add((id: 'w$i', anchor: false, child: _WorkedFor(fold, open: open, vm: vm)));
      if (!open) foldedUntil = fold.end;
    }
    // Inside a closed fold: its steps and passing words stay folded; what
    // the answer made (pictures, plans) still shows.
    // What still waits for the person is never folded away: held while the work
    // went on, it outlives the answer, and "2 waiting" must have a card to go to
    // (the owner, 2026-12-17: pressing it did nothing, both cards inside a fold).
    final stillAsks = switch (item) {
      ToolCall(:final id) => promptsByTool[id]?.needsAnswer ?? false,
      PermissionPrompt(:final needsAnswer, :final toolUseId) =>
        needsAnswer && !(toolUseId != null && toolIds.contains(toolUseId)),
      _ => false,
    };
    if (i < foldedUntil &&
        !stillAsks &&
        (item is ToolCall || item is AssistantText || item is PermissionPrompt)) {
      continue;
    }
    if (item is UserMessage) inApp = fromApp(item.from);
    if (inApp) {
      final needed = switch (item) {
        PermissionPrompt(needsAnswer: true) => true,
        TurnSummary(ok: false) => true,
        _ => false,
      };
      if (!needed) continue;
      flush();
      if (item is TurnSummary) {
        rows.add((
          id: i,
          anchor: false,
          child: ProblemCard(
            problem: diagnose(item.error, engineId: item.engineId),
            vm: vm,
            last: i == items.length - 1,
          ),
        ));
      } else if (item is PermissionPrompt) {
        // Its step is not shown, so it is drawn from the request.
        final call = ToolCall(id: item.requestId, name: item.toolName, input: item.input);
        rows.add((
          id: i,
          anchor: false,
          child: item.isQuestion ? _Question(item, vm) : _Step(call, item, vm),
        ));
      }
      continue;
    }
    final p = item is ToolCall ? promptsByTool[item.id] : null;
    final quiet =
        (item is ToolCall && !(p?.needsAnswer ?? false)) ||
        (item is AssistantText && item.text.isEmpty) ||
        (item is PermissionPrompt &&
            !item.isQuestion &&
            item.toolUseId != null &&
            toolIds.contains(item.toolUseId));
    final asking =
        (item is ToolCall && (p?.needsAnswer ?? false)) ||
        (item is PermissionPrompt &&
            !item.isQuestion &&
            item.needsAnswer &&
            !(item.toolUseId != null && toolIds.contains(item.toolUseId)));
    if (!quiet) flush();
    if (!quiet && !asking) flushAsks();
    switch (item) {
      case UserMessage(:final text, :final attachments):
        ask = i;
        rows.add((
          id: i,
          anchor: true,
          child: _User(
            text,
            i,
            vm,
            attachments: attachments,
            sentAt: item.sentAt,
            from: item.from,
            key: ObjectKey(item),
          ),
        ));
      case AssistantText(:final text):
        final streaming = vm.busy && i == items.length - 1;
        // A folder move, or a note for the next part, is Helmy's to act on,
        // not the user's to read.
        final shown = withoutGoalMarker(
          withoutNextPart(withoutFolderLines(text, streaming: streaming), streaming: streaming),
        );
        if (shown.isEmpty) continue;
        rows.add((
          id: i,
          anchor: false,
          child: Builder(
            builder: (context) => Markdown(
              shown,
              streaming: streaming,
              onLink: (url) => openAnswerLink(context, url, vm),
            ),
          ),
        ));
      case ToolCall call when call.name == 'ExitPlanMode':
        rows.add((id: i, anchor: false, child: _PlanApproval(call, p, vm)));
      case ToolCall call:
        if (quiet) {
          run.add((i, call, p));
        } else if (asking) {
          waits(i, call, p!);
        } else {
          rows.add((id: i, anchor: false, child: _Step(call, p, vm)));
        }
      case PermissionPrompt p when p.isQuestion:
        rows.add((id: i, anchor: false, child: _Question(p, vm)));
      case PermissionPrompt p:
        if (p.toolUseId != null && toolIds.contains(p.toolUseId)) continue;
        // An approval for something that has no step: draw one from the request.
        final call = ToolCall(id: p.requestId, name: p.toolName, input: p.input);
        if (asking) {
          waits(i, call, p);
        } else {
          rows.add((id: i, anchor: false, child: _Step(call, p, vm)));
        }
      case ImageItem image:
        rows.add((id: i, anchor: false, child: _Image(image, vm)));
      case TaskList list:
        rows.add((id: i, anchor: false, child: _Tasks(list)));
      case Learned l:
        if (!l.undone) rows.add((id: i, anchor: false, child: _Learned(l, vm)));
      case TurnSummary s:
        if (!s.ok) {
          rows.add((
            id: i,
            anchor: false,
            child: ProblemCard(
              problem: diagnose(s.error, engineId: s.engineId),
              vm: vm,
              last: i == items.length - 1,
            ),
          ));
        }
        if (ask != null) {
          rows.add((
            id: 'a$i',
            anchor: false,
            child: _AnswerActions(
              ask,
              ask == lastAsk,
              vm,
              sentAt: (items[ask] as UserMessage).sentAt,
              endedAt: s.endedAt,
              end: i,
              by: s,
            ),
          ));
        }
      case Notice(:final text, :final fix?) when Fix.values.any((f) => f.link == fix):
        rows.add((
          id: i,
          anchor: false,
          child: ProblemCard(
            problem: Problem(
              text,
              Fix.values.firstWhere((f) => f.link == fix),
              details: (items[i] as Notice).details,
              // A held chat whose connection is at its limit, with nowhere to
              // carry on by itself: the card offers the way forward there is.
              limit: fix == Fix.chooseForMe.link && isUsageLimit(text),
            ),
            vm: vm,
            last: i == items.length - 1,
          ),
        ));
      case Notice(:final text):
        rows.add((id: i, anchor: false, child: _Notice(text)));
    }
  }
  flush();
  flushAsks();
  // Each answer's rows tell which answer is under the mouse, so its actions
  // show while any part of it is.
  final out = <ChatRow>[];
  int? owner;
  for (final r in rows) {
    if (r.child is _User) {
      owner = r.id as int;
      out.add(r);
    } else {
      out.add((
        id: r.id,
        anchor: r.anchor,
        child: owner == null ? r.child : _AnswerHover(owner, r.child),
      ));
    }
  }
  return [
    for (final row in out)
      (
        id: row.id,
        anchor: row.anchor,
        child: MarkdownCodeAction(open: vm.editCode, child: row.child),
      ),
  ];
}

/// The answer under the mouse, by the message it answers.
final _hoveredAnswer = ValueNotifier<int?>(null);

/// A row of an answer: under the mouse, its answer shows its actions.
class _AnswerHover extends StatelessWidget {
  const _AnswerHover(this.ask, this.child);
  final int ask;
  final Widget child;

  @override
  Widget build(BuildContext context) => MouseRegion(
    onEnter: (_) => _hoveredAnswer.value = ask,
    onExit: (_) {
      if (_hoveredAnswer.value == ask) _hoveredAnswer.value = null;
    },
    child: child,
  );
}

/// Puts [text] on the clipboard and says so.
Future<void> copyWithToast(BuildContext context, ChatViewModel vm, String text) async {
  await vm.copy(text);
  if (context.mounted) showToast(context, title: 'Copied', duration: const Duration(seconds: 2));
}

/// "I'll remember: …", quietly, with Undo.
class _Learned extends StatelessWidget {
  const _Learned(this.item, this.vm);
  final Learned item;
  final ChatViewModel vm;

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    final c = t.colors;
    return Row(
      spacing: 8,
      children: [
        AshlarIcon(AshlarIconsRoundedStroke.bulb, size: 14, color: c.mutedForeground),
        Flexible(
          child: Text(
            "I'll remember: ${item.text}",
            style: t.text.xs.copyWith(color: c.mutedForeground),
          ),
        ),
        Pressable(
          onPressed: () => vm.forgetLesson(item),
          semanticLabel: 'Undo',
          builder: (context, state) => Text(
            'Undo',
            style: t.text.xs.copyWith(
              color: state.hovered ? c.foreground : c.mutedForeground,
              decoration: TextDecoration.underline,
            ),
          ),
        ),
      ],
    );
  }
}
