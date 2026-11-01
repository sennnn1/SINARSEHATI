import 'dart:math';

import 'package:flutter/material.dart';

import '../models/models.dart';
import 'barang_repo.dart';
import 'kontak_repo.dart';
import 'pengaturan_repo.dart';
import 'pengguna_repo.dart';
import 'sales_repo.dart';
import '../utils/lokasi.dart';
import 'transaksi_repo.dart';
import '../utils/format.dart';

/// Penyimpanan data aplikasi. Data barang, pelanggan, transaksi, dan kartu
/// stok disinkronkan ke Supabase kalau repo-nya diisi; data lain masih in-memory.
class AppState extends ChangeNotifier {
  AppState() {
    muatDataContoh();
  }

  static const kategoriList = [
    'Besi & Baja',
    'Cat',
    'Perlengkapan Bangunan',
    'Alat Pertukangan',
    'Kunci & Engsel',
    'Lainnya',
  ];
  static const satuanList = [
    'Bh', 'Pcs', 'Lusin', 'Pasang', 'Sak', 'Kaleng', 'Kg', 'Tube', 'Batang', //
    'Lembar', 'Galon', 'Set', 'Meter', 'Box', 'Kotak', 'Dus', 'Roll', //
  ];
  static const roleList = ['Owner', 'Admin', 'Sales'];

  /// Saran daerah di form pelanggan/supplier; daerah lain tetap bisa diketik.
  static const daerahSaran = [
    'Banda Aceh', 'Aceh Besar', 'Sabang', 'Lhokseumawe', 'Langsa', 'Meulaboh', //
    'Sigli', 'Bireuen', 'Takengon', 'Lhoksukon', 'Kuala Simpang', //
    'Medan', 'Binjai', 'Deli Serdang', 'Pematangsiantar', 'Tebing Tinggi', //
    'Kisaran', 'Tanjung Balai', 'Rantau Prapat', 'Kabanjahe', 'Sibolga', 'Padang Sidempuan',
  ];

  /// Label untuk pelanggan/supplier yang daerahnya belum diisi.
  static const tanpaDaerah = 'Belum diisi';

  final List<Barang> barang = [];
  final List<Kontak> supplier = [];
  final List<Kontak> pelanggan = [];
  final List<Transaksi> penjualan = [];
  final List<Transaksi> pembelian = [];
  final List<Pengguna> pengguna = [];
  final List<MutasiStok> mutasi = [];
  final List<Kunjungan> kunjungan = [];
  final List<PesananSales> pesananSales = [];
  final List<Biaya> biaya = [];
  ProfilToko profil = ProfilToko(nama: '', alamat: '', telepon: '', email: '');
  PengaturanFaktur faktur = PengaturanFaktur();

  /// Diisi di main.dart saat aplikasi memakai Supabase.
  BarangRepo? repo;
  KontakRepo? pelangganRepo;
  KontakRepo? supplierRepo;
  PengaturanRepo? pengaturanRepo;
  TransaksiRepo? transaksiRepo;
  PenggunaRepo? penggunaRepo;
  SalesRepo? salesRepo;

  /// Pengambil lokasi GPS untuk check-in/out; diisi di main.dart. Kosong di tes.
  AmbilLokasi? ambilLokasi;

  /// Pesan error saat memuat kunjungan & pesanan sales (mis. sales.sql belum dijalankan).
  String? errorSales;

  /// Pesan error saat memuat daftar pengguna (mis. pengguna.sql belum dijalankan).
  String? errorPengguna;

  /// Pesan error saat memuat transaksi (mis. transaksi.sql belum dijalankan).
  String? errorTransaksi;

  /// Pesan error saat memuat pelanggan (mis. tabel belum dibuat di Supabase).
  String? errorPelanggan;

  /// Pesan error saat memuat supplier (mis. supplier.sql belum dijalankan).
  String? errorSupplier;

  /// Pesan error saat memuat profil toko & pengaturan faktur.
  String? errorPengaturan;

  /// True selama daftar barang sedang diambil dari Supabase.
  bool memuatBarang = false;

  /// Pesan error terakhir saat sinkron ke Supabase (null kalau tidak ada).
  String? errorSinkron;

  /// Mengambil semua data yang disimpan di Supabase sekaligus (paralel).
  Future<void> muatDariSupabase() => Future.wait([
        muatBarangDariSupabase(),
        muatPelangganDariSupabase(),
        muatSupplierDariSupabase(),
        muatPengaturanDariSupabase(),
        muatTransaksiDariSupabase(),
        muatPenggunaDariSupabase(),
        muatSalesDariSupabase(),
      ]);

  /// Mengganti kunjungan dan pesanan sales dengan isi Supabase.
  Future<void> muatSalesDariSupabase() async {
    final r = salesRepo;
    if (r == null) return;
    try {
      final k = await r.semuaKunjungan();
      final p = await r.semuaPesanan();
      kunjungan
        ..clear()
        ..addAll(k);
      pesananSales
        ..clear()
        ..addAll(p);
      errorSales = null;
    } catch (e) {
      errorSales = 'Data kunjungan & pesanan sales belum bisa dimuat. ${pesanErrorSales(e)}';
      debugPrint(errorSales);
    }
    notifyListeners();
  }

  /// Mengganti daftar pengguna dengan isi tabel `pengguna` di Supabase.
  /// Owner mendapat semua akun; role lain hanya melihat akunnya sendiri.
  Future<void> muatPenggunaDariSupabase() async {
    final r = penggunaRepo;
    if (r == null) return;
    try {
      final data = await r.semua();
      pengguna
        ..clear()
        ..addAll(data);
      errorPengguna = null;
    } catch (e) {
      errorPengguna = 'Daftar pengguna belum bisa dimuat. ${pesanErrorPengguna(e)}';
      debugPrint(errorPengguna);
    }
    notifyListeners();
  }

