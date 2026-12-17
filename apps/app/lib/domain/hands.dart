/// Hands: an agent using this computer's apps for the person, as fast as it
/// can. What it sees (a window's controls, as text), what it may do, and
/// which of those things wait for the person's yes. No Flutter and no system
/// calls here: each desktop's half is in `data/services/hands/`.
library;

/// Where something is on the screen, in points from the main display's top
/// left.
typedef Box = ({double x, double y, double w, double h});

/// One thing in a window: a control, or words on it.
class const Control({
  /// What the agent calls it (e12). The same control keeps it between reads.
  required final String ref,

  /// button, field, checkbox, link, text, row...
  required final String role,
  final String name = '',
  final String value = '',
  final Box? box,
  final bool enabled = true,
  final bool focused = false,

  /// Checked, chosen, or on; null where it is neither.
  final bool? on,

  /// A password field: its value is never read, and the agent never types
  /// into it.
  final bool secret = false,
}) {
  /// As the agent reads it, in one line.
  String get line {
    final b = StringBuffer('$ref $role');
    if (name.isNotEmpty) b.write(' "${_short(name, 160)}"');
    if (secret) {
      b.write(' (password: the person types this)');
    } else if (value.isNotEmpty && value != name) {
      b.write(' = "${_short(value, 400)}"');
    }
    if (on case final on?) b.write(on ? ' [on]' : ' [off]');
    if (!enabled) b.write(' [disabled]');
    if (focused) b.write(' [focused]');
    return b.toString();
  }
}

String _short(String s, int most) {
  final one = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return one.length <= most ? one : '${one.substring(0, most)}… (${one.length} characters)';
}

/// The window in front, as an agent sees it.
class const WindowView({
  required final int pid,
  required final String app,

  /// The app's own id (com.apple.mail), where the system gives one.
  final String appId = '',
  final String title = '',
  final Box? box,
  final List<Control> controls = const [],

  /// Other windows showing, front to back, as "App: title".
  final List<String> others = const [],

  /// There was more than is listed.
  final bool cut = false,
}) {
  Control? operator [](String ref) => controls.where((c) => c.ref == ref).firstOrNull;

  String get heading => '$app${title.isEmpty ? '' : ': "${_short(title, 120)}"'}';

  /// A page of mail listed whole was 24,000 characters, sent again at every
  /// look; held to 6,000, a web app's menus filled it and the page itself was
  /// left out, so the agent pointed by guesswork (2026-12-16).
  static const most = 16000;

  /// All of it, for a first look, up to [most] characters.
  String get text {
    final lines = [
      'In front: $heading',
      if (others.isNotEmpty) 'Also open: ${others.take(8).join(' | ')}',
      if (controls.isEmpty)
        'This window lists no controls. Use look with picture true, then click by x and y.',
    ];
    var size = lines.join('\n').length;
    var left = 0;
    for (final c in controls) {
      if (left > 0 || size + c.line.length > most) {
        left++;
        continue;
      }
      lines.add(c.line);
      size += c.line.length + 1;
    }
    if (left > 0) {
      lines.add('($left more controls not listed. Scroll to them, or look with picture true.)');
    } else if (cut) {
      lines.add('(There is more. Scroll to see it.)');
    }
    return lines.join('\n');
  }

  /// A title without the counts in it: "Inbox (8,207)" is still the inbox.
  static String _steadyTitle(String t) => t.replaceAll(RegExp(r'\(\d[\d,.]*\)\s*'), '').trim();

  /// What it shows, whatever moved, without what changes by itself: other
  /// tabs' names, and a browser's memory counts.
  String get gist =>
      '$pid|$title|${controls.where((c) => !_aside(c)).map((c) => _steady(c.line)).join('\n')}';

  static bool _aside(Control c) => c.role == 'tab' && c.on == false;
  static final _counts = RegExp(
    r'( - )?(high )?memory usage( - |: )[\d.,]+ [KMG]B',
    caseSensitive: false,
  );
  static String _steady(String line) => line.replaceAll(_counts, '');

  /// Same content, whatever moved.
  String get signature => '$pid|$title|${controls.map((c) => c.line).join('\n')}';

  /// What is new here since [before]: only the lines that changed, so a step
  /// costs the agent little to read. All of it in another window, or when
  /// most of it changed.
  String since(WindowView? before) {
    if (before == null || before.pid != pid || _steadyTitle(before.title) != _steadyTitle(title)) {
      return text;
    }
    final had = {for (final c in before.controls) c.ref: _steady(c.line)};
    final has = {for (final c in controls) c.ref};
    final changed = [
      for (final c in controls)
        // Another tab renamed is not news; a new one is.
        if (had[c.ref] != _steady(c.line) && !(_aside(c) && had.containsKey(c.ref))) c.line,
    ];
    final gone = [
      for (final ref in had.keys)
        if (!has.contains(ref)) ref,
    ];
    if (changed.isEmpty && gone.isEmpty) return 'Nothing changed in $heading.';
    if (changed.length > 40 && changed.length > controls.length * .6) return text;
    var size = 0;
    final shown = changed.takeWhile((l) => (size += l.length + 1) < most).toList();
    return [
      'Changed in $heading:',
      ...shown,
      if (shown.length < changed.length) '(${changed.length - shown.length} more changed.)',
      if (gone.isNotEmpty)
        gone.length > 12 ? 'Gone: ${gone.length} controls' : 'Gone: ${gone.join(' ')}',
    ].join('\n');
  }
}

