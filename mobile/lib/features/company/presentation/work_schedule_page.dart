import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/raiku_widgets.dart';
import '../../../core/widgets/server_time_text.dart';
import '../../auth/application/auth_controller.dart';
import '../application/member_providers.dart';
import '../domain/work_schedule.dart';

/// Admin mengatur jam absen perusahaan: kapan absen masuk dibuka, batas
/// telat, dan kapan absen pulang paling cepat. Dicek dengan jam server.
class WorkSchedulePage extends ConsumerStatefulWidget {
  const WorkSchedulePage({super.key});

  @override
  ConsumerState<WorkSchedulePage> createState() => _WorkSchedulePageState();
}

class _WorkSchedulePageState extends ConsumerState<WorkSchedulePage> {
  late WorkSchedule _s = ref
      .read(authControllerProvider)
      .user!
      .company
      .schedule;
  bool _saving = false;
  String? _error;

  Future<void> _pick(
    String title,
    int current,
    WorkSchedule Function(int minutes) apply,
  ) async {
    final picked = await showTimePicker(
      context: context,
      helpText: title.toUpperCase(),
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null) return;
    setState(() {
      _s = apply(picked.hour * 60 + picked.minute);
      _error = null;
    });
  }

  WorkSchedule _copy({
    int? inFrom,
    int? late,
    int? outFrom,
    OfficeZone? zone,
  }) => WorkSchedule(
    clockInFrom: inFrom ?? _s.clockInFrom,
    lateAfter: late ?? _s.lateAfter,
    clockOutFrom: outFrom ?? _s.clockOutFrom,
    zone: zone ?? _s.zone,
  );

  Future<void> _save() async {
    if (!_s.isValid) {
      setState(
        () => _error = 'Urutan jam harus: absen masuk dibuka ≤ batas telat < absen pulang.',
      );
      return;
    }
    final company = ref.read(authControllerProvider).user!.company;
    setState(() => _saving = true);
    try {
      await ref.read(companyRepositoryProvider).setSchedule(company.id, _s);
      await ref.read(authControllerProvider.notifier).reload();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Jam kerja disimpan.')));
      Navigator.of(context).pop(true);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final zone = _s.zone.label;

    Widget timeRow(String label, String hint, int minutes, VoidCallback onTap) {
      return InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: const TextStyle(
                        color: Raiku.ink,
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(hint, style: t.bodyMedium),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Text(
                '${WorkSchedule.format(minutes)} $zone',
                style: Raiku.number.copyWith(fontSize: 18, color: Raiku.ink),
              ),
              const SizedBox(width: 4),
              const Icon(Icons.edit_outlined, size: 18, color: Raiku.muted),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Jam kerja')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
          children: [
            RaikuCard(
              child: Row(
                children: [
                  Text('JAM SERVER', style: Raiku.label(color: Raiku.muted)),
                  const Spacer(),
                  ServerTimeText(
                    schedule: _s,
                    style: Raiku.number.copyWith(
                      fontSize: 18,
                      color: Raiku.ink,
                    ),
                  ),
                ],
              ),
            ),
            RaikuCard(
              title: 'Zona waktu kantor',
              child: SegmentedButton<OfficeZone>(
                segments: [
                  for (final z in OfficeZone.values)
                    ButtonSegment(value: z, label: Text(z.label)),
                ],
                selected: {_s.zone},
                showSelectedIcon: false,
                onSelectionChanged: (v) =>
                    setState(() => _s = _copy(zone: v.first)),
              ),
            ),
            RaikuCard(
              title: 'Jam absen',
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  timeRow(
                    'Absen masuk dibuka',
                    'Sebelum jam ini karyawan belum bisa absen masuk.',
                    _s.clockInFrom,
                    () => _pick(
                      'Absen masuk dibuka',
                      _s.clockInFrom,
                      (m) => _copy(inFrom: m),
                    ),
                  ),
                  const Divider(height: 1, color: Raiku.disabled),
                  timeRow(
                    'Batas jam masuk',
                    'Masuk setelah jam ini dihitung telat.',
                    _s.lateAfter,
                    () => _pick(
                      'Batas jam masuk',
                      _s.lateAfter,
                      (m) => _copy(late: m),
                    ),
                  ),
                  const Divider(height: 1, color: Raiku.disabled),
                  timeRow(
                    'Absen pulang paling cepat',
                    'Sebelum jam ini karyawan belum bisa absen pulang.',
                    _s.clockOutFrom,
                    () => _pick(
                      'Absen pulang paling cepat',
                      _s.clockOutFrom,
                      (m) => _copy(outFrom: m),
                    ),
                  ),
                ],
              ),
            ),
            Text(
              'Semua jam dicek dengan jam server, jadi mengubah jam di HP '
              'tidak berpengaruh.',
              style: t.bodyMedium,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              MsgBlock(_error!, kind: MsgKind.bad),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Simpan jam kerja'),
            ),
          ],
        ),
      ),
    );
  }
}
