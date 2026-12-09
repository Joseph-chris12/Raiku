import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/validators.dart';
import '../../../core/widgets/raiku_widgets.dart';
import '../../auth/application/auth_controller.dart';
import '../../auth/data/auth_repository.dart';
import '../application/member_providers.dart';
import 'face_photo_field.dart';

/// Admin mendaftarkan karyawan baru ke perusahaannya: foto wajah dulu
/// (dicocokkan dengan selfie saat absen, supaya tidak bisa titip absen),
/// lalu data akun.
class AddMemberPage extends ConsumerStatefulWidget {
  const AddMemberPage({super.key});

  @override
  ConsumerState<AddMemberPage> createState() => _AddMemberPageState();
}

class _AddMemberPageState extends ConsumerState<AddMemberPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _email = TextEditingController();
  final _department = TextEditingController();
  final _password = TextEditingController();
  Uint8List? _face;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    for (final c in [_name, _email, _department, _password]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    final formOk = _formKey.currentState!.validate();
    if (_face == null) {
      setState(
        () => _error = 'Ambil atau unggah foto wajah karyawan terlebih dahulu.',
      );
      return;
    }
    if (!formOk) return;
    final admin = ref.read(authControllerProvider).user!;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final member = await ref
          .read(memberRepositoryProvider)
          .addMember(
            companyId: admin.company.id,
            name: _name.text,
            email: _email.text,
            password: _password.text,
            facePhoto: _face!,
            department: _department.text,
          );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${member.name} terdaftar sebagai ${member.employeeCode}.',
          ),
        ),
      );
      Navigator.of(context).pop(true);
    } on AuthException catch (e) {
      setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final company = ref.watch(authControllerProvider).user?.company.name ?? '';
    return Scaffold(
      appBar: AppBar(title: const Text('Tambah karyawan')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeading(
                  'Karyawan baru',
                  sub:
                      'Karyawan ini bisa absen di $company. Kode karyawan dibuat otomatis.',
                ),
                RaikuCard(
                  title: '1 · Foto wajah',
                  child: FacePhotoField(
                    onChanged: (jpeg) => setState(() {
                      _face = jpeg;
                      if (jpeg != null) _error = null;
                    }),
                  ),
                ),
                RaikuCard(
                  title: '2 · Data karyawan',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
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
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Email karyawan',
                        ),
                        validator: Validators.email,
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: _department,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.next,
                        decoration: const InputDecoration(
                          labelText: 'Departemen',
                          hintText: 'Opsional',
                        ),
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: _password,
                        obscureText: true,
                        onFieldSubmitted: (_) => _submit(),
                        decoration: const InputDecoration(
                          labelText: 'Kata sandi awal',
                          helperText:
                              'Berikan ke karyawan untuk login pertama kali.',
                        ),
                        validator: Validators.password,
                      ),
                    ],
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 4),
                  MsgBlock(_error!, kind: MsgKind.bad),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Daftarkan'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