/// How quickly Hands moves: slower is easier to follow.
enum HandsSpeed {
  deliberate('Deliberate', Duration(milliseconds: 650)),
  balanced('Balanced', Duration(milliseconds: 180)),
  fast('Fast', Duration.zero);

  const HandsSpeed(this.label, this.pause);
  final String label;

  /// How long its pointer takes to reach what it is about to use.
  final Duration pause;
}

/// Words on a control that does something others see, that costs money, or
/// that cannot be taken back.
final _weighty = RegExp(
  r'\b(send|reply all|post|publish|tweet|share|submit|pay|buy|purchase|order|checkout|check out|'
  r'subscribe|unsubscribe|donate|transfer|withdraw|book|reserve|confirm|approve|sign|accept|'
  r'delete|erase|remove|empty (trash|bin)|discard|wipe|format|reset|revoke|uninstall|deactivate|'
  r'merge|deploy|release|push|force|shut ?down|restart|log ?out|sign ?out|call|invite)\b',
  caseSensitive: false,
);

/// Apps where Return runs a command: whatever the agent typed goes to a shell.
final _terminals = RegExp(
  r'(^|\.)(terminal|iterm2?|warp|ghostty|kitty|alacritty|wezterm|hyper|konsole|gnome-terminal|'
  r'powershell|windowsterminal|cmd)\b',
  caseSensitive: false,
);

/// Apps where Return sends what was written.
final _messengers = RegExp(
  r'\b(messages|mobilesms|slack|discord|whatsapp|telegram|signal|teams|messenger|mail|outlook)\b',
  caseSensitive: false,
);

/// What does something when it is pressed, rather than opening or choosing.
const _pressed = {'button', 'menu button', 'menu item', 'link', 'switch', 'checkbox'};

bool isTerminal(WindowView v) => _terminals.hasMatch(v.appId) || _terminals.hasMatch(v.app);

/// The question to put to the person before [step] is done in [view]; null
/// when it can go ahead. Judged here from what the step touches, whatever the
/// agent says of it; [step]'s own `ask` can only add a question, never lift one.
String? questionFor(Map step, WindowView view) {
  final own = '${step['ask'] ?? ''}'.trim();
  final what = '${step['do']}';
  final at = view['${step['ref'] ?? ''}'];
  String? q;
  switch (what) {
    case 'press' || 'click' || 'set' || 'pick':
      if (what != 'set' && at != null && _pressed.contains(at.role)) {
        // A command is a few words; a long name is a title that has one in it.
        if (at.name.length <= 48 && _weighty.hasMatch(at.name)) {
          q = 'Press "${_short(at.name, 60)}" in ${view.app}?';
        }
      }
    case 'menu':
      final path = [for (final p in (step['path'] as List?) ?? const []) '$p'];
      if (path.isNotEmpty && _weighty.hasMatch(path.last)) {
        q = 'Choose ${path.join(' > ')} in ${view.app}?';
      }
    case 'type':
      if ('${step['text'] ?? ''}'.contains('\n')) q = _onReturn(view, '${step['text']}');
    case 'key':
      final key = '${step['key']}'.toLowerCase();
      final mods = [for (final m in (step['mods'] as List?) ?? const []) '$m'];
      if (key == 'return' || key == 'enter') {
        final focused = view.controls.where((c) => c.focused).firstOrNull;
        q = _onReturn(view, focused?.value ?? '', held: mods.isNotEmpty);
        // Return presses the button in focus.
        if (q == null && focused != null && focused.role == 'button') {
          if (_weighty.hasMatch(focused.name)) {
            q = 'Press "${_short(focused.name, 60)}" in ${view.app}?';
          }
        }
      }
      if ((key == 'delete' || key == 'forwarddelete') && mods.contains('cmd')) {
        q = 'Delete what is selected in ${view.app}?';
      }
      if (key == 'q' && mods.contains('cmd')) q = 'Quit ${view.app}?';
  }
  if (q != null) return q;
  return own.isEmpty ? null : _short(own, 140);
}

