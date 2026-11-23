import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hibari_makmur/auth/demo_auth_service.dart';
import 'package:hibari_makmur/data/app_state.dart';
import 'package:hibari_makmur/main.dart';
import 'package:hibari_makmur/models/models.dart';
import 'package:hibari_makmur/shell.dart';

ItemTransaksi _item(Barang b, {int qty = 1, double? harga, double diskon = 0}) => ItemTransaksi(
    kodeBarang: b.kode,
    namaBarang: b.nama,
    satuan: b.satuan,
    qty: qty,
    harga: harga ?? b.hargaJual,
    diskon: diskon,
    hargaPokok: b.hargaBeli);

/// Retur [qty] dari baris [urutan] faktur [t], nilai per satuan dari faktur.
Retur _retur(Transaksi t, {required bool penjualan, int urutan = 0, int qty = 1, bool keStok = true, DateTime? tanggal}) {
  final i = t.items[urutan];
  return Retur(
    kode: '',
    penjualan: penjualan,
    kodeTransaksi: t.kode,
    tanggal: tanggal ?? DateUtils.dateOnly(DateTime.now()),
    keStok: keStok,
    items: [
      ItemRetur(
        urutan: urutan,
        kodeBarang: i.kodeBarang,
        namaBarang: i.namaBarang,
        satuan: i.satuan,
        qty: qty,
        isi: i.isi,
        harga: t.nilaiPerSatuan(i),
        hargaPokok: i.hargaPokok,
      ),
    ],
  );
}

Future<Transaksi> _jual(AppState s, Barang b, {int qty = 4, double harga = 10000, double diskonFaktur = 0}) async {
  final t = Transaksi(
    kode: s.kodePenjualanBaru,
    tanggal: DateUtils.dateOnly(DateTime.now()),
    pihak: 'UMUM',
    status: 'Piutang',
    diskon: diskonFaktur,
    items: [_item(b, qty: qty, harga: harga)],
  );
  expect(await s.tambahPenjualan(t), isNull);
  return t;
}

