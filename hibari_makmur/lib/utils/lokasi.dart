import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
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
  if (kIsWeb) return _ambilLokasiBrowser();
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

/// Versi browser. Sengaja tidak memakai checkPermission/requestPermission milik
/// geolocator web: requestPermission di sana menganggap gagal apa pun (sinyal
/// lemah, waktu habis) sebagai "izin diblokir permanen", dan batas waktunya salah
/// satuan (mikro- dibaca mili-detik) sehingga bisa menunggu berjam-jam. Di sini
/// browser langsung diminta lokasi (browser menampilkan sendiri dialog izinnya),
/// dengan batas waktu dari sisi Dart. Kalau GPS akurat gagal, dicoba sekali lagi
/// dengan akurasi rendah (Wi-Fi/jaringan seluler) supaya laptop & HP di dalam
/// ruangan tetap dapat titik.
Future<Koordinat> _ambilLokasiBrowser() async {
  Future<Position> minta(LocationAccuracy akurasi, Duration batas) => Geolocator.getCurrentPosition(
        locationSettings: LocationSettings(accuracy: akurasi),
      ).timeout(batas);

  try {
    Position p;
    try {
      p = await minta(LocationAccuracy.high, const Duration(seconds: 15));
    } on PermissionDeniedException {
      rethrow;
    } catch (_) {
      p = await minta(LocationAccuracy.low, const Duration(seconds: 15));
    }
    return Koordinat(p.latitude, p.longitude, akurasi: p.accuracy);
  } on PermissionDeniedException {
    throw const LokasiGagal(
        'Izin lokasi ditolak browser. Ketuk ikon gembok di samping alamat web, izinkan Lokasi, lalu coba lagi.');
  } on TimeoutException {
    throw const LokasiGagal('Lokasi belum ditemukan. Pastikan GPS HP menyala, pindah ke tempat terbuka, lalu coba lagi.');
  } on PositionUpdateException {
    throw const LokasiGagal('Lokasi tidak tersedia. Pastikan GPS/lokasi HP menyala, lalu coba lagi.');
  } catch (e) {
    final teks = '$e'.toLowerCase();
    if (teks.contains('secure') || teks.contains('https')) {
      throw const LokasiGagal('Lokasi hanya bisa diambil lewat alamat https.');
    }
    if (teks.contains('denied') || teks.contains('permission')) {
      throw const LokasiGagal(
          'Izin lokasi ditolak browser. Ketuk ikon gembok di samping alamat web, izinkan Lokasi, lalu coba lagi.');
    }
    throw LokasiGagal('Tidak bisa mengambil lokasi: $e');
  }
}
