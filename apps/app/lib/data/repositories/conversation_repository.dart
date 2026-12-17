import 'package:flutter/foundation.dart';

import '../../domain/models/chat_item.dart';
import '../../domain/activity_words.dart';
import '../../domain/models/engine.dart';
import '../../domain/models/session.dart';
import '../../domain/models/workspaces.dart';
import '../../domain/problem.dart';
import '../../utils/result.dart';
import '../services/engines/agent_engine.dart';

/// What one session's conversation looks like right now.
/// A message written while the agent was busy, sent when it is free.
/// [from]: what sent it, when not the person (UserMessage.from).
typedef Queued = ({String text, List<String> attachments, Set<Capability> needs, String? from});

class Conversation {
  final List<ChatItem> items = [];
  bool loaded = false;
  bool busy = false;
  bool thinking = false;

  /// How full the context of the engine that answered last is.
  ContextUse? context;

  /// The tokens of the turn working now, as its connection reports them;
  /// null until it has.
  TurnTokens? tokens;

  /// Messages waiting for the turn to end, oldest first.
  final List<Queued> queue = [];

  /// Every connection was at its usage limit: the message waits, and goes by
  /// itself at this time. Null when nothing is held.
  DateTime? heldUntil;

  /// The last turn ended because you stopped it: nothing to tell you of.
  bool stoppedByYou = false;

  int get pendingPrompts => items.whereType<PermissionPrompt>().where((p) => p.needsAnswer).length;
}

/// Live conversations. Each message goes to whichever engine the router picks,
/// in a background process per session and engine; the caller never learns
/// which. Notifies on every change.
abstract class ConversationRepository extends ChangeNotifier {
  /// The workspace [session] is in; null when the person has none (workspaces.dart).
  Future<Workspace?> workspaceFor(Session session) async => null;

  Future<ActivitySummary?> describeActivities(
    String sessionId,
    List<ToolCall> calls, {
    String context = '',
  }) async => null;
  Conversation of(String sessionId);

  /// Whether any chat is working now.
  bool get anyBusy => false;

  /// Says [text] in [sessionId]'s conversation, as Helmy: a line for the
  /// person, never sent to a connection. Kept with the conversation when it
  /// is next saved.
  void note(String sessionId, String text) {
    of(sessionId).items.add(Notice(text));
    notifyListeners();
  }

  Future<void> load(String sessionId);

  /// What was said in a session, as plain text to search, without loading it
  /// onto the screen.
  Future<String> searchText(String sessionId);

  /// Copies [from]'s conversation up to item [upTo] (included) into [to],
  /// then a note of where it came from: a fork. Its connections hear what
  /// was said with the first message sent there.
  Future<void> copy(String from, String to, {required int upTo, required String note});

  /// Makes [items] session [to]'s conversation, as brought in from a
  /// connection's own history, then [note] of where it came from.
  Future<void> adopt(String to, List<ChatItem> items, {required String note});

  /// [needs] adds what the caller knows the message needs to what its words
  /// say: "make the collar red" from an image's Refine button needs a picture
  /// made, though it never says so.
  Future<Result<void>> send(
    Session session,
    String text, {
    List<String> attachments = const [],
    Set<Capability> needs = const {},
    String? from,
  });

  /// Goes back to the user's message at [index] and sends [text] in its
  /// place. What came after is kept as a version of its own (see [Branches]);
  /// every engine starts a new thread from what came before. Files changed on
  /// disk stay.
  Future<Result<void>> rewind(Session session, int index, String text);

  /// Shows version [to] of the conversation from the edited message at
  /// [index] on. Files on disk are not touched.
  Future<Result<void>> showBranch(Session session, int index, int to);

  /// [call]'s command in plain words, asked of an agent outside the
  /// conversation, and kept on the step.
  Future<Result<String>> explain(String sessionId, ToolCall call);

  /// Stops work an agent left running in the background.
  void stopTask(String sessionId, String taskId);

  void interrupt(String sessionId);

  /// Whether only the model on this Mac could answer the last message (no
  /// connection online was on and reachable), or null before any was sent.
  bool? get onlyThisMac => null;

  /// Every engine's slash commands for [session], each once, by name.
  Future<List<SlashCommand>> commands(Session session);

  /// The connections a chat can be held to (Developer mode), each with the
  /// models it offers; one that offers no choice is still listed.
  Future<List<({String id, String name, List<ModelChoice> models})>> connectionModels() async =>
      const [];

  /// A connection's name, as Settings shows it; null when it is not set up.
  String? connectionName(String engineId) => null;

  /// Takes back a message that was waiting its turn.
  void unqueue(String sessionId, int index);

  /// Sends the waiting message at [index] now: it goes first in line and the
  /// turn under way stops, so the agent takes it up at once, redirected.
  void steer(String sessionId, int index);

  /// Asks the session's engine to shrink the conversation into a summary.
  Future<Result<void>> compact(Session session);

  void answerPermission(String sessionId, PermissionPrompt prompt, PermissionAnswer answer);

  void answerQuestion(String sessionId, PermissionPrompt prompt);

  /// Tells the agent to carry on without what it is waiting for the person
  /// on, which waits for them instead: for when they have gone away.
  void carryOn(String sessionId) {}

  /// Starts the next part of long work from the note its last part ended
  /// with, which the chat offered (decision 0017: offered, not sent).
  Future<void> startNextPart(String sessionId) async {}

  /// Offers, in the chat, to carry on work Helmy closed in the middle of.
  Future<void> offerCarryOn(String sessionId) async {}

  /// Carries on work Helmy closed in the middle of, as the person asked.
  Future<void> carryOnAfterRestart(String sessionId) async {}

  /// Whether a new chat in [repo] works in a worktree of its own, as the
  /// project is set.
  bool ownCopiesIn(String repo) => false;

  /// Starts a fresh session in the chat: the conversation stays on screen,
  /// and no connection is handed it again.
  Future<void> clear(String sessionId) async {}

  /// The person paused while writing [text] in [sessionId]: routing may read
  /// it now, so sending it does not wait on that. Sends nothing.
  void prepare(String sessionId, String text) {}

  /// Applies a new permission level to whatever runs this session.
  Future<void> setLevel(String sessionId, PermissionLevel level);

  /// Ends every process of the session; the next message resumes in new ones.
  Future<void> stop(String sessionId);

  /// The way forward from the usage limit [sessionId] stopped at, as things
  /// stand now; null where it cannot be told.
  Future<LimitWay?> limitWay(String sessionId) async => null;

  /// Sends the message at [index] again, now, to where there is room: the
  /// connection that stopped at its limit is set aside, and a held chat
  /// carries on elsewhere (the model on this Mac included).
  Future<Result<void>> continueElsewhere(Session session, int index, String text) =>
      rewind(session, index, text);

  /// Sends the message at [index] again by itself at [until], when the limit
  /// that stopped it has reset. It waits in the thread, as a message held for
  /// room does, and stopping lets it go.
  Future<Result<void>> retryAt(Session session, int index, String text, DateTime until) async =>
      .error(Exception('Not here'));

  Future<void> forget(String sessionId);

  /// Takes back a lesson Helmy learned in [sessionId]'s chat.
  Future<void> forgetLesson(String sessionId, Learned item) async {}
}
