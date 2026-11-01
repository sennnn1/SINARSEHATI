import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hibari_makmur/auth/demo_auth_service.dart';
import 'package:hibari_makmur/data/app_state.dart';
import 'package:hibari_makmur/main.dart';
import 'package:hibari_makmur/models/models.dart';
import 'package:hibari_makmur/shell.dart';

Future<AppState> _bukaApp(WidgetTester tester, String email) async {
  tester.view.physicalSize = const Size(1600, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final state = AppState();
  final auth = DemoAuthService(state, jeda: Duration.zero);
  await auth.login(email, DemoAuthService.passwordDemo);
  await tester.pumpWidget(SinarSehatiApp(state: state, auth: auth));
  await tester.pumpAndSettle();
  return state;
}

Kunjungan _kunjungan({
  Duration lama = const Duration(minutes: 40),
  bool checkOut = true,
  double? lat = 5.5483,
  double? latOut,
  DateTime? masuk,
}) {
  final cin = masuk ?? DateTime.now().subtract(const Duration(days: 1));
  return Kunjungan(
    kode: 'KJ1',
    sales: 'Rina',
    outlet: 'TOKO MAJU',
    checkIn: cin,
    checkOut: checkOut ? cin.add(lama) : null,
    latIn: lat,
    lngIn: lat == null ? null : 95.3238,
    latOut: latOut ?? lat,
    lngOut: (latOut ?? lat) == null ? null : 95.3238,
  );
}

void main() {
  group('Kunjungan', () {
    test('kunjungan normal berstatus Selesai tanpa peringatan', () {
      final k = _kunjungan();
      expect(k.durasi, const Duration(minutes: 40));
      expect(k.peringatan, isEmpty);
      expect(k.status, 'Selesai');
      expect(k.tautanPeta, contains('5.5483,95.3238'));
    });

    test('kunjungan yang mencurigakan ditandai Perlu Dicek', () {
      expect(_kunjungan(lama: const Duration(minutes: 3)).peringatan.single, contains('sangat singkat'));
      // Check-out sekitar 1,6 km dari titik check-in.
      final jauh = _kunjungan(latOut: 5.5627);
      expect(jauh.jarakKeluarMasuk, greaterThan(1500));
      expect(jauh.peringatan.single, contains('dari lokasi check-in'));
      expect(_kunjungan(lat: null).peringatan.single, contains('GPS'));
      final lupa = _kunjungan(checkOut: false, masuk: DateTime.now().subtract(const Duration(hours: 10)));
      expect(lupa.peringatan.single, contains('8 jam'));
      expect(jauh.status, 'Perlu Dicek');
    });

    test('kunjungan yang sedang berjalan berstatus Berlangsung', () {
      final k = _kunjungan(checkOut: false, masuk: DateTime.now().subtract(const Duration(minutes: 20)));
      expect(k.berlangsung, isTrue);
      expect(k.durasi, isNull);
      expect(k.status, 'Berlangsung');
    });
  });

  group('Pesanan sales', () {
    test('total memperhitungkan diskon barang dan diskon pesanan', () {
      final s = AppState();
      final b = s.barang.first;
      final p = PesananSales(
        kode: 'PS1',
        tanggal: DateTime.now(),
        sales: 'Rina',
        outlet: 'TOKO MAJU',
        diskon: 1000,
        items: [
          ItemTransaksi(
              kodeBarang: b.kode, namaBarang: b.nama, satuan: b.satuan, qty: 2, harga: 10000, diskon: 10),
        ],
      );
      expect(p.subtotal, 18000);
      expect(p.total, 17000);
    });

    test('proses pesanan membuat penjualan dan mengurangi stok', () async {
      final s = AppState();
      final p = s.pesananSales.firstWhere((e) => e.baru);
      final stokAwal = {for (final i in p.items) i.kodeBarang: s.cariBarang(i.kodeBarang)!.stok};
      final total = p.total;

      final err = await s.prosesPesanan(p, statusBayar: 'Piutang', oleh: 'Budi');
      expect(err, isNull);
      expect(p.status, 'Diproses');
      expect(p.diprosesOleh, 'Budi');
      expect(p.kodePenjualan, 'PJ00001');

      final t = s.penjualan.single;
      expect(t.kode, p.kodePenjualan);
      expect(t.pihak, p.outlet);
      expect(t.status, 'Piutang');
      expect(t.total, total);
      expect(t.catatan, contains(p.kode));
      for (final i in p.items) {
        expect(s.cariBarang(i.kodeBarang)!.stok, stokAwal[i.kodeBarang]! - i.qtyDasar);
      }
      // Pesanan yang sudah diproses tidak bisa diproses atau dibatalkan lagi.
      expect(await s.prosesPesanan(p, statusBayar: 'Lunas', oleh: 'Budi'), contains('sudah diproses'));
      expect(await s.batalkanPesanan(p, oleh: 'Budi'), contains('sudah diproses'));
      expect(s.penjualan, hasLength(1));
    });

    test('proses pesanan ditolak kalau stok tidak cukup dan status tetap Baru', () async {
      final s = AppState();
      final p = s.pesananSales.firstWhere((e) => e.baru);
      s.cariBarang(p.items.first.kodeBarang)!.stok = 0;

      final err = await s.prosesPesanan(p, statusBayar: 'Lunas', oleh: 'Budi');
      expect(err, contains('Stok'));
      expect(p.status, 'Baru');
      expect(p.kodePenjualan, isNull);
      expect(s.penjualan, isEmpty);
    });

    test('batalkan pesanan tidak mengubah stok', () async {
      final s = AppState();
      final p = s.pesananSales.firstWhere((e) => e.baru);
      final stok = s.barang.map((b) => b.stok).toList();
      expect(await s.batalkanPesanan(p, oleh: 'Budi'), isNull);
      expect(p.status, 'Dibatalkan');
      expect(s.barang.map((b) => b.stok).toList(), stok);
      expect(s.penjualan, isEmpty);
    });
  });

  testWidgets('Admin memproses pesanan dari halaman Pesanan Sales', (tester) async {
    final state = await _bukaApp(tester, 'admin@sinarsehati.id');
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Pesanan Sales');
    await tester.pumpAndSettle();
    expect(find.text('Menunggu Diproses'), findsOneWidget);
    expect(find.text('2 pesanan'), findsWidgets);

    // Detail pesanan menampilkan barang dan tombol proses.
    await tester.tap(find.byTooltip('Detail Pesanan').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Pesanan PS0000'), findsOneWidget);
    expect(find.text('Proses'), findsOneWidget);
    await tester.tap(find.text('Proses'));
    await tester.pumpAndSettle();
    expect(find.text('Status Pembayaran'), findsOneWidget);
    await tester.tap(find.text('Proses jadi Penjualan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    expect(state.penjualan, hasLength(1));
    expect(state.pesananSales.where((p) => p.baru), hasLength(1));
    expect(find.textContaining('diproses menjadi penjualan PJ00001'), findsOneWidget);
  });

  testWidgets('Halaman Kunjungan Sales menandai kunjungan yang perlu dicek', (tester) async {
    await _bukaApp(tester, DemoAuthService.emailDemo);
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Kunjungan Sales');
    await tester.pumpAndSettle();
    expect(find.text('Jumlah Kunjungan'), findsOneWidget);
    expect(find.text('4'), findsWidgets);
    // Demo: satu kunjungan terlalu singkat dan satu check-out di lokasi lain.
    expect(find.text('2 kunjungan'), findsOneWidget);
    expect(find.text('Perlu Dicek'), findsWidgets);

    await tester.tap(find.byTooltip('Detail Kunjungan').first);
    await tester.pumpAndSettle();
    expect(find.text('Aktivitas'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Menu Sales hanya untuk Owner dan Admin', (tester) async {
    await _bukaApp(tester, 'sales@sinarsehati.id');
    Finder diSidebar(String t) => find.descendant(of: find.byType(Sidebar), matching: find.text(t));
    expect(diSidebar('Penjualan'), findsOneWidget);
    expect(diSidebar('Pesanan Sales'), findsNothing);
    expect(diSidebar('Kunjungan Sales'), findsNothing);
  });
}