  /// Menyimpan perubahan nama / role / status ke database.
  /// Mengembalikan pesan error, atau null kalau berhasil.
  Future<String?> ubahPenggunaDb(Pengguna p) async {
    final r = penggunaRepo;
    if (r == null || p.id == null) return 'Pengguna tidak ditemukan.';
    try {
      await r.ubah(p.id!, nama: p.nama, role: p.role, aktif: p.aktif);
    } catch (e) {
      return pesanErrorPengguna(e);
    }
    final i = pengguna.indexWhere((e) => e.id == p.id);
    if (i >= 0) pengguna[i] = p;
    notifyListeners();
    return null;
  }

  /// Mengganti penjualan, pembelian, dan kartu stok dengan isi Supabase.
  Future<void> muatTransaksiDariSupabase() async {
    final r = transaksiRepo;
    if (r == null) return;
    try {
      final data = await r.semua();
      final kartu = await r.mutasi();
      penjualan
        ..clear()
        ..addAll(data.penjualan);
      pembelian
        ..clear()
        ..addAll(data.pembelian);
      mutasi
        ..clear()
        ..addAll(kartu);
      errorTransaksi = null;
    } catch (e) {
      errorTransaksi = 'Data transaksi belum bisa dimuat. ${pesanErrorDb(e)}';
      debugPrint(errorTransaksi);
    }
    notifyListeners();
  }

  /// Mengganti daftar supplier dengan isi tabel `supplier` di Supabase.
  Future<void> muatSupplierDariSupabase() async {
    final r = supplierRepo;
    if (r == null) return;
    try {
      final data = await r.semua();
      supplier
        ..clear()
        ..addAll(data);
      errorSupplier = null;
    } catch (e) {
      errorSupplier = 'Data supplier belum bisa dimuat dari Supabase. '
          'Pastikan isi supabase/jalankan_semua.sql sudah dijalankan. ($e)';
      debugPrint(errorSupplier);
    }
    notifyListeners();
  }

  /// Mengganti profil toko & pengaturan faktur dengan isi tabel `pengaturan_toko`.
  Future<void> muatPengaturanDariSupabase() async {
    final r = pengaturanRepo;
    if (r == null) return;
    try {
      final data = await r.muat();
      if (data == null) {
        errorPengaturan = 'Profil toko belum ada di Supabase. Jalankan isi supabase/jalankan_semua.sql.';
      } else {
        profil = data.profil;
        faktur = data.faktur;
        errorPengaturan = null;
      }
    } catch (e) {
      errorPengaturan = 'Profil toko belum bisa dimuat dari Supabase. '
          'Pastikan isi supabase/jalankan_semua.sql sudah dijalankan. ($e)';
      debugPrint(errorPengaturan);
    }
    notifyListeners();
  }

  /// Mengganti daftar pelanggan dengan isi tabel `pelanggan` di Supabase.
  Future<void> muatPelangganDariSupabase() async {
    final r = pelangganRepo;
    if (r == null) return;
    try {
      final data = await r.semua();
      pelanggan
        ..clear()
        ..addAll(data);
      errorPelanggan = null;
    } catch (e) {
      errorPelanggan =
          'Data pelanggan belum bisa dimuat dari Supabase. '
          'Pastikan isi supabase/jalankan_semua.sql sudah dijalankan. ($e)';
      debugPrint(errorPelanggan);
    }
    notifyListeners();
  }

  /// Mengganti daftar barang dengan isi tabel `barang` di Supabase.
  Future<void> muatBarangDariSupabase() async {
    final r = repo;
    if (r == null) return;
    memuatBarang = true;
    notifyListeners();
    try {
      final data = await r.semua();
      barang
        ..clear()
        ..addAll(data);
      errorSinkron = null;
    } catch (e) {
      errorSinkron = 'Gagal memuat barang dari Supabase: $e';
      debugPrint(errorSinkron);
    }
    memuatBarang = false;
    notifyListeners();
  }

  void _sinkron(Future<void> Function(BarangRepo r) aksi) {
    final r = repo;
    if (r != null) _tangkapError(aksi(r));
  }

  void _sinkronKontak(bool isSupplier, Future<void> Function(KontakRepo r) aksi) {
    final r = isSupplier ? supplierRepo : pelangganRepo;
    if (r != null) _tangkapError(aksi(r));
  }

  void _tangkapError(Future<void> f) {
    f.catchError((Object e) {
      errorSinkron = 'Perubahan terakhir gagal disimpan ke Supabase: ${pesanErrorDb(e)}';
      debugPrint('$errorSinkron ($e)');
      notifyListeners();
    });
  }

  void tutupErrorSinkron() {
    errorSinkron = null;
    notifyListeners();
  }

  // ---------------------------------------------------------------- Barang
  Barang? cariBarang(String kode) {
    for (final b in barang) {
      if (b.kode == kode) return b;
    }
    return null;
  }

  /// Barang yang perlu diisi ulang. Barang dengan min. stok 0 (belum diatur)
  /// tidak ikut, supaya notifikasi tidak penuh oleh barang hasil impor Excel.
  List<Barang> get stokMenipis =>
      barang.where((b) => b.minStok > 0 && b.stok <= b.minStok).toList()
        ..sort((a, b) => (a.stok / max(a.minStok, 1)).compareTo(b.stok / max(b.minStok, 1)));

