import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';

/// Foto tidak bisa diambil; [pesan] aman ditampilkan ke pengguna.
class FotoGagal implements Exception {
  const FotoGagal(this.pesan);

  final String pesan;

  @override
  String toString() => pesan;
}

/// Pengambil foto dari kamera. Di aplikasi Android dipakai [ambilFotoKamera];
/// tes menggantinya dengan foto palsu karena kamera tidak ada di lingkungan tes.
/// [selfie] true = kamera depan.
typedef AmbilFoto = Future<Uint8List> Function({required bool selfie});

/// Membuka kamera perangkat (bukan galeri, supaya foto benar-benar diambil di
/// tempat). Foto dikecilkan supaya hemat kuota & penyimpanan.
Future<Uint8List> ambilFotoKamera({required bool selfie}) async {
  try {
    final f = await ImagePicker().pickImage(
      source: ImageSource.camera,
      preferredCameraDevice: selfie ? CameraDevice.front : CameraDevice.rear,
      maxWidth: 1280,
      maxHeight: 1280,
      imageQuality: 60,
    );
    if (f == null) throw const FotoGagal('Foto belum diambil.');
    return await f.readAsBytes();
  } on FotoGagal {
    rethrow;
  } catch (e) {
    throw FotoGagal('Kamera tidak bisa dibuka: $e');
  }
}
