import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hibari_makmur/data/app_state.dart';
import 'package:hibari_makmur/models/models.dart';

/// Alur sesuai revisi dosen: pesanan pembelian -> penerimaan, pesanan salesman ->
/// pengiriman (penjualan mencatat nomor pesanan), dan jatuh tempo piutang/hutang.
void main() {
  late AppState s;

  setUp(() {
    s = AppState()..muatDataContoh();
  });

  ItemTransaksi item(String kode, int qty, double harga) {
    final b = s.cariBarang(kode)!;
    return ItemTransaksi(kodeBarang: kode, namaBarang: b.nama, satuan: b.satuan, qty: qty, harga: harga);
  }

  test('pesanan pembelian -> penerimaan menambah stok dan menandai pesanan Diterima', () async {
    final pp = PesananPembelian(
      kode: s.kodePesananPembelianBaru,
      tanggal: DateTime(2026, 11, 1),
      supplier: 'PT BESI UTAMA',
      items: [item('BRG0050', 10, 35000)],
    );
    expect(await s.simpanPesananPembelian(pp), isNull);
    final stok = s.cariBarang('BRG0050')!.stok;
    expect(stok, 30, reason: 'pesanan belum mengubah stok');

    final terima = Transaksi(
      kode: s.kodePembelianBaru,
      tanggal: DateTime(2026, 11, 3),
      pihak: 'PT BESI UTAMA',
      items: [item('BRG0050', 10, 35000)],
      status: 'Hutang',
      jatuhTempo: DateTime(2026, 12, 3),
      kodePesanan: pp.kode,
    );
    expect(await s.tambahPembelian(terima), isNull);
    expect(s.cariBarang('BRG0050')!.stok, stok + 10);
    expect(pp.status, 'Diterima');
    expect(pp.kodePembelian, terima.kode);

    // Penerimaan dihapus: pesanan dibuka lagi.
    expect(await s.hapusTransaksi(terima, isPenjualan: false), isNull);
    expect(pp.status, 'Dipesan');
    expect(await s.batalkanPesananPembelian(pp), isNull);
    expect(pp.status, 'Dibatalkan');
  });

  test('pesanan salesman diproses jadi pengiriman dengan nomor pesanan & jatuh tempo', () async {
    final p = s.pesananSales.firstWhere((p) => p.kode == 'PS00001');
    final tempo = DateUtils.dateOnly(DateTime.now()).add(const Duration(days: 14));
    expect(await s.prosesPesanan(p, statusBayar: 'Piutang', oleh: 'Budi', jatuhTempo: tempo), isNull);
    final t = s.penjualan.firstWhere((t) => t.kode == p.kodePenjualan);
    expect(t.kodePesanan, 'PS00001');
    expect(t.jatuhTempo, tempo);
    expect(t.status, 'Piutang');
    expect(p.status, 'Diproses');
  });

  test('pesanan sales bisa di-pending lalu tetap bisa diproses', () async {
    final p = s.pesananSales.firstWhere((p) => p.kode == 'PS00001');
    expect(await s.pendingPesanan(p, alasan: 'Stok kosong', oleh: 'Budi'), isNull);
    expect(p.status, 'Pending');
    expect(p.alasanPending, 'Stok kosong');
    expect(p.menunggu, isTrue);
    final err = await s.prosesPesanan(p, statusBayar: 'Lunas', oleh: 'Budi');
    expect(err, isNull);
    expect(p.status, 'Diproses');
    expect(await s.pendingPesanan(p, alasan: 'x', oleh: 'Budi'), isNotNull, reason: 'sudah diproses');
  });

  test('sebagian barang dipending: sisanya jadi penjualan, barang terpilih jadi pesanan Pending baru', () async {
    final p = s.pesananSales.firstWhere((p) => p.kode == 'PS00001');
    final kodeBarang = [for (final i in p.items) i.kodeBarang];
    final stokPending = s.cariBarang(kodeBarang[1])!.stok;
    final err = await s.prosesPesanan(p,
        statusBayar: 'Lunas', oleh: 'Budi', pendingPosisi: [1], alasanPending: 'Stok kosong');
    expect(err, isNull);
    expect(p.status, 'Diproses');
    expect(p.items.map((i) => i.kodeBarang), [kodeBarang[0], kodeBarang[2]]);
    final t = s.penjualan.firstWhere((t) => t.kode == p.kodePenjualan);
    expect(t.items.map((i) => i.kodeBarang), [kodeBarang[0], kodeBarang[2]]);
    expect(s.cariBarang(kodeBarang[1])!.stok, stokPending, reason: 'barang pending belum mengurangi stok');

    final sisa = s.pesananSales.firstWhere((x) => x.kode == s.pesananPendingTerakhir);
    expect(sisa.status, 'Pending');
    expect(sisa.kodePesananAsal, 'PS00001');
    expect(sisa.outlet, p.outlet);
    expect(sisa.alasanPending, 'Stok kosong');
    expect(sisa.items.single.kodeBarang, kodeBarang[1]);
    // Pesanan pending itu nanti tetap bisa diproses.
    expect(await s.prosesPesanan(sisa, statusBayar: 'Lunas', oleh: 'Budi'), isNull);
    expect(sisa.status, 'Diproses');
  });

  test('stok kurang: pesanan tidak dipecah dan tetap menunggu', () async {
    final p = s.pesananSales.firstWhere((p) => p.kode == 'PS00001');
    final jumlah = s.pesananSales.length;
    s.cariBarang(p.items.first.kodeBarang)!.stok = 0;
    final err = await s.prosesPesanan(p, statusBayar: 'Lunas', oleh: 'Budi', pendingPosisi: [1]);
    expect(err, contains('tidak cukup'));
    expect(p.items.length, 3, reason: 'barang tidak dipindah');
    expect(s.pesananSales.length, jumlah);
    expect(p.menunggu, isTrue);
  });

  test('semua barang dipilih pending saat proses ditolak', () async {
    final p = s.pesananSales.firstWhere((p) => p.kode == 'PS00001');
    expect(await s.prosesPesanan(p, statusBayar: 'Lunas', oleh: 'Budi', pendingPosisi: [0, 1, 2]), isNotNull);
    expect(p.menunggu, isTrue);
  });

  test('pesanan pending bisa dibatalkan', () async {
    final p = s.pesananSales.firstWhere((p) => p.kode == 'PS00001');
    await s.pendingPesanan(p, alasan: '', oleh: 'Budi');
    expect(await s.batalkanPesanan(p, oleh: 'Budi'), isNull);
    expect(p.status, 'Dibatalkan');
  });

  test('barang yang sudah dipakai transaksi tidak bisa dihapus, barang lain bisa', () async {
    final p = s.pesananSales.firstWhere((p) => p.kode == 'PS00001');
    final dipakai = p.items.first.kodeBarang;
    final err = await s.hapusBarang(dipakai);
    expect(err, contains('tidak bisa dihapus'));
    expect(s.cariBarang(dipakai), isNotNull);

    final bebas = s.barang.firstWhere((b) => s.pemakaianBarang(b.kode).isEmpty).kode;
    expect(await s.hapusBarang(bebas), isNull);
    expect(s.cariBarang(bebas), isNull);
  });

  test('jatuh tempo lewat hanya untuk yang belum lunas', () {
    Transaksi tx(String status) => Transaksi(
          kode: 'PJ1',
          tanggal: DateTime(2026, 1, 1),
          pihak: 'UMUM',
          items: const [],
          status: status,
          jatuhTempo: DateTime(2026, 1, 31),
        );
    expect(tx('Piutang').jatuhTempoLewat(DateTime(2026, 1, 31)), isFalse);
    expect(tx('Piutang').jatuhTempoLewat(DateTime(2026, 2, 1)), isTrue);
    expect(tx('Lunas').jatuhTempoLewat(DateTime(2026, 2, 1)), isFalse);
  });

  test('data salesman bisa diubah dan ditambah', () async {
    final x = s.salesman.first
      ..telepon = '0811'
      ..daerah = 'Medan';
    expect(await s.simpanSalesman(x), isNull);
    expect(s.salesman.first.daerah, 'Medan');
    final baru = Salesman(kode: s.kodeSalesmanBaru, nama: 'Andi');
    expect(baru.kode, 'SLS003');
    expect(await s.simpanSalesman(baru, baru: true), isNull);
    expect(s.salesman.length, 3);
  });
}