  double get nilaiStok => barang.fold(0, (s, b) => s + b.nilaiStok);

  /// Menyimpan data barang. Kalau [stokBaru] diisi dan berbeda dari stok
  /// sekarang, stok ikut diubah dan dicatat di kartu stok sebagai penyesuaian.
  void simpanBarang(Barang b, {String? kodeLama, int? stokBaru}) {
    final i = barang.indexWhere((e) => e.kode == (kodeLama ?? b.kode));
    if (i >= 0) {
      barang[i] = b;
    } else {
      barang.add(b);
    }
    final perubahan = stokBaru == null ? 0 : stokBaru - b.stok;
    const ket = 'Ubah data barang';
    final r = repo;
    final t = transaksiRepo;
    if (r != null) {
      // Berurutan: data barang (mungkin ganti kode) dulu, baru stoknya.
      _tangkapError(() async {
        await r.simpan(b, kodeLama: kodeLama, baru: i < 0);
        if (perubahan != 0 && t != null) await t.sesuaikanStok(b.kode, stokBaru!, ket);
      }());
    }
    if (perubahan != 0) _ubahStok(b, perubahan, ket, DateTime.now(), sinkron: t == null);
    notifyListeners();
  }

  void hapusBarang(String kode) {
    barang.removeWhere((b) => b.kode == kode);
    _sinkron((r) => r.hapus(kode));
    notifyListeners();
  }

  /// Penyesuaian stok manual (stock opname).
  void sesuaikanStok(String kode, int stokBaru, String keterangan) {
    final b = cariBarang(kode);
    if (b == null) return;
    final r = transaksiRepo;
    if (r != null) {
      // Database mencatat stok dan kartu stok sekaligus.
      _tangkapError(r.sesuaikanStok(kode, stokBaru, keterangan));
    }
    _ubahStok(b, stokBaru - b.stok, keterangan, DateTime.now(), sinkron: r == null);
    notifyListeners();
  }

  /// [sinkron] false kalau stok di database sudah diubah oleh fungsi database.
  void _ubahStok(Barang b, int delta, String keterangan, DateTime tanggal, {bool sinkron = true}) {
    b.stok = max(0, b.stok + delta);
    if (sinkron) _sinkron((r) => r.ubahStok(b.kode, b.stok));
    mutasi.insert(
      0,
      MutasiStok(
        tanggal: tanggal,
        kodeBarang: b.kode,
        namaBarang: b.nama,
        perubahan: delta,
        stokAkhir: b.stok,
        keterangan: keterangan,
      ),
    );
  }

  // ------------------------------------------------------ Supplier/Pelanggan
  void simpanKontak(bool isSupplier, Kontak k, {String? kodeLama}) {
    final list = isSupplier ? supplier : pelanggan;
    final i = list.indexWhere((e) => e.kode == (kodeLama ?? k.kode));
    if (i >= 0) {
      list[i] = k;
    } else {
      list.add(k);
    }
    _sinkronKontak(isSupplier, (r) => r.simpan(k, kodeLama: kodeLama));
    notifyListeners();
  }

  void hapusKontak(bool isSupplier, String kode) {
    (isSupplier ? supplier : pelanggan).removeWhere((e) => e.kode == kode);
    _sinkronKontak(isSupplier, (r) => r.hapus(kode));
    notifyListeners();
  }

  // -------------------------------------------------------------- Transaksi
  /// Menyimpan penjualan. Mengembalikan pesan error, atau null kalau berhasil.
  /// Dengan Supabase, nomor faktur [Transaksi.kode] diganti nomor dari database.
  Future<String?> tambahPenjualan(Transaksi t) async {
    final butuh = <String, int>{};
    for (final i in t.items) {
      butuh[i.kodeBarang] = (butuh[i.kodeBarang] ?? 0) + i.qtyDasar;
    }
    for (final e in butuh.entries) {
      final b = cariBarang(e.key);
      if (b == null) return 'Barang ${e.key} tidak ditemukan';
      if (b.stok < e.value) {
        return 'Stok ${b.nama} tidak cukup (tersedia ${b.stok} ${b.satuan})';
      }
    }
    final err = await _simpanKeDb(t, penjualan: true);
    if (err != null) return err;
    for (final i in t.items) {
      final b = cariBarang(i.kodeBarang)!;
      i.hargaPokok = b.hargaBeli * i.isi;
      _ubahStok(b, -i.qtyDasar, 'Penjualan ${t.kode}${_keteranganSatuan(i)}', t.tanggal,
          sinkron: transaksiRepo == null);
    }
    penjualan.add(t);
    notifyListeners();
    return null;
  }

  /// Menyimpan pembelian. Mengembalikan pesan error, atau null kalau berhasil.
  Future<String?> tambahPembelian(Transaksi t) async {
    final err = await _simpanKeDb(t, penjualan: false);
    if (err != null) return err;
    for (final i in t.items) {
      final b = cariBarang(i.kodeBarang);
      if (b == null) continue;
      // Harga beli terakhir per satuan dasar = harga setelah diskon ÷ isi (mis. per Dus ÷ 50).
      b.hargaBeli = i.hargaBersih / i.isi;
      i.hargaPokok = i.hargaBersih;
      _ubahStok(b, i.qtyDasar, 'Pembelian ${t.kode}${_keteranganSatuan(i)}', t.tanggal,
          sinkron: transaksiRepo == null);
    }
    pembelian.add(t);
    notifyListeners();
    return null;
  }

  /// Mis. " (2 Dus)" untuk kartu stok kalau dibeli/dijual bukan dalam satuan dasar.
  static String _keteranganSatuan(ItemTransaksi i) => i.isi > 1 ? ' (${i.qty} ${i.satuan})' : '';

