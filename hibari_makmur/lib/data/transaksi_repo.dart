import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';

/// Akses tabel penjualan, penjualan_item, pembelian, pembelian_item, retur, dan
/// mutasi_stok di Supabase (lihat supabase/transaksi.sql & retur.sql). Simpan/hapus
/// lewat fungsi database supaya nomor faktur, stok, dan kartu stok berubah bersamaan.
class TransaksiRepo {
  TransaksiRepo(this._db);

  final SupabaseClient _db;

  /// Semua transaksi beserta itemnya, dipisah penjualan & pembelian.
  Future<({List<Transaksi> penjualan, List<Transaksi> pembelian})> semua() async {
    // Nama pelanggan/supplier & barang diambil lewat FOREIGN KEY (JOIN),
    // tidak disalin ke tabel transaksi.
    final hasil = await Future.wait([
      _semua('penjualan', '*, pelanggan(nama, daerah), penjualan_item(*, barang(nama, satuan))'),
      _semua('pembelian', '*, supplier(nama, daerah), pembelian_item(*, barang(nama, satuan))'),
    ]);
    return (
      penjualan: [for (final m in hasil[0]) _dariMap(m, penjualan: true)],
      pembelian: [for (final m in hasil[1]) _dariMap(m, penjualan: false)],
    );
  }

  /// Supabase membatasi 1000 baris per request, jadi diambil per halaman.
  Future<List<Map<String, dynamic>>> _semua(String tabel, String kolom) async {
    const perHalaman = 1000;
    final hasil = <Map<String, dynamic>>[];
    for (var dari = 0;; dari += perHalaman) {
      final rows = await _db.from(tabel).select(kolom).order('kode').range(dari, dari + perHalaman - 1);
      hasil.addAll(rows);
      if (rows.length < perHalaman) break;
    }
    return hasil;
  }

  /// Menyimpan transaksi baru; mengembalikan nomor faktur dari database.
  /// [kodePihak] = kode pelanggan / supplier; kalau null database mencarinya dari nama.
  Future<String> simpan(Transaksi t, {required bool penjualan, String? kodePihak}) async {
    final kode = await _db.rpc('simpan_transaksi', params: {
      'p_jenis': penjualan ? 'penjualan' : 'pembelian',
      ..._paramFaktur(t, kodePihak),
      'p_kode_pesanan': t.kodePesanan,
    });
    return kode as String;
  }

  /// Memproses pesanan sales [kodePesanan] jadi penjualan [t] dalam satu
  /// panggilan & satu transaksi database (lihat proses_pesanan_penjualan di
  /// sales.sql). Barang di [posisiPending] dipisah ke pesanan Pending baru.
  Future<({String penjualan, String? pending})> prosesPesanan(String kodePesanan, Transaksi t,
      {String? kodePihak, List<int> posisiPending = const [], String alasanPending = ''}) async {
    final v = await _db.rpc('proses_pesanan_penjualan', params: {
      'p_kode': kodePesanan,
      ..._paramFaktur(t, kodePihak),
      'p_posisi': posisiPending,
      'p_alasan': alasanPending,
    }) as Map<String, dynamic>;
    return (penjualan: v['penjualan'] as String, pending: v['pending'] as String?);
  }

  static Map<String, dynamic> _paramFaktur(Transaksi t, String? kodePihak) => {
      'p_tanggal': _tgl(t.tanggal),
      'p_pihak': t.pihak,
      'p_kode_pihak': kodePihak,
      'p_status': t.status,
      'p_catatan': t.catatan,
      'p_daerah': t.daerah,
      'p_diskon': t.diskon,
      'p_jatuh_tempo': t.jatuhTempo == null ? null : _tgl(t.jatuhTempo!),
      'p_items': [
        for (final i in t.items)
          {
            'kode_barang': i.kodeBarang,
            'satuan': i.satuan,
            'qty': i.qty,
            'isi': i.isi,
            'harga': i.harga,
            'diskon': i.diskon,
          },
      ],
    };

