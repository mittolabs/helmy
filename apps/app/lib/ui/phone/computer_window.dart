import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../data/repositories/settings_repository.dart';
import '../../data/services/remote/remote_crypto.dart';
import '../../data/services/remote/remote_link.dart';
import 'phone_shell.dart';

/// Another of the person's computers, opened in this window: its chats, as
/// a paired phone has them, to read, start and steer there. What runs, runs
/// on that computer.
class ComputerWindow extends StatefulWidget {
  const ComputerWindow({super.key, required this.index});

  /// Which of the paired computers (Settings, Phone), in their order.
  final int index;

  @override
  State<ComputerWindow> createState() => _ComputerWindowState();
}

class _ComputerWindowState extends State<ComputerWindow> {
  RemoteLink? _link;
  PhoneLook _look = PhoneLook.system;

  @override
  void initState() {
    super.initState();
    final computers = context.read<SettingsRepository>().settings.computers;
    final pairing = widget.index < computers.length ? Pairing.parse(computers[widget.index]) : null;
    if (pairing != null) {
      _link = RemoteLink(pairing);
      unawaited(_link!.connect());
    }
  }

  @override
  void dispose() {
    _link?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final link = _link;
    if (link == null) {
      return const Center(child: Text('That computer is no longer paired.'));
    }
    return PhoneShell(
      link: link,
      look: _look,
      onLook: (l) => setState(() => _look = l),
      onUnpair: () => context.go('/'),
      leaveLabel: 'Back to this computer',
    );
  }
}