  Future<String?> _simpanKeDb(Transaksi t, {required bool penjualan}) async {
    final r = transaksiRepo;
    if (r == null) return null;
    try {
      t.kode = await r.simpan(t, penjualan: penjualan);
      return null;
    } catch (e) {
      return pesanErrorDb(e);
    }
  }

  /// Menghapus transaksi dan mengembalikan stok seperti semula.
  /// Mengembalikan pesan error, atau null kalau berhasil.
  Future<String?> hapusTransaksi(Transaksi t, {required bool isPenjualan}) async {
    final r = transaksiRepo;
    if (r != null) {
      try {
        await r.hapus(t.kode);
      } catch (e) {
        return pesanErrorDb(e);
      }
    }
    for (final i in t.items) {
      final b = cariBarang(i.kodeBarang);
      if (b == null) continue;
      _ubahStok(b, isPenjualan ? i.qtyDasar : -i.qtyDasar, 'Batal ${t.kode}', DateTime.now(), sinkron: r == null);
    }
    (isPenjualan ? penjualan : pembelian).remove(t);
    notifyListeners();
    return null;
  }

  // ----------------------------------------------- Kunjungan & pesanan sales
  /// Kunjungan [sales] yang sedang berlangsung (belum check-out), null kalau tidak ada.
  Kunjungan? kunjunganAktif(String sales) {
    Kunjungan? hasil;
    for (final k in kunjungan) {
      if (k.sales == sales && k.berlangsung && (hasil == null || k.checkIn.isAfter(hasil.checkIn))) hasil = k;
    }
    return hasil;
  }

  /// Alasan check-in ditolak, atau null kalau boleh: lokasi GPS wajib dan harus
  /// dalam radius [Kunjungan.radiusOutlet] dari titik outlet terdaftar.
  /// [outlet] null = outlet baru (titiknya nanti = lokasi sales saat ini).
  static String? cekLokasiCheckIn(Kontak? outlet, Koordinat? lokasi) {
    if (lokasi == null) return 'Lokasi GPS wajib untuk check-in. Izinkan akses lokasi lalu coba lagi.';
    if (outlet == null) return null;
    if (!outlet.adaLokasi) {
      return 'Outlet ${outlet.nama} belum punya titik lokasi. Daftarkan titiknya dulu saat berada di outlet.';
    }
    final jarak = jarakMeter(lokasi.lat, lokasi.lng, outlet.lat!, outlet.lng!);
    if (jarak > Kunjungan.radiusOutlet) {
      return 'Anda berada ${jarak.round()} m dari ${outlet.nama}. '
          'Check-in hanya bisa dalam radius ${Kunjungan.radiusOutlet.round()} m dari outlet.';
    }
    return null;
  }

  /// Check-in ke outlet terdaftar dengan [kodePelanggan], atau outlet baru
  /// bernama [outlet] (kodePelanggan null) yang langsung masuk Data Pelanggan
  /// dengan titik = [lokasi]. Satu sales hanya boleh punya satu kunjungan berjalan.
  /// Dengan Supabase, waktu, nomor, dan cek jarak dilakukan database.
  Future<String?> checkIn({
    required String sales,
    required String outlet,
    String? kodePelanggan,
    String daerah = '',
    Koordinat? lokasi,
    String catatan = '',
  }) async {
    final aktif = kunjunganAktif(sales);
    if (aktif != null) return 'Anda masih punya kunjungan yang belum check-out (${aktif.kode}).';
    final terdaftar = kodePelanggan == null ? null : pelanggan.where((k) => k.kode == kodePelanggan).firstOrNull;
    if (kodePelanggan != null && terdaftar == null) return 'Outlet tidak ditemukan.';
    if (terdaftar == null && pelanggan.any((k) => k.nama.toLowerCase() == outlet.trim().toLowerCase())) {
      return 'Outlet ${outlet.trim()} sudah terdaftar. Pilih dari daftar pelanggan.';
    }
    final tolak = cekLokasiCheckIn(terdaftar, lokasi);
    if (tolak != null) return tolak;
    final r = salesRepo;
    if (r != null) {
      try {
        await r.checkIn(
          outlet: outlet,
          kodePelanggan: kodePelanggan,
          daerah: daerah,
          lat: lokasi!.lat,
          lng: lokasi.lng,
          catatan: catatan,
        );
      } catch (e) {
        return pesanErrorSales(e);
      }
      await Future.wait([muatSalesDariSupabase(), muatPelangganDariSupabase()]);
      return null;
    }
    if (terdaftar == null) {
      // Outlet baru dari lapangan: titik lokasinya = lokasi sales saat ini.
      pelanggan.add(Kontak(
        kode: kodeKontakBaru(false),
        nama: outlet.trim(),
        daerah: daerah,
        lat: lokasi!.lat,
        lng: lokasi.lng,
      ));
    }
    kunjungan.insert(
      0,
      Kunjungan(
        kode: _kodeBerikut('KJ', kunjungan.map((e) => e.kode), 5),
        sales: sales,
        outlet: terdaftar?.nama ?? outlet.trim(),
        daerah: terdaftar?.daerah ?? daerah,
        checkIn: DateTime.now(),
        latIn: lokasi?.lat,
        lngIn: lokasi?.lng,
        catatan: catatan,
      ),
    );
    notifyListeners();
    return null;
  }

