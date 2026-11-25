import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';

/// Akses tabel kontak di Supabase, mis. `pelanggan` (lihat supabase/pelanggan.sql).
class KontakRepo {
  KontakRepo(this._db, this.tabel);

  final SupabaseClient _db;
  final String tabel;

  SupabaseQueryBuilder get _tabel => _db.from(tabel);

  Future<List<Kontak>> semua() async {
    final rows = await _tabel.select().order('kode');
    return rows.map(_dariMap).toList();
  }

  Future<void> simpan(Kontak k, {String? kodeLama}) async {
    if (kodeLama != null && kodeLama != k.kode) {
      await _tabel.update(_keMap(k)).eq('kode', kodeLama);
    } else {
      await _tabel.upsert(_keMap(k));
    }
  }

  Future<void> hapus(String kode) => _tabel.delete().eq('kode', kode);

  static Kontak _dariMap(Map<String, dynamic> m) => Kontak(
        kode: m['kode'] as String,
        nama: m['nama'] as String,
        telepon: (m['telepon'] as String?) ?? '',
        alamat: (m['alamat'] as String?) ?? '',
        daerah: (m['daerah'] as String?) ?? '',
        lat: (m['lat'] as num?)?.toDouble(),
        lng: (m['lng'] as num?)?.toDouble(),
        termin: (m['termin'] as int?) ?? 0,
        fotoToko: m['foto_toko'] as String?,
      );

  static const bucketFotoToko = 'foto-pelanggan';

  /// Mengunggah foto toko pelanggan [kode] ke folder akun ini, lalu mencatat
  /// lokasinya di kolom foto_toko. Mengembalikan lokasi file.
  Future<String> unggahFotoToko(String kode, Uint8List data) async {
    final waktu = DateTime.now().toUtc().toIso8601String().replaceAll(RegExp(r'[^0-9]'), '').substring(0, 14);
    final path = '${_db.auth.currentUser!.id}/${kode}_$waktu.jpg';
    await _db.storage
        .from(bucketFotoToko)
        .uploadBinary(path, data, fileOptions: const FileOptions(contentType: 'image/jpeg', upsert: true));
    await _tabel.update({'foto_toko': path}).eq('kode', kode);
    return path;
  }

  Future<Uint8List> unduhFotoToko(String path) => _db.storage.from(bucketFotoToko).download(path);

  /// Titik lokasi hanya ada di tabel pelanggan (supplier tidak punya kolomnya).
  Map<String, dynamic> _keMap(Kontak k) => {
        'kode': k.kode,
        'nama': k.nama,
        'telepon': k.telepon,
        'alamat': k.alamat,
        'daerah': k.daerah,
        'termin': k.termin,
        if (tabel == 'pelanggan') ...{'lat': k.lat, 'lng': k.lng},
      };
}
