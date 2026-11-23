import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';

/// Akses tabel `barang` di Supabase (lihat supabase/schema.sql).
class BarangRepo {
  BarangRepo(this._db);

  final SupabaseClient _db;

  SupabaseQueryBuilder get _tabel => _db.from('barang');

  /// Supabase membatasi 1000 baris per request, jadi diambil per halaman.
  Future<List<Barang>> semua() async {
    const perHalaman = 1000;
    final hasil = <Barang>[];
    for (var dari = 0;; dari += perHalaman) {
      final rows = await _tabel.select().order('kode').range(dari, dari + perHalaman - 1);
      hasil.addAll(rows.map(_dariMap));
      if (rows.length < perHalaman) break;
    }
    return hasil;
  }

  /// Hanya kolom yang dikelola aplikasi; kolom asal Excel (grup, item,
  /// isi_pack, catatan, dll.) tidak ikut tertimpa.
  /// Stok hanya ditulis untuk barang [baru]; perubahan stok barang lama lewat
  /// fungsi sesuaikan_stok supaya tercatat di kartu stok dan tidak menimpa stok
  /// yang baru saja berubah karena transaksi kasir lain.
  Future<void> simpan(Barang b, {String? kodeLama, bool baru = false}) async {
    if (baru) {
      // HPP awal barang baru = harga belinya; selanjutnya dihitung database saat pembelian.
      await _tabel.insert({..._keMap(b), 'stok': b.stok, 'hpp_rata': b.hargaBeli});
    } else {
      await _tabel.update(_keMap(b)).eq('kode', kodeLama ?? b.kode);
    }
  }

  Future<void> hapus(String kode) => _tabel.delete().eq('kode', kode);

  Future<void> ubahStok(String kode, int stok) => _tabel.update({'stok': stok}).eq('kode', kode);

  static Barang _dariMap(Map<String, dynamic> m) => Barang(
        kode: m['kode'] as String,
        nama: m['nama'] as String,
        kategori: m['kategori'] as String,
        satuan: m['satuan'] as String,
        stok: m['stok'] as int,
        minStok: m['min_stok'] as int,
        hargaBeli: (m['harga_beli'] as num).toDouble(),
        hargaJual: (m['harga_jual'] as num).toDouble(),
        isiKotak: (m['isi_kotak'] as int?) ?? 0,
        isiDus: (m['isi_dus'] as int?) ?? 0,
        hppRata: (m['hpp_rata'] as num?)?.toDouble() ?? 0,
        garansiBulan: (m['garansi_bulan'] as int?) ?? 12,
        kodeSupplier: m['kode_supplier'] as String?,
      );

  static Map<String, dynamic> _keMap(Barang b) => {
        'kode': b.kode,
        'nama': b.nama,
        'kategori': b.kategori,
        'satuan': b.satuan,
        'min_stok': b.minStok,
        'harga_beli': b.hargaBeli,
        'harga_jual': b.hargaJual,
        'isi_kotak': b.isiKotak,
        'isi_dus': b.isiDus,
        'garansi_bulan': b.garansiBulan,
        'kode_supplier': b.kodeSupplier,
      };
}
