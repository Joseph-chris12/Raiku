import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../features/company/domain/work_schedule.dart';
import '../../services/server_clock.dart';

/// Jam server yang berjalan tiap detik, dalam zona waktu kantor, mis.
/// "08:21:57 WIB". Selama belum tersinkron dengan server ditandai "…".
class ServerTimeText extends ConsumerStatefulWidget {
  const ServerTimeText({super.key, required this.schedule, this.style});
  final WorkSchedule schedule;
  final TextStyle? style;

  @override
  ConsumerState<ServerTimeText> createState() => _ServerTimeTextState();
}

class _ServerTimeTextState extends ConsumerState<ServerTimeText> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    final clock = ref.read(serverClockProvider);
    clock.sync().then((_) {
      if (mounted) setState(() {});
    }, onError: (_) {});
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final clock = ref.watch(serverClockProvider);
    final s = widget.schedule;
    final time = DateFormat.Hms().format(s.officeTime(clock.now()));
    return Text(
      '$time ${s.zone.label}${clock.synced ? '' : ' …'}',
      style: widget.style,
    );
  }
}