  Future<String?> checkOut(Kunjungan k, {Koordinat? lokasi, String catatan = ''}) async {
    if (!k.berlangsung) return 'Kunjungan ${k.kode} sudah check-out.';
    final sisa = k.sisaSebelumCheckOut();
    if (sisa > Duration.zero) {
      return 'Check-out baru bisa ${Kunjungan.durasiMinimum.inMinutes} menit setelah check-in '
          '(sisa ${sisa.inMinutes + 1} menit).';
    }
    final r = salesRepo;
    if (r != null) {
      try {
        await r.checkOut(k.kode, lat: lokasi?.lat, lng: lokasi?.lng, catatan: catatan);
      } catch (e) {
        return pesanErrorSales(e);
      }
      await muatSalesDariSupabase();
      return null;
    }
    k
      ..checkOut = DateTime.now()
      ..latOut = lokasi?.lat
      ..lngOut = lokasi?.lng;
    if (catatan.isNotEmpty) k.catatan = k.catatan.isEmpty ? catatan : '${k.catatan}\n$catatan';
    notifyListeners();
    return null;
  }

  Future<String?> tambahAktivitas(Kunjungan k, String keterangan) async {
    if (!k.berlangsung) return 'Kunjungan ${k.kode} sudah check-out.';
    final r = salesRepo;
    if (r != null) {
      try {
        await r.tambahAktivitas(k.kode, keterangan);
      } catch (e) {
        return pesanErrorSales(e);
      }
      await muatSalesDariSupabase();
      return null;
    }
    k.aktivitas.add(AktivitasKunjungan(waktu: DateTime.now(), keterangan: keterangan));
    notifyListeners();
    return null;
  }

  /// Menyimpan pesanan sales baru (status Baru). Dengan Supabase, nomor pesanan
  /// diganti nomor dari database dan harga Sales dihitung ulang di server.
  Future<String?> simpanPesananBaru(PesananSales p) async {
    final r = salesRepo;
    if (r != null) {
      try {
        p.kode = await r.simpanPesanan(p);
      } catch (e) {
        return pesanErrorSales(e);
      }
      await muatSalesDariSupabase();
      return null;
    }
    pesananSales.insert(0, p);
    notifyListeners();
    return null;
  }

  // ------------------------------------------------------- Pesanan sales
  /// Memproses pesanan sales menjadi transaksi penjualan (stok berkurang).
  /// Mengembalikan pesan error, atau null kalau berhasil.
  Future<String?> prosesPesanan(PesananSales p, {required String statusBayar, required String oleh}) async {
    if (!p.baru) return 'Pesanan ${p.kode} sudah ${p.status.toLowerCase()}.';
    final r = salesRepo;
    // Pesanan "diambil" dulu supaya admin lain tidak memprosesnya bersamaan.
    if (r != null) {
      try {
        if (!await r.klaimPesanan(p.kode, oleh)) {
          return 'Pesanan ${p.kode} sudah diproses atau dibatalkan pengguna lain. Muat ulang halaman.';
        }
      } catch (e) {
        return pesanErrorSales(e);
      }
    }
    final t = Transaksi(
      kode: kodePenjualanBaru,
      tanggal: DateUtils.dateOnly(DateTime.now()),
      pihak: p.outlet,
      status: statusBayar,
      daerah: p.daerah,
      diskon: p.diskon,
      catatan: 'Dari pesanan ${p.kode} (sales ${p.sales})${p.catatan.isEmpty ? '' : '. ${p.catatan}'}',
      items: [
        for (final i in p.items)
          ItemTransaksi(
            kodeBarang: i.kodeBarang,
            namaBarang: i.namaBarang,
            satuan: i.satuan,
            qty: i.qty,
            harga: i.harga,
            diskon: i.diskon,
            isi: i.isi,
            satuanDasar: i.satuanDasar,
          ),
      ],
    );
    final err = await tambahPenjualan(t);
    if (err != null) {
      if (r != null) {
        try {
          await r.kembalikanKeBaru(p.kode);
        } catch (e) {
          debugPrint('Gagal mengembalikan status pesanan ${p.kode}: $e');
        }
      }
      return err;
    }
    p
      ..status = 'Diproses'
      ..kodePenjualan = t.kode
      ..diprosesOleh = oleh;
    if (r != null) _tangkapError(r.isiKodePenjualan(p.kode, t.kode));
    notifyListeners();
    return null;
  }

  /// Membatalkan pesanan sales yang masih baru (stok tidak berubah).
  Future<String?> batalkanPesanan(PesananSales p, {required String oleh}) async {
    if (!p.baru) return 'Pesanan ${p.kode} sudah ${p.status.toLowerCase()}.';
    final r = salesRepo;
    if (r != null) {
      try {
        if (!await r.batalkanPesanan(p.kode, oleh)) {
          return 'Pesanan ${p.kode} sudah diproses atau dibatalkan pengguna lain. Muat ulang halaman.';
        }
      } catch (e) {
        return pesanErrorSales(e);
      }
    }
    p
      ..status = 'Dibatalkan'
      ..diprosesOleh = oleh;
    notifyListeners();
    return null;
  }

  void ubahStatus(Transaksi t, String status) {
    t.status = status;
    final r = transaksiRepo;
    if (r != null) _tangkapError(r.ubahStatus(t.kode, status));
    notifyListeners();
  }

  Iterable<Transaksi> dalam(List<Transaksi> list, DateTimeRange r) => list.where((t) => dalamRentang(t.tanggal, r));

  double totalDalam(List<Transaksi> list, DateTimeRange r) => dalam(list, r).fold(0, (s, t) => s + t.total);

  double labaKotorDalam(DateTimeRange r) => dalam(penjualan, r).fold(0, (s, t) => s + t.labaKotor);

