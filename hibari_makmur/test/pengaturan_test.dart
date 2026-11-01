import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hibari_makmur/auth/demo_auth_service.dart';
import 'package:hibari_makmur/data/app_state.dart';
import 'package:hibari_makmur/main.dart';
import 'package:hibari_makmur/models/models.dart';
import 'package:hibari_makmur/shell.dart';

void main() {
  test('Pengaturan faktur tetap sama setelah disimpan ke JSON dan dibaca lagi', () {
    final f = PengaturanFaktur(
      ukuran: 'Struk 80 mm',
      judulPenjualan: 'NOTA',
      catatanKaki: 'Terima kasih',
      tampilkanLogo: false,
      hitamPutih: true,
      rangkap: 'NCR 3 ply',
      labelLembar: ['Pembeli', 'Toko', 'Gudang'],
    );
    // Kolom jsonb Supabase kembali sebagai Map<String, dynamic> dengan List<dynamic>.
    final dibaca = PengaturanFaktur.dariMap(jsonDecode(jsonEncode(f.keMap())) as Map<String, dynamic>);
    expect(dibaca.keMap(), f.keMap());
  });

  test('Pengaturan faktur kosong atau rusak memakai nilai bawaan', () {
    final bawaan = PengaturanFaktur().keMap();
    expect(PengaturanFaktur.dariMap(const {}).keMap(), bawaan);
    final rusak = PengaturanFaktur.dariMap(const {'ukuran': 'Kertas Aneh', 'rangkap': 9, 'labelLembar': ['A']});
    expect(rusak.ukuran, 'A5');
    expect(rusak.rangkap, 'Tidak');
    expect(rusak.labelLembar, ['Pelanggan', 'Arsip Toko', 'Gudang']);
  });

  testWidgets('Form profil toko ikut berganti saat profil dimuat dari database', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState();
    final auth = DemoAuthService(state, jeda: Duration.zero);
    await auth.login(DemoAuthService.emailDemo, DemoAuthService.passwordDemo);
    await tester.pumpWidget(SinarSehatiApp(state: state, auth: auth));
    await tester.pumpAndSettle();

    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Pengaturan');
    await tester.pumpAndSettle();
    expect(find.text('Sinar Sehati'), findsWidgets);

    // Seperti muatPengaturanDariSupabase selesai setelah halaman sudah terbuka.
    state
      ..profil = ProfilToko(nama: 'TOKO DARI DATABASE', alamat: 'Jl. Merdeka 1', telepon: '0812', email: 'a@b.id')
      ..notifyListeners();
    await tester.pumpAndSettle();
    expect(find.text('TOKO DARI DATABASE'), findsOneWidget);
    expect(find.text('Jl. Merdeka 1'), findsOneWidget);
  });
}
