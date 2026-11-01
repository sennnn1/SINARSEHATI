import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// Titik koordinat GPS beserta akurasinya (meter).
class Koordinat {
  const Koordinat(this.lat, this.lng, {this.akurasi});

  final double lat;
  final double lng;
  final double? akurasi;

  /// "5.54830, 95.32380"
  String get teks => '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';
}

/// Membaca titik dari teks koordinat ("5.5483, 95.3238") atau tautan Google Maps
/// (".../@5.5483,95.3238,17z", "...?q=5.5483,95.3238", "...!3d5.5483!4d95.3238").
/// Null kalau tidak ada koordinat yang valid.
Koordinat? bacaKoordinat(String teks) {
  final t = teks.trim();
  const angka = r'(-?\d{1,3}(?:\.\d+)?)';
  final pola = [
    RegExp('!3d$angka!4d$angka'),
    RegExp('@$angka,\\s*$angka'),
    RegExp('[?&](?:q|query|ll)=$angka,\\s*$angka'),
    RegExp('^$angka\\s*[,; ]\\s*$angka\$'),
  ];
  for (final p in pola) {
    final m = p.firstMatch(t);
    if (m == null) continue;
    final lat = double.parse(m.group(1)!);
    final lng = double.parse(m.group(2)!);
    if (lat.abs() <= 90 && lng.abs() <= 180) return Koordinat(lat, lng);
  }
  return null;
}

/// Lokasi tidak bisa diambil; [pesan] aman ditampilkan ke pengguna.
class LokasiGagal implements Exception {
  const LokasiGagal(this.pesan);

  final String pesan;

  @override
  String toString() => pesan;
}

/// Pengambil lokasi. Di aplikasi dipakai [ambilLokasiPerangkat]; tes menggantinya
/// dengan lokasi palsu karena GPS tidak ada di lingkungan tes.
typedef AmbilLokasi = Future<Koordinat> Function();

/// Mengambil lokasi GPS perangkat (Android, Windows, dan browser). Melempar
/// [LokasiGagal] kalau GPS mati, izin ditolak, lokasi tak ditemukan, atau
/// lokasi terdeteksi palsu (aplikasi mock location).
Future<Koordinat> ambilLokasiPerangkat() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw const LokasiGagal('Layanan lokasi (GPS) perangkat mati. Nyalakan lalu coba lagi.');
    }
    var izin = await Geolocator.checkPermission();
    if (izin == LocationPermission.denied) izin = await Geolocator.requestPermission();
    if (izin == LocationPermission.denied) {
      throw const LokasiGagal('Izin lokasi ditolak. Izinkan akses lokasi untuk melakukan check-in.');
    }
    if (izin == LocationPermission.deniedForever) {
      throw const LokasiGagal('Izin lokasi diblokir. Aktifkan lagi di pengaturan browser atau aplikasi.');
    }
    final p = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 20)),
    );
    if (p.isMocked) {
      throw const LokasiGagal('Lokasi terdeteksi palsu (mock location). Matikan aplikasi lokasi palsu lalu coba lagi.');
    }
    return Koordinat(p.latitude, p.longitude, akurasi: p.accuracy);
  } on LokasiGagal {
    rethrow;
  } on TimeoutException {
    throw const LokasiGagal('Lokasi belum ditemukan dalam 20 detik. Pindah ke tempat terbuka lalu coba lagi.');
  } catch (e) {
    throw LokasiGagal('Tidak bisa mengambil lokasi: $e');
  }
}
