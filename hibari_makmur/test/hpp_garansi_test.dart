import 'package:flutter_test/flutter_test.dart';
import 'package:hibari_makmur/data/app_state.dart';
import 'package:hibari_makmur/models/models.dart';

/// HPP rata-rata tertimbang (moving average) dan masa garansi, harus sama
/// dengan simpan_transaksi di supabase/transaksi.sql.
void main() {
  Barang barang({int stok = 0, double beli = 0, double hpp = 0, int garansi = 12}) => Barang(
        kode: 'TST1',
        nama: 'Palu Uji',
        kategori: 'Lainnya',
        satuan: 'Pcs',
        stok: stok,
        minStok: 0,
        hargaBeli: beli,
        hargaJual: 20000,
        hppRata: hpp,
        garansiBulan: garansi,
      );

  ItemTransaksi item(int qty, double harga) =>
      ItemTransaksi(kodeBarang: 'TST1', namaBarang: 'Palu Uji', satuan: 'Pcs', qty: qty, harga: harga);

  test('HPP rata-rata tertimbang dihitung ulang setiap pembelian', () {
    final b = barang(stok: 4, hpp: 5000, beli: 5000);
    b.catatPembelian(5, 7000);
    // (4 x 5.000 + 5 x 7.000) / 9 = 6.111,11
    expect(b.hppRata, 6111.11);
    expect(b.hargaBeli, 7000);
    expect(barang(stok: 0, hpp: 5000).hpp, 5000);
    // Barang lama tanpa HPP memakai harga beli.
    expect(barang(beli: 4000).hpp, 4000);
  });

  test('nilai persediaan memakai HPP rata-rata', () {
    expect(barang(stok: 10, beli: 7000, hpp: 6000).nilaiStok, 60000);
  });

  test('tambahBulan membatasi ke akhir bulan seperti PostgreSQL', () {
    expect(tambahBulan(DateTime(2026, 3, 15), 12), DateTime(2027, 3, 15));
    expect(tambahBulan(DateTime(2026, 1, 31), 1), DateTime(2026, 2, 28));
    expect(tambahBulan(DateTime(2024, 2, 29), 12), DateTime(2025, 2, 28));
  });

  test('status garansi Masih Berlaku sampai tanggal akhirnya', () {
    final i = item(1, 20000)..garansiSampai = DateTime(2027, 3, 2);
    expect(i.garansiBerlaku(DateTime(2027, 3, 2, 18)), isTrue);
    expect(i.garansiBerlaku(DateTime(2027, 3, 3)), isFalse);
    expect(item(1, 20000).garansiBerlaku(), isNull);
  });

  test('penjualan & pembelian (tanpa database) mengisi HPP dan garansi', () async {
    final s = AppState();
    final b = barang(stok: 4, beli: 5000, hpp: 5000);
    s.barang.add(b);
    final supplier = s.supplier.first.nama;
    final pelanggan = s.pelanggan.first.nama;

    expect(
        await s.tambahPembelian(Transaksi(
            kode: s.kodePembelianBaru, tanggal: DateTime(2026, 3, 1), pihak: supplier, items: [item(5, 7000)], status: 'Lunas')),
        isNull);
    expect(b.hppRata, 6111.11);

    final pj = Transaksi(
        kode: s.kodePenjualanBaru, tanggal: DateTime(2026, 3, 2), pihak: pelanggan, items: [item(2, 20000)], status: 'Lunas');
    expect(await s.tambahPenjualan(pj), isNull);
    expect(pj.items.single.hargaPokok, 6111.11);
    expect(pj.items.single.garansiSampai, DateTime(2027, 3, 2));
    expect(pj.labaKotor, closeTo(2 * (20000 - 6111.11), 0.01));

    b.garansiBulan = 0;
    final tanpa = Transaksi(
        kode: s.kodePenjualanBaru, tanggal: DateTime(2026, 3, 2), pihak: pelanggan, items: [item(1, 20000)], status: 'Lunas');
    await s.tambahPenjualan(tanpa);
    expect(tanpa.items.single.garansiSampai, isNull);
  });
}
