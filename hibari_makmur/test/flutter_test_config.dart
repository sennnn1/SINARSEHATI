import 'dart:async';

import 'package:hibari_makmur/widgets/peta_kunjungan.dart';

/// Dijalankan sebelum semua tes: peta tidak mengunduh gambar dari internet.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  Peta.muatUbin = false;
  await testMain();
}