String? _onReturn(WindowView view, String words, {bool held = false}) {
  final said = words.trim();
  if (isTerminal(view)) {
    return said.isEmpty ? 'Run this in ${view.app}?' : 'Run "${_short(said, 100)}" in ${view.app}?';
  }
  if (_messengers.hasMatch(view.appId) || _messengers.hasMatch(view.app) || held) {
    return said.isEmpty
        ? 'Send this in ${view.app}?'
        : 'Send "${_short(said, 100)}" in ${view.app}?';
  }
  return null;
}

/// What the person's marker draws (the owner, 2026-12-16, board hands-v3 3A): a free pen
/// line, a highlighter swipe, a circle, an arrow or a box from where the drag starts to where
/// it ends, or the rubber, which takes away what it touches.
enum HandsTool {
  pen('drew a line through'),
  highlight('highlighted'),
  circle('circled'),
  arrow('drew an arrow to'),
  box('boxed'),
  erase('');

  const HandsTool(this.said);

  /// How the agent is told what was drawn.
  final String said;
}

/// The marker's colors: Helmy's red, ink, his cream, yellow, green and blue.
const handsColors = ['#E2452C', '#16161A', '#F6EAD9', '#F5C451', '#3FAE6A', '#5B8DEF'];

/// What the person drew on the screen, in points.
class HandsInk {
  HandsInk(this.points, {this.kind = HandsTool.pen, this.color = '#E2452C'});
  final List<({double x, double y})> points;
  final HandsTool kind;

  /// #RRGGBB.
  final String color;
  bool get highlight => kind == HandsTool.highlight;

  /// Told to the agent already.
  bool sent = false;
}

/// Where a drawing's x sits: just right of its "Helmy" tag, above its corner. The overlay lets
/// clicks through everywhere else.
Box markX(Box b) => (x: b.x + b.w + 6, y: b.y - 28, w: 22, h: 22);

/// Something drawn over the screen to show the person a place.
class const HandsMark({
  required final String id,

  /// circle, box, arrow, highlight, note
  required final String kind,
  required final Box box,
  final String words = '',

  /// #RRGGBB, or empty for Helmy's accent.
  final String color = '',

  /// The control it is about, to follow whether it is still there.
  final String ref = '',

  /// Asked to stay up: else it goes by itself.
  final bool keep = false,
});

const _yes = {
  'yes',
  'yeah',
  'yep',
  'yup',
  'sure',
  'ok',
  'okay',
  'go',
  'go on',
  'go ahead',
  'do it',
  'send it', //
  'send', 'confirm', 'approve', 'approved', 'correct', 'absolutely', 'definitely', 'of course',
  'please do', 'yes please', 'continue', 'carry on', 'thats right', 'sounds good', 'delete it',
};
const _no = {
  'no', 'nope', 'nah', 'dont', 'do not', 'dont do it', 'dont send it', 'no thanks', 'not now', //
  'never mind', 'nevermind', 'not yet', 'leave it', 'no dont',
};

