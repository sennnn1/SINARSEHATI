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
