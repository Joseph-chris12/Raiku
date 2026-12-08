/// Validator form bersama.
class Validators {
  const Validators._();

  static final _email = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  static String? required(String? v, String label) =>
      (v == null || v.trim().isEmpty) ? '$label wajib diisi' : null;

  static String? email(String? v) => (v == null || !_email.hasMatch(v.trim()))
      ? 'Masukkan email yang valid'
      : null;

  static String? password(String? v) =>
      (v == null || v.length < 8) ? 'Minimal 8 karakter' : null;
}
