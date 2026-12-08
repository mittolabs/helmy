import 'dart:convert';
import 'dart:io';

/// An issue of the repository a chat works in, as GitHub has it.
typedef Issue = ({int number, String title, String url});

/// The open issues of the repository [cwd] is in, newest first, read with
/// the GitHub CLI the person signed in to (`gh`). Empty where there is no
/// `gh`, no GitHub remote, or no network: issues are offered, never needed.
Future<List<Issue>> openIssues(String cwd) async {
  try {
    final r = await Process.run('gh', [
      'issue',
      'list',
      '--state',
      'open',
      '--limit',
      '100',
      '--json',
      'number,title,url',
    ], workingDirectory: cwd).timeout(const Duration(seconds: 10));
    if (r.exitCode != 0) return const [];
    return issuesFromJson('${r.stdout}');
  } on Object {
    return const [];
  }
}

/// `gh issue list --json number,title,url`, read.
List<Issue> issuesFromJson(String json) {
  final list = jsonDecode(json);
  if (list is! List) return const [];
  return [
    for (final i in list.whereType<Map>())
      if (i['number'] is int && i['title'] is String && i['url'] is String)
        (number: i['number'] as int, title: i['title'] as String, url: i['url'] as String),
  ];
}

/// The issues [text] refers to, as `#123`, among [known].
List<Issue> issuesIn(String text, List<Issue> known) {
  final named = {for (final m in RegExp(r'(?:^|[\s(])#(\d+)\b').allMatches(text)) int.parse(m[1]!)};
  return [
    for (final i in known)
      if (named.contains(i.number)) i,
  ];
}

/// The issues offered for what follows `#`: by number, else by words in the title.
List<Issue> issuesFor(String typed, List<Issue> all) {
  final t = typed.toLowerCase();
  if (t.isEmpty) return all.take(20).toList();
  return all
      .where((i) => '${i.number}'.startsWith(t) || i.title.toLowerCase().contains(t))
      .take(20)
      .toList();
}
