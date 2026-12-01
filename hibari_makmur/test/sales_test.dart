import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hibari_makmur/auth/demo_auth_service.dart';
import 'package:hibari_makmur/data/app_state.dart';
import 'package:hibari_makmur/main.dart';
import 'package:hibari_makmur/models/models.dart';
import 'package:hibari_makmur/pages/kunjungan_aksi.dart';
import 'package:hibari_makmur/pages/kunjungan_sales_page.dart';
import 'package:hibari_makmur/pages/pesanan_sales_page.dart' show LinkPenjualan;
import 'package:hibari_makmur/pages/transaksi_page.dart' show DetailTransaksiDialog;
import 'package:hibari_makmur/shell.dart';
import 'package:hibari_makmur/utils/lokasi.dart';
import 'package:hibari_makmur/widgets/peta_kunjungan.dart';

/// Gambar PNG 1x1 piksel sebagai pengganti foto kamera di tes.
final _foto = Uint8List.fromList(const [
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52, //
  0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
  0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
  0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99, 0x3D, 0x1D, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45,
  0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
]);

/// Faktur penjualan Piutang Rp 100.000 untuk tes penagihan.
Transaksi _piutang(AppState s) {
  final b = s.barang.first;
  final t = Transaksi(
    kode: 'PJ99999',
    tanggal: DateTime.now(),
    pihak: s.pelanggan.firstWhere((k) => k.nama != 'UMUM').nama,
    items: [ItemTransaksi(kodeBarang: b.kode, namaBarang: b.nama, satuan: b.satuan, qty: 10, harga: 10000)],
    status: 'Piutang',
    jatuhTempo: DateTime.now().add(const Duration(days: 30)),
  );
  s.penjualan.add(t);
  return t;
}

/// Mengambil foto selfie di dialog check-in (kamera dipalsukan).
Future<void> _ambilFoto(WidgetTester tester) async {
  for (final t in ['Ambil Foto Selfie']) {
    await tester.ensureVisible(find.text(t));
    await tester.pumpAndSettle();
    await tester.tap(find.text(t));
    await tester.pumpAndSettle();
  }
}

