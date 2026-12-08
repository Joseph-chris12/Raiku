import 'dart:io';

import 'maps_link.dart' show MapsLinkException, isShortMapsLink;

/// Ikuti redirect maps.app.goo.gl / goo.gl/maps sampai dapat URL google.com/maps.
Future<Uri?> resolveShortLink(Uri uri) async {
  final client = HttpClient()
    ..userAgent = 'Mozilla/5.0'
    ..connectionTimeout = const Duration(seconds: 10);
  try {
    for (var i = 0; i < 5 && isShortMapsLink(uri); i++) {
      final req = await client.getUrl(uri);
      req.followRedirects = false;
      final res = await req.close();
      await res.drain<void>();
      final location = res.headers.value(HttpHeaders.locationHeader);
      if (location == null) break;
      uri = uri.resolve(location);
    }
    if (isShortMapsLink(uri)) {
      throw const MapsLinkException(
        'Link pendek tidak bisa dibuka. Coba salin ulang link-nya.',
      );
    }
    return uri;
  } on IOException {
    throw const MapsLinkException(
      'Gagal membuka link. Periksa koneksi internet lalu coba lagi.',
    );
  } finally {
    client.close();
  }
}
