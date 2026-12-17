import 'dart:async';
import 'dart:io';

/// Who a folder's work is for, as git says: the email its commits are made
/// with, and the owner of the repository it pushes to. What a workspace knows
/// its projects by (workspaces.dart). Read once per folder; a folder that is
/// not a repository has neither.
class GitIdentity {
  final _known = <String, Future<({String? email, String? owner})>>{};

  Future<({String? email, String? owner})> of(String folder) => _known[folder] ??= _read(folder);

  /// Forgets what was read, for a folder whose repository changed.
  void forget(String folder) => _known.remove(folder);

  static Future<({String? email, String? owner})> _read(String folder) async {
    Future<String?> git(List<String> args) async {
      try {
        final r = await Process.run('git', [
          '-C',
          folder,
          ...args,
        ]).timeout(const Duration(seconds: 5));
        final out = '${r.stdout}'.trim();
        return r.exitCode == 0 && out.isNotEmpty ? out : null;
      } on Object {
        return null;
      }
    }

    final (email, remote) = await (
      git(['config', 'user.email']),
      git(['remote', 'get-url', 'origin']),
    ).wait;
    return (email: email, owner: ownerOf(remote));
  }

  /// The owner in a remote's address: `git@github.com:mittolabs/helmy.git` and
  /// `https://github.com/mittolabs/helmy` are both "mittolabs".
  static String? ownerOf(String? remote) {
    if (remote == null) return null;
    final m = RegExp(r'[:/]([^/:]+)/[^/]+?(?:\.git)?/?$').firstMatch(remote.trim());
    return m?[1];
  }
}