  double biayaDalam(DateTimeRange r) => biaya.where((b) => dalamRentang(b.tanggal, r)).fold(0, (s, b) => s + b.jumlah);

  List<int> get tahunTersedia {
    final set = <int>{DateTime.now().year};
    for (final t in [...penjualan, ...pembelian]) {
      set.add(t.tanggal.year);
    }
    return set.toList()..sort();
  }

  // -------------------------------------------------------------- Kode baru
  String _kodeBerikut(String prefix, Iterable<String> kode, int digit) {
    var maks = 0;
    for (final k in kode) {
      if (!k.startsWith(prefix)) continue;
      final n = int.tryParse(k.substring(prefix.length));
      if (n != null && n > maks) maks = n;
    }
    return '$prefix${(maks + 1).toString().padLeft(digit, '0')}';
  }

  String get kodeBarangBaru => _kodeBerikut('BRG', barang.map((e) => e.kode), 4);
  String get kodePenjualanBaru => _kodeBerikut('PJ', penjualan.map((e) => e.kode), 5);
  String get kodePembelianBaru => _kodeBerikut('PB', pembelian.map((e) => e.kode), 5);
  String get kodePesananBaru => _kodeBerikut('PS', pesananSales.map((e) => e.kode), 5);
  String kodeKontakBaru(bool isSupplier) => isSupplier
      ? _kodeBerikut('SUP', supplier.map((e) => e.kode), 3)
      : _kodeBerikut('PLG', pelanggan.map((e) => e.kode), 3);

  // ---------------------------------------------------- Pengguna & lainnya
  void simpanPengguna(Pengguna p, {String? usernameLama}) {
    final i = pengguna.indexWhere((e) => e.username == (usernameLama ?? p.username));
    if (i >= 0) {
      pengguna[i] = p;
    } else {
      pengguna.add(p);
    }
    notifyListeners();
  }

  Pengguna? penggunaDenganEmail(String email) {
    final e = email.trim().toLowerCase();
    for (final p in pengguna) {
      if (p.email.toLowerCase() == e) return p;
    }
    return null;
  }

  void hapusPengguna(String username) {
    pengguna.removeWhere((e) => e.username == username);
    notifyListeners();
  }

  void tambahBiaya(Biaya b) {
    biaya.add(b);
    notifyListeners();
  }

  void hapusBiaya(Biaya b) {
    biaya.remove(b);
    notifyListeners();
  }

  void simpanFaktur(PengaturanFaktur f) {
    faktur = f;
    final r = pengaturanRepo;
    if (r != null) _tangkapError(r.simpanFaktur(f));
    notifyListeners();
  }

  /// Daerah yang sudah dipakai pelanggan & supplier (urut abjad).
  List<String> get daerahTerpakai {
    final set = <String>{};
    for (final d in [
      for (final k in [...pelanggan, ...supplier]) k.daerah,
      for (final t in [...penjualan, ...pembelian]) t.daerah,
    ]) {
      if (d.trim().isNotEmpty) set.add(d.trim());
    }
    return set.toList()..sort();
  }

  /// Daerah pelanggan (atau supplier) dengan nama [nama].
  String daerahPihak(bool isSupplier, String nama) {
    final d = cariKontak(isSupplier, nama)?.daerah.trim() ?? '';
    return d.isEmpty ? tanpaDaerah : d;
  }

  /// Daerah transaksi [t]; transaksi lama tanpa daerah memakai daerah pelanggannya.
  String daerahTransaksi(Transaksi t, {required bool penjualan}) =>
      t.daerah.trim().isNotEmpty ? t.daerah.trim() : daerahPihak(!penjualan, t.pihak);

  /// Menyamakan penulisan daerah dengan yang sudah ada (mis. "medan" → "Medan"),
  /// supaya laporan per daerah tidak terpecah karena beda huruf besar/kecil.
  String rapikanDaerah(String daerah) {
    final d = daerah.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (d.isEmpty) return '';
    for (final x in [...daerahTerpakai, ...daerahSaran]) {
      if (x.toLowerCase() == d.toLowerCase()) return x;
    }
    return d.split(' ').map((w) => w.isEmpty ? w : w[0].toUpperCase() + w.substring(1)).join(' ');
  }

  Kontak? cariKontak(bool isSupplier, String nama) {
    for (final k in isSupplier ? supplier : pelanggan) {
      if (k.nama == nama) return k;
    }
    return null;
  }

  void simpanProfil(ProfilToko p) {
    profil = p;
    final r = pengaturanRepo;
    if (r != null) _tangkapError(r.simpanProfil(p));
    notifyListeners();
  }

