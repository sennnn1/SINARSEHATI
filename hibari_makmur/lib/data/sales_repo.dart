import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';

/// Pesan error Supabase yang ramah untuk data kunjungan & pesanan sales.
String pesanErrorSales(Object e) {
  if (e is PostgrestException) {
    // Tabel atau fungsi belum dibuat di Supabase.
    if (const {'PGRST205', '42P01', 'PGRST202'}.contains(e.code)) {
      return 'Database belum diperbarui. Jalankan (ulang) isi supabase/jalankan_semua.sql '
          'di SQL Editor Supabase.';
    }
    return e.message;
  }
  return 'Tidak bisa terhubung ke database. ($e)';
}

/// Akses tabel kunjungan, kunjungan_aktivitas, pesanan_sales, dan
/// pesanan_sales_item di Supabase (lihat supabase/sales.sql). Data kunjungan &
/// pesanan masuk dari aplikasi Android sales; website membacanya dan admin
/// memproses pesanan menjadi penjualan.
class SalesRepo {
  SalesRepo(this._db);

  final SupabaseClient _db;

  /// Supabase membatasi 1000 baris per request, jadi diambil per halaman.
  Future<List<Map<String, dynamic>>> _semua(String tabel, String kolom, String urut) async {
    const perHalaman = 1000;
    final hasil = <Map<String, dynamic>>[];
    for (var dari = 0;; dari += perHalaman) {
      final rows = await _db
          .from(tabel)
          .select(kolom)
          .order(urut, ascending: false)
          .range(dari, dari + perHalaman - 1);
      hasil.addAll(rows);
      if (rows.length < perHalaman) break;
    }
    return hasil;
  }

  Future<List<Kunjungan>> semuaKunjungan() async {
    final rows = await _semua('kunjungan', '*, kunjungan_aktivitas(*)', 'check_in');
    return rows.map(_kunjungan).toList();
  }

  Future<List<PesananSales>> semuaPesanan() async {
    final rows = await _semua('pesanan_sales', '*, pesanan_sales_item(*)', 'tanggal');
    return rows.map(_pesanan).toList();
  }

  /// Check-in kunjungan. Waktu diambil dari server (bukan dari perangkat) supaya
  /// tidak bisa dimanipulasi; mengembalikan nomor kunjungan.
  Future<String> checkIn({
    required String outlet,
    String? kodePelanggan,
    String daerah = '',
    double? lat,
    double? lng,
    String catatan = '',
  }) async {
    final kode = await _db.rpc('check_in_kunjungan', params: {
      'p_outlet': outlet,
      'p_kode_pelanggan': kodePelanggan,
      'p_daerah': daerah,
      'p_lat': lat,
      'p_lng': lng,
      'p_catatan': catatan,
    });
    return kode as String;
  }

  Future<void> checkOut(String kode, {double? lat, double? lng, String catatan = ''}) => _db.rpc(
      'check_out_kunjungan',
      params: {'p_kode': kode, 'p_lat': lat, 'p_lng': lng, 'p_catatan': catatan});

  Future<void> tambahAktivitas(String kode, String keterangan) =>
      _db.rpc('tambah_aktivitas_kunjungan', params: {'p_kode': kode, 'p_keterangan': keterangan});

  /// Menyimpan pesanan baru; mengembalikan nomor pesanan dari database.
  Future<String> simpanPesanan(PesananSales p) async {
    final kode = await _db.rpc('simpan_pesanan_sales', params: {
      'p_outlet': p.outlet,
      'p_daerah': p.daerah,
      'p_catatan': p.catatan,
      'p_kode_kunjungan': p.kodeKunjungan,
      'p_diskon': p.diskon,
      'p_items': [
        for (final i in p.items)
          {
            'kode_barang': i.kodeBarang,
            'satuan': i.satuan,
            'qty': i.qty,
            'harga': i.harga,
            'diskon': i.diskon,
          },
      ],
    });
    return kode as String;
  }

