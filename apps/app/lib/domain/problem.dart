import '../utils/format.dart';

/// The one action that fixes a problem, where it happened.
enum Fix {
  /// Sign the connection that failed in again, through the browser.
  signIn,

  /// Send the message again.
  retry,

  /// Set up a connection: nothing can answer yet.
  setup,

  /// Start the model on this computer.
  startLocal,

  /// Allow speech recognition for Helmy (the system's own pane).
  allowSpeech,

  /// Allow notifications for Helmy (the system's own pane).
  allowNotifications,

  /// Allow Helmy to press keys on this Mac: locking it, the media keys.
  allowAccessibility,

  /// Allow Helmy to see this Mac's screen: for a phone, or an agent using it.
  allowScreenRecording,

  /// Install what carries taps and typing to iOS simulators (AXe).
  installDeviceInput,

  /// Let Helmy choose the connection again, for a chat held to one that
  /// cannot answer now, and send the message again.
  chooseForMe,

  /// Start the next part of long work, fresh, from its note.
  nextPart,

  /// Shrink a long conversation into a summary.
  compact,

  /// Carry on work Helmy closed in the middle of.
  carryOn,

  /// Nothing to press: it fixes itself, at [Problem.until].
  wait;

  /// As written in a `helmy://fix/<name>` link.
  String get link => switch (this) {
    signIn => 'sign-in',
    retry => 'retry',
    setup => 'setup',
    startLocal => 'start-local',
    allowSpeech => 'allow-speech',
    allowNotifications => 'allow-notifications',
    allowAccessibility => 'allow-accessibility',
    allowScreenRecording => 'allow-screen-recording',
    installDeviceInput => 'install-device-input',
    chooseForMe => 'choose-for-me',
    nextPart => 'next-part',
    compact => 'compact',
    carryOn => 'carry-on',
    wait => 'wait',
  };

  static Fix? fromLink(String url) {
    final m = RegExp(r'^helmy://fix/([a-z-]+)').firstMatch(url);
    return m == null ? null : Fix.values.where((f) => f.link == m[1]).firstOrNull;
  }

  /// What its button says.
  String get label => switch (this) {
    signIn => 'Sign in again',
    retry => 'Try again',
    setup => 'Set up a connection',
    startLocal => 'Start it',
    allowSpeech => 'Allow speech recognition',
    allowNotifications => 'Allow notifications',
    allowAccessibility => 'Allow Accessibility',
    allowScreenRecording => 'Allow Screen Recording',
    installDeviceInput => 'Install it',
    chooseForMe => 'Let Helmy choose',
    nextPart => 'Start the next part',
    compact => 'Compact it',
    carryOn => 'Carry on',
    wait => '',
  };
}

/// Something that went wrong, as Helmy tells it: what happened and why, in
/// its own words, and the one action that fixes it. [details] is the raw
/// account, with the names of the connections taken out.
class Problem {
  const Problem(this.what, this.fix, {this.details, this.engineId, this.until, this.limit = false});

  final String what;
  final Fix fix;
  final String? details;

  /// The connection it happened in, for [Fix.signIn]; never shown.
  final String? engineId;

  /// When it fixes itself (a usage limit resetting), when known.
  final DateTime? until;

  /// A connection reached its usage limit: the card offers a way forward
  /// ([LimitWay]) rather than only waiting.
  final bool limit;
}

/// The way forward from a usage limit, as things stand: whether another
/// connection has room, whether only the model on this Mac does, or when the
/// first frees up. Times are only ones a connection reported, never guessed.
class const LimitWay({
  /// When the connection that stopped frees up, as it reported.
  final DateTime? waitUntil,

  /// Another connection online has room.
  final bool elsewhere = false,

  /// Only the model on this Mac has room.
  final bool onThisMac = false,

  /// In a held chat (Developer mode) only: the connection and model it would
  /// carry on with, by name. Never set in an ordinary chat, where Helmy
  /// chooses and names nothing.
  final String? carryOnWith,

  /// Nothing has room: when the first connection frees up, as reported.
  final DateTime? firstFree,
}) {
  /// Nothing anywhere has room.
  bool get stuck => !elsewhere && !onThisMac;

  /// What to wait for: the one that stopped, or with nothing else left, the
  /// first to free up.
  DateTime? get waitFor => waitUntil ?? (stuck ? firstFree : null);

  /// The line said under the problem, when the buttons alone do not say it.
  String? line(DateTime? now) {
    if (onThisMac) return 'Nothing online has room right now, but the model on this Mac can go on.';
    if (!stuck) return null;
    return firstFree == null
        ? 'Nothing else I can use has room either, and none said when it frees up.'
        : 'Nothing else I can use has room either; the first frees up ${atTime(firstFree!, now)}.';
  }

  /// The button that goes on now, or null when nothing can.
  String? get goLabel => elsewhere
      ? (carryOnWith == null ? 'Continue now' : 'Continue with $carryOnWith')
      : onThisMac
      ? 'Continue on this Mac'
      : null;
}

