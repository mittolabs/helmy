import '../../core/key_bindings.dart';
import '../../core/markdown_typing.dart';

import 'dart:async';
import 'dart:io';

import '../../../domain/problem.dart' show clockAt;

import 'package:ashlar_icons/ashlar_icons.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior, kSecondaryMouseButton;
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/ashlar/empty.dart';
import '../../core/ashlar/scroll_area.dart';
import '../../core/windows.dart';

import '../../../data/services/chat_apps.dart';
import '../../../data/services/issues.dart';

import '../../../data/repositories/settings_repository.dart';
import '../../../utils/project_files.dart';
import '../../../utils/starters.dart';
import '../../../data/services/engines/attachments.dart';
import '../../../domain/models/chat_item.dart';
import 'screen/auto_route.dart';
import '../../../domain/models/engine.dart';
import '../../../domain/models/session.dart';
import '../../../domain/models/workspaces.dart';
import '../../../utils/format.dart';
import '../../core/ashlar/message_scroller.dart';
import '../../core/ashlar/pressable.dart';

import 'package:flutter/services.dart';

import '../../core/ashlar/attachment.dart';
import '../../core/ashlar/button.dart';
import '../../core/ashlar/dialog.dart';
import '../../core/ashlar/spinner.dart';
import '../../core/ashlar/switch.dart';
import '../../core/ashlar/markdown.dart';
import '../../core/ashlar/input.dart';
import '../../core/ashlar/toast.dart';
import '../../core/ashlar/dropdown_menu.dart';
import '../../core/ashlar/selection.dart';
import '../../core/ashlar/shimmer.dart';
import '../../core/ashlar/theme.dart';
import '../../core/ashlar/tooltip.dart';
import '../../../utils/result.dart';
import '../view_models/chat_view_model.dart';
import '../../../data/repositories/stash_repository.dart';
import '../../shell/view_models/sidebar_view_model.dart';
import '../../shell/widgets/tour.dart';
import '../../core/helmy_dialog.dart';
import 'background_panel.dart';
import 'changes_panel.dart';
import 'media.dart';
import 'design_panel.dart';
import 'files_panel.dart';
import 'file_editor.dart';
import 'window_picker.dart';
import '../../../data/services/window_snapshots.dart';
import 'side_chat_panel.dart';
import 'preview_panel.dart';
import 'project_menu.dart';
import 'ship_panel.dart';
import 'device_panel.dart';
import 'terminal_panel.dart';
import 'chat_items.dart';
import 'composer.dart';
import 'saved_toast.dart';
import 'usage_chip.dart';
import 'webhook_dialog.dart';
import '../../core/window_layout.dart';
import '../../../utils/platform.dart';
import 'file_popup.dart';
import '../../../data/services/vault.dart';
import '../../../data/services/vault_tools.dart';
import '../../../data/services/notify_service.dart' show dictation, spoken;
import '../../../domain/model_names.dart';
import '../../core/connection_logo.dart';
import '../../../utils/paths.dart';

part 'screen/composer_area.dart';
part 'screen/wait_offer.dart';
part 'screen/empty.dart';
part 'screen/find.dart';
part 'screen/header.dart';
part 'screen/side_panels.dart';
part 'screen/vault_card.dart';
part 'screen/tray.dart';
part 'screen/voice.dart';

class ChatScreen extends StatefulWidget {
  const new({super.key, required this.viewModel, this.bar});
  final ChatViewModel viewModel;

  /// Shown inside another screen's panel (a side chat): this bar in place of
  /// the header, and no panel of its own.
  final Widget? bar;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

/// A suggestion under the cursor: what it shows, and the text it puts in place
/// of what was typed.
typedef _Suggestion = ({String label, String detail, String insert});

class _ChatScreenState extends State<ChatScreen> {
  late final _composer = FocusNode(onKeyEvent: _onKey);
  final _text = MarkdownTypingController();
  List<_Suggestion> _suggestions = const [];

  /// The suggestion Enter and Tab take: the first, or one walked to with the arrows.
  int _picked = 0;

  // Find in this session (⌘F).
  bool _finding = false;

  /// A snapshot was just taken: the flash shows.
  bool _flash = false;
  final _find = TextEditingController();
  final _findFocus = FocusNode();
  final _scroller = MessageScrollerController();

