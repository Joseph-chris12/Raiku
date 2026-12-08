import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/validators.dart';
import '../../../core/widgets/raiku_widgets.dart';
import '../application/auth_controller.dart';
import '../data/auth_repository.dart';

/// Daftar perusahaan baru; pendaftar menjadi admin perusahaan tersebut.
class RegisterCompanyPage extends ConsumerStatefulWidget {
  const RegisterCompanyPage({super.key});

  @override
  ConsumerState<RegisterCompanyPage> createState() =>
      _RegisterCompanyPageState();
}

class _RegisterCompanyPageState extends ConsumerState<RegisterCompanyPage> {
  final _formKey = GlobalKey<FormState>();
  final _company = TextEditingController();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_company, _name, _email, _password, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      // Router akan membawa admin ke halamannya setelah state berubah.
      await ref
          .read(authControllerProvider.notifier)
          .registerCompany(
            companyName: _company.text,
            adminName: _name.text,
            email: _email.text,
            password: _password.text,
          );
    } on AuthException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Buat baru')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const PageHeading(
                  'Perusahaan baru',
                  sub: 'Data absen setiap perusahaan terpisah. Kamu menjadi admin-nya.',
                ),
                RaikuCard(
                  title: 'Perusahaan',
                  child: TextFormField(
                    controller: _company,
                    textCapitalization: TextCapitalization.words,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Nama perusahaan',
                    ),
                    validator: (v) => Validators.required(v, 'Nama perusahaan'),
                  ),
                ),
                RaikuCard(
                  title: 'Akun admin',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Admin bisa mendaftarkan karyawan dan melihat rekap absen.',
                        style: theme.textTheme.bodyMedium,
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: _name,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Nama lengkap',
                        ),
                        validator: (v) => Validators.required(v, 'Nama'),
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        autofillHints: const [AutofillHints.email],
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Email admin',
                        ),
                        validator: Validators.email,
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: _password,
                        obscureText: true,
                        autofillHints: const [AutofillHints.newPassword],
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Kata sandi',
                        ),
                        validator: Validators.password,
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: _confirm,
                        obscureText: true,
                        onFieldSubmitted: (_) => _submit(),
                        decoration: const InputDecoration(
                          labelText: 'Ulangi kata sandi',
                        ),
                        validator: (v) => v != _password.text
                            ? 'Kata sandi tidak sama'
                            : null,
                      ),
                    ],
                  ),
                ),
                if (_error != null) ...[
                  MsgBlock(_error!, kind: MsgKind.bad),
                  const SizedBox(height: 16),
                ],
                const SizedBox(height: 4),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Daftar & masuk'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
