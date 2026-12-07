import 'package:supabase_flutter/supabase_flutter.dart';

import '../models/models.dart';

/// Daftar pengguna (role & status akun). Dibuat abstrak supaya bisa diganti
/// tiruan saat pengujian.
abstract class PenggunaRepo {
  Future<List<Pengguna>> semua();

  /// Mengubah nama, role, status, dan halaman yang boleh dibuka ([aksesMenu]
  /// null = bawaan role). Melempar error kalau tidak diizinkan (hanya Owner).
  Future<void> ubah(String id,
      {required String nama, required String role, required bool aktif, List<String>? aksesMenu});

  /// Owner membuat akun login baru (langsung aktif). [email] boleh ID seperti
  /// SLS01 (menjadi sls01@sinarsehati.id). Melempar error kalau gagal.
  Future<void> buat(
      {required String email,
      required String password,
      required String nama,
      required String role,
      List<String>? aksesMenu});

  /// Owner mengganti password akun [id]. Melempar error kalau gagal.
  Future<void> gantiPassword(String id, String password);
}

/// Tabel `pengguna` di Supabase (lihat supabase/pengguna.sql). Hak ubah dijaga
/// oleh RLS di database, bukan hanya oleh tampilan aplikasi.
class SupabasePenggunaRepo implements PenggunaRepo {
  SupabasePenggunaRepo(this._db);

  final SupabaseClient _db;

  @override
  Future<List<Pengguna>> semua() async {
    final rows = await _db.from('pengguna').select().order('dibuat_pada', ascending: false);
    return [
      for (final m in rows)
        Pengguna(
          id: m['id'] as String,
          username: (m['email'] as String).split('@').first,
          email: m['email'] as String,
          nama: m['nama'] as String,
          role: m['role'] as String,
          aktif: m['aktif'] as bool,
          aksesMenu: (m['akses_menu'] as List?)?.cast<String>(),
          dibuatPada: DateTime.tryParse(m['dibuat_pada'] as String? ?? '')?.toLocal(),
        ),
    ];
  }

  @override
  Future<void> ubah(String id,
      {required String nama, required String role, required bool aktif, List<String>? aksesMenu}) async {
    final hasil = await _db
        .from('pengguna')
        .update({'nama': nama, 'role': role, 'aktif': aktif, 'akses_menu': aksesMenu})
        .eq('id', id)
        .select();
    // RLS menolak diam-diam (0 baris) kalau yang mengubah bukan Owner.
    if (hasil.isEmpty) throw const PostgrestException(message: 'Hanya Owner yang boleh mengubah pengguna.');
  }

  /// Lewat fungsi database buat_akun_pengguna (lihat supabase/pengguna.sql),
  /// karena membuat akun login butuh hak yang tidak dimiliki aplikasi.
  @override
  Future<void> buat(
      {required String email,
      required String password,
      required String nama,
      required String role,
      List<String>? aksesMenu}) async {
    await _db.rpc('buat_akun_pengguna', params: {
      'p_email': email,
      'p_password': password,
      'p_nama': nama,
      'p_role': role,
      'p_akses_menu': aksesMenu,
    });
  }

  /// Lewat fungsi database ganti_password_pengguna (hanya Owner).
  @override
  Future<void> gantiPassword(String id, String password) async {
    await _db.rpc('ganti_password_pengguna', params: {'p_id': id, 'p_password': password});
  }
}

/// Pesan error yang ramah untuk ditampilkan ke pengguna.
String pesanErrorPengguna(Object e) {
  if (e is PostgrestException) {
    if (e.code == '42P01' || e.code == 'PGRST205') {
      return 'Tabel pengguna belum ada di Supabase. Jalankan isi supabase/jalankan_semua.sql di SQL Editor.';
    }
    if (e.code == '42703' || e.code == 'PGRST204') {
      return 'Kolom akses_menu belum ada di Supabase. Jalankan supabase/akses_menu.sql di SQL Editor.';
    }
    if (e.code == 'PGRST202') {
      return 'Fungsi akun pengguna belum ada di Supabase. Jalankan supabase/update_online_2026_12_07.sql di SQL Editor.';
    }
    return e.message;
  }
  return 'Tidak bisa terhubung ke database. Periksa koneksi internet.';
}
