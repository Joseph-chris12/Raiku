// Membaca koordinat dari link Google Maps tanpa API key.
// Logika parsing diadaptasi dari skill flutter-maps-link-autofill; bagian
// Places API (alamat, jam buka, dsb) tidak dipakai karena kita hanya butuh
// titik kantor.
import 'maps_link_resolver_stub.dart'
    if (dart.library.io) 'maps_link_resolver_io.dart'
    as resolver;

class ParsedMapsLink {
  const ParsedMapsLink({this.name, this.latitude, this.longitude});
  final String? name;
  final double? latitude;
  final double? longitude;
  bool get hasCoordinates => latitude != null && longitude != null;
}

class MapsLinkException implements Exception {
  const MapsLinkException(this.message);
  final String message;
  @override
  String toString() => message;
}

bool looksLikeMapsLink(String text) {
  final t = text.trim().toLowerCase();
  return t.contains('google.com/maps') ||
      t.contains('maps.google.') ||
      t.contains('goo.gl') ||
      t.startsWith('geo:');
}

bool isShortMapsLink(Uri uri) =>
    uri.host.endsWith('goo.gl') || uri.host == 'g.co';

/// Link (pendek atau panjang) → nama tempat + koordinat.
/// Melempar [MapsLinkException] dengan pesan yang bisa ditampilkan.
Future<ParsedMapsLink> readMapsLink(String link) async {
  var uri = Uri.tryParse(link.trim());
  if (uri == null || (!uri.hasScheme && !link.contains('/'))) {
    throw const MapsLinkException('Itu bukan link Google Maps.');
  }
  if (isShortMapsLink(uri)) {
    final resolved = await resolver.resolveShortLink(uri);
    if (resolved == null) {
      throw const MapsLinkException(
        'Link pendek (maps.app.goo.gl) tidak bisa dibuka di versi web. Buka '
        'link itu di browser, lalu salin alamat lengkap dari address bar.',
      );
    }
    uri = resolved;
  }
  final parsed = parseMapsUrl(uri);
  if (!parsed.hasCoordinates) {
    throw const MapsLinkException(
      'Koordinat tidak ditemukan di link ini. Di Google Maps, tekan lama titik '
      'kantor sampai muncul pin, lalu bagikan link-nya.',
    );
  }
  return parsed;
}

/// Ambil nama tempat dan koordinat dari URL Google Maps.
ParsedMapsLink parseMapsUrl(Uri uri) {
  String? name;
  double? lat, lng;

  // /maps/place/Nama+Tempat/@-6.98,110.41,17z/data=...
  final segs = uri.pathSegments;
  final i = segs.indexOf('place');
  if (i != -1 && i + 1 < segs.length && !segs[i + 1].startsWith('@')) {
    name = Uri.decodeComponent(segs[i + 1].replaceAll('+', ' ')).trim();
  }

  final full = Uri.decodeFull(uri.toString());
  const num = r'(-?\d+(?:\.\d+)?)';

  // !3d..!4d.. = titik tempatnya sendiri, lebih akurat dari @ (tengah layar).
  final pin = RegExp('!3d$num!4d$num').firstMatch(full);
  final at = RegExp('@$num,$num').firstMatch(full);
  final m = pin ?? at;
  if (m != null) {
    lat = double.parse(m.group(1)!);
    lng = double.parse(m.group(2)!);
  }

  // ?q=-6.98,110.41  ?query=..  ?ll=..  ?destination=..  atau geo:-6.98,110.41
  final coord = RegExp('^\\s*$num\\s*,\\s*$num');
  for (final key in ['q', 'query', 'll', 'center', 'destination']) {
    final v = uri.queryParameters[key];
    if (v == null || v.isEmpty) continue;
    final c = coord.firstMatch(v);
    if (c != null) {
      lat ??= double.parse(c.group(1)!);
      lng ??= double.parse(c.group(2)!);
    } else if (key == 'q' || key == 'query') {
      name ??= v.trim();
    }
  }
  if (uri.scheme == 'geo') {
    final c = coord.firstMatch(uri.path);
    if (c != null) {
      lat ??= double.parse(c.group(1)!);
      lng ??= double.parse(c.group(2)!);
    }
  }

  if (lat != null && (lat.abs() > 90 || lng!.abs() > 180)) lat = lng = null;
  return ParsedMapsLink(name: name, latitude: lat, longitude: lng);
}
