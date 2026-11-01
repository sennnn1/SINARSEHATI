import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';

/// Akses tabel `pengaturan_toko` (satu baris, id = 1) di Supabase: profil toko
/// untuk kop faktur dan pengaturan tampilan faktur (lihat supabase/pengaturan.sql).
class PengaturanRepo {
  PengaturanRepo(this._db);

  final SupabaseClient _db;

  SupabaseQueryBuilder get _tabel => _db.from('pengaturan_toko');

  /// Null kalau barisnya belum ada (pengaturan.sql belum dijalankan).
  Future<({ProfilToko profil, PengaturanFaktur faktur})?> muat() async {
    final m = await _tabel.select().eq('id', 1).maybeSingle();
    if (m == null) return null;
    return (
      profil: ProfilToko(
        nama: (m['nama'] as String?) ?? '',
        alamat: (m['alamat'] as String?) ?? '',
        telepon: (m['telepon'] as String?) ?? '',
        email: (m['email'] as String?) ?? '',
      ),
      faktur: PengaturanFaktur.dariMap((m['faktur'] as Map?)?.cast<String, dynamic>() ?? const {}),
    );
  }

  Future<void> simpanProfil(ProfilToko p) => _tabel
      .update({'nama': p.nama, 'alamat': p.alamat, 'telepon': p.telepon, 'email': p.email})
      .eq('id', 1);

  Future<void> simpanFaktur(PengaturanFaktur f) => _tabel.update({'faktur': f.keMap()}).eq('id', 1);
}