  Future<void> hapus(String kode) => _db.rpc('hapus_transaksi', params: {'p_kode': kode});

  /// Semua pesanan pembelian beserta barang & nomor penerimaannya.
  Future<List<PesananPembelian>> semuaPesananPembelian() async {
    final rows = await _semua('pesanan_pembelian',
        '*, supplier(nama), pembelian(kode), pesanan_pembelian_item(*, barang(nama, satuan))');
    return [
      for (final m in rows)
        PesananPembelian(
          kode: m['kode'] as String,
          tanggal: DateTime.parse(m['tanggal'] as String),
          supplier: _nama(m['supplier'], m['kode_supplier']),
          status: m['status'] as String,
          catatan: (m['catatan'] as String?) ?? '',
          kodePembelian: _kodeTerkait(m['pembelian']),
          diskon: (m['diskon'] as num?)?.toDouble() ?? 0,
          items: [
            for (final i in [...(m['pesanan_pembelian_item'] as List).cast<Map<String, dynamic>>()]
              ..sort((a, b) => (a['urutan'] as int).compareTo(b['urutan'] as int)))
              ItemTransaksi(
                kodeBarang: i['kode_barang'] as String,
                namaBarang: _nama(i['barang'], i['kode_barang']),
                satuan: i['satuan'] as String,
                qty: i['qty'] as int,
                harga: (i['harga'] as num).toDouble(),
                diskon: (i['diskon'] as num?)?.toDouble() ?? 0,
                isi: (i['isi'] as int?) ?? 1,
                satuanDasar: ((i['barang'] as Map?)?['satuan'] as String?)?.nonKosong,
              ),
          ],
        ),
    ];
  }

  /// Menyimpan pesanan pembelian baru; mengembalikan nomor pesanan (PP00001).
  Future<String> simpanPesananPembelian(PesananPembelian p, {String? kodeSupplier}) async {
    final kode = await _db.rpc('simpan_pesanan_pembelian', params: {
      'p_tanggal': _tgl(p.tanggal),
      'p_supplier': p.supplier,
      'p_kode_supplier': kodeSupplier,
      'p_catatan': p.catatan,
      'p_diskon': p.diskon,
      'p_items': [
        for (final i in p.items)
          {'kode_barang': i.kodeBarang, 'satuan': i.satuan, 'qty': i.qty, 'harga': i.harga, 'diskon': i.diskon},
      ],
    });
    return kode as String;
  }

  Future<void> batalkanPesananPembelian(String kode) =>
      _db.rpc('batalkan_pesanan_pembelian', params: {'p_kode': kode});

  /// Kode dari relasi balik (`pembelian(kode)`), yang bisa berupa objek atau daftar.
  static String? _kodeTerkait(Object? v) {
    if (v is Map) return v['kode'] as String?;
    if (v is List && v.isNotEmpty) return (v.first as Map)['kode'] as String?;
    return null;
  }

  /// Semua retur beserta itemnya (lihat supabase/retur.sql).
  Future<List<Retur>> semuaRetur() async {
    // Retur penjualan & retur pembelian ada di tabel masing-masing; barang yang
    // diretur dirujuk ke baris faktur asal (penjualan_item / pembelian_item).
    final hasil = await Future.wait([
      _db
          .from('retur_penjualan')
          .select('*, retur_penjualan_item(*, penjualan_item(urutan, kode_barang, satuan, isi, '
              'harga_pokok, barang(nama)))')
          .order('kode'),
      _db
          .from('retur_pembelian')
          .select('*, retur_pembelian_item(*, pembelian_item(urutan, kode_barang, satuan, isi, '
              'harga, diskon, barang(nama)))')
          .order('kode'),
    ]);
    return [
      for (final m in hasil[0]) _returDariMap(m, penjualan: true),
      for (final m in hasil[1]) _returDariMap(m, penjualan: false),
    ];
  }