  /// The words chosen in the conversation, for a comment on them.
  String _chosen = '';

  /// A right-click is down: on macOS it picks the word under it, which
  /// would put a longer choice it landed in out of reach.
  bool _rightDown = false;

  void _choose(String words) {
    // A word picked by a right-click inside what was chosen keeps the choice.
    if (_rightDown && _chosen.contains(words.trim()) && words.trim().isNotEmpty) return;
    _chosen = words;
  }

  int _hit = 0;

  /// The rows whose text has what is searched for, in order.
  List<int> get _matches {
    final q = _find.text.trim().toLowerCase();
    if (!_finding || q.isEmpty) return const [];
    return [
      for (final (i, item) in vm.items.indexed)
        if (switch (item) {
          UserMessage(:final text) || AssistantText(:final text) => text.toLowerCase().contains(q),
          _ => false,
        })
          i,
    ];
  }

  void _openFind() {
    setState(() => _finding = true);
    _find.selection = TextSelection(baseOffset: 0, extentOffset: _find.text.length);
    _findFocus.requestFocus();
  }

  void _closeFind() {
    setState(() => _finding = false);
    _composer.requestFocus();
  }

  /// Whether the row [id] is the match being shown.
  bool _isHit(Object id) {
    final m = _matches;
    return m.isNotEmpty && m[_hit % m.length] == id;
  }

  /// Moves to the next match ([step] 1) or the one before (-1).
  void _go(int step) {
    final m = _matches;
    if (m.isEmpty) return;
    setState(() => _hit = (_hit + step) % m.length);
    _scroller.scrollToMessage(m[_hit]);
  }

  /// Where the up arrow is in what you sent before; null when not browsing.
  int? _back;

  ChatViewModel get vm => widget.viewModel;

  @override
  void initState() {
    super.initState();
    vm.focusRequests.addListener(_focus);
    vm.draftInserts.addListener(_insert);
    snapshotRequests.addListener(_snapshot);
    // One asked for before this screen was open (both Shift keys from
    // another app, with no conversation showing).
    WidgetsBinding.instance.addPostFrameCallback((_) => _snapshot());
    // What was being written here when the thread was last left.
    _text.text = vm.draft;
    _text.addListener(_suggest);
    _text.addListener(_keepDraft);
  }

  String _kept = '';

  void _keepDraft() {
    if (_text.text == _kept) return;
    _kept = _text.text;
    vm.keepDraft(_text.text);
  }

  @override
  void didUpdateWidget(ChatScreen old) {
    super.didUpdateWidget(old);
    if (old.viewModel == widget.viewModel) return;
    // Another thread in the same place: this one's words stay with it.
    old.viewModel.keepDraft(_text.text);
    unawaited(old.viewModel.saveDraft());
    _kept = vm.draft;
    _text.text = vm.draft;
  }

  /// "/" at the start offers commands; "@word" at the cursor offers files.
  Future<void> _suggest() async {
    final text = _text.text;
    final caret = _text.selection.baseOffset < 0 ? text.length : _text.selection.baseOffset;
    final before = text.substring(0, caret.clamp(0, text.length));
    final command = RegExp(r'^/([\w:.-]*)$').firstMatch(before);
    final mention = RegExp(r'(?:^|\s)@([^\s@]*)$').firstMatch(before);
    final issue = RegExp(r'(?:^|\s)#(\w*)$').firstMatch(before);
    List<_Suggestion> next = const [];
    if (command != null) {
      final typed = command.group(1)!;
      final all = await vm.commands();
      next = [
        for (final c in all.where((c) => c.name.startsWith(typed)))
          (label: '/${c.name}', detail: c.description, insert: '/${c.name} '),
      ];
    } else if (mention != null) {
      final typed = mention.group(1)!;
      final picked = fuzzyPick(await vm.files(fresh: typed.isEmpty), typed);
      next = [for (final p in picked) (label: p, detail: '', insert: '@$p ')];
    } else if (issue != null) {
      // "#" offers the repository's open issues, from GitHub.
      final typed = issue.group(1)!;
      next = [
        for (final i in issuesFor(typed, await vm.issues()))
          (label: '#${i.number}', detail: i.title, insert: '#${i.number} '),
      ];
    }
    if (!mounted || _text.text != text) return;
    setState(() {
      _suggestions = next;
      _picked = 0;
    });
  }