/// What is said to a question: yes, no, or null when it is something else.
/// "Yes, but…" and "no, send it to Ben" are more than an answer, so null.
bool? meansAnswer(String heard) {
  final s = heard
      .toLowerCase()
      .replaceAll(RegExp('[^a-z ]'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (_yes.contains(s)) return true;
  if (_no.contains(s)) return false;
  // "Yes go ahead", "no don't".
  for (final (set, answer) in [(_yes, true), (_no, false)]) {
    for (final first in set) {
      if (s.startsWith('$first ') && set.contains(s.substring(first.length + 1))) return answer;
    }
  }
  return null;
}

final _shutName = RegExp(
  r'^(close|minimi[sz]e|zoom|full ?screen) button$|'
  r'\b(close|minimi[sz]e|hide|quit)\b.*\b(window|tab|app)s?\b|'
  r'\b(window|tab|app)\b.*\b(close|minimi[sz]e)\b|red (close )?button',
  caseSensitive: false,
);

/// Whether [step] puts away a whole window, tab or app.
bool shutsAway(Map step, WindowView view) {
  final name = view['${step['ref'] ?? ''}']?.name ?? '';
  return switch ('${step['do']}') {
    'press' || 'click' => _shutName.hasMatch(name) || _shutName.hasMatch('${step['what'] ?? ''}'),
    'key' =>
      const {'w', 'q', 'h', 'm'}.contains('${step['key']}'.toLowerCase()) &&
          ((step['mods'] as List?) ?? const []).contains('cmd'),
    'menu' => RegExp(
      r'^(close|quit|hide|minimi[sz]e)\b',
      caseSensitive: false,
    ).hasMatch('${((step['path'] as List?) ?? const ['']).lastOrNull ?? ''}'),
    _ => false,
  };
}

/// Whether [said] is about a whole window, tab or app, and not something in it.
bool namesWindow(String said, WindowView view) {
  final s = said.toLowerCase();
  final words = s.split(RegExp(r'[^\p{L}\p{N}]+', unicode: true)).map(_one).toSet();
  // "The settings" is System Settings, and "the browser" Brave Browser.
  final names = view.app.toLowerCase().split(RegExp(r'[^\p{L}\p{N}]+', unicode: true));
  return RegExp(
        r'\b(windows?|tabs?|apps?|applications?|page|document|file|quit|exit|minimi[sz]e|everything)\b',
      ).hasMatch(s) ||
      names.any(
        (n) => n.length > 2 && !const {'the', 'for', 'and'}.contains(n) && words.contains(_one(n)),
      );
}

String _one(String word) =>
    word.length > 3 && word.endsWith('s') ? word.substring(0, word.length - 1) : word;

/// Whether [said] holds to closing something, once told what it would close.
bool meansShut(String said) =>
    meansAnswer(said) == true ||
    RegExp(r'\b(close|shut|quit|exit|hide|minimi[sz]e)\b', caseSensitive: false).hasMatch(said);

/// Words said mid-sentence that mean stop, heard before the sentence ends.
bool meansStop(String heard) {
  final s = heard.toLowerCase().replaceAll(RegExp(r"[^a-z' ]"), '').trim();
  return const {
    'stop', 'stop it', 'stop stop', 'stop that', 'wait stop', 'no stop', 'cancel', 'cancel that', //
  }.contains(s);
}

final _sight = RegExp(
  r"\b(see|look|looks|looking|show|shows|showing|watch|screen|cover\w*|hid(e|es|ing|den)|block\w*|"
  r"in (the|my) way|behind|on top|over(lap\w*|lay)|underneath|picture|photo|image|icon|logo|"
  r"colou?r\w*|red|blue|green|yellow|orange|chart|graph|video|map|drawing|left|right|top|bottom|"
  r"corner|middle|this|that|these|those|there|here|still|again|wrong|stuck|broken|"
  r"menu|pop ?-?up|banner|ad|dialog|overlay|"
  r"(did|does|is|was|has)n'?t|not (that|working|there|it))\b|^no\b",
  caseSensitive: false,
);

/// Whether what the person said is about how the screen looks, points at
/// something, or says the last try went wrong: a picture goes with it.
bool meansLook(String said) => _sight.hasMatch(said.replaceAll('’', "'"));

final _blind = RegExp(
  r"(can't|cannot|can not|couldn't|could not|unable to|don't|do not) "
  r'(\w+ )?(see|tell|find|identify|locate|make out)|'
  r'(could|can) you (say|tell|describe|show|point|clarify)|'
  r"which (one|menu|window|part|thing)|not sure (what|which|where)|what (do|did) you mean|don't know (what|which|where)",
  caseSensitive: false,
);

final _unfinished = RegExp(
  r"\b(next|then|now),? i('ll| will| am going to|'m going to)\b|"
  r"\bnot (done|finished) yet\b|\bhaven't (\w+ ){0,3}yet\b|\bnothing (is |was )?\w+ yet\b|"
  r"\bstill (need|have) to\b|\bnext,? i\b|\bi'll (start|continue|go on|move on|pick|label|create|do|open|send)\b",
  caseSensitive: false,
);

final _allDone = RegExp(
  r'\b(all|every|each|everything)\b[^.]{0,80}\b(done|labell?ed|sorted|archived|deleted|moved|filed|marked|updated|cleared)\b',
  caseSensitive: false,
);

/// Whether an answer says a whole job over many things is done.
bool saysAllDone(String answer) => _allDone.hasMatch(answer);

/// Whether an answer stops to say what it will do, rather than doing it
/// (2026-12-16: "Next I'll pick the marketing mail and label it", and the
/// turn ended there).
bool saysUnfinished(String answer) => _unfinished.hasMatch(answer.replaceAll('’', "'"));

final _decide = RegExp(
  r"\b(decide|decisions?|your call|up to you|figure it out|just do it|don't ask|stop asking|"
  r"you (choose|pick)|whatever you think|use your judg(e)?ment)\b",
  caseSensitive: false,
);

/// Whether the person told it to make the choices itself.
bool meansDecide(String said) => _decide.hasMatch(said.replaceAll('’', "'"));

/// Whether an answer gives up for not seeing, or asks the person something: a
/// look at the screen may tell, and costs less than a question.
bool saysBlind(String answer) =>
    answer.contains('?') || _blind.hasMatch(answer.replaceAll('’', "'"));

/// Whether [said] sounds like someone asking Hands to do something (to answer another voice
/// with a polite no, rather than say nothing): it names Helmy, asks (can you, could you,
/// please), or starts with a doing word. Talk, songs and the radio mostly do not.
bool soundsLikeARequest(String said) {
  final s = said.trim().toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}\s]', unicode: true), '');
  if (s.isEmpty) return false;
  if (RegExp(r'\b(helmy|hands)\b').hasMatch(s)) return true;
  if (RegExp(r'^(please|can you|could you|will you|would you|i want you to|go and)\b')
      .hasMatch(s)) {
    return true;
  }
  final first = s
      .split(RegExp(r'\s+'))
      .firstWhere((w) => w != 'and' && w != 'now' && w != 'just', orElse: () => '');
  return _doing.contains(first);
}