  static Retur _returDariMap(Map<String, dynamic> m, {required bool penjualan}) {
    final baris = penjualan ? 'penjualan_item' : 'pembelian_item';
    return Retur(
      kode: m['kode'] as String,
      penjualan: penjualan,
      kodeTransaksi: m[penjualan ? 'kode_penjualan' : 'kode_pembelian'] as String,
      tanggal: DateTime.parse(m['tanggal'] as String),
      // Retur pembelian selalu mengurangi stok.
      keStok: penjualan ? m['ke_stok'] as bool : true,
      catatan: (m['catatan'] as String?) ?? '',
      items: [
        for (final i in (m[penjualan ? 'retur_penjualan_item' : 'retur_pembelian_item'] as List)
            .cast<Map<String, dynamic>>())
          if (i[baris] case final Map<String, dynamic> ti)
            ItemRetur(
              urutan: ti['urutan'] as int,
              kodeBarang: ti['kode_barang'] as String,
              namaBarang: _nama(ti['barang'], ti['kode_barang']),
              satuan: ti['satuan'] as String,
              qty: i['qty'] as int,
              isi: (ti['isi'] as int?) ?? 1,
              harga: (i['harga'] as num).toDouble(),
              hargaPokok: penjualan ? (ti['harga_pokok'] as num).toDouble() : _hargaBersih(ti),
            ),
      ],
    );
  }

  /// Harga per satuan setelah diskon barang (pembelian tidak menyimpan HPP).
  static double _hargaBersih(Map<String, dynamic> i) =>
      (i['harga'] as num).toDouble() * (1 - ((i['diskon'] as num?)?.toDouble() ?? 0) / 100);

  /// Menyimpan retur baru; nilai & stok dihitung database. Mengembalikan nomor retur.
  Future<String> simpanRetur(Retur r) async {
    final kode = await _db.rpc('simpan_retur', params: {
      'p_kode_transaksi': r.kodeTransaksi,
      'p_tanggal': _tgl(r.tanggal),
      'p_items': [
        for (final i in r.items) {'urutan': i.urutan, 'qty': i.qty},
      ],
      'p_ke_stok': r.keStok,
      'p_catatan': r.catatan,
    });
    return kode as String;
  }

  Future<void> hapusRetur(String kode) => _db.rpc('hapus_retur', params: {'p_kode': kode});

  /// Mencatat waktu faktur pertama kali dicetak (cetak ulang tidak mengubahnya).
  Future<void> tandaiDicetak(String kode, {required bool penjualan}) => _db
      .from(penjualan ? 'penjualan' : 'pembelian')
      .update({'dicetak_pada': DateTime.now().toUtc().toIso8601String()})
      .eq('kode', kode)
      .isFilter('dicetak_pada', null);

  Future<void> ubahStatus(String kode, String status, {required bool penjualan}) =>
      _db.from(penjualan ? 'penjualan' : 'pembelian').update({'status': status}).eq('kode', kode);

  /// Kartu stok terbaru.
  Future<List<MutasiStok>> mutasi({int batas = 1000}) async {
    final rows =
        await _db.from('mutasi_stok').select('*, barang(nama)').order('id', ascending: false).limit(batas);
    return [
      for (final m in rows)
        MutasiStok(
          tanggal: DateTime.parse(m['tanggal'] as String).toLocal(),
          kodeBarang: m['kode_barang'] as String,
          namaBarang: _nama(m['barang'], m['kode_barang']),
          perubahan: m['perubahan'] as int,
          stokAkhir: m['stok_akhir'] as int,
          keterangan: m['keterangan'] as String,
        ),
    ];
  }

  Future<void> sesuaikanStok(String kode, int stok, String keterangan) => _db.rpc('sesuaikan_stok',
      params: {'p_kode': kode, 'p_stok': stok, 'p_keterangan': keterangan});