  void _sendStarter(String prompt) {
    _text.clear();
    vm.send.execute(prompt);
  }

  /// Puts [s] in place of the word being typed.
  void _take(_Suggestion s) {
    final text = _text.text;
    final caret = _text.selection.baseOffset < 0 ? text.length : _text.selection.baseOffset;
    final before = text.substring(0, caret);
    final start = s.insert.startsWith('/')
        ? 0
        : before.lastIndexOf(s.insert.startsWith('#') ? '#' : '@');
    final after = text.substring(caret);
    _text.value = TextEditingValue(
      text: '${text.substring(0, start)}${s.insert}$after',
      selection: TextSelection.collapsed(offset: start + s.insert.length),
    );
    setState(() => _suggestions = const []);
    _composer.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return .ignored;
    final key = e.logicalKey;
    if (key == LogicalKeyboardKey.enter && _suggestions.isNotEmpty) {
      _take(_suggestions[_picked.clamp(0, _suggestions.length - 1)]);
      return .handled;
    }
    // ⇧⌘Enter while the agent works: send now, redirecting it.
    if (key == LogicalKeyboardKey.enter &&
        vm.busy &&
        Desktop.current.commandHeld &&
        HardwareKeyboard.instance.isShiftPressed) {
      final text = _text.text;
      if (text.trim().isEmpty && !vm.hasExtras) return .handled;
      _text.clear();
      _back = null;
      setState(() => _suggestions = const []);
      // The other of what Enter does while it works.
      if (context.read<SettingsRepository>().settings.steerByDefault) {
        vm.send.execute(text);
      } else {
        vm.sendNow(text);
      }
      return .handled;
    }
    final withMeta = !context.read<SettingsRepository>().settings.sendWithEnter;
    // Sent in the background (⌘Enter; ⌥⌘Enter where ⌘Enter sends): this chat
    // works on it while a new one opens, to send the next.
    if (key == LogicalKeyboardKey.enter &&
        e is KeyDownEvent &&
        widget.bar == null &&
        Desktop.current.commandHeld &&
        !HardwareKeyboard.instance.isShiftPressed &&
        (!withMeta || HardwareKeyboard.instance.isAltPressed)) {
      if (_text.text.trim().isEmpty && !vm.hasExtras) return .handled;
      unawaited(_sendInBackground());
      return .handled;
    }
    if (Composer.handleEnter(e, () => _submit(_text.text), withMeta: withMeta) == .handled) {
      return .handled;
    }
    final meta = Desktop.current.commandHeld;
    // Shift+Tab steps through who approves, as in Claude Code.
    if (key == LogicalKeyboardKey.tab &&
        e is KeyDownEvent &&
        HardwareKeyboard.instance.isShiftPressed &&
        widget.bar == null) {
      unawaited(vm.setApprovals(vm.approvals.next));
      return .handled;
    }
    if (key == LogicalKeyboardKey.tab && _suggestions.isNotEmpty) {
      _take(_suggestions[_picked.clamp(0, _suggestions.length - 1)]);
      return .handled;
    }
    // Up and down walk the suggestions while they show.
    if ((key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.arrowUp) &&
        _suggestions.isNotEmpty) {
      final step = key == LogicalKeyboardKey.arrowDown ? 1 : -1;
      setState(() => _picked = (_picked + step) % _suggestions.length);
      return .handled;
    }
    if (key == LogicalKeyboardKey.escape && _suggestions.isNotEmpty) {
      setState(() => _suggestions = const []);
      return .handled;
    }
    // Esc stops the agent while it works, as in Claude Code.
    if (key == LogicalKeyboardKey.escape && e is KeyDownEvent && widget.bar == null && vm.busy) {
      vm.interrupt();
      return .handled;
    }
    // Up and down walk what you sent before, from an empty box or while walking.
    final history = vm.history;
    if (key == LogicalKeyboardKey.arrowUp &&
        (_text.text.isEmpty || _back != null) &&
        history.isNotEmpty) {
      _back = ((_back ?? history.length) - 1).clamp(0, history.length - 1);
      _put(history[_back!]);
      return .handled;
    }
    if (key == LogicalKeyboardKey.arrowDown && _back != null) {
      _back = _back! + 1;
      if (_back! >= history.length) {
        _back = null;
        _put('');
      } else {
        _put(history[_back!]);
      }
      return .handled;
    }
    // ⌘V: a picture becomes an attachment; anything else pastes as text.
    if (meta && key == LogicalKeyboardKey.keyV) {
      _paste();
      return .handled;
    }
    // ⌘S: what is written goes aside; in an empty box, the latest comes back.
    if (meta && key == LogicalKeyboardKey.keyS && widget.bar == null) {
      unawaited(_stashOrTake());
      return .handled;
    }
    return .ignored;
  }