const _doing = {
  'attach',
  'approve',
  'bookmark',
  'build',
  'choose',
  'circle',
  'color',
  'colour',
  'compare',
  'connect',
  'count',
  'drag',
  'drop',
  'duplicate',
  'edit',
  'enable',
  'disable',
  'explain',
  'flag',
  'forward',
  'group',
  'hide',
  'highlight',
  'install',
  'join',
  'list',
  'look',
  'maximize',
  'merge',
  'minimize',
  'mute',
  'organize',
  'pick',
  'pin',
  'plan',
  'refresh',
  'reload',
  'rename',
  'resize',
  'restart',
  'review',
  'rewrite',
  'rotate',
  'run',
  'schedule',
  'shorten',
  'star',
  'summarize',
  'switch',
  'tell',
  'test',
  'tidy',
  'translate',
  'try',
  'underline',
  'unmute',
  'unsubscribe',
  'update',
  'use',
  'zoom',
  'add',
  'answer',
  'archive',
  'book',
  'buy',
  'call',
  'change',
  'check',
  'clear',
  'click',
  'close',
  'continue',
  'copy',
  'create',
  'delete',
  'do',
  'download',
  'draw',
  'email',
  'erase',
  'fill',
  'find',
  'finish',
  'fix',
  'go',
  'label',
  'make',
  'mark',
  'message',
  'move',
  'open',
  'order',
  'paint',
  'paste',
  'pay',
  'play',
  'post',
  'press',
  'print',
  'put',
  'read',
  'remove',
  'reply',
  'save',
  'scroll',
  'search',
  'select',
  'send',
  'set',
  'share',
  'show',
  'sort',
  'start',
  'submit',
  'take',
  'turn',
  'type',
  'undo',
  'upload',
  'write',
};

