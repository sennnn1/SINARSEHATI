import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'app_state.dart';

/// Memantau perubahan database lewat Supabase Realtime, supaya data baru dari
/// HP sales (pesanan, check-in, tagihan) langsung muncul di web tanpa refresh.
/// Setiap perubahan memuat ulang kelompok data terkait; beberapa perubahan
/// beruntun digabung (jeda singkat) supaya tidak memuat berkali-kali.
class PemantauRealtime {
  PemantauRealtime(this._db, this._state);

  final SupabaseClient _db;
  final AppState _state;
  RealtimeChannel? _kanal;
  final _tunda = <String, Timer>{};

  static const jeda = Duration(milliseconds: 800);

  void mulai() {
    berhenti();
    final kelompok = <String, (List<String>, Future<void> Function())>{
      'sales': (
        ['pesanan_penjualan', 'pesanan_penjualan_item', 'kunjungan', 'kunjungan_aktivitas', 'penagihan', 'salesman'],
        _state.muatSalesDariSupabase,
      ),
      'transaksi': (['penjualan', 'pembelian', 'pesanan_pembelian'], _state.muatTransaksiDariSupabase),
      'barang': (['barang'], _state.muatBarangDariSupabase),
      'pelanggan': (['pelanggan'], _state.muatPelangganDariSupabase),
    };
    var kanal = _db.channel('sinar-sehati-perubahan');
    for (final MapEntry(key: nama, value: (tabel, muat)) in kelompok.entries) {
      for (final t in tabel) {
        kanal = kanal.onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: t,
          callback: (_) => _jadwalkan(nama, muat),
        );
      }
    }
    _kanal = kanal..subscribe();
  }

  void _jadwalkan(String nama, Future<void> Function() muat) {
    _tunda[nama]?.cancel();
    _tunda[nama] = Timer(jeda, () => muat());
  }

  void berhenti() {
    for (final t in _tunda.values) {
      t.cancel();
    }
    _tunda.clear();
    final k = _kanal;
    _kanal = null;
    if (k != null) _db.removeChannel(k);
  }
}