  void _put(String text) => _text.value = TextEditingValue(
    text: text,
    selection: TextSelection.collapsed(offset: text.length),
  );

  Future<void> _paste() async {
    if (await vm.pasteImage()) return;
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final paste = data?.text;
    if (paste == null || paste.isEmpty) return;
    final v = _text.value;
    final start = v.selection.start < 0 ? v.text.length : v.selection.start;
    final end = v.selection.end < 0 ? v.text.length : v.selection.end;
    _text.value = TextEditingValue(
      text: v.text.replaceRange(start, end, paste),
      selection: TextSelection.collapsed(offset: start + paste.length),
    );
  }

  /// [child] as the part the first-run tour points at, in the chat itself
  /// (not one on the side).
  Widget _tourMark(TourStop stop, Widget child) =>
      widget.bar == null ? TourTarget(stop: stop, child: child) : child;

  void _submit(String text) {
    if (text.trim().isEmpty && !vm.hasExtras) return;
    // "/side" or "/btw", and a question: asked in a side chat, not here.
    final side = RegExp(r'^/(?:side|btw)\b\s*([\s\S]*)$').firstMatch(text.trim());
    if (side != null && widget.bar == null) {
      _text.clear();
      setState(() => _suggestions = const []);
      final ask = side.group(1)!.trim();
      unawaited(vm.sideChat(ask: ask.isEmpty ? null : ask));
      return;
    }
    // A secret pasted in: offered to the vault, its name sent in its place.
    final secrets = SecretSpotter.find(text);
    if (secrets.isNotEmpty && _hasVault) {
      unawaited(_offerVault(text, secrets));
      return;
    }
    _deliver(text);
  }

  bool get _hasVault {
    try {
      context.read<Vault>();
      return true;
    } on ProviderNotFoundException {
      return false;
    }
  }

  Future<void> _offerVault(String text, List<SpottedSecret> secrets) async {
    final session = vm.session;
    if (session == null) return;
    final kept = await showAshlarDialog<String>(
      context: context,
      builder: (_) => _KeepSecrets(
        text: text,
        secrets: secrets,
        project: session.repo ?? session.cwd,
        vault: context.read<Vault>(),
      ),
    );
    // Cancelled: the words stay in the box, unsent.
    if (kept == null || !mounted) return;
    _deliver(kept);
  }

  /// What the message box says while the chat works or waits; null otherwise.
  String? _working(ChatViewModel vm) => vm.heldUntil != null
      ? 'Waiting for room. What you send waits its turn.'
      : vm.busy
      ? context.watch<SettingsRepository>().settings.steerByDefault
            ? 'Working. What you send goes in now, redirecting it; '
                  '${Desktop.current.keys('⇧⌘Enter')} has it wait its turn instead.'
            : 'Working. What you send waits its turn; '
                  '${Desktop.current.keys('⇧⌘Enter')} sends it now instead.'
      : null;

  // Dictation: words heard go into the box after what was typed.
  bool _dictating = false;
  String? _dictationTrouble;
  String _beforeDictation = '';
  StreamSubscription<({String text, bool last})>? _dictated;