void main() {
  test('Retur penjualan mengurangi total, menambah stok, dan nilainya ikut diskon faktur', () async {
    final s = AppState();
    final b = s.barang.firstWhere((x) => x.stok >= 10);
    b.hargaBeli = 6000;
    final stokAwal = b.stok;
    // 4 × 10.000 = 40.000, diskon faktur 4.000 → total 36.000 (9.000 per buah).
    final t = await _jual(s, b, diskonFaktur: 4000);
    expect(b.stok, stokAwal - 4);
    expect(t.nilaiPerSatuan(t.items.first), closeTo(9000, 0.001));

    final r = _retur(t, penjualan: true, qty: 1);
    expect(await s.tambahRetur(t, r), isNull);
    expect(r.kode, 'RJ00001');
    expect(t.totalFaktur, 36000);
    expect(t.nilaiRetur, closeTo(9000, 0.001));
    expect(t.total, closeTo(27000, 0.001));
    expect(b.stok, stokAwal - 3);
    // HPP hanya untuk 3 barang yang benar-benar keluar.
    expect(t.hpp, closeTo(18000, 0.001));
    expect(t.labaKotor, closeTo(9000, 0.001));
    expect(s.mutasi.first.keterangan, 'Retur RJ00001 (${t.kode})');
    expect(t.sisaRetur(0), 3);
  });

  test('Retur barang rusak tidak menambah stok dan tetap jadi biaya', () async {
    final s = AppState();
    final b = s.barang.firstWhere((x) => x.stok >= 10);
    b.hargaBeli = 6000;
    final t = await _jual(s, b);
    final stokSetelahJual = b.stok;
    expect(await s.tambahRetur(t, _retur(t, penjualan: true, qty: 2, keStok: false)), isNull);
    expect(b.stok, stokSetelahJual);
    expect(t.total, 20000);
    expect(t.hpp, 24000); // 4 barang tetap dihitung: 2 terjual + 2 rusak.
    expect(t.labaKotor, -4000);
  });

  test('Retur tidak boleh melebihi sisa qty, sebelum tanggal faktur, dan faktur dengan retur tidak bisa dihapus', () async {
    final s = AppState();
    final b = s.barang.firstWhere((x) => x.stok >= 10);
    final t = await _jual(s, b, qty: 2);
    expect(await s.tambahRetur(t, _retur(t, penjualan: true, qty: 3)), contains('melebihi'));
    expect(
        await s.tambahRetur(
            t, _retur(t, penjualan: true, tanggal: t.tanggal.subtract(const Duration(days: 1)))),
        contains('sebelum tanggal faktur'));
    expect(await s.tambahRetur(t, _retur(t, penjualan: true, qty: 2)), isNull);
    expect(await s.tambahRetur(t, _retur(t, penjualan: true, qty: 1)), contains('sisa 0'));
    expect(await s.hapusTransaksi(t, isPenjualan: true), contains('Hapus returnya dulu'));
  });

  test('Retur pembelian mengurangi stok; menghapus retur mengembalikan stok dan total', () async {
    final s = AppState();
    final b = s.barang.first;
    final t = Transaksi(
      kode: s.kodePembelianBaru,
      tanggal: DateUtils.dateOnly(DateTime.now()),
      pihak: 'Supplier',
      status: 'Hutang',
      items: [_item(b, qty: 5, harga: 8000)],
    );
    expect(await s.tambahPembelian(t), isNull);
    final stokSetelahBeli = b.stok;
    final r = _retur(t, penjualan: false, qty: 2);
    expect(await s.tambahRetur(t, r), isNull);
    expect(r.kode, 'RB00001');
    expect(b.stok, stokSetelahBeli - 2);
    expect(t.total, 24000);

    expect(await s.hapusRetur(r), isNull);
    expect(b.stok, stokSetelahBeli);
    expect(t.total, 40000);
    expect(s.retur, isEmpty);
  });

  testWidgets('Halaman Retur tampil untuk Owner dan menampilkan retur', (tester) async {
    tester.view.physicalSize = const Size(1600, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final state = AppState();
    final b = state.barang.firstWhere((x) => x.stok >= 10);
    final t = await _jual(state, b);
    expect(await state.tambahRetur(t, _retur(t, penjualan: true, qty: 1)), isNull);
    final auth = DemoAuthService(state, jeda: Duration.zero);
    await auth.login(DemoAuthService.emailDemo, DemoAuthService.passwordDemo);
    await tester.pumpWidget(SinarSehatiApp(state: state, auth: auth));
    await tester.pumpAndSettle();

    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Retur');
    await tester.pumpAndSettle();
    expect(find.text('Daftar Retur'), findsOneWidget);
    expect(find.text('RJ00001'), findsOneWidget);
    expect(find.text(t.kode), findsOneWidget);

    // Form retur dari tombol Retur Baru.
    await tester.tap(find.text('Retur Baru'));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('${t.kode} · UMUM'));
    await tester.pumpAndSettle();
    expect(find.text('Barang masuk stok lagi'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Qty retur'), '1');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Simpan Retur'));
    await tester.pumpAndSettle();
    expect(state.retur.length, 2);
    expect(t.qtyRetur(0), 2);

    // Laporan retur dipisah: penjualan berisi kedua retur, pembelian kosong.
    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Laporan Retur Penjualan');
    await tester.pumpAndSettle();
    expect(find.text('Laporan Retur Penjualan'), findsWidgets);
    expect(find.text('RJ00001'), findsOneWidget);
    expect(find.text('RJ00002'), findsOneWidget);
    expect(find.text('Barang Paling Sering Diretur'), findsOneWidget);

    tester.widget<ShellNav>(find.byType(ShellNav)).buka('Laporan Retur Pembelian');
    await tester.pumpAndSettle();
    expect(find.text('Tidak ada retur pada periode ini'), findsOneWidget);
  });
}