/// Whether a connection reports exhausted usage, including conversational errors.
bool isUsageLimit(String text) => RegExp(
  r"usage limit|rate.?limit|quota|\b429\b|too many requests|limit reached|hit your .*limit|hit (?:the |a )?.*limit",
  caseSensitive: false,
).hasMatch(text);

/// [raw] (a connection's own error) diagnosed: the cause, said plainly, and
/// its fix. Every problem gets one; one Helmy cannot explain still says what
/// happened, offers to try again, and keeps the details.
Problem diagnose(String? raw, {String? engineId, DateTime? now}) {
  final text = raw ?? '';
  final e = text.toLowerCase();
  final details = text.trim().isEmpty ? null : text.trim();
  Problem p(String what, Fix fix, {DateTime? until, bool limit = false}) =>
      Problem(what, fix, details: details, engineId: engineId, until: until, limit: limit);

  if (RegExp(r'ollama is not running|11434|connection refused.*11434|11434.*refused').hasMatch(e)) {
    return p('The model on this computer is not running.', .startLocal);
  }
  if (isUsageLimit(text)) {
    // Claude says when, as "...|<seconds since 1970>".
    final stamp = int.tryParse(RegExp(r'\|(\d{9,})').firstMatch(text)?[1] ?? '');
    final until = stamp == null ? null : DateTime.fromMillisecondsSinceEpoch(stamp * 1000);
    return until == null
        ? p("I've reached a usage limit, and wasn't told when it frees up.", .retry, limit: true)
        : p(
            "I've reached a usage limit. It frees up ${atTime(until, now)}.",
            .wait,
            until: until,
            limit: true,
          );
  }
  if (RegExp(r'overloaded|\b529\b|\b503\b|capacity|unavailable').hasMatch(e)) {
    return p(
      "The service I work through is overloaded right now. It usually passes in a minute.",
      .retry,
    );
  }
  if (RegExp(r'log ?in|sign ?in|\bauth|\b401\b|\b403\b|credential|api key|expired|oauth')
      .hasMatch(e)) {
    return p('My sign-in has expired, so I was turned away.', .signIn);
  }
  if (RegExp(r'context|too long|too large|max(imum)? tokens|prompt is too').hasMatch(e)) {
    return p(
      'This conversation has grown too long for me to take in at once. '
      'Compact it from the menu, or start a new thread (⇧⌘N).',
      .retry,
    );
  }
  if (RegExp(r'network|offline|internet|enotfound|econn|timed? ?out|socket|host lookup')
      .hasMatch(e)) {
    return p("I couldn't reach the internet. When you're back online, try again.", .retry);
  }
  return p(
    details == null
        ? 'Something stopped me before I could finish, and I was not told why.'
        : 'Something went wrong while I was working on this. The details are below.',
    .retry,
  );
}

/// When [t] is, to follow a verb: "at 3:40 PM", "tomorrow at 9:00 AM",
/// "on 11/6 at 9:00 AM".
String atTime(DateTime t, DateTime? now) {
  final when = clockAt(t, now);
  if (!when.contains(' at ')) return 'at $when';
  return when.startsWith('tomorrow') ? when : 'on $when';
}

/// [t] as a person says it: "3:40 PM", "tomorrow at 9:00 AM", "11/6 at 9:00 AM".
String clockAt(DateTime t, DateTime? now) {
  final n = now ?? DateTime.now();
  final time = clock(t);
  final days = DateTime(t.year, t.month, t.day).difference(DateTime(n.year, n.month, n.day)).inDays;
  return days == 0
      ? time
      : days == 1
      ? 'tomorrow at $time'
      : '${t.month}/${t.day} at $time';
}
