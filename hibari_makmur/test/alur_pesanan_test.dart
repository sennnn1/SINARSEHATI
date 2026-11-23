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
