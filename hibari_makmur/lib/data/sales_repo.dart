import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';

/// Pesan error Supabase yang ramah untuk data kunjungan & pesanan sales.
String pesanErrorSales(Object e) {
  if (e is PostgrestException) {
    // Tabel atau fungsi belum dibuat di Supabase.
    if (const {'PGRST200', 'PGRST205', '42P01', '42703', 'PGRST202'}.contains(e.code)) {
      return 'Database belum diperbarui. Jalankan supabase/perbaikan_skema.sql lalu '
          'supabase/jalankan_semua.sql di SQL Editor Supabase.';
    }
    return e.message;
  }
  return 'Tidak bisa terhubung ke database. ($e)';
}

/// Akses tabel kunjungan, kunjungan_aktivitas, pesanan_sales, dan
/// pesanan_penjualan_item di Supabase (lihat supabase/sales.sql). Data kunjungan &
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
    // Nama sales & outlet diambil lewat FOREIGN KEY (sales_id -> pengguna,
    // kode_pelanggan -> pelanggan), tidak disalin ke tabel kunjungan.
    final rows = await _semua(
        'kunjungan', '*, salesman(nama), pelanggan(nama, daerah), kunjungan_aktivitas(*)', 'check_in');
    return rows.map(_kunjungan).toList();
  }

  Future<List<Penagihan>> semuaPenagihan() async {
    final rows = await _semua('penagihan', '*, salesman(nama)', 'tanggal');
    return [
      for (final m in rows)
        Penagihan(
          kode: m['kode'] as String,
          kodePenjualan: m['kode_penjualan'] as String,
          sales: ((m['salesman'] as Map?)?['nama'] as String?) ?? '-',
          tanggal: DateTime.parse(m['tanggal'] as String).toLocal(),
          jumlah: (m['jumlah'] as num).toDouble(),
          metode: (m['metode'] as String?) ?? 'Tunai',
          catatan: (m['catatan'] as String?) ?? '',
          status: (m['status'] as String?) ?? 'Menunggu',
          diperiksaPada: m['diperiksa_pada'] == null ? null : DateTime.parse(m['diperiksa_pada'] as String).toLocal(),
        ),
    ];
  }

  Future<String> catatPenagihan(String kodePenjualan, double jumlah, String metode, String catatan) async {
    final kode = await _db.rpc('catat_penagihan', params: {
      'p_kode_penjualan': kodePenjualan,
      'p_jumlah': jumlah,
      'p_metode': metode,
      'p_catatan': catatan,
    });
    return kode as String;
  }

  Future<void> periksaPenagihan(String kode, bool setuju) =>
      _db.rpc('periksa_penagihan', params: {'p_kode': kode, 'p_setuju': setuju});

  Future<List<PesananSales>> semuaPesanan() async {
    // Nama salesman, pemroses, outlet & barang diambil lewat FOREIGN KEY; nomor
    // pengirimannya dari penjualan.kode_pesanan (relasi balik).
    final rows = await _semua(
        'pesanan_penjualan',
        '*, salesman(nama), pengguna(nama), pelanggan(nama, daerah), penjualan(kode), '
            'pesanan_penjualan_item(*, barang(nama, satuan))',
        'tanggal');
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
    required Uint8List fotoSelfie,
  }) async {
    // Selfie diunggah dulu ke folder milik akun ini, lalu lokasinya disimpan
    // bersama kunjungan. Database menolak check-in tanpa selfie.
    final waktu = DateTime.now().toUtc().toIso8601String().replaceAll(RegExp(r'[^0-9]'), '').substring(0, 14);
    final selfie = await _unggahFoto(fotoSelfie, '${waktu}_selfie.jpg');
    final kode = await _db.rpc('check_in_kunjungan', params: {
      'p_outlet': outlet,
      'p_kode_pelanggan': kodePelanggan,
      'p_daerah': daerah,
      'p_lat': lat,
      'p_lng': lng,
      'p_catatan': catatan,
      'p_foto_selfie': selfie,
    });
    return kode as String;
  }

  static const bucketFoto = 'foto-kunjungan';

  Future<String> _unggahFoto(Uint8List data, String nama) async {
    final path = '${_db.auth.currentUser!.id}/$nama';
    await _db.storage
        .from(bucketFoto)
        .uploadBinary(path, data, fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true));
    return path;
  }

  /// Isi file foto kunjungan (hanya Owner/Admin dan pemilik foto yang boleh).
  Future<Uint8List> unduhFoto(String path) => _db.storage.from(bucketFoto).download(path);

  Future<void> checkOut(String kode, {double? lat, double? lng, String catatan = ''}) => _db.rpc(
      'check_out_kunjungan',
      params: {'p_kode': kode, 'p_lat': lat, 'p_lng': lng, 'p_catatan': catatan});

  /// Owner/Admin menutup kunjungan sales tanpa syarat jarak (lihat sales.sql).
  Future<void> bantuCheckOut(String kode, {String alasan = ''}) =>
      _db.rpc('bantu_check_out_kunjungan', params: {'p_kode': kode, 'p_alasan': alasan});

  Future<void> tambahAktivitas(String kode, String keterangan) =>
      _db.rpc('tambah_aktivitas_kunjungan', params: {'p_kode': kode, 'p_keterangan': keterangan});

  /// Menyimpan pesanan baru; mengembalikan nomor pesanan dari database.
  /// [kodePelanggan] = kode outlet; kalau null database mencarinya dari nama.
  Future<String> simpanPesanan(PesananSales p, {String? kodePelanggan}) async {
    final kode = await _db.rpc('simpan_pesanan_penjualan', params: {
      'p_outlet': p.outlet,
      'p_kode_pelanggan': kodePelanggan,
      'p_catatan': p.catatan,
      'p_kode_kunjungan': p.kodeKunjungan,
      'p_diskon': p.diskon,
      'p_termin': p.termin,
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

  /// Id akun yang login; disimpan di diproses_oleh (FOREIGN KEY ke pengguna).
  String? get _idSaya => _db.auth.currentUser?.id;

  /// Mengambil pesanan untuk diproses: hanya berhasil kalau statusnya masih
  /// "Baru", jadi dua admin tidak bisa memproses pesanan yang sama.
  Future<bool> klaimPesanan(String kode, String oleh) async {
    final rows = await _db
        .from('pesanan_penjualan')
        .update({'status': 'Diproses', 'diproses_oleh': _idSaya})
        .eq('kode', kode)
        .inFilter('status', const ['Baru', 'Pending'])
        .select('kode');
    return rows.isNotEmpty;
  }

  /// Mengembalikan status pesanan (Baru / Pending) kalau pembuatan penjualannya
  /// gagal. Pesanan Pending tetap Pending beserta alasannya.
  Future<void> kembalikanStatus(String kode, String status) => _db
      .from('pesanan_penjualan')
      .update({'status': status, if (status == 'Baru') 'diproses_oleh': null})
      .eq('kode', kode)
      .eq('status', 'Diproses');

  /// Membatalkan pesanan yang masih Baru / Pending; false kalau statusnya sudah berubah.
  Future<bool> batalkanPesanan(String kode, String oleh) async {
    final rows = await _db
        .from('pesanan_penjualan')
        .update({'status': 'Dibatalkan', 'diproses_oleh': _idSaya})
        .eq('kode', kode)
        .inFilter('status', const ['Baru', 'Pending'])
        .select('kode');
    return rows.isNotEmpty;
  }

  /// Menunda pesanan (status Pending) beserta alasannya; false kalau
  /// pesanannya sudah diproses / dibatalkan pengguna lain.
  Future<bool> pendingPesanan(String kode, String alasan) async {
    final rows = await _db
        .from('pesanan_penjualan')
        .update({'status': 'Pending', 'alasan_pending': alasan, 'diproses_oleh': _idSaya})
        .eq('kode', kode)
        .inFilter('status', const ['Baru', 'Pending'])
        .select('kode');
    return rows.isNotEmpty;
  }

  /// Memindah barang di [posisi] (urutan ke-0, 1, ..) ke pesanan Pending baru;
  /// mengembalikan nomor pesanan pending itu.
  Future<String> pisahPending(String kode, List<int> posisi, String alasan) async {
    final v = await _db.rpc('pisah_pesanan_pending',
        params: {'p_kode': kode, 'p_posisi': posisi, 'p_alasan': alasan});
    return v as String;
  }

  static DateTime _waktu(Object? v) => DateTime.parse(v as String).toLocal();

  /// Kode dari relasi balik (`penjualan(kode)`), yang bisa berupa objek atau daftar.
  static String? _kodeTerkait(Object? v) {
    if (v is Map) return v['kode'] as String?;
    if (v is List && v.isNotEmpty) return (v.first as Map)['kode'] as String?;
    return null;
  }

  // ------------------------------------------------------------- Salesman
  Future<List<Salesman>> semuaSalesman() async {
    final rows = await _db.from('salesman').select('*, pengguna(email)').order('kode');
    return [
      for (final m in rows)
        Salesman(
          kode: m['kode'] as String,
          nama: m['nama'] as String,
          telepon: (m['telepon'] as String?) ?? '',
          alamat: (m['alamat'] as String?) ?? '',
          daerah: (m['daerah'] as String?) ?? '',
          aktif: (m['aktif'] as bool?) ?? true,
          idPengguna: m['id_pengguna'] as String?,
          email: ((m['pengguna'] as Map?)?['email'] as String?) ?? '',
        ),
    ];
  }

  /// Menyimpan perubahan data salesman (atau menambah salesman baru).
  Future<void> simpanSalesman(Salesman s, {bool baru = false}) async {
    final data = {
      'nama': s.nama,
      'telepon': s.telepon,
      'alamat': s.alamat,
      'daerah': s.daerah,
      'aktif': s.aktif,
    };
    if (baru) {
      await _db.from('salesman').insert({'kode': s.kode, ...data});
    } else {
      await _db.from('salesman').update(data).eq('kode', s.kode);
    }
  }

  /// Kolom dari hasil JOIN, mis. `pengguna(nama)`; '-' kalau kosong (akun dihapus).
  static String _dari(Object? join, String kolom) => ((join as Map?)?[kolom] as String?) ?? '-';
  static double? _angka(Object? v) => (v as num?)?.toDouble();

  static Kunjungan _kunjungan(Map<String, dynamic> m) {
    final akt = [...((m['kunjungan_aktivitas'] as List?) ?? const []).cast<Map<String, dynamic>>()]
      ..sort((a, b) => (a['waktu'] as String).compareTo(b['waktu'] as String));
    return Kunjungan(
      kode: m['kode'] as String,
      sales: _dari(m['salesman'], 'nama'),
      outlet: _dari(m['pelanggan'], 'nama'),
      daerah: (m['pelanggan'] as Map?)?['daerah'] as String? ?? '',
      checkIn: _waktu(m['check_in']),
      checkOut: m['check_out'] == null ? null : _waktu(m['check_out']),
      latIn: _angka(m['lat_in']),
      lngIn: _angka(m['lng_in']),
      latOut: _angka(m['lat_out']),
      lngOut: _angka(m['lng_out']),
      catatan: (m['catatan'] as String?) ?? '',
      fotoToko: m['foto_toko'] as String?,
      fotoSelfie: m['foto_selfie'] as String?,
      aktivitas: [
        for (final a in akt) AktivitasKunjungan(waktu: _waktu(a['waktu']), keterangan: a['keterangan'] as String),
      ],
    );
  }

  static PesananSales _pesanan(Map<String, dynamic> m) {
    final items = [...((m['pesanan_penjualan_item'] as List?) ?? const []).cast<Map<String, dynamic>>()]
      ..sort((a, b) => (a['urutan'] as int).compareTo(b['urutan'] as int));
    return PesananSales(
      kode: m['kode'] as String,
      tanggal: _waktu(m['tanggal']),
      sales: _dari(m['salesman'], 'nama'),
      outlet: _dari(m['pelanggan'], 'nama'),
      daerah: (m['pelanggan'] as Map?)?['daerah'] as String? ?? '',
      status: m['status'] as String,
      catatan: (m['catatan'] as String?) ?? '',
      diskon: (m['diskon'] as num?)?.toDouble() ?? 0,
      kodeKunjungan: m['kode_kunjungan'] as String?,
      termin: (m['termin'] as num?)?.toInt() ?? 0,
      alasanPending: (m['alasan_pending'] as String?) ?? '',
      kodePesananAsal: m['kode_pesanan_asal'] as String?,
      kodePenjualan: _kodeTerkait(m['penjualan']),
      diprosesOleh: m['diproses_oleh'] == null ? null : _dari(m['pengguna'], 'nama'),
      items: [
        for (final i in items)
          ItemTransaksi(
            kodeBarang: i['kode_barang'] as String,
            namaBarang: _dari(i['barang'], 'nama'),
            satuan: i['satuan'] as String,
            qty: i['qty'] as int,
            harga: (i['harga'] as num).toDouble(),
            diskon: (i['diskon'] as num?)?.toDouble() ?? 0,
            isi: (i['isi'] as int?) ?? 1,
            satuanDasar: (i['barang'] as Map?)?['satuan'] as String?,
          ),
      ],
    );
  }
}
