import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/raiku_widgets.dart';
import '../../../core/widgets/server_time_text.dart';
import '../../attendance/application/attendance_providers.dart';
import '../../attendance/domain/attendance_record.dart';
import '../../auth/application/auth_controller.dart';
import '../../company/application/member_providers.dart';
import '../../company/domain/work_schedule.dart';
import '../../company/presentation/members_tab.dart';

/// Halaman admin perusahaan: rekap kehadiran dan daftar karyawan.
class AdminHomePage extends ConsumerWidget {
  const AdminHomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authControllerProvider).user!;

    Future<void> addMember() async {
      final added = await context.push<bool>('/admin/members/new');
      if (added == true) ref.invalidate(membersProvider);
    }

    return DefaultTabController(
      length: 2,
      child: Builder(
        builder: (context) {
          final tabs = DefaultTabController.of(context);
          return Scaffold(
            appBar: AppBar(
              toolbarHeight: 64,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(user.company.name, overflow: TextOverflow.ellipsis),
                  Text(
                    'ADMIN · ${user.name.toUpperCase()}',
                    style: Raiku.label(
                      color: Raiku.muted,
                      weight: FontWeight.w500,
                    ),
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
              actions: [
                PopupMenuButton<String>(
                  tooltip: 'Pengaturan',
                  icon: const Icon(Icons.settings_outlined),
                  onSelected: (path) => context.push(path),
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: '/admin/settings/office',
                      child: ListTile(
                        leading: Icon(Icons.place_outlined),
                        title: Text('Lokasi kantor'),
                      ),
                    ),
                    PopupMenuItem(
                      value: '/admin/settings/schedule',
                      child: ListTile(
                        leading: Icon(Icons.schedule),
                        title: Text('Jam kerja'),
                      ),
                    ),
                  ],
                ),
                IconButton(
                  tooltip: 'Keluar',
                  icon: const Icon(Icons.logout),
                  onPressed: () =>
                      ref.read(authControllerProvider.notifier).signOut(),
                ),
              ],
              bottom: const PreferredSize(
                preferredSize: Size.fromHeight(44),
                child: TabBar(
                  tabs: [
                    Tab(text: 'HARI INI', height: 44),
                    Tab(text: 'KARYAWAN', height: 44),
                  ],
                ),
              ),
            ),
            body: const TabBarView(children: [_AttendanceTab(), MembersTab()]),
            floatingActionButton: ListenableBuilder(
              listenable: tabs,
              builder: (context, _) => tabs.index == 1
                  ? FloatingActionButton.extended(
                      onPressed: addMember,
                      icon: const Icon(Icons.person_add_alt),
                      label: const Text('Tambah karyawan'),
                    )
                  : const SizedBox.shrink(),
            ),
          );
        },
      ),
    );
  }
}

class _AttendanceTab extends ConsumerStatefulWidget {
  const _AttendanceTab();

  @override
  ConsumerState<_AttendanceTab> createState() => _AttendanceTabState();
}

class _AttendanceTabState extends ConsumerState<_AttendanceTab> {
  DateTime _day = DateUtils.dateOnly(DateTime.now());

  Future<void> _pickDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2024),
      lastDate: DateTime.now(),
    );
    if (picked != null) setState(() => _day = picked);
  }

  @override
  Widget build(BuildContext context) {
    final report = ref.watch(dailyReportProvider(_day));

    return RefreshIndicator(
      onRefresh: () => ref.refresh(dailyReportProvider(_day).future),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
        children: [
          const PageHeading(
            'Kehadiran',
            sub: 'Siapa yang sudah absen, dan siapa yang belum.',
          ),
          const _OfficeStatus(),
          const _ScheduleStatus(),
          RaikuCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickDate,
                        icon: const Icon(
                          Icons.calendar_today_outlined,
                          size: 18,
                        ),
                        label: Text(
                          DateFormat(
                            'EEE, d MMM yyyy',
                            'id',
                          ).format(_day).toUpperCase(),
                          style: Raiku.label(size: 13, weight: FontWeight.w500),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () =>
                          ref.invalidate(dailyReportProvider(_day)),
                      child: const Text('Muat ulang'),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                StatsGrid({
                  for (final s in DayStatus.values)
                    s: report.value?.where((r) => r.status == s).length ?? 0,
                }),
                const _Legend(),
              ],
            ),
          ),
          RaikuCard(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: report.when(
              loading: () => const EmptyNote('Memuat…'),
              error: (e, _) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: MsgBlock('Gagal memuat rekap: $e', kind: MsgKind.bad),
              ),
              data: (rows) => rows.isEmpty
                  ? const EmptyNote(
                      'Belum ada karyawan aktif. Tambahkan di tab Karyawan.',
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'KARYAWAN',
                                  style: Raiku.label(color: Raiku.muted),
                                ),
                              ),
                              Text(
                                'STATUS',
                                style: Raiku.label(color: Raiku.muted),
                              ),
                            ],
                          ),
                        ),
                        ledgerDivider,
                        for (final (i, r) in rows.indexed) ...[
                          if (i > 0) ledgerDivider,
                          _LedgerRow(r),
                        ],
                      ],
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Penjelasan arti tiap status, sama dengan web.
class _Legend extends StatelessWidget {
  const _Legend();

