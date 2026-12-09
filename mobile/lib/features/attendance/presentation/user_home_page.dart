import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/raiku_widgets.dart';
import '../../../core/widgets/server_time_text.dart';
import '../../../services/server_clock.dart';
import '../../company/domain/work_schedule.dart';
import '../../auth/application/auth_controller.dart';
import '../application/attendance_providers.dart';
import '../domain/attendance_record.dart';

/// Halaman karyawan: absen masuk/pulang dan riwayat hari ini.
class UserHomePage extends ConsumerWidget {
  const UserHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authControllerProvider).user!;
    final events = ref.watch(myTodayEventsProvider);
    final t = Theme.of(context).textTheme;
    final list = events.value ?? const <ClockEvent>[];
    final hasIn = list.any((e) => e.type == ClockType.clockIn);
    final hasOut = list.any((e) => e.type == ClockType.clockOut);

    final schedule = user.company.schedule;
    final serverClock = ref.watch(serverClockProvider);

    Future<void> clock(ClockType type) async {
      // Cek jam lebih dulu (jam server); server tetap memeriksa ulang.
      try {
        await serverClock.sync();
      } catch (_) {}
      final blocked = schedule.blockReason(type, serverClock.now());
      if (blocked != null) {
        if (!context.mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(blocked)));
        return;
      }
      if (!context.mounted) return;
      final done = await context.push<bool>('/user/clock', extra: type);
      if (done == true) ref.invalidate(myTodayEventsProvider);
    }

    final codeLine = [
      user.employeeCode,
      if (user.department.isNotEmpty) user.department,
    ].join(' · ');

    return Scaffold(
      appBar: AppBar(
        title: Text(user.company.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Keluar',
            icon: const Icon(Icons.logout),
            onPressed: () =>
                ref.read(authControllerProvider.notifier).signOut(),
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => ref.refresh(myTodayEventsProvider.future),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: [
            Text(
              DateFormat(
                'EEEE, d MMMM yyyy',
                'id',
              ).format(schedule.officeTime(serverClock.now())).toUpperCase(),
              style: Raiku.label(color: Raiku.muted, weight: FontWeight.w500),
            ),
            const SizedBox(height: 6),
            Text('Halo, ${user.name}', style: t.headlineMedium),
            const SizedBox(height: 6),
            Text(codeLine, style: Raiku.number.copyWith(color: Raiku.muted)),
            const SizedBox(height: 20),
            RaikuCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Text(
                        'JAM SERVER',
                        style: Raiku.label(color: Raiku.muted),
                      ),
                      const Spacer(),
                      ServerTimeText(
                        schedule: schedule,
                        style: Raiku.number.copyWith(
                          fontSize: 16,
                          color: Raiku.ink,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 24, color: Raiku.disabled),
                  Row(
                    children: [
                      Text(
                        'STATUS HARI INI',
                        style: Raiku.label(color: Raiku.muted),
                      ),
                      const Spacer(),
                      _TodayStamp(hasIn: hasIn, hasOut: hasOut),
                    ],
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: () => clock(ClockType.clockIn),
                    icon: const Icon(Icons.login),
                    label: const Text('Absen masuk'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: hasIn ? () => clock(ClockType.clockOut) : null,
                    icon: const Icon(Icons.logout),
                    label: const Text('Absen pulang'),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Masuk mulai ${WorkSchedule.format(schedule.clockInFrom)}, '
                    'telat setelah ${WorkSchedule.format(schedule.lateAfter)}, '
                    'pulang mulai ${WorkSchedule.format(schedule.clockOutFrom)} '
                    '${schedule.zone.label}.'
                    '${hasIn ? '' : ' Absen pulang bisa setelah absen masuk.'}',
                    style: t.bodyMedium,
                  ),
                ],
              ),
            ),
            RaikuCard(
              title: 'Riwayat hari ini',
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: events.when(
                loading: () => const EmptyNote('Memuat…'),
                error: (e, _) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: MsgBlock('Gagal memuat: $e', kind: MsgKind.bad),
                ),
                data: (list) => list.isEmpty
                    ? const EmptyNote('Belum ada absen hari ini.')
                    : Column(
                        children: [
                          for (final (i, e) in list.indexed) ...[
                            if (i > 0)
                              const Divider(height: 1, color: Raiku.disabled),
                            _EventRow(e),
                          ],
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TodayStamp extends StatelessWidget {
  const _TodayStamp({required this.hasIn, required this.hasOut});
  final bool hasIn;
  final bool hasOut;

  @override
  Widget build(BuildContext context) {
    if (hasOut) {
      return const Tag('Selesai', foreground: Raiku.ok, borderColor: Raiku.ok);
    }
    if (hasIn) return const Tag('Sudah masuk', background: Raiku.signal);
    return const Tag(
      'Belum absen',
      background: Raiku.ink,
      foreground: Colors.white,
    );
  }
}

class _EventRow extends StatelessWidget {
  const _EventRow(this.event);
  final ClockEvent event;

  @override
  Widget build(BuildContext context) {
    final isIn = event.type == ClockType.clockIn;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Row(
        children: [
          Text(
            DateFormat.Hm().format(event.timestamp),
            style: Raiku.number.copyWith(fontSize: 15, color: Raiku.ink),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              isIn ? 'Masuk' : 'Pulang',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w500,
                color: Raiku.ink,
              ),
            ),
          ),
          Text(
            '${event.distanceMeters.round()} M DARI KANTOR',
            style: Raiku.label(color: Raiku.muted, weight: FontWeight.w500),
          ),
        ],
      ),
    );
  }
}