  Future<void> _dictate(bool on) async {
    if (!on) {
      await _dictated?.cancel();
      _dictated = null;
      await vm.dictate(on: false);
      if (mounted) setState(() => _dictating = false);
      return;
    }
    final before = _text.text.trimRight();
    _beforeDictation = before.isEmpty ? '' : '$before ';
    _dictated ??= dictation.stream.listen((w) {
      if (!mounted || !_dictating) return;
      _text.value = TextEditingValue(
        text: '$_beforeDictation${w.text}',
        selection: TextSelection.collapsed(
          offset: (_beforeDictation.length + w.text.length).toInt(),
        ),
      );
      if (w.last) unawaited(_dictate(false));
    });
    setState(() {
      _dictating = true;
      _dictationTrouble = null;
    });
    final why = await vm.dictate(on: true);
    if (why != null && mounted) {
      await _dictated?.cancel();
      _dictated = null;
      setState(() {
        _dictating = false;
        _dictationTrouble = why;
      });
    }
  }

  /// What the vault asks in this chat; nothing where there is no vault.
  static List<VaultRequest> _vaultAsks(BuildContext context, String session) {
    try {
      return context.watch<VaultRequests>().of(session);
    } on ProviderNotFoundException {
      return const [];
    }
  }

  void _deliver(String text) {
    _text.clear();
    _back = null;
    setState(() => _suggestions = const []);
    // Set to redirect: sent now while it works, rather than waiting its turn.
    if (vm.busy && context.read<SettingsRepository>().settings.steerByDefault) {
      vm.sendNow(text);
      return;
    }
    vm.send.execute(text);
  }

  StashRepository? get _stash {
    try {
      return context.read<StashRepository>();
    } on ProviderNotFoundException {
      return null;
    }
  }

  /// Puts what is written aside (words, files, pictures), or, with nothing
  /// written, brings back the latest put aside.
  Future<void> _stashOrTake() async {
    final stash = _stash;
    if (stash == null) return;
    if (_text.text.trim().isEmpty && vm.attachments.isEmpty) {
      final s = await stash.takeLatest();
      if (s == null || !mounted) return;
      _put(s.text);
      vm.attach(s.attachments);
      return;
    }
    await stash.stash(_text.text, [
      ...vm.attachments,
    ], from: vm.chatTitle ?? vm.session?.title ?? '');
    _text.clear();
    vm.attachments.clear();
    vm.keepDraft('');
    if (!mounted) return;
    setState(() {});
    showToast(
      context,
      title: 'Draft saved',
      description: '${Desktop.current.keys('⌘S')} in an empty box, in any chat, brings it back.',
    );
  }

  /// Sends what is written, then opens a new chat in the same folder: this
  /// one goes on working where it is.
  Future<void> _sendInBackground() async {
    final title = vm.chatTitle ?? vm.session?.title ?? 'this chat';
    final cwd = vm.session?.cwd;
    final router = GoRouter.of(context);
    _submit(_text.text);
    final SidebarViewModel list;
    try {
      list = context.read<SidebarViewModel>();
    } on ProviderNotFoundException {
      return;
    }
    if (cwd == null) return;
    final made = await list.createIn(cwd);
    if (!mounted) return;
    if (made case Ok(:final value)) {
      showToast(context, title: 'Sent to "$title". It goes on working there.');
      router.go('/s/${value.id}');
    }
  }

  void _focus() => _composer.requestFocus();

  /// A window asked to go into this message (the conversation on screen,
  /// not a side chat's).
  Future<void> _snapshot() async {
    final asked = snapshotRequests.value;
    if (asked == null || widget.bar != null || !mounted) return;
    snapshotRequests.value = null;
    final snaps = context.read<WindowSnapshots>();
    final result = await vm.snapshotWindow(asked.window);
    if (asked.fromKeys) await snaps.activate();
    if (!mounted) return;
    if (result == .taken) {
      // Taken: heard and seen, as set.
      final s = context.read<SettingsRepository>().settings;
      if (s.snapshotSound.isNotEmpty) unawaited(snaps.sound(s.snapshotSound));
      if (s.snapshotFlash) setState(() => _flash = true);
      return;
    }
    showToast(
      context,
      title: result == .notAllowed
          ? "macOS isn't letting Helmy see that window"
          : "That window couldn't be snapshotted",
      description: result == .notAllowed
          ? 'Allow Helmy under Screen Recording in Privacy & Security, then try again.'
          : 'It may have closed. Try again with it in front.',
      type: .error,
      duration: const Duration(seconds: 8),
      action: result == .notAllowed
          ? Button(
              size: .sm,
              onPressed: () => vm.open(screenRecordingPane),
              child: const Text('Open Screen Recording'),
            )
          : null,
    );
  }