  @override
  Widget build(BuildContext context) {
    const items = {
      DayStatus.present: 'absen masuk sebelum batas telat.',
      DayStatus.late: 'absen masuk setelah batas telat.',
      DayStatus.absent: 'terdaftar, belum absen sama sekali.',
      DayStatus.incomplete: 'sudah masuk, belum absen pulang.',
    };
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.only(top: 14),
      decoration: const BoxDecoration(border: Border(top: Raiku.line)),
      child: Column(
        children: [
          for (final e in items.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(width: 128, child: StatusPill(e.key, expand: true)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      e.value,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _LedgerRow extends StatelessWidget {
  const _LedgerRow(this.row);
  final AttendanceRow row;

  @override
  Widget build(BuildContext context) {
    String t(DateTime? d) => d == null ? '–' : DateFormat.Hm().format(d);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 44,
            child: Text(row.employeeCode, style: Raiku.number),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  row.name,
                  style: const TextStyle(
                    color: Raiku.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (row.department.isNotEmpty)
                  Text(
                    row.department,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                const SizedBox(height: 4),
                Text(
                  'MASUK ${t(row.clockIn)}   KELUAR ${t(row.clockOut)}',
                  style: Raiku.number.copyWith(
                    fontSize: 12,
                    color: Raiku.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          StatusPill(row.status),
        ],
      ),
    );
  }
}

/// Kotak lokasi kantor: peringatan kuning bila belum diatur, ringkasan bila sudah.
class _OfficeStatus extends ConsumerWidget {
  const _OfficeStatus();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final office = ref.watch(authControllerProvider).user?.company.office;
    void open() => context.push('/admin/settings/office');

    if (office == null) {
      return Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(14),
        decoration: Raiku.box(color: Raiku.signal),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Lokasi kantor belum diatur. Karyawan belum bisa absen sampai titik '
              'kantor dan radiusnya diatur.',
              style: TextStyle(
                color: Raiku.ink,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: open,
              icon: const Icon(Icons.place_outlined),
              label: const Text('Atur lokasi kantor'),
            ),
          ],
        ),
      );
    }

    return RaikuCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          const Icon(Icons.place_outlined, color: Raiku.ink),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  office.name,
                  style: const TextStyle(
                    color: Raiku.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  '${office.latitude.toStringAsFixed(5)}, ${office.longitude.toStringAsFixed(5)}',
                  style: Raiku.number.copyWith(
                    fontSize: 12,
                    color: Raiku.muted,
                  ),
                ),
                Text(
                  'RADIUS ${office.radiusMeters.round()} M',
                  style: Raiku.label(
                    color: Raiku.muted,
                    weight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          TextButton(onPressed: open, child: const Text('UBAH')),
        ],
      ),
    );
  }
}

/// Ringkasan jam kerja dan jam server, dengan tombol ubah.
class _ScheduleStatus extends ConsumerWidget {
  const _ScheduleStatus();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(authControllerProvider).user!.company.schedule;
    final z = s.zone.label;
    return RaikuCard(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          const Icon(Icons.schedule, color: Raiku.ink),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ServerTimeText(
                  schedule: s,
                  style: const TextStyle(
                    color: Raiku.ink,
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                Text(
                  'MASUK ${WorkSchedule.format(s.clockInFrom)} · '
                  'TELAT > ${WorkSchedule.format(s.lateAfter)} · '
                  'PULANG ${WorkSchedule.format(s.clockOutFrom)} $z',
                  style: Raiku.number.copyWith(
                    fontSize: 12,
                    color: Raiku.muted,
                  ),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: () => context.push('/admin/settings/schedule'),
            child: const Text('UBAH'),
          ),
        ],
      ),
    );
  }
}