  // ------------------------------------------------------------ Data contoh
  void muatDataContoh() {
    barang
      ..clear()
      ..addAll([
        _b('BRG0003', 'Besi Beton 10mm', 'Besi & Baja', 'Batang', 120, 30, 65000, 75000),
        _b('BRG0005', 'Plat Besi 2mm', 'Besi & Baja', 'Lembar', 40, 10, 180000, 210000),
        _b('BRG0012', 'Semen Tiga Roda', 'Perlengkapan Bangunan', 'Sak', 5, 20, 45000, 50000),
        _b('BRG0021', 'Besi Hollow 4x4', 'Besi & Baja', 'Pcs', 80, 20, 16000, 20000),
        _b('BRG0031', 'Cat Nippon 1kg', 'Cat', 'Kaleng', 3, 15, 21000, 25000)..isiDus = 12,
        _b('BRG0034', 'Cat Avian 5kg', 'Cat', 'Galon', 25, 10, 95000, 115000),
        _b('BRG0045', 'Paku 5 cm', 'Perlengkapan Bangunan', 'Kg', 2, 10, 8000, 10000),
        _b('BRG0050', 'Palu Kambing', 'Alat Pertukangan', 'Pcs', 30, 10, 35000, 45000),
        _b('BRG0052', 'Gergaji Kayu', 'Alat Pertukangan', 'Pcs', 18, 5, 55000, 70000),
        _b('BRG0067', 'Lem Kaca', 'Lainnya', 'Tube', 6, 20, 10000, 13000)..isiKotak = 12..isiDus = 144,
        _b('BRG0071', 'Kunci Pintu Solid', 'Kunci & Engsel', 'Set', 22, 8, 85000, 110000),
        _b('BRG0089', 'Engsel Pintu', 'Kunci & Engsel', 'Pcs', 3, 15, 11000, 15000)..isiKotak = 10..isiDus = 50,
        _b('BRG0090', 'Pipa PVC 3/4"', 'Perlengkapan Bangunan', 'Batang', 60, 20, 22000, 28000),
        _b('BRG0095', 'Meteran 5m', 'Alat Pertukangan', 'Pcs', 15, 5, 25000, 35000),
        _b('BRG0098', 'Amplas Kayu', 'Lainnya', 'Lembar', 90, 30, 2500, 4000)..isiDus = 100,
        // Dijual per lusin: 1 Dus = 5 Lusin (60 Bh).
        _b('BRG0099', 'Water Pas Eurostar 12"', 'Alat Pertukangan', 'Lusin', 8, 2, 300000, 360000)..isiDus = 5,
      ]);

    supplier
      ..clear()
      ..addAll([
        Kontak(
          kode: 'SUP001',
          nama: 'PT BESI UTAMA',
          telepon: '061-4550123',
          alamat: 'Jl. Industri No. 12',
          daerah: 'Medan',
        ),
        Kontak(
          kode: 'SUP002',
          nama: 'CV CAT MAKMUR',
          telepon: '0812-3456-7890',
          alamat: 'Jl. Merdeka No. 45',
          daerah: 'Medan',
        ),
        Kontak(
          kode: 'SUP003',
          nama: 'TOKO TEKNIK JAYA',
          telepon: '0813-2222-1111',
          alamat: 'Jl. Pahlawan No. 8',
          daerah: 'Banda Aceh',
        ),
        Kontak(
          kode: 'SUP004',
          nama: 'SINAR LOGAM',
          telepon: '061-7778899',
          alamat: 'Jl. Sisingamangaraja',
          daerah: 'Medan',
        ),
        Kontak(
          kode: 'SUP005',
          nama: 'MITRA BANGUNAN',
          telepon: '0815-9090-1212',
          alamat: 'Jl. Teuku Umar No. 101',
          daerah: 'Banda Aceh',
        ),
      ]);

    pelanggan
      ..clear()
      ..addAll([
        Kontak(
          kode: 'PLG001',
          nama: 'TOKO MAJU',
          telepon: '0812-1111-2222',
          alamat: 'Jl. Melati No. 3',
          daerah: 'Banda Aceh',
          lat: 5.5483,
          lng: 95.3238,
        ),
        Kontak(
          kode: 'PLG002',
          nama: 'BANGUN JAYA',
          telepon: '0813-3333-4444',
          alamat: 'Jl. Kenanga No. 17',
          daerah: 'Medan',
        ),
        Kontak(
          kode: 'PLG003',
          nama: 'PERINTIS MAKMUR',
          telepon: '0821-5555-6666',
          alamat: 'Jl. Anggrek No. 9',
          daerah: 'Lhokseumawe',
        ),
        Kontak(
          kode: 'PLG004',
          nama: 'KITA BAKARAN BATU',
          telepon: '0857-7777-8888',
          alamat: 'Jl. Mawar No. 21',
          daerah: 'Medan',
        ),
        Kontak(
          kode: 'PLG005',
          nama: 'KO FENDY',
          telepon: '0819-9999-0000',
          alamat: 'Jl. Dahlia No. 5',
          daerah: 'Binjai',
          lat: 3.6001,
          lng: 98.4854,
        ),
        Kontak(kode: 'PLG006', nama: 'UMUM', alamat: '-'),
      ]);

    pengguna
      ..clear()
      ..addAll([
        Pengguna(username: 'owner', nama: 'Pemilik Toko', role: 'Owner', email: 'owner@sinarsehati.id'),
        Pengguna(username: 'admin', nama: 'Budi Santoso', role: 'Admin', email: 'admin@sinarsehati.id'),
        Pengguna(username: 'sales1', nama: 'Rina Lestari', role: 'Sales', email: 'sales@sinarsehati.id'),
        Pengguna(username: 'sales2', nama: 'Dewi Anggraini', role: 'Sales', email: 'dewi@sinarsehati.id', aktif: false),
      ]);

    profil = ProfilToko(
      nama: 'Sinar Sehati',
      alamat: 'Toko Perkakas & Kunci Pintu',
      telepon: '0812-0000-1234',
      email: 'admin@sinarsehati.id',
    );

    // Penjualan & pembelian mulai kosong; dengan Supabase diambil dari database.
    penjualan.clear();
    pembelian.clear();
    biaya.clear();
    mutasi.clear();
    _muatSalesContoh();
    notifyListeners();
    // Saat memakai Supabase, barang, pelanggan & transaksi tetap diambil dari database.
    if (repo != null) muatDariSupabase();
  }