  /// Text asked to go into the message (a file mentioned from the Files
  /// tab): at the cursor, a space before it if it would join a word.
  void _insert() {
    final add = vm.draftInserts.value;
    if (add == null) return;
    vm.draftInserts.value = null;
    final text = _text.text;
    final at = _text.selection.isValid ? _text.selection.start : text.length;
    final gap = at > 0 && !RegExp(r'\s').hasMatch(text[at - 1]) ? ' ' : '';
    final next =
        '${text.substring(0, at)}$gap$add${text.substring(_text.selection.isValid ? _text.selection.end : at)}';
    _text.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: at + gap.length + add.length),
    );
    _composer.requestFocus();
  }

  @override
  void dispose() {
    // Dictation ends with the chat it was for.
    if (_dictating) unawaited(vm.dictate(on: false));
    unawaited(_dictated?.cancel());
    // Left: what was being written stays with the thread.
    vm.keepDraft(_text.text);
    unawaited(vm.saveDraft());
    vm.focusRequests.removeListener(_focus);
    vm.draftInserts.removeListener(_insert);
    snapshotRequests.removeListener(_snapshot);
    _composer.dispose();
    _text.dispose();
    _find.dispose();
    _findFocus.dispose();
    _scroller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AshlarTheme.of(context);
    _text
      ..enabled = context.watch<SettingsRepository>().settings.formatAsYouType
      ..marks = t.colors.mutedForeground.withValues(alpha: .7)
      ..codeBackground = t.colors.muted;
    // How wide the conversation reads, from settings.
    final column = context.watch<SettingsRepository>().settings.width.pixels;
    Widget inColumn(Widget child) => Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: column),
        child: child,
      ),
    );
    final screen = CallbackShortcuts(
      bindings: {
        bindingOf(.find, context.watch<SettingsRepository>().settings.keys).activator: _openFind,
        // The project's action again (the last run, else its first).
        Desktop.current.shortcut(LogicalKeyboardKey.keyR): () {
          if (actionToRun(vm) case final a?) vm.run(a);
        },
        Desktop.current.shortcut(LogicalKeyboardKey.keyO, shift: true): () => vm.openIn(),
        // The terminal under the conversation, as in an editor.
        Desktop.current.shortcut(LogicalKeyboardKey.keyJ): vm.toggleTerminal,
        // ⌘⌥1 to ⌘⌥9: the actions in the project menu's order.
        for (final (i, key) in actionKeys.indexed)
          SingleActivator(
            key,
            meta: Desktop.current.commandIsMeta,
            control: !Desktop.current.commandIsMeta,
            alt: true,
          ): () {
            if (i < vm.actions.length) vm.run(vm.actions[i]);
          },
      },
      child: ColoredBox(
        color: t.colors.background,
        child: ListenableBuilder(
          listenable: vm,
          builder: (context, _) {
            final session = vm.session;
            if (session == null) {
              return const Center(child: Text('This chat no longer exists.'));
            }
            final rows = buildRows(
              vm,
              stepsOpen: context.read<SettingsRepository>().settings.stepsOpen,
            );
            return DropTarget(
              onDragDone: (detail) => vm.attach(detail.files.map((f) => f.path)),
              child: _SidePanels(
                vm: vm,
                chat: Column(
                  children: [
                    if (widget.bar case final bar?)
                      bar
                    else
                      TitleBar(
                        // Redrawn into or out of full screen, where its start moves.
                        child: ListenableBuilder(
                          listenable: windowFullScreen,
                          builder: (context, _) => _Header(vm: vm, session: session),
                        ),
                      ),
                    if (_finding)
                      _FindBar(
                        controller: _find,
                        focus: _findFocus,
                        count: _matches.length,
                        at: _hit,
                        onChanged: () {
                          setState(() => _hit = 0);
                          final m = _matches;
                          if (m.isNotEmpty) _scroller.scrollToMessage(m.first);
                        },
                        onNext: () => _go(1),
                        onPrevious: () => _go(-1),
                        onClose: _closeFind,
                      ),
                    if (vm.items.isEmpty && !vm.busy && !_finding)
                      Expanded(
                        child: _Hello(offline: vm.onlyThisMac, vm: vm),
                      )
                    else
                      Expanded(
                        // As AshlarPageRoute does; go_router pages do not get it by themselves.
                        // What answers show (`![words](where)`): pictures,
                        // players, documents, pages.
                        child: MarkdownMedia(
                          show: (where, words) => Media(
                            where: where,
                            words: words,
                            cwd: session.cwd,
                            actions: vm,
                            apps: isChatApp(where) ? context.read<ChatApps>() : null,
                            session: session.id,
                          ),
                          child: _FadeUnderHeader(
                            child: Listener(
                              onPointerDown: (e) =>
                                  _rightDown = e.buttons & kSecondaryMouseButton != 0,
                              onPointerUp: (_) => _rightDown = false,
                              child: SelectableRegion(
                                selectionControls: AshlarSelectionControls(t.colors.foreground),
                                onSelectionChanged: (chosen) => _choose(chosen?.plainText ?? ''),
                                contextMenuBuilder: (context, state) => AshlarSelectionMenu(
                                  anchors: state.contextMenuAnchors,
                                  items: [
                                    ...state.contextMenuButtonItems,
                                    // A comment on the words chosen, to go with the next message.
                                    if (_chosen.trim().isNotEmpty)
                                      ContextMenuButtonItem(
                                        label: 'Comment',
                                        onPressed: () {
                                          vm.comment(_chosen);
                                          state.hideToolbar();
                                          state.clearSelection();
                                        },
                                      ),
                                    // A side chat about the words chosen: quoted
                                    // there, for the person to ask about.
                                    if (_chosen.trim().isNotEmpty && widget.bar == null)
                                      ContextMenuButtonItem(
                                        label: 'Ask in a side chat',
                                        onPressed: () {
                                          final quote = _chosen;
                                          state.hideToolbar();
                                          state.clearSelection();
                                          unawaited(vm.sideChat(quote: quote));
                                        },
                                      ),
                                  ],
                                ),
                                child: MessageScroller(
                                  controller: _scroller,
                                  busy: vm.busy,
                                  gap: 14,
                                  padding: .fromLTRB(
                                    sideMargin(context),
                                    8,
                                    sideMargin(context),
                                    32,
                                  ),
                                  semanticLabel: 'Chat',
                                  items: [
                                    for (final r in rows)
                                      MessageScrollerItem(
                                        id: r.id,
                                        anchor: r.anchor,
                                        child: inColumn(
                                          Container(
                                            decoration: _isHit(r.id)
                                                ? BoxDecoration(
                                                    color: t.colors.foreground.withValues(
                                                      alpha: .06,
                                                    ),
                                                    borderRadius: .circular(t.radiusLg),
                                                  )
                                                : null,
                                            child: Align(
                                              alignment: AlignmentDirectional.centerStart,
                                              child: r.child,
                                            ),
                                          ),
                                        ),
                                      ),
                                    if (vm.busy)
                                      MessageScrollerItem(
                                        id: 'working',
                                        child: inColumn(_Working(vm: vm)),
                                      ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (vm.queue.isNotEmpty) inColumn(_Queue(vm: vm)),
                    // Secrets still in the project's .env files: offered to the vault.
                    if (widget.bar == null)
                      inColumn(
                        _EnvOffer(
                          key: ValueKey(session.repo ?? session.cwd),
                          project: session.repo ?? session.cwd,
                        ),
                      ),
                    // What the vault asks of the person: a secret, or a go-ahead.
                    if (widget.bar == null)
                      for (final r in _vaultAsks(context, vm.sessionId))
                        inColumn(
                          _VaultCard(
                            key: ObjectKey(r),
                            request: r,
                            project: session.repo ?? session.cwd,
                          ),
                        ),
                    // What the last answer leaves it waiting on, outside it: offered
                    // to set aside until then.
                    if (widget.bar == null)
                      if (vm.waitOffer case final on?) inColumn(_WaitOffer(vm: vm, on: on)),
                    // A draft put aside, offered back while the box is empty.
                    if (widget.bar == null)
                      ValueListenableBuilder(
                        valueListenable: _text,
                        builder: (context, value, _) => value.text.isEmpty
                            ? inColumn(_StashChip(onTake: () => unawaited(_stashOrTake())))
                            : const SizedBox.shrink(),
                      ),
                    if (_suggestions.isNotEmpty)
                      inColumn(_SuggestionList(items: _suggestions, picked: _picked, onPick: _take))
                    else if (vm.items.isEmpty && !vm.busy)
                      inColumn(_Starters(vm: vm, text: _text, onSend: _sendStarter)),
                    Padding(
                      padding: .fromLTRB(sideMargin(context), 0, sideMargin(context), 20),
                      child: inColumn(
                        _tourMark(
                          TourStop.message,
                          Composer(
                            controller: _text,
                            focusNode: _composer,
                            font: context.watch<SettingsRepository>().settings.promptFont,
                            onSubmit: _submit,
                            placeholder: vm.pendingNeeds.contains(Capability.imageGeneration)
                                ? 'Describe the change to this image'
                                : widget.bar != null
                                ? 'Ask on the side'
                                : 'Ask Helmy anything…',
                            listening: _dictating,
                            status: _dictating
                                ? 'Listening. Pause when you are done, or press stop.'
                                : _dictationTrouble ?? _working(vm),
                            attachments: [
                              for (final path in vm.attachments) _Attached(path: path, vm: vm),
                              for (var i = 0; i < vm.comments.length; i++)
                                _Comment(
                                  key: ValueKey(vm.comments[i].id),
                                  i: i,
                                  vm: vm,
                                  latest: i == vm.comments.length - 1,
                                ),
                            ],
                            actions: [
                              DropdownMenu(
                                side: .top,
                                items: [
                                  MenuItem(
                                    leading: const AshlarIcon(
                                      AshlarIconsRoundedStroke.paperclip,
                                      size: 16,
                                    ),
                                    onPressed: () async {
                                      final files = await openFiles(confirmButtonText: 'Attach');
                                      vm.attach(files.map((f) => f.path));
                                    },
                                    child: const Text('Attach files...'),
                                  ),
                                  if (Platform.isMacOS)
                                    MenuItem(
                                      leading: const AshlarIcon(
                                        AshlarIconsRoundedStroke.appWindow,
                                        size: 16,
                                      ),
                                      onPressed: () => pickWindow(context, vm),
                                      child: const Text('Screenshot a window...'),
                                    ),
                                ],
                                builder: (context, menu) => _tourMark(
                                  TourStop.attach,
                                  ComposerButton(
                                    icon: AshlarIconsRoundedStroke.plus,
                                    label: 'Attach files or a window (or paste a picture)',
                                    onPressed: menu.open,
                                  ),
                                ),
                              ),
                            ],
                            // The project, files and tools, under the box; talk instead of typing.
                            tray: widget.bar == null
                                ? _Tray(
                                    vm: vm,
                                    session: session,
                                    onWaiting: () {
                                      if (vm.firstWaitingRow case final row?) {
                                        _scroller.scrollToMessage(row);
                                      }
                                    },
                                  )
                                : null,
                            onVoice: widget.bar == null && Platform.isMacOS
                                ? () => unawaited(
                                    showAshlarDialog<void>(
                                      context: context,
                                      builder: (_) => _VoiceSession(vm: vm),
                                    ),
                                  )
                                : null,
                            trailing: [
                              if (Platform.isMacOS)
                                ComposerButton(
                                  icon: _dictating
                                      ? AshlarIconsRoundedStroke.playerStop
                                      : AshlarIconsRoundedStroke.microphone,
                                  label: _dictating ? 'Stop dictating' : 'Dictate',
                                  live: _dictating,
                                  onPressed: () => unawaited(_dictate(!_dictating)),
                                ),
                              if (vm.busy)
                                ComposerButton(
                                  icon: AshlarIconsRoundedStroke.square,
                                  label: 'Stop',
                                  onPressed: vm.interrupt,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
    // A snapshot taken: a white flash over the conversation, gone at once.
    return Stack(
      children: [
        screen,
        IgnorePointer(
          child: AnimatedOpacity(
            opacity: _flash ? .5 : 0,
            duration: Duration(milliseconds: _flash ? 40 : 260),
            onEnd: () {
              if (_flash && mounted) setState(() => _flash = false);
            },
            child: const ColoredBox(color: Color(0xFFFFFFFF), child: SizedBox.expand()),
          ),
        ),
      ],
    );
  }
}
