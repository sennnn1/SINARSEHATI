import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hibari_makmur/auth/demo_auth_service.dart';
import 'package:hibari_makmur/data/app_state.dart';
import 'package:hibari_makmur/main.dart';
import 'package:hibari_makmur/models/models.dart';
import 'package:hibari_makmur/shell.dart';
import 'package:hibari_makmur/utils/lokasi.dart';

Future<AppState> _bukaApp(WidgetTester tester, String email) async {
  tester.view.physicalSize = const Size(1600, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // GPS tidak ada di tes, jadi lokasinya dipalsukan.
  final state = AppState()..ambilLokasi = () async => const Koordinat(5.5483, 95.3238, akurasi: 10);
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

  test('Check-in, aktivitas, dan check-out mengubah kunjungan', () async {
    final s = AppState();
    expect(s.kunjunganAktif('Budi Sales'), isNull);
    expect(
        await s.checkIn(
            sales: 'Budi Sales', outlet: 'TOKO MAJU', daerah: 'Banda Aceh', lokasi: const Koordinat(5.5, 95.3)),
        isNull);
    final k = s.kunjunganAktif('Budi Sales')!;
    expect(k.kode, 'KJ00005');
    expect(k.adaGps, isTrue);
    expect(k.berlangsung, isTrue);

    // Satu sales hanya boleh punya satu kunjungan berjalan.
    expect(await s.checkIn(sales: 'Budi Sales', outlet: 'KO FENDY'), contains('belum check-out'));

    expect(await s.tambahAktivitas(k, 'Cek stok'), isNull);
    expect(k.aktivitas.single.keterangan, 'Cek stok');
    expect(await s.checkOut(k, lokasi: const Koordinat(5.5, 95.3), catatan: 'Pesan 1 dus'), isNull);
    expect(k.berlangsung, isFalse);
    expect(k.catatan, 'Pesan 1 dus');
    expect(k.latOut, 5.5);

    expect(await s.checkOut(k), contains('sudah check-out'));
    expect(await s.tambahAktivitas(k, 'Terlambat'), contains('sudah check-out'));
    expect(s.kunjunganAktif('Budi Sales'), isNull);
  });

  test('Pesanan baru disimpan berstatus Baru tanpa mengubah stok', () async {
    final s = AppState();
    final b = s.barang.first;
    final stok = b.stok;
    final p = PesananSales(
      kode: s.kodePesananBaru,
      tanggal: DateTime.now(),
      sales: 'Rina Lestari',
      outlet: 'TOKO MAJU',
      items: [ItemTransaksi(kodeBarang: b.kode, namaBarang: b.nama, satuan: b.satuan, qty: 2, harga: b.hargaJual)],
    );
    expect(p.kode, 'PS00004');
    expect(await s.simpanPesananBaru(p), isNull);
    expect(s.pesananSales.first, same(p));
    expect(p.baru, isTrue);
    expect(b.stok, stok);
    expect(s.penjualan, isEmpty);
  });

  testWidgets('Sales check-out dari kunjungan yang sedang berjalan', (tester) async {
    final state = await _bukaApp(tester, 'sales@sinarsehati.id');
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Kunjungan Sales');
    await tester.pumpAndSettle();
    expect(find.textContaining('Sedang berkunjung di TOKO MAJU'), findsOneWidget);
    // Sales hanya melihat datanya sendiri, tanpa rekap seluruh sales.
    expect(find.text('Rekap per Sales'), findsNothing);

    await tester.tap(find.text('Check-out').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Lokasi didapat: 5.54830, 95.32380'), findsOneWidget);
    await tester.tap(find.text('Check-out').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    expect(state.kunjunganAktif('Rina Lestari'), isNull);
    expect(find.textContaining('Check-out berhasil'), findsOneWidget);
    expect(find.text('Check-in'), findsOneWidget);
  });

  testWidgets('Sales check-in di outlet baru menambahkannya ke Data Pelanggan', (tester) async {
    final state = await _bukaApp(tester, 'sales@sinarsehati.id');
    final aktif = state.kunjunganAktif('Rina Lestari')!;
    await state.checkOut(aktif);
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Kunjungan Sales');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Check-in').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Outlet yang dikunjungi'), 'TOKO BARU');
    await tester.pumpAndSettle();
    expect(find.textContaining('Outlet baru akan ditambahkan'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Daerah outlet baru'), 'sabang');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check-in Kunjungan')); // menutup daftar saran, bukan dialog
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check-in').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final k = state.kunjunganAktif('Rina Lestari')!;
    expect(k.outlet, 'TOKO BARU');
    expect(k.daerah, 'Sabang');
    expect(k.latIn, 5.5483);
    expect(state.cariKontak(false, 'TOKO BARU')?.daerah, 'Sabang');
    expect(find.textContaining('Sedang berkunjung di TOKO BARU'), findsOneWidget);
  });

  testWidgets('Check-in tanpa GPS dibolehkan tetapi ditandai Perlu Dicek', (tester) async {
    final state = await _bukaApp(tester, 'sales@sinarsehati.id');
    state.ambilLokasi = () async => throw const LokasiGagal('Izin lokasi ditolak.');
    await state.checkOut(state.kunjunganAktif('Rina Lestari')!);
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Kunjungan Sales');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Check-in').first);
    await tester.pumpAndSettle();
    expect(find.text('Izin lokasi ditolak.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Outlet yang dikunjungi'), 'TOKO MAJU');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check-in Kunjungan')); // menutup daftar saran, bukan dialog
    await tester.pumpAndSettle();

    // Tanpa memilih "tanpa GPS", check-in ditolak.
    await tester.tap(find.text('Check-in').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('Lokasi belum didapat'), findsOneWidget);
    await tester.tap(find.byType(Checkbox));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check-in').last);
    await tester.pumpAndSettle();

    final k = state.kunjunganAktif('Rina Lestari')!;
    expect(k.adaGps, isFalse);
    expect(k.peringatan, contains('Tidak ada data GPS saat check-in'));
  });

  testWidgets('Sales mengambil pesanan atas kunjungan yang berjalan', (tester) async {
    final state = await _bukaApp(tester, 'sales@sinarsehati.id');
    final b = state.barang.firstWhere((e) => e.nama == 'Besi Beton 10mm');
    final stok = b.stok;
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Pesanan Sales');
    await tester.pumpAndSettle();
    // Sales tidak bisa memproses atau membatalkan pesanan.
    expect(find.byTooltip('Proses jadi Penjualan'), findsNothing);
    expect(find.byTooltip('Batalkan Pesanan'), findsNothing);

    await tester.tap(find.text('Pesanan Baru'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Outlet / Pelanggan'), findsOneWidget);
    expect(find.text('Status Pembayaran'), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, 'Barang 1'), b.nama);
    await tester.pumpAndSettle();
    await tester.tap(find.text('${b.kode} — ${b.nama}').last);
    await tester.pumpAndSettle();
    // Harga mengikuti harga jual dan terkunci untuk Sales.
    expect(tester.widget<TextField>(find.widgetWithText(TextField, 'Harga / ${b.satuan}')).readOnly, isTrue);
    await tester.tap(find.text('Simpan Pesanan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final p = state.pesananSales.first;
    expect(p.kode, 'PS00004');
    expect(p.sales, 'Rina Lestari');
    expect(p.outlet, 'TOKO MAJU');
    expect(p.kodeKunjungan, 'KJ00004');
    expect(p.baru, isTrue);
    expect(p.items.single.harga, b.hargaJual);
    expect(b.stok, stok);
    expect(find.textContaining('PS00004 tersimpan'), findsOneWidget);
  });

  testWidgets('Check-in hanya untuk Sales dan Owner, admin hanya memantau', (tester) async {
    await _bukaApp(tester, 'admin@sinarsehati.id');
    Finder diSidebar(String t) => find.descendant(of: find.byType(Sidebar), matching: find.text(t));
    expect(diSidebar('Pesanan Sales'), findsOneWidget);
    expect(diSidebar('Kunjungan Sales'), findsOneWidget);
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Kunjungan Sales');
    await tester.pumpAndSettle();
    expect(find.text('Rekap per Sales'), findsOneWidget);
    expect(find.text('Kunjungan Saya'), findsNothing);
    expect(find.text('Check-in'), findsNothing);
  });

  testWidgets('Sales melihat menu Sales tetapi bukan Pembelian', (tester) async {
    await _bukaApp(tester, 'sales@sinarsehati.id');
    Finder diSidebar(String t) => find.descendant(of: find.byType(Sidebar), matching: find.text(t));
    expect(diSidebar('Penjualan'), findsOneWidget);
    expect(diSidebar('Pesanan Sales'), findsOneWidget);
    expect(diSidebar('Kunjungan Sales'), findsOneWidget);
    expect(diSidebar('Pembelian'), findsNothing);
  });
}
