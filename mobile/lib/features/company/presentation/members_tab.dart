import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/raiku_widgets.dart';
import '../../auth/data/auth_repository.dart';
import '../../auth/domain/app_user.dart';
import '../application/member_providers.dart';
import 'face_photo_field.dart';

/// Daftar karyawan perusahaan, dengan tombol aktif/nonaktif.
class MembersTab extends ConsumerWidget {
  const MembersTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final members = ref.watch(membersProvider);
    return RefreshIndicator(
      onRefresh: () => ref.refresh(membersProvider.future),
      child: ListView(
        // Ruang di bawah supaya baris terakhir tidak tertutup tombol tambah.
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 96),
        children: [
          PageHeading(
            'Daftar karyawan',
            sub: members.hasValue
                ? '${members.value!.where((m) => m.active).length} aktif dari '
                      '${members.value!.length} terdaftar. Akun nonaktif tidak bisa login.'
                : 'Siapa saja yang boleh absen di perusahaan ini.',
          ),
          RaikuCard(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: members.when(
              loading: () => const EmptyNote('Memuat…'),
              error: (e, _) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: MsgBlock('Gagal memuat karyawan: $e', kind: MsgKind.bad),
              ),
              data: (list) => list.isEmpty
                  ? const EmptyNote(
                      'Belum ada karyawan. Tekan "Tambah karyawan" untuk '
                      'mendaftarkan siapa saja yang boleh absen di perusahaan ini.',
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 44,
                                child: Text(
                                  'KODE',
                                  style: Raiku.label(color: Raiku.muted),
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  'NAMA',
                                  style: Raiku.label(color: Raiku.muted),
                                ),
                              ),
                            ],
                          ),
                        ),
                        ledgerDivider,
                        for (final (i, m) in list.indexed) ...[
                          if (i > 0) ledgerDivider,
                          _MemberRow(m),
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

class _MemberRow extends ConsumerWidget {
  const _MemberRow(this.member);
  final AppUser member;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Future<void> toggle() async {
      await ref
          .read(memberRepositoryProvider)
          .setActive(member.company.id, member.email, !member.active);
      ref.invalidate(membersProvider);
    }

    final muted = Theme.of(context).textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 44,
            child: Text(member.employeeCode ?? '–', style: Raiku.number),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  member.name,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w500,
                    color: member.active ? Raiku.ink : Raiku.muted,
                  ),
                ),
                Text(
                  [
                    if (member.department.isNotEmpty) member.department,
                    member.email,
                  ].join(' · '),
                  style: muted,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    member.active
                        ? const Tag(
                            'Aktif',
                            foreground: Raiku.ok,
                            borderColor: Raiku.ok,
                          )
                        : const Tag(
                            'Nonaktif',
                            background: Raiku.paper,
                            foreground: Raiku.muted,
                          ),
                    if (!member.hasFace)
                      const Tag(
                        'Belum ada foto wajah',
                        foreground: Raiku.bad,
                        borderColor: Raiku.bad,
                      ),
                  ],
                ),
                TextButton.icon(
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 36),
                  ),
                  onPressed: () async {
                    final saved = await Navigator.of(context).push<bool>(
                      MaterialPageRoute(
                        builder: (_) => _FacePhotoPage(member: member),
                      ),
                    );
                    if (saved == true) ref.invalidate(membersProvider);
                  },
                  icon: const Icon(Icons.face_outlined, size: 18),
                  label: Text(
                    member.hasFace ? 'Ganti foto wajah' : 'Tambah foto wajah',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              textStyle: const TextStyle(
                fontFamily: Raiku.display,
                fontWeight: FontWeight.w700,
                fontSize: 13,
              ),
            ),
            onPressed: toggle,
            child: Text(member.active ? 'Nonaktifkan' : 'Aktifkan lagi'),
          ),
        ],
      ),
    );
  }
}

/// Admin mengganti foto wajah terdaftar karyawan.
class _FacePhotoPage extends ConsumerStatefulWidget {
  const _FacePhotoPage({required this.member});
  final AppUser member;

  @override
  ConsumerState<_FacePhotoPage> createState() => _FacePhotoPageState();
}

class _FacePhotoPageState extends ConsumerState<_FacePhotoPage> {
  Uint8List? _face;
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(memberRepositoryProvider).setFace(widget.member, _face!);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Foto wajah ${widget.member.name} disimpan.')),
      );
      Navigator.of(context).pop(true);
    } on AuthException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = 'Gagal menyimpan: $e');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.member;
    return Scaffold(
      appBar: AppBar(title: const Text('Foto wajah')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              PageHeading(
                '${m.employeeCode ?? ''} · ${m.name}',
                sub: 'Selfie saat absen dicocokkan dengan foto ini.',
              ),
              RaikuCard(
                child: FacePhotoField(
                  onChanged: (jpeg) => setState(() => _face = jpeg),
                ),
              ),
              if (_error != null) ...[
                MsgBlock(_error!, kind: MsgKind.bad),
                const SizedBox(height: 16),
              ],
              FilledButton(
                onPressed: _face == null || _saving ? null : _save,
                child: _saving
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Simpan foto wajah'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
