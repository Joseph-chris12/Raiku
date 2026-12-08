import 'package:flutter/material.dart';

import '../../features/attendance/domain/attendance_record.dart';
import '../theme/app_theme.dart';

/// Logo teks "RAIKU" + tagline mono (padanan `.brand`).
class RaikuBrand extends StatelessWidget {
  const RaikuBrand({
    super.key,
    this.tagline = 'Presensi wajah',
    this.large = false,
  });
  final String tagline;
  final bool large;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        _Mark(size: large ? 28 : 18),
        SizedBox(width: large ? 12 : 8),
        Text(
          'RAIKU',
          style: TextStyle(
            fontFamily: Raiku.display,
            fontWeight: FontWeight.w700,
            fontSize: large ? 30 : 20,
            letterSpacing: large ? 1.4 : 0.8,
            color: Raiku.ink,
          ),
        ),
        SizedBox(width: large ? 12 : 10),
        Flexible(
          child: Text(
            tagline.toUpperCase(),
            style: Raiku.label(color: Raiku.muted, weight: FontWeight.w500),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

/// Ikon kotak hitam dengan sudut biru, sama dengan favicon web.
class _Mark extends StatelessWidget {
  const _Mark({required this.size});
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      color: Raiku.ink,
      alignment: Alignment.bottomRight,
      padding: EdgeInsets.all(size * 0.19),
      child: Container(
        width: size * 0.25,
        height: size * 0.25,
        color: Raiku.accent,
      ),
    );
  }
}

/// Judul halaman + kalimat penjelas (padanan `h1` + `.sub`).
class PageHeading extends StatelessWidget {
  const PageHeading(this.title, {super.key, this.sub});
  final String title;
  final String? sub;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: t.headlineMedium),
        if (sub != null) ...[
          const SizedBox(height: 6),
          Text(sub!, style: t.bodyMedium),
        ],
        const SizedBox(height: 20),
      ],
    );
  }
}

/// Kotak putih bergaris (padanan `.card`).
class RaikuCard extends StatelessWidget {
  const RaikuCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.title,
  });
  final Widget child;
  final EdgeInsetsGeometry padding;
  final String? title;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 16),
      decoration: Raiku.box(),
      padding: padding,
      child: title == null
          ? child
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(title!, style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                child,
              ],
            ),
    );
  }
}

/// Stempel status kehadiran (padanan `.pill.present` dst).
class StatusPill extends StatelessWidget {
  const StatusPill(this.status, {super.key, this.expand = false});
  final DayStatus status;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, line) = switch (status) {
      DayStatus.present => (Raiku.surface, Raiku.ok, Raiku.ok),
      DayStatus.late => (Raiku.badBg, Raiku.bad, Raiku.bad),
      DayStatus.absent => (Raiku.ink, Colors.white, Raiku.border),
      DayStatus.incomplete => (Raiku.paper, Raiku.muted, Raiku.border),
    };
    return Tag(
      status.label,
      background: bg,
      foreground: fg,
      borderColor: line,
      expand: expand,
    );
  }
}

/// Stempel kecil mono huruf besar dengan warna bebas.
class Tag extends StatelessWidget {
  const Tag(
    this.text, {
    super.key,
    this.background = Raiku.surface,
    this.foreground = Raiku.ink,
    this.borderColor = Raiku.border,
    this.expand = false,
  });
  final String text;
  final Color background;
  final Color foreground;
  final Color borderColor;

  /// Isi lebar induk dengan teks di tengah (dipakai di legenda).
  final bool expand;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: expand ? double.infinity : null,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: Raiku.box(color: background, borderColor: borderColor),
      child: Text(
        text.toUpperCase(),
        textAlign: TextAlign.center,
        style: Raiku.label(color: foreground),
      ),
    );
  }
}

/// Ringkasan empat kotak angka (padanan `.stats`): 2×2 di HP.
class StatsGrid extends StatelessWidget {
  const StatsGrid(this.counts, {super.key});
  final Map<DayStatus, int> counts;

  @override
  Widget build(BuildContext context) {
    Widget cell(DayStatus s) => Expanded(
      child: Container(
        color: Raiku.surface,
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${counts[s] ?? 0}',
              style: const TextStyle(
                color: Raiku.ink,
                fontSize: 34,
                height: 1.1,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.7,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            Text(
              s.label.toUpperCase(),
              style: Raiku.label(color: Raiku.muted, weight: FontWeight.w500),
            ),
          ],
        ),
      ),
    );

    // Garis 1px di antara sel dibuat dari latar hitam yang mengintip di celah.
    return Container(
      decoration: Raiku.box(color: Raiku.border),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          IntrinsicHeight(
            child: Row(
              children: [
                cell(DayStatus.present),
                const SizedBox(width: 1),
                cell(DayStatus.late),
              ],
            ),
          ),
          const SizedBox(height: 1),
          IntrinsicHeight(
            child: Row(
              children: [
                cell(DayStatus.absent),
                const SizedBox(width: 1),
                cell(DayStatus.incomplete),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

enum MsgKind { ok, warn, bad, info }

/// Blok pesan datar (padanan `.msg.ok/.warn/.bad`): teksnya selalu menjelaskan
/// apa yang terjadi.
class MsgBlock extends StatelessWidget {
  const MsgBlock(this.text, {super.key, this.kind = MsgKind.info});
  final String text;
  final MsgKind kind;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, line) = switch (kind) {
      MsgKind.ok => (Raiku.surface, Raiku.ok, Raiku.ok),
      MsgKind.warn => (Raiku.signal, Raiku.ink, Raiku.border),
      MsgKind.bad => (Raiku.badBg, Raiku.bad, Raiku.bad),
      MsgKind.info => (Raiku.surface, Raiku.ink, Raiku.border),
    };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: Raiku.box(color: bg, borderColor: line),
      child: Text(
        text,
        style: TextStyle(color: fg, fontSize: 14, fontWeight: FontWeight.w500),
      ),
    );
  }
}

/// Teks kosong di tengah (padanan `.empty`).
class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodyMedium,
    ),
  );
}

/// Baris pemisah tipis antarbaris tabel.
const ledgerDivider = Divider(height: 1, thickness: 1, color: Raiku.border);
