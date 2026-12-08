import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/raiku_widgets.dart';

/// Layar pertama: daftarkan perusahaan baru, atau masuk ke akun yang ada.
class WelcomePage extends StatelessWidget {
  const WelcomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const RaikuBrand(large: true, tagline: 'Absen kantor'),
                  const SizedBox(height: 28),
                  Text(
                    'Absen dengan wajah dan lokasi.',
                    style: t.headlineMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Karyawan absen dari HP di area kantor. Admin melihat siapa yang '
                    'hadir, telat, atau belum datang.',
                    style: t.bodyMedium,
                  ),
                  const SizedBox(height: 32),
                  _ChoiceBox(
                    index: '01',
                    title: 'Buat baru',
                    subtitle: 'Daftarkan perusahaan dan akun admin.',
                    onTap: () => context.push('/register'),
                    primary: true,
                  ),
                  const SizedBox(height: 12),
                  _ChoiceBox(
                    index: '02',
                    title: 'Masuk',
                    subtitle: 'Sudah punya akun admin atau karyawan.',
                    onTap: () => context.push('/login'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ChoiceBox extends StatefulWidget {
  const _ChoiceBox({
    required this.index,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.primary = false,
  });

  final String index;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final bool primary;

  @override
  State<_ChoiceBox> createState() => _ChoiceBoxState();
}

class _ChoiceBoxState extends State<_ChoiceBox> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    // Sama seperti tombol web: aksen → hitam saat ditekan; putih → kertas.
    final bg = widget.primary
        ? (_pressed ? Raiku.ink : Raiku.accent)
        : (_pressed ? Raiku.paper : Raiku.surface);
    final onDark = widget.primary && _pressed;
    final fg = onDark ? Colors.white : Raiku.ink;
    final sub = onDark
        ? Colors.white.withValues(alpha: 0.85)
        : (widget.primary ? Raiku.ink.withValues(alpha: 0.75) : Raiku.muted);

    return Semantics(
      button: true,
      label: '${widget.title}. ${widget.subtitle}',
      child: GestureDetector(
        onTapDown: (_) => setState(() => _pressed = true),
        onTapCancel: () => setState(() => _pressed = false),
        onTapUp: (_) => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 80),
          transform: Matrix4.translationValues(0, _pressed ? 1 : 0, 0),
          decoration: Raiku.box(color: bg),
          padding: const EdgeInsets.fromLTRB(18, 16, 16, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text(
                    widget.index,
                    style: Raiku.label(color: sub, weight: FontWeight.w500),
                  ),
                  const Spacer(),
                  Icon(Icons.arrow_forward, color: fg, size: 22),
                ],
              ),
              const SizedBox(height: 18),
              Text(
                widget.title,
                style: TextStyle(
                  fontSize: 26,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.5,
                  color: fg,
                  height: 1.1,
                ),
              ),
              const SizedBox(height: 4),
              Text(widget.subtitle, style: TextStyle(fontSize: 14, color: sub)),
            ],
          ),
        ),
      ),
    );
  }
}