  static String _tgl(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Nama dari hasil JOIN (`barang(nama)`, `pelanggan(nama)`, ...); [cadangan] kalau kosong.
  static String _nama(Object? join, Object? cadangan) =>
      ((join as Map?)?['nama'] as String?) ?? (cadangan as String? ?? '-');

  static Transaksi _dariMap(Map<String, dynamic> m, {required bool penjualan}) {
    final pihak = m[penjualan ? 'pelanggan' : 'supplier'] as Map?;
    final items = [...(m[penjualan ? 'penjualan_item' : 'pembelian_item'] as List).cast<Map<String, dynamic>>()]
      ..sort((a, b) {
        // Urutan sama dengan supabase/retur.sql (urutan, lalu id): retur merujuk posisi baris.
        final u = (a['urutan'] as int).compareTo(b['urutan'] as int);
        return u != 0 ? u : (a['id'] as int).compareTo(b['id'] as int);
      });
    return Transaksi(
      kode: m['kode'] as String,
      tanggal: DateTime.parse(m['tanggal'] as String),
      pihak: _nama(pihak, m['kode_pelanggan'] ?? m['kode_supplier']),
      status: m['status'] as String,
      catatan: (m['catatan'] as String?) ?? '',
      // Daerah faktur; kalau kosong memakai daerah pelanggan / supplier.
      daerah: ((m['daerah'] as String?) ?? '').isNotEmpty
          ? m['daerah'] as String
          : (pihak?['daerah'] as String?) ?? '',
      diskon: (m['diskon'] as num?)?.toDouble() ?? 0,
      jatuhTempo: m['jatuh_tempo'] == null ? null : DateTime.parse(m['jatuh_tempo'] as String),
      kodePesanan: (penjualan ? m['kode_pesanan'] : m['kode_pesanan_pembelian']) as String?,
      dicetakPada: m['dicetak_pada'] == null ? null : DateTime.parse(m['dicetak_pada'] as String).toLocal(),
      items: [
        for (final i in items)
          ItemTransaksi(
            kodeBarang: i['kode_barang'] as String,
            namaBarang: _nama(i['barang'], i['kode_barang']),
            satuan: i['satuan'] as String,
            qty: i['qty'] as int,
            harga: (i['harga'] as num).toDouble(),
            diskon: (i['diskon'] as num?)?.toDouble() ?? 0,
            isi: (i['isi'] as int?) ?? 1,
            satuanDasar: ((i['barang'] as Map?)?['satuan'] as String?)?.nonKosong,
            // Pembelian tidak menyimpan HPP: harga pokoknya = harga beli setelah diskon.
            hargaPokok: penjualan ? (i['harga_pokok'] as num).toDouble() : _hargaBersih(i),
            garansiSampai: i['garansi_sampai'] == null ? null : DateTime.parse(i['garansi_sampai'] as String),
          ),
      ],
    );
  }
}

extension on String {
  String? get nonKosong => isEmpty ? null : this;
}

/// Pesan error Supabase yang ramah untuk ditampilkan ke pengguna.
String pesanErrorDb(Object e) {
  if (e is PostgrestException) {
    // Fungsi, tabel, atau kolom belum dibuat di Supabase.
    if (const {'PGRST200', 'PGRST202', 'PGRST204', 'PGRST205', '42P01', '42703'}.contains(e.code)) {
      return 'Database belum diperbarui. Jalankan supabase/perbaikan_skema.sql lalu '
          'supabase/jalankan_semua.sql di SQL Editor Supabase.';
    }
    // FOREIGN KEY: data masih dipakai di tabel lain (mis. barang yang sudah pernah dijual).
    if (e.code == '23503') {
      return 'Data ini sudah dipakai di transaksi, kunjungan, atau pesanan sehingga tidak bisa dihapus.';
    }
    return e.message;
  }
  return 'Tidak bisa terhubung ke database. Periksa koneksi internet. ($e)';
}
