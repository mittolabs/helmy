import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/services/machine_load.dart';

/// How much room a computer has, read from what each system prints.
void main() {
  test("a Mac's vm_stat: free, inactive, speculative and purgeable pages", () {
    const vm =
        'Mach Virtual Memory Statistics: (page size of 16384 bytes)\n'
        'Pages free:                                     4218.\n'
        'Pages active:                                 282073.\n'
        'Pages inactive:                               280008.\n'
        'Pages speculative:                              1480.\n'
        'Pages purgeable:                                8402.\n';
    expect(macAvailable(vm), (4218 + 280008 + 1480 + 8402) * 16384);
  });

  test("Linux's meminfo, and df's last line", () {
    expect(
      linuxMemory('MemTotal:       16303040 kB\nMemFree: 1 kB\nMemAvailable:    9876543 kB\n'),
      (9876543 * 1024, 16303040 * 1024),
    );
    expect(
      dfFree(
        'Filesystem 1024-blocks Used Available Capacity\n'
        '/dev/disk3s1 482797652 418126588 12430028 98% /System/Volumes/Data\n',
      ),
      (12430028 * 1024, 482797652 * 1024),
    );
  });

  test('short on memory or disk is said; with room, or unmeasured, nothing is', () {
    const gb = 1024 * 1024 * 1024;
    expect(
      shortOn((memFree: 1 * gb, memTotal: 16 * gb, diskFree: 5 * gb, diskTotal: 500 * gb)),
      'Short on memory and disk space: agents there may slow or fail.',
    );
    expect(
      shortOn((memFree: 8 * gb, memTotal: 16 * gb, diskFree: 50 * gb, diskTotal: 500 * gb)),
      isNull,
    );
    expect(shortOn((memFree: null, memTotal: null, diskFree: null, diskTotal: null)), isNull);
    expect(
      loadLine((memFree: 3 * gb, memTotal: 18 * gb, diskFree: 12 * gb, diskTotal: 0)),
      '3.0 GB of 18 GB memory free · 12 GB disk free',
    );
  });
}