  /// Kunjungan & pesanan sales contoh untuk mode demo (tanggal relatif terhadap hari ini).
  void _muatSalesContoh() {
    final skrg = DateTime.now();
    DateTime hariLalu(int hari, int jam, [int menit = 0]) =>
        DateTime(skrg.year, skrg.month, skrg.day - hari, jam, menit);
    AktivitasKunjungan akt(DateTime mulai, int menit, String ket) =>
        AktivitasKunjungan(waktu: mulai.add(Duration(minutes: menit)), keterangan: ket);

    final k1 = hariLalu(3, 9);
    final k2 = hariLalu(2, 10);
    final k3 = hariLalu(1, 13);
    kunjungan
      ..clear()
      ..addAll([
        Kunjungan(
          kode: 'KJ00001',
          sales: 'Rina Lestari',
          outlet: 'TOKO MAJU',
          daerah: 'Banda Aceh',
          checkIn: k1,
          checkOut: k1.add(const Duration(minutes: 42)),
          latIn: 5.5483,
          lngIn: 95.3238,
          latOut: 5.5484,
          lngOut: 95.3239,
          catatan: 'Stok batu grinda hampir habis, minta penawaran.',
          aktivitas: [
            akt(k1, 5, 'Cek stok di rak outlet'),
            akt(k1, 15, 'Menawarkan produk baru'),
            akt(k1, 35, 'Mengambil pesanan PS00001'),
          ],
        ),
        Kunjungan(
          kode: 'KJ00002',
          sales: 'Rina Lestari',
          outlet: 'KO FENDY',
          daerah: 'Binjai',
          checkIn: k2,
          checkOut: k2.add(const Duration(minutes: 3)),
          latIn: 3.6001,
          lngIn: 98.4854,
          latOut: 3.6001,
          lngOut: 98.4854,
          aktivitas: [akt(k2, 1, 'Bertemu pemilik outlet')],
        ),
        Kunjungan(
          kode: 'KJ00003',
          sales: 'Rina Lestari',
          outlet: 'TOKO MAJU',
          daerah: 'Banda Aceh',
          checkIn: k3,
          checkOut: k3.add(const Duration(hours: 1, minutes: 15)),
          latIn: 5.5560,
          lngIn: 95.3170,
          latOut: 5.5700,
          lngOut: 95.3300,
          catatan: 'Check-out dari lokasi yang berbeda.',
          aktivitas: [akt(k3, 10, 'Menagih pembayaran'), akt(k3, 50, 'Mengambil pesanan PS00002')],
        ),
        Kunjungan(
          kode: 'KJ00004',
          sales: 'Rina Lestari',
          outlet: 'TOKO MAJU',
          daerah: 'Banda Aceh',
          checkIn: skrg.subtract(const Duration(minutes: 45)),
          latIn: 5.5483,
          lngIn: 95.3238,
          aktivitas: [
            AktivitasKunjungan(waktu: skrg.subtract(const Duration(minutes: 43)), keterangan: 'Cek stok di rak outlet'),
          ],
        ),
      ]);

    ItemTransaksi item(String kode, int qty, {String? satuan, int isi = 1, double diskon = 0}) {
      final b = cariBarang(kode)!;
      return ItemTransaksi(
        kodeBarang: b.kode,
        namaBarang: b.nama,
        satuan: satuan ?? b.satuan,
        qty: qty,
        harga: b.hargaJual * isi,
        diskon: diskon,
        isi: isi,
        satuanDasar: b.satuan,
      );
    }

    pesananSales
      ..clear()
      ..addAll([
        PesananSales(
          kode: 'PS00001',
          tanggal: hariLalu(3, 9, 35),
          sales: 'Rina Lestari',
          outlet: 'TOKO MAJU',
          daerah: 'Banda Aceh',
          kodeKunjungan: 'KJ00001',
          catatan: 'Kirim besok pagi.',
          items: [item('BRG0003', 10), item('BRG0021', 20), item('BRG0050', 3)],
        ),
        PesananSales(
          kode: 'PS00002',
          tanggal: hariLalu(1, 13, 50),
          sales: 'Rina Lestari',
          outlet: 'TOKO MAJU',
          daerah: 'Banda Aceh',
          kodeKunjungan: 'KJ00003',
          diskon: 5000,
          items: [item('BRG0099', 1, satuan: 'Dus', isi: 5, diskon: 5), item('BRG0098', 20)],
        ),
        PesananSales(
          kode: 'PS00003',
          tanggal: hariLalu(2, 11),
          sales: 'Rina Lestari',
          outlet: 'KO FENDY',
          daerah: 'Binjai',
          status: 'Dibatalkan',
          catatan: 'Dibatalkan: outlet belum jadi pesan.',
          items: [item('BRG0052', 2)],
        ),
      ]);
  }

  Barang _b(String kode, String nama, String kat, String sat, int stok, int min, double beli, double jual) => Barang(
    kode: kode,
    nama: nama,
    kategori: kat,
    satuan: sat,
    stok: stok,
    minStok: min,
    hargaBeli: beli,
    hargaJual: jual,
  );
}

/// Menyediakan [AppState] ke seluruh widget. Ambil dengan `AppScope.of(context)`.
///
/// [pemicu] (opsional) menentukan kapan widget di bawahnya dibangun ulang;
/// dipakai shell agar halaman yang sedang tersembunyi tidak ikut rebuild.
class AppScope extends InheritedNotifier<Listenable> {
  const AppScope({super.key, required this.state, Listenable? pemicu, required super.child})
    : super(notifier: pemicu ?? state);

  final AppState state;

  static AppState of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<AppScope>()!.state;

  /// Ambil state tanpa ikut rebuild (untuk dipakai di callback).
  static AppState read(BuildContext context) => context.getInheritedWidgetOfExactType<AppScope>()!.state;
}