/// What Helmy says the moment he is told something, before the agent has thought (the owner,
/// 2026-12-16: "Draw a lion." went 11.5 s with no sign it was heard). Said on this computer,
/// and only when there is something real to say back: a request as what he is doing
/// ("Drawing a lion."), a thing wanted or added as coming ("A cat, coming up."). Anything
/// else gets nothing: the same "Got it" on everything was worse than no answer (the owner).
String? acknowledge(String said) {
  var s = said.trim().replaceAll(RegExp(r'[.!]+$'), '').trim();
  if (s.isEmpty) return null;
  if (said.trim().endsWith('?') &&
      !RegExp(r'^(can|could|will|would) you\b', caseSensitive: false).hasMatch(s)) {
    return null;
  }
  s = s
      .replaceFirst(RegExp(r'^(helmy|hands)[,:]?\s+', caseSensitive: false), '')
      .replaceFirst(
        RegExp(
          r'^(please|can you|could you|will you|would you|i want you to|go and|now|just|and|also|plus)\s+',
          caseSensitive: false,
        ),
        '',
      )
      // A wish is a request too: "I want to draw a lion", "let's do the receipts".
      .replaceFirst(
        RegExp(
          r"^(i want to|i'd like to|i would like to|i need to|i need you to|let's|let us|lets)\s+",
          caseSensitive: false,
        ),
        '',
      )
      .replaceFirst(RegExp(r'^(please|now|just)\s+', caseSensitive: false), '')
      .replaceAll(RegExp(r'[?]+$'), '')
      .replaceFirst(RegExp(r',?\s*please$', caseSensitive: false), '');
  final words = s.split(RegExp(r'\s+'));
  final verb = words.first.toLowerCase();
  // A thing, wanted or added: "I'd like a lion", "And a cat.", "A lion."
  final thing = RegExp(
    r"^(?:(?:i want|i'd like|i would like|i need|give me|get me)\s+)?((?:a|an|the|some|another|one more|more)\s+.+)$",
    caseSensitive: false,
  ).firstMatch(s);
  if (!_doing.contains(verb)) {
    if (thing case final m?) return '${_cap(_yours(m[1]!))}, coming up.';
    return null;
  }
  final rest = _yours(words.skip(1).join(' '));
  return '${_cap(_ing(verb))}${rest.isEmpty ? '' : ' $rest'}.';
}

String _cap(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

/// [said] as Helmy says it back: my to your, me to you.
String _yours(String said) {
  const mine = {
    'my': 'your',
    'me': 'you',
    'mine': 'yours',
    'i': 'you',
    'myself': 'yourself',
    "i'm": "you're",
  };
  return [
    for (final w in said.split(RegExp(r'\s+')))
      if (w.isNotEmpty) mine[w.toLowerCase()] ?? w,
  ].join(' ');
}

/// draw: drawing, make: making, put: putting, go: going.
String _ing(String v) {
  const odd = {
    'drag': 'dragging',
    'drop': 'dropping',
    'pin': 'pinning',
    'plan': 'planning',
    'star': 'starring',
    'flag': 'flagging',
    'tidy': 'tidying',
    'try': 'trying',
    'put': 'putting',
    'set': 'setting',
    'stop': 'stopping',
    'get': 'getting',
    'run': 'running',
    'cut': 'cutting',
    'pay': 'paying',
    'do': 'doing',
    'go': 'going',
    'see': 'seeing',
  };
  if (odd[v] case final o?) return o;
  if (v.endsWith('ie')) return '${v.substring(0, v.length - 2)}ying';
  if (v.endsWith('e') && !v.endsWith('ee')) return '${v.substring(0, v.length - 1)}ing';
  return '${v}ing';
}

/// Helmy's answer when [said] is only a greeting or his name, said on this computer with no
/// agent turn: "Hey, Helmy." took 1.7 s through a model for a "Hey!" (2026-12-16). Null when
/// there is more to it than that.
String? greetingBack(String said) {
  final s = said.trim().toLowerCase().replaceAll(RegExp(r'[^\p{L}\s]', unicode: true), ' ').trim();
  final words = s.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return null;
  const name = {'helmy', 'hands'};
  const greeting = {
    'hey',
    'hi',
    'hello',
    'hiya',
    'howdy',
    'yo',
    'there',
    'good',
    'morning',
    'afternoon',
    'evening',
  };
  if (words.every(name.contains)) return "I'm here.";
  if (!greeting.contains(words.first)) return null;
  if (!words.every((w) => greeting.contains(w) || name.contains(w))) return null;
  return 'Hey! What should we do?';
}
