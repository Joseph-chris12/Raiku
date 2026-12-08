import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/raiku_widgets.dart';
import '../../../services/location_service.dart';
import '../../../services/maps_link/maps_link.dart';
import '../../auth/application/auth_controller.dart';
import '../application/member_providers.dart';
import '../domain/office_location.dart';

/// Admin mengatur titik kantor dan radius absen perusahaannya.
class OfficeSettingsPage extends ConsumerStatefulWidget {
  const OfficeSettingsPage({super.key});

  @override
  ConsumerState<OfficeSettingsPage> createState() => _OfficeSettingsPageState();
}

class _OfficeSettingsPageState extends ConsumerState<OfficeSettingsPage> {
  final _formKey = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _link = TextEditingController();
  final _lat = TextEditingController();
  final _lng = TextEditingController();
  double _radius = OfficeLocation.defaultRadius;

  Timer? _debounce;
  bool _locating = false;
  bool _readingLink = false;
  bool _saving = false;

  /// Hasil langkah terakhir (lokasi HP / link), ditampilkan di bawah tombolnya.
  (String, MsgKind)? _notice;

  @override
  void initState() {
    super.initState();
    final company = ref.read(authControllerProvider).user!.company;
    final office = company.office;
    if (office != null) {
      _name.text = office.name;
      _lat.text = office.latitude.toStringAsFixed(6);
      _lng.text = office.longitude.toStringAsFixed(6);
      _radius = office.radiusMeters.clamp(
        OfficeLocation.minRadius,
        OfficeLocation.maxRadius,
      );
    } else {
      _name.text = 'Kantor ${company.name}';
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    for (final c in [_name, _link, _lat, _lng]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fill(double lat, double lng) {
    _lat.text = lat.toStringAsFixed(6);
    _lng.text = lng.toStringAsFixed(6);
  }

  Future<void> _useCurrentLocation() async {
    setState(() {
      _locating = true;
      _notice = null;
    });
    try {
      final p = await ref.read(locationServiceProvider).currentPosition();
      _fill(p.latitude, p.longitude);
      setState(
        () => _notice = (
          'Lokasi HP dipakai (akurasi ±${p.accuracy.round()} m). Pastikan kamu '
              'sedang berada di kantor.',
          MsgKind.ok,
        ),
      );
    } on LocationException catch (e) {
      setState(() => _notice = (e.message, MsgKind.bad));
    } catch (e) {
      setState(() => _notice = ('Gagal mengambil lokasi: $e', MsgKind.bad));
    } finally {
      if (mounted) setState(() => _locating = false);
    }
  }

  void _onLinkChanged(String text) {
    _debounce?.cancel();
    if (!looksLikeMapsLink(text)) return;
    _debounce = Timer(const Duration(milliseconds: 400), () => _readLink(text));
  }

  Future<void> _pasteLink() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) return;
    _link.text = text;
    await _readLink(text);
  }

  Future<void> _readLink(String text) async {
    setState(() {
      _readingLink = true;
      _notice = null;
    });
    try {
      final parsed = await readMapsLink(text);
      _fill(parsed.latitude!, parsed.longitude!);
      final place = parsed.name;
      setState(
        () => _notice = (
          place == null
              ? 'Koordinat diambil dari link.'
              : 'Koordinat "$place" diambil dari link.',
          MsgKind.ok,
        ),
      );
    } on MapsLinkException catch (e) {
      setState(() => _notice = (e.message, MsgKind.bad));
    } finally {
      if (mounted) setState(() => _readingLink = false);
    }
  }

  static double? _parseCoord(String? v) =>
      double.tryParse((v ?? '').trim().replaceAll(',', '.'));

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final company = ref.read(authControllerProvider).user!.company;
    final office = OfficeLocation(
      name: _name.text.trim(),
      latitude: _parseCoord(_lat.text)!,
      longitude: _parseCoord(_lng.text)!,
      radiusMeters: _radius,
    );
    setState(() => _saving = true);
    try {
      await ref.read(companyRepositoryProvider).setOffice(company.id, office);
      await ref.read(authControllerProvider.notifier).reload();
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Lokasi kantor disimpan.')));
      Navigator.of(context).pop(true);
    } catch (e) {
      setState(() => _notice = ('Gagal menyimpan: $e', MsgKind.bad));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final hasOffice =
        ref.watch(authControllerProvider).user?.company.office != null;
    const spinner = SizedBox.square(
      dimension: 18,
      child: CircularProgressIndicator(strokeWidth: 2),
    );

    String? coordValidator(String? v, {required bool isLat}) {
      final d = _parseCoord(v);
      if (d == null) {
        return 'Isi angka, mis. ${isLat ? '-6.175392' : '106.827153'}';
      }
      if (isLat ? d.abs() > 90 : d.abs() > 180) {
        return isLat ? 'Lintang harus -90 s/d 90' : 'Bujur harus -180 s/d 180';
      }
      return null;
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Lokasi kantor')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const PageHeading(
                  'Lokasi kantor',
                  sub: 'Karyawan hanya bisa absen di dalam radius titik ini.',
                ),
                if (!hasOffice) ...[
                  const MsgBlock(
                    'Lokasi kantor belum diatur. Sampai diatur, karyawan belum bisa absen.',
                    kind: MsgKind.warn,
                  ),
                  const SizedBox(height: 16),
                ],
                RaikuCard(
                  title: 'Ambil titik',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('Pilih salah satu:', style: t.bodyMedium),
                      const SizedBox(height: 12),
                      OutlinedButton.icon(
                        onPressed: _locating ? null : _useCurrentLocation,
                        icon: _locating
                            ? spinner
                            : const Icon(Icons.my_location),
                        label: const Text('Pakai lokasi saya sekarang'),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Pakai ini kalau kamu sedang di kantor.',
                        style: t.bodyMedium,
                      ),
                      const SizedBox(height: 20),
                      TextFormField(
                        controller: _link,
                        keyboardType: TextInputType.url,
                        onChanged: _onLinkChanged,
                        decoration: InputDecoration(
                          labelText: 'Link Google Maps',
                          hintText: 'Tempel link di sini',
                          suffixIcon: _readingLink
                              ? const Padding(
                                  padding: EdgeInsets.all(14),
                                  child: spinner,
                                )
                              : IconButton(
                                  tooltip: 'Tempel',
                                  icon: const Icon(Icons.content_paste),
                                  onPressed: _pasteLink,
                                ),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Di Google Maps: tekan lama titik kantor, lalu Bagikan, lalu Salin link.',
                        style: t.bodyMedium,
                      ),
                      if (_notice != null) ...[
                        const SizedBox(height: 12),
                        MsgBlock(_notice!.$1, kind: _notice!.$2),
                      ],
                    ],
                  ),
                ),
                RaikuCard(
                  title: 'Titik dan radius',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextFormField(
                        controller: _name,
                        textCapitalization: TextCapitalization.words,
                        decoration: const InputDecoration(
                          labelText: 'Nama lokasi',
                        ),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Isi nama lokasi'
                            : null,
                      ),
                      const SizedBox(height: 20),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _lat,
                              style: Raiku.number.copyWith(fontSize: 15),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    signed: true,
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Lintang (lat)',
                              ),
                              validator: (v) => coordValidator(v, isLat: true),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextFormField(
                              controller: _lng,
                              style: Raiku.number.copyWith(fontSize: 15),
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    signed: true,
                                    decimal: true,
                                  ),
                              decoration: const InputDecoration(
                                labelText: 'Bujur (lng)',
                              ),
                              validator: (v) {
                                final err = coordValidator(v, isLat: false);
                                if (err != null) return err;
                                final lat = _parseCoord(_lat.text);
                                if (lat != null &&
                                    !OfficeLocation.isValidCoordinate(
                                      lat,
                                      _parseCoord(v)!,
                                    )) {
                                  return 'Titik 0,0 tidak valid';
                                }
                                return null;
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Text(
                            'RADIUS ABSEN',
                            style: Raiku.label(color: Raiku.muted),
                          ),
                          const Spacer(),
                          Text(
                            '${_radius.round()} M',
                            style: Raiku.label(size: 14),
                          ),
                        ],
                      ),
                      Slider(
                        value: _radius,
                        min: OfficeLocation.minRadius,
                        max: OfficeLocation.maxRadius,
                        divisions:
                            ((OfficeLocation.maxRadius -
                                        OfficeLocation.minRadius) /
                                    10)
                                .round(),
                        label: '${_radius.round()} m',
                        activeColor: Raiku.accentDeep,
                        inactiveColor: Raiku.disabled,
                        onChanged: (v) => setState(() => _radius = v),
                      ),
                      Text(
                        'GPS HP bisa meleset 10–50 m, terutama di dalam gedung. '
                        '100–200 m biasanya cukup untuk satu gedung.',
                        style: t.bodyMedium,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 4),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving ? spinner : const Text('Simpan lokasi'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