  /// Mengambil pesanan untuk diproses: hanya berhasil kalau statusnya masih
  /// "Baru", jadi dua admin tidak bisa memproses pesanan yang sama.
  Future<bool> klaimPesanan(String kode, String oleh) async {
    final rows = await _db
        .from('pesanan_sales')
        .update({'status': 'Diproses', 'diproses_oleh': oleh})
        .eq('kode', kode)
        .eq('status', 'Baru')
        .select('kode');
    return rows.isNotEmpty;
  }

  /// Mengembalikan pesanan ke "Baru" kalau pembuatan penjualannya gagal.
  Future<void> kembalikanKeBaru(String kode) =>
      _db.from('pesanan_sales').update({'status': 'Baru', 'diproses_oleh': null}).eq('kode', kode);

  Future<void> isiKodePenjualan(String kode, String kodePenjualan) =>
      _db.from('pesanan_sales').update({'kode_penjualan': kodePenjualan}).eq('kode', kode);

  /// Membatalkan pesanan yang masih "Baru"; false kalau statusnya sudah berubah.
  Future<bool> batalkanPesanan(String kode, String oleh) async {
    final rows = await _db
        .from('pesanan_sales')
        .update({'status': 'Dibatalkan', 'diproses_oleh': oleh})
        .eq('kode', kode)
        .eq('status', 'Baru')
        .select('kode');
    return rows.isNotEmpty;
  }

  static DateTime _waktu(Object? v) => DateTime.parse(v as String).toLocal();
  static double? _angka(Object? v) => (v as num?)?.toDouble();

  static Kunjungan _kunjungan(Map<String, dynamic> m) {
    final akt = [...(m['kunjungan_aktivitas'] as List).cast<Map<String, dynamic>>()]
      ..sort((a, b) => (a['waktu'] as String).compareTo(b['waktu'] as String));
    return Kunjungan(
      kode: m['kode'] as String,
      sales: m['sales_nama'] as String,
      outlet: m['outlet'] as String,
      daerah: (m['daerah'] as String?) ?? '',
      checkIn: _waktu(m['check_in']),
      checkOut: m['check_out'] == null ? null : _waktu(m['check_out']),
      latIn: _angka(m['lat_in']),
      lngIn: _angka(m['lng_in']),
      latOut: _angka(m['lat_out']),
      lngOut: _angka(m['lng_out']),
      catatan: (m['catatan'] as String?) ?? '',
      aktivitas: [
        for (final a in akt) AktivitasKunjungan(waktu: _waktu(a['waktu']), keterangan: a['keterangan'] as String),
      ],
    );
  }

  static PesananSales _pesanan(Map<String, dynamic> m) {
    final items = [...(m['pesanan_sales_item'] as List).cast<Map<String, dynamic>>()]
      ..sort((a, b) => (a['urutan'] as int).compareTo(b['urutan'] as int));
    return PesananSales(
      kode: m['kode'] as String,
      tanggal: _waktu(m['tanggal']),
      sales: m['sales_nama'] as String,
      outlet: m['outlet'] as String,
      daerah: (m['daerah'] as String?) ?? '',
      status: m['status'] as String,
      catatan: (m['catatan'] as String?) ?? '',
      diskon: (m['diskon'] as num?)?.toDouble() ?? 0,
      kodeKunjungan: m['kode_kunjungan'] as String?,
      kodePenjualan: m['kode_penjualan'] as String?,
      diprosesOleh: m['diproses_oleh'] as String?,
      items: [
        for (final i in items)
          ItemTransaksi(
            kodeBarang: i['kode_barang'] as String,
            namaBarang: i['nama_barang'] as String,
            satuan: i['satuan'] as String,
            qty: i['qty'] as int,
            harga: (i['harga'] as num).toDouble(),
            diskon: (i['diskon'] as num?)?.toDouble() ?? 0,
            isi: (i['isi'] as int?) ?? 1,
            satuanDasar: (i['satuan_dasar'] as String?)?.isEmpty ?? true ? null : i['satuan_dasar'] as String,
          ),
      ],
    );
  }
}