Future<AppState> _bukaApp(WidgetTester tester, String email) async {
  tester.view.physicalSize = const Size(1600, 1100);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  // GPS tidak ada di tes, jadi lokasinya dipalsukan.
  final state = AppState()
    ..ambilLokasi = (() async => const Koordinat(5.5483, 95.3238, akurasi: 10))
    // Kamera juga tidak ada di tes.
    ..ambilFoto = (({required bool selfie}) async => _foto);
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
    await tester.ensureVisible(find.byTooltip('Detail Pesanan').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Detail Pesanan').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('Pesanan PS0000'), findsOneWidget);
    expect(find.text('Proses'), findsOneWidget);
    await tester.tap(find.text('Proses'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Pembayaran dari sales'), findsOneWidget);
    await tester.tap(find.text('Kirim / Proses jadi Penjualan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    expect(state.penjualan, hasLength(1));
    expect(state.pesananSales.where((p) => p.baru), hasLength(1));
    expect(find.textContaining('dikirim sebagai penjualan PJ00001'), findsOneWidget);

    // Penjualan dari pesanan mencatat sales yang mengambil pesanannya.
    final pj = state.penjualan.single;
    final sales = state.salesPenjualan(pj)!;
    expect(sales.nama, state.pesananSales.firstWhere((p) => p.kodePenjualan == pj.kode).sales);
    expect(state.teksSalesPenjualan(pj), contains(sales.nama));

    // Nomor penjualan di tabel bisa ditekan untuk langsung membuka fakturnya.
    final link = find.widgetWithText(LinkPenjualan, 'PJ00001');
    await tester.ensureVisible(link);
    await tester.pumpAndSettle();
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.byType(DetailTransaksiDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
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

    // Peta baru tampil setelah tombol Peta ditekan.
    expect(find.byType(PetaKunjungan), findsNothing);
    await tester.tap(find.text('Peta'));
    await tester.pumpAndSettle();
    expect(find.byType(PetaKunjungan), findsOneWidget);
    await tester.tap(find.text('Tutup'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Detail Kunjungan').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Detail Kunjungan').first);
    await tester.pumpAndSettle();
    expect(find.text('Aktivitas'), findsOneWidget);
    expect(find.byType(PetaSatuKunjungan), findsNothing);
    await tester.ensureVisible(find.text('Lihat Peta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lihat Peta'));
    await tester.pumpAndSettle();
    expect(find.byType(PetaSatuKunjungan), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Check-in dalam radius outlet, aktivitas, dan check-out setelah 10 menit', () async {
    final s = AppState();
    const dekat = Koordinat(5.5486, 95.3240); // sekitar 40 m dari TOKO MAJU
    expect(s.kunjunganAktif('Budi Sales'), isNull);
    expect(await s.checkIn(fotoSelfie: _foto, sales: 'Budi Sales', outlet: 'TOKO MAJU', kodePelanggan: 'PLG001', lokasi: dekat),
        isNull);
    final k = s.kunjunganAktif('Budi Sales')!;
    expect(k.kode, 'KJ00005');
    expect(k.outlet, 'TOKO MAJU');
    expect(k.daerah, 'Banda Aceh');
    expect(k.latIn, 5.5486);

    // Satu sales hanya boleh punya satu kunjungan berjalan.
    expect(await s.checkIn(fotoSelfie: _foto, sales: 'Budi Sales', outlet: 'KO FENDY', kodePelanggan: 'PLG005', lokasi: dekat),
        contains('belum check-out'));

    expect(await s.tambahAktivitas(k, 'Cek stok'), isNull);
    expect(k.aktivitas.single.keterangan, 'Cek stok');

    // Belum 10 menit: check-out ditolak.
    expect(await s.checkOut(k, lokasi: dekat), contains('10 menit'));
    expect(k.berlangsung, isTrue);
    expect(k.sisaSebelumCheckOut(), greaterThan(const Duration(minutes: 9)));
    expect(k.sisaSebelumCheckOut(k.checkIn.add(const Duration(minutes: 11))), Duration.zero);

    // Kunjungan Rina di demo sudah berjalan 45 menit: boleh check-out.
    final rina = s.kunjunganAktif('Rina Lestari')!;
    expect(await s.checkOut(rina, lokasi: dekat, catatan: 'Pesan 1 dus'), isNull);
    expect(rina.berlangsung, isFalse);
    expect(rina.catatan, 'Pesan 1 dus');
    expect(rina.latOut, 5.5486);
    expect(await s.checkOut(rina), contains('sudah check-out'));
    expect(await s.tambahAktivitas(rina, 'Terlambat'), contains('sudah check-out'));
  });

  test('Check-in ditolak di luar radius 100 m, tanpa GPS, atau outlet tanpa titik', () async {
    final s = AppState();
    // Sekitar 1,6 km dari TOKO MAJU.
    expect(await s.checkIn(fotoSelfie: _foto, sales: 'Budi', outlet: 'TOKO MAJU', kodePelanggan: 'PLG001',
            lokasi: const Koordinat(5.5627, 95.3238)),
        allOf(contains('radius 100 m'), contains('m dari TOKO MAJU')));
    expect(await s.checkIn(fotoSelfie: _foto, sales: 'Budi', outlet: 'TOKO MAJU', kodePelanggan: 'PLG001'), contains('GPS wajib'));
    // BANGUN JAYA belum punya titik lokasi.
    expect(await s.checkIn(fotoSelfie: _foto, sales: 'Budi', outlet: 'BANGUN JAYA', kodePelanggan: 'PLG002',
            lokasi: const Koordinat(3.59, 98.67)),
        contains('belum punya titik lokasi'));
    // Nama outlet yang sudah terdaftar tidak boleh didaftarkan ulang sebagai outlet baru.
    expect(await s.checkIn(fotoSelfie: _foto, sales: 'Budi', outlet: 'toko maju', lokasi: const Koordinat(5.5483, 95.3238)),
        contains('sudah terdaftar'));
    expect(s.kunjunganAktif('Budi'), isNull);
  });

  test('Titik lokasi dibaca dari koordinat atau tautan Google Maps', () {
    for (final teks in [
      '5.5483, 95.3238',
      '5.5483,95.3238',
      'https://www.google.com/maps/@5.5483,95.3238,17z',
      'https://maps.google.com/?q=5.5483,95.3238',
      'https://www.google.com/maps/place/Toko/@5.54,95.32,17z/data=!3m1!4b1!4m6!3m5!1s0x0:0x0!8m2!3d5.5483!4d95.3238',
    ]) {
      final k = bacaKoordinat(teks);
      expect(k, isNotNull, reason: teks);
      expect(k!.lat, closeTo(5.5483, 0.0001), reason: teks);
      expect(k.lng, closeTo(95.3238, 0.0001), reason: teks);
    }
    expect(bacaKoordinat('Banda Aceh'), isNull);
    expect(bacaKoordinat('95.5, 200'), isNull);
    expect(jarakMeter(5.5483, 95.3238, 5.5483, 95.3238), 0);
    expect(jarakMeter(5.5483, 95.3238, 5.5492, 95.3238), closeTo(100, 1));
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
    await _ambilFoto(tester);
    await tester.ensureVisible(find.text('Check-in').last);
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

  testWidgets('Check-in tanpa GPS ditolak (lokasi wajib)', (tester) async {
    final state = await _bukaApp(tester, 'sales@sinarsehati.id');
    state.ambilLokasi = () async => throw const LokasiGagal('Izin lokasi ditolak.');
    await state.checkOut(state.kunjunganAktif('Rina Lestari')!);
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Kunjungan Sales');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Check-in').first);
    await tester.pumpAndSettle();
    expect(find.text('Izin lokasi ditolak.'), findsOneWidget);
    // Tidak ada pilihan lanjut tanpa GPS saat check-in.
    expect(find.byType(Checkbox), findsNothing);
    await tester.enterText(find.widgetWithText(TextField, 'Outlet yang dikunjungi'), 'TOKO MAJU');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check-in Kunjungan')); // menutup daftar saran, bukan dialog
    await tester.pumpAndSettle();
    await _ambilFoto(tester);
    await tester.ensureVisible(find.text('Check-in').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check-in').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('GPS wajib'), findsOneWidget);
    expect(state.kunjunganAktif('Rina Lestari'), isNull);
  });

  testWidgets('Check-in di luar radius 100 m ditolak dan jaraknya ditampilkan', (tester) async {
    final state = await _bukaApp(tester, 'sales@sinarsehati.id');
    state.ambilLokasi = () async => const Koordinat(5.5627, 95.3238, akurasi: 10); // ±1,6 km
    await state.checkOut(state.kunjunganAktif('Rina Lestari')!);
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Kunjungan Sales');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Check-in').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Outlet yang dikunjungi'), 'TOKO MAJU');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check-in Kunjungan'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Terlalu jauh'), findsOneWidget);
    await _ambilFoto(tester);
    await tester.ensureVisible(find.text('Check-in').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check-in').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('radius 100 m dari outlet'), findsWidgets);
    expect(state.kunjunganAktif('Rina Lestari'), isNull);
  });

  testWidgets('Tombol check-out baru aktif setelah 10 menit', (tester) async {
    final state = await _bukaApp(tester, 'sales@sinarsehati.id');
    await state.checkOut(state.kunjunganAktif('Rina Lestari')!);
    await state.checkIn(fotoSelfie: _foto, 
        sales: 'Rina Lestari', outlet: 'TOKO MAJU', kodePelanggan: 'PLG001', lokasi: const Koordinat(5.5483, 95.3238));
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Kunjungan Sales');
    await tester.pumpAndSettle();

    final tombol = find.ancestor(
        of: find.textContaining('menit lagi'), matching: find.bySubtype<ButtonStyleButton>());
    expect(find.text('Check-out (10 menit lagi)'), findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(tombol).onPressed, isNull);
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
    expect(find.textContaining('Pembayaran dari sales'), findsNothing);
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
    // Use case Salesman: tidak membuat transaksi penjualan / melihat laporan omset.
    expect(diSidebar('Penjualan'), findsNothing);
    expect(diSidebar('Laporan Penjualan'), findsNothing);
    expect(diSidebar('Pesanan Sales'), findsOneWidget);
    expect(diSidebar('Kunjungan Sales'), findsOneWidget);
    expect(diSidebar('Pembelian'), findsNothing);
  });

  testWidgets('Owner mengisi titik lokasi outlet dari tautan Google Maps', (tester) async {
    final state = await _bukaApp(tester, DemoAuthService.emailDemo);
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Data Pelanggan');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tambah Pelanggan'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Nama Pelanggan'), 'TOKO BARU');
    await tester.enterText(find.widgetWithText(TextFormField, 'Titik lokasi outlet'),
        'https://www.google.com/maps/@5.5501,95.3301,17z');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    final k = state.cariKontak(false, 'TOKO BARU')!;
    expect(k.lat, 5.5501);
    expect(k.lng, 95.3301);
  });

  testWidgets('Sales tidak bisa mengubah titik lokasi outlet', (tester) async {
    await _bukaApp(tester, 'sales@sinarsehati.id');
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Data Pelanggan');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Ubah').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ubah').first);
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(find.descendant(
        of: find.widgetWithText(TextFormField, 'Titik lokasi outlet'), matching: find.byType(TextField)));
    expect(field.readOnly, isTrue);
    expect(find.text('Pakai lokasi saya sekarang'), findsNothing);
  });

  testWidgets('Sales menambah pelanggan baru dengan titik dari GPS-nya', (tester) async {
    final state = await _bukaApp(tester, 'sales@sinarsehati.id');
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Data Pelanggan');
    await tester.pumpAndSettle();
    // Sales tidak bisa menghapus pelanggan.
    expect(find.byTooltip('Hapus'), findsNothing);

    await tester.tap(find.text('Tambah Pelanggan'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextFormField, 'Nama Pelanggan'), 'TOKO LAPANGAN');
    // Sales tidak bisa mengetik koordinat, hanya lewat GPS.
    final field = tester.widget<TextField>(find.descendant(
        of: find.widgetWithText(TextFormField, 'Titik lokasi outlet'), matching: find.byType(TextField)));
    expect(field.readOnly, isTrue);
    await tester.tap(find.text('Pakai lokasi saya sekarang'));
    await tester.pumpAndSettle();
    expect(find.text('5.54830, 95.32380'), findsOneWidget);
    // Di aplikasi Android, Sales wajib memotret toko.
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();
    expect(find.text('Ambil foto toko dulu.'), findsOneWidget);
    expect(state.cariKontak(false, 'TOKO LAPANGAN'), isNull);
    await tester.ensureVisible(find.text('Ambil Foto Toko'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ambil Foto Toko'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan'));
    await tester.pumpAndSettle();

    final k = state.cariKontak(false, 'TOKO LAPANGAN')!;
    expect(k.lat, closeTo(5.5483, 0.00001));
    expect(k.lng, closeTo(95.3238, 0.00001));
    expect(await state.unduhFotoToko(k), _foto);
  });

  testWidgets('Sales mendaftarkan titik outlet lama yang belum punya lokasi saat check-in', (tester) async {
    final state = await _bukaApp(tester, 'sales@sinarsehati.id');
    await state.checkOut(state.kunjunganAktif('Rina Lestari')!);
    expect(state.cariKontak(false, 'BANGUN JAYA')!.adaLokasi, isFalse);
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Kunjungan Sales');
    await tester.pumpAndSettle();

    await tester.tap(find.text('Check-in').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Outlet yang dikunjungi'), 'BANGUN JAYA');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check-in Kunjungan')); // menutup daftar saran
    await tester.pumpAndSettle();
    expect(find.textContaining('belum punya titik lokasi'), findsOneWidget);

    await tester.tap(find.text('Jadikan lokasi saya titik outlet ini'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Jarak ke outlet: 0 m'), findsOneWidget);
    await _ambilFoto(tester);
    await tester.ensureVisible(find.text('Check-in').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Check-in').last);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    expect(state.cariKontak(false, 'BANGUN JAYA')!.lat, 5.5483);
    expect(state.kunjunganAktif('Rina Lestari')!.outlet, 'BANGUN JAYA');
  });

  test('Check-in ditolak tanpa foto toko atau selfie', () async {
    final s = AppState();
    final aktif = s.kunjunganAktif('Rina Lestari');
    if (aktif != null) await s.checkOut(aktif);
    const dekat = Koordinat(5.5486, 95.3240);
    expect(await s.checkIn(sales: 'Rina Lestari', outlet: 'TOKO MAJU', kodePelanggan: 'PLG001', lokasi: dekat),
        contains('foto selfie'));
    expect(
        await s.checkIn(
            fotoSelfie: _foto,
            sales: 'Rina Lestari',
            outlet: 'TOKO MAJU',
            kodePelanggan: 'PLG001',
            lokasi: dekat),
        isNull);
    final k = s.kunjunganAktif('Rina Lestari')!;
    expect(k.adaFoto, isTrue);
    expect(k.fotoToko, isNull);
    expect(await s.unduhFotoKunjungan(k.fotoSelfie!), _foto);
  });

  testWidgets('Web: tidak ada Check-in; tekan nama toko menampilkan foto', (tester) async {
    KunjunganSalesPage.tampilkanCheckIn = false;
    addTearDown(() => KunjunganSalesPage.tampilkanCheckIn = true);
    final state = await _bukaApp(tester, 'owner@sinarsehati.id');
    await state.checkOut(state.kunjunganAktif('Rina Lestari')!);
    await state.checkIn(
        fotoSelfie: _foto,
        sales: 'Rina Lestari',
        outlet: 'TOKO MAJU',
        kodePelanggan: 'PLG001',
        lokasi: const Koordinat(5.5483, 95.3238));
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Kunjungan Sales');
    await tester.pumpAndSettle();
    expect(find.text('Kunjungan Saya'), findsNothing);
    expect(find.text('Check-in'), findsNothing);

    await tester.tap(find.text('TOKO MAJU').first);
    await tester.pumpAndSettle();
    expect(find.byType(FotoKunjunganDialog), findsOneWidget);
    expect(find.text('Foto Selfie Sales'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('Foto toko pelanggan tersimpan di Data Pelanggan', () async {
    final s = AppState();
    final k = s.pelanggan.firstWhere((e) => e.kode == 'PLG001');
    expect(await s.unduhFotoToko(k), isNull);
    expect(await s.simpanFotoToko(k, _foto), isNull);
    expect(k.fotoToko, isNotNull);
    expect(await s.unduhFotoToko(k), _foto);
  });

  test('Penagihan sales menunggu persetujuan, lalu faktur lunas', () async {
    final s = AppState();
    final t = _piutang(s);
    final total = t.total;
    expect(s.sisaTagihan(t), total);
    // Cicilan pertama oleh sales: menunggu, piutang belum berkurang.
    expect(await s.catatPenagihan(t: t, jumlah: 1000, sales: 'Rina Lestari', admin: false), isNull);
    final p = s.penagihan.first;
    expect(p.menunggu, isTrue);
    expect(s.sisaPiutang(t), total);
    expect(s.sisaTagihan(t), total - 1000);
    // Tidak bisa menagih melebihi sisa.
    expect(await s.catatPenagihan(t: t, jumlah: total, sales: 'Rina Lestari', admin: false), contains('melebihi'));
    // Admin menerima setoran.
    expect(await s.periksaPenagihan(p, true), isNull);
    expect(s.sisaPiutang(t), total - 1000);
    expect(t.lunas, isFalse);
    // Sisa ditagih Admin sendiri: langsung disetujui, faktur lunas.
    expect(await s.catatPenagihan(t: t, jumlah: total - 1000, sales: '-', admin: true), isNull);
    expect(t.lunas, isTrue);
    expect(s.sisaPiutang(t), 0);
  });

  test('Tagihan yang ditolak tidak mengurangi piutang', () async {
    final s = AppState();
    final t = _piutang(s);
    await s.catatPenagihan(t: t, jumlah: 5000, sales: 'Rina Lestari', admin: false);
    final p = s.penagihan.first;
    expect(await s.periksaPenagihan(p, false), isNull);
    expect(p.status, 'Ditolak');
    expect(s.sisaTagihan(t), t.total);
    expect(await s.periksaPenagihan(p, true), contains('sudah diperiksa'));
  });

  testWidgets('Piutang langsung tampil di Penagihan dan bisa ditagih', (tester) async {
    final state = await _bukaApp(tester, 'admin@sinarsehati.id');
    final t = _piutang(state);
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Penagihan');
    await tester.pumpAndSettle();
    expect(find.text('Piutang Belum Lunas (1)'), findsOneWidget);
    expect(find.widgetWithText(LinkPenjualan, t.kode), findsOneWidget);

    await tester.ensureVisible(find.text('Tagih'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tagih'));
    await tester.pumpAndSettle();
    // Faktur & jumlah sudah terisi, tinggal simpan.
    expect(find.widgetWithText(TextField, '100.000'), findsOneWidget);
    await tester.tap(find.text('Simpan Tagihan'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // Dicatat Admin: langsung diterima, faktur lunas dan hilang dari daftar piutang.
    expect(t.lunas, isTrue);
    expect(find.text('Piutang Belum Lunas (0)'), findsOneWidget);
  });

  testWidgets('Penagihan tampil untuk piutang dari pesanan sales', (tester) async {
    final state = await _bukaApp(tester, 'admin@sinarsehati.id');
    final p = state.pesananSales.firstWhere((e) => e.baru);
    expect(
        await state.prosesPesanan(p,
            statusBayar: 'Piutang', oleh: 'Admin', jatuhTempo: DateTime.now().add(const Duration(days: 30))),
        isNull);
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Penagihan');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Piutang Belum Lunas (1)'), findsOneWidget);
  });
}
