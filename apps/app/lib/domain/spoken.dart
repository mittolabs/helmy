/// What a recognizer makes of "Helmy", which is no word of English: the
/// nearest words and names that are.
const _heardAs = r'(?:helm(?:i|ie|ey|y)|hellmy|elm(?:i|y|ie)|el me|hel me|hell me|helm me|help me)';

final _never = RegExp(r'\b(?:helmi|helmie|helmey|hellmy)\b', caseSensitive: false);
final _greeted = RegExp(r'^((?:hi|hey|hello)[,.]? )' + _heardAs + r'\b', caseSensitive: false);
final _called = RegExp(
  r'^((?:(?:okay|ok|thanks|thank you|good (?:morning|afternoon|evening)|so|and)[,.]? )?)' +
      _heardAs +
      r'(?=,|!)',
  caseSensitive: false,
);
final _thanked = RegExp(
  r'^((?:okay|ok|thanks|thank you)[,.]? )' + _heardAs + r'(?=[.?!]?$)',
  caseSensitive: false,
);

/// Called at the end: "It is for you, Elmy."
final _calledLast = RegExp(r'(, )' + _heardAs + r'(?=[.?!]?$)', caseSensitive: false);
final _opened = RegExp(
  r'\b((?:open|launch|quit|restart) )' + _heardAs + r'\b',
  caseSensitive: false,
);

/// [heard] with Helmy's own name put right, only where a name belongs: after
/// a greeting, called out before a comma, or opened like an app. "Help me
/// write this" stays as it is, and so does someone called Elmi.
String withHelmy(String heard) {
  var s = heard.replaceAll(_never, 'Helmy');
  for (final r in [_greeted, _called, _thanked, _calledLast, _opened]) {
    s = s.replaceFirstMapped(r, (m) => '${m[1]}Helmy');
  }
  return s;
}
