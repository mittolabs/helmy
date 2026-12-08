import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/services/issues.dart';

/// "#" offers the repository's open issues; a message names them as #123.
void main() {
  const listed =
      '[{"number":12,"title":"Login fails on Safari","url":"https://github.com/o/r/issues/12"},'
      '{"number":120,"title":"Dark mode","url":"https://github.com/o/r/issues/120"}]';

  test("gh's list is read, and what is offered follows what is typed", () {
    final all = issuesFromJson(listed);
    expect(all.map((i) => i.number), [12, 120]);
    expect(issuesFor('12', all).map((i) => i.number), [12, 120], reason: 'by number');
    expect(issuesFor('dark', all).single.number, 120, reason: 'by title');
    expect(issuesFor('', all), hasLength(2));
  });

  test('a message names the issues it takes up, and only known ones', () {
    final all = issuesFromJson(listed);
    expect(issuesIn('Fix #12, then look at (#120) and #7', all).map((i) => i.number), [12, 120]);
    expect(issuesIn('issue#12 is not a mention', all), isEmpty);
  });

}
