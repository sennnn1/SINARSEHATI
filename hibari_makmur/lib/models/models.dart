import 'dart:math';

/// Jarak dua titik GPS dalam meter (rumus haversine).
double jarakMeter(double lat1, double lng1, double lat2, double lng2) {
  const r = 6371000.0;
  double rad(double d) => d * pi / 180;
  final dLat = rad(lat2 - lat1);
  final dLng = rad(lng2 - lng1);
  final a = pow(sin(dLat / 2), 2) + cos(rad(lat1)) * cos(rad(lat2)) * pow(sin(dLng / 2), 2);
  return 2 * r * asin(sqrt(a));
}

class Barang {
  Barang({
    required this.kode,
    required this.nama,
    required this.kategori,
    required this.satuan,
    required this.stok,
    required this.minStok,
    required this.hargaBeli,
    required this.hargaJual,
    this.isiKotak = 0,
    this.isiDus = 0,
  });

  String kode;
  String nama;
  String kategori;
  String satuan;
  int stok;
  int minStok;

  /// Harga beli & jual per [satuan] (satuan dasar: Pcs, Lusin, Kotak, dst).
  double hargaBeli;
  double hargaJual;

  /// Isi satu Kotak / satu Dus dalam [satuan] dasar; 0 = tidak dijual per kotak/dus.
  /// Diisi dari Pack 1 / Pack 2 di price list (untuk barang per lusin sudah dibagi 12).
  int isiKotak;
  int isiDus;

  double get nilaiStok => stok * hargaBeli;

  /// Satuan yang bisa dipilih di transaksi beserta isinya dalam satuan dasar,
  /// mis. Pcs (1), Kotak (10), Dus (50).
  List<({String nama, int isi})> get satuanTersedia => [
        (nama: satuan, isi: 1),
        if (isiKotak > 1 && satuan != 'Kotak') (nama: 'Kotak', isi: isiKotak),
        if (isiDus > 1 && satuan != 'Dus') (nama: 'Dus', isi: isiDus),
      ];

  /// Isi [namaSatuan] dalam satuan dasar (1 kalau satuan dasar / tidak dikenal).
  int isiSatuan(String namaSatuan) =>
      satuanTersedia.where((s) => s.nama == namaSatuan).firstOrNull?.isi ?? 1;

  /// Mis. "1 Dus = 5 Lusin (60 Bh)" untuk barang per lusin, "1 Dus = 400 Bh" untuk lainnya.
  String keteranganIsi(String namaSatuan) {
    final isi = isiSatuan(namaSatuan);
    final bh = satuan == 'Lusin' ? ' (${isi * 12} Bh)' : '';
    return '1 $namaSatuan = $isi $satuan$bh';
  }

  /// Stok dalam bentuk dus + sisa, mis. "2 Dus + 20 Pcs"; null kalau tidak ada dus.
  String? stokDalamDus() {
    if (isiDus <= 1 || satuan == 'Dus' || stok < isiDus) return null;
    final sisa = stok % isiDus;
    return '${stok ~/ isiDus} Dus${sisa == 0 ? '' : ' + $sisa $satuan'}';
  }

  String get statusStok => stok <= 0
      ? 'Habis'
      : stok <= minStok
          ? 'Menipis'
          : 'Aman';

  Barang copy() => Barang(
        kode: kode,
        nama: nama,
        kategori: kategori,
        satuan: satuan,
        stok: stok,
        minStok: minStok,
        hargaBeli: hargaBeli,
        hargaJual: hargaJual,
        isiKotak: isiKotak,
        isiDus: isiDus,
      );
}

/// Dipakai untuk Supplier maupun Pelanggan.
class Kontak {
  Kontak({
    required this.kode,
    required this.nama,
    this.telepon = '',
    this.alamat = '',
    this.daerah = '',
    this.lat,
    this.lng,
  });

  String kode;
  String nama;
  String telepon;
  String alamat;

  /// Kota / kabupaten, mis. Banda Aceh, Medan. Dipakai untuk laporan per daerah.
  String daerah;

  /// Titik lokasi outlet (khusus pelanggan); sales hanya bisa check-in dalam
  /// radius [Kunjungan.radiusOutlet] dari titik ini. Diatur Owner/Admin.
  double? lat;
  double? lng;

  bool get adaLokasi => lat != null && lng != null;
}

class ItemTransaksi {
  ItemTransaksi({
    required this.kodeBarang,
    required this.namaBarang,
    required this.satuan,
    required this.qty,
    required this.harga,
    this.diskon = 0,
    this.hargaPokok = 0,
    this.isi = 1,
    String? satuanDasar,
  }) : satuanDasar = satuanDasar ?? satuan;

  final String kodeBarang;
  final String namaBarang;

  /// Satuan yang dipakai di transaksi (mis. Dus); [qty] dan [harga] dalam satuan ini.
  final String satuan;
  final int qty;
  final double harga;

  /// Isi satu [satuan] dalam [satuanDasar] barang, mis. 1 Dus = 50 Pcs.
  final int isi;
  final String satuanDasar;

  /// Jumlah dalam satuan dasar; inilah yang menambah / mengurangi stok.
  int get qtyDasar => qty * isi;

  /// Harga per satuan dasar (per buah / per lusin), mis. harga per Dus ÷ 36.
  double get hargaDasar => harga / isi;

  /// Diskon per barang dalam persen (0–100).
  final double diskon;

  /// Harga beli per [satuan] saat transaksi (untuk menghitung HPP / laba kotor).
  double hargaPokok;

  /// Qty × harga sebelum diskon.
  double get bruto => qty * harga;
  double get nilaiDiskon => bruto * diskon / 100;

  /// Harga satuan setelah diskon barang.
  double get hargaBersih => harga * (1 - diskon / 100);
  double get subtotal => bruto - nilaiDiskon;
}

class Transaksi {
  Transaksi({
    required this.kode,
    required this.tanggal,
    required this.pihak,
    required this.items,
    required this.status,
    this.catatan = '',
    this.daerah = '',
    this.diskon = 0,
  });

  String kode;
  final DateTime tanggal;

  /// Nama pelanggan (penjualan) atau supplier (pembelian).
  final String pihak;

  /// Daerah tujuan/asal transaksi; awalnya diambil dari daerah pelanggan,
  /// bisa diubah (mis. pelanggan UMUM dari Medan).
  final String daerah;
  final List<ItemTransaksi> items;
  String status;
  final String catatan;

  /// Potongan untuk seluruh faktur dalam rupiah (di luar diskon per barang).
  final double diskon;

  bool get lunas => status == 'Lunas';

  /// Jumlah subtotal barang (sudah dikurangi diskon per barang).
  double get subtotal => items.fold(0, (s, i) => s + i.subtotal);
  double get diskonBarang => items.fold(0, (s, i) => s + i.nilaiDiskon);
  double get totalDiskon => diskonBarang + diskon;
  bool get adaDiskon => totalDiskon > 0;
  double get total => subtotal - diskon < 0 ? 0 : subtotal - diskon;

  /// Bagian [total] milik satu barang: potongan faktur dibagi rata
  /// sebanding subtotal tiap barang (dipakai di laporan per barang/daerah).
  double porsiTotal(ItemTransaksi i) => subtotal == 0 ? 0 : i.subtotal / subtotal * total;
  double get hpp => items.fold(0, (s, i) => s + i.qty * i.hargaPokok);
  double get labaKotor => total - hpp;
  int get jumlahQty => items.fold(0, (s, i) => s + i.qty);
}

class Pengguna {
  Pengguna({
    required this.username,
    required this.nama,
    required this.role,
    this.email = '',
    this.aktif = true,
    this.id,
    this.dibuatPada,
  });

  String username;
  String nama;
  String email;
  String role;
  bool aktif;

  /// Id akun di Supabase (kosong di mode demo).
  String? id;
  DateTime? dibuatPada;
}

class MutasiStok {
  MutasiStok({
    required this.tanggal,
    required this.kodeBarang,
    required this.namaBarang,
    required this.perubahan,
    required this.stokAkhir,
    required this.keterangan,
  });

  final DateTime tanggal;
  final String kodeBarang;
  final String namaBarang;
  final int perubahan;
  final int stokAkhir;
  final String keterangan;
}

class Biaya {
  Biaya({required this.tanggal, required this.keterangan, required this.jumlah});

  final DateTime tanggal;
  final String keterangan;
  final double jumlah;
}

class ProfilToko {
  ProfilToko({
    required this.nama,
    required this.alamat,
    required this.telepon,
    required this.email,
  });

  String nama;
  String alamat;
  String telepon;
  String email;
}

/// Pengaturan tampilan faktur (diatur di menu Pengaturan).
class PengaturanFaktur {
  PengaturanFaktur({
    this.ukuran = 'A5',
    this.judulPenjualan = 'FAKTUR PENJUALAN',
    this.judulPembelian = 'BUKTI PEMBELIAN',
    this.catatanKaki =
        'Terima kasih atas kepercayaan Anda.\nBarang yang sudah dibeli tidak dapat dikembalikan.',
    this.tampilkanLogo = true,
    this.tampilkanTandaTangan = true,
    this.tampilkanTerbilang = true,
    this.hitamPutih = false,
    this.rangkap = 'Tidak',
    List<String>? labelLembar,
  }) : labelLembar = labelLembar ?? ['Pelanggan', 'Arsip Toko', 'Gudang'];

  static const ukuranList = [
    'A4', 'A5', 'Continuous Form', 'Continuous 1/2', 'Struk 80 mm', 'Struk 58 mm', //
  ];

  /// - Tidak       : satu lembar biasa.
  /// - NCR 3 ply   : kertas rangkap 3 (putih/merah/kuning) untuk printer dot matrix;
  ///                 sekali cetak jadi 3, jadi PDF tetap 1 halaman + keterangan warna lembar.
  /// - 3 lembar    : kertas biasa; PDF berisi 3 salinan dengan label lembar masing-masing.
  static const rangkapList = ['Tidak', 'NCR 3 ply', '3 lembar'];
  static const warnaNcr = ['Putih', 'Merah', 'Kuning'];

  String ukuran;
  String judulPenjualan;
  String judulPembelian;
  String catatanKaki;
  bool tampilkanLogo;
  bool tampilkanTandaTangan;
  bool tampilkanTerbilang;

  /// Tanpa warna/arsiran & tanpa logo — paling jelas untuk printer dot matrix
  /// dan tembusan kertas rangkap.
  bool hitamPutih;
  String rangkap;

  /// Peruntukan lembar 1, 2, 3 (mis. Pelanggan, Arsip Toko, Gudang).
  List<String> labelLembar;

  bool get struk => ukuran.startsWith('Struk');

  /// Untuk disimpan di kolom `faktur` (jsonb) tabel pengaturan_toko.
  Map<String, dynamic> keMap() => {
        'ukuran': ukuran,
        'judulPenjualan': judulPenjualan,
        'judulPembelian': judulPembelian,
        'catatanKaki': catatanKaki,
        'tampilkanLogo': tampilkanLogo,
        'tampilkanTandaTangan': tampilkanTandaTangan,
        'tampilkanTerbilang': tampilkanTerbilang,
        'hitamPutih': hitamPutih,
        'rangkap': rangkap,
        'labelLembar': labelLembar,
      };

  /// Kebalikan [keMap]; isian yang tidak ada memakai nilai bawaan.
  factory PengaturanFaktur.dariMap(Map<String, dynamic> m) {
    final d = PengaturanFaktur();
    T ambil<T>(String k, T bawaan) => m[k] is T ? m[k] as T : bawaan;
    final ukuran = ambil('ukuran', d.ukuran);
    final rangkap = ambil('rangkap', d.rangkap);
    final label = m['labelLembar'];
    return PengaturanFaktur(
      ukuran: ukuranList.contains(ukuran) ? ukuran : d.ukuran,
      judulPenjualan: ambil('judulPenjualan', d.judulPenjualan),
      judulPembelian: ambil('judulPembelian', d.judulPembelian),
      catatanKaki: ambil('catatanKaki', d.catatanKaki),
      tampilkanLogo: ambil('tampilkanLogo', d.tampilkanLogo),
      tampilkanTandaTangan: ambil('tampilkanTandaTangan', d.tampilkanTandaTangan),
      tampilkanTerbilang: ambil('tampilkanTerbilang', d.tampilkanTerbilang),
      hitamPutih: ambil('hitamPutih', d.hitamPutih),
      rangkap: rangkapList.contains(rangkap) ? rangkap : d.rangkap,
      labelLembar: label is List && label.length == 3 ? [for (final l in label) '$l'] : null,
    );
  }
}

/// Satu catatan aktivitas sales selama kunjungan, mis. "Menawarkan produk baru".
class AktivitasKunjungan {
  AktivitasKunjungan({required this.waktu, required this.keterangan});

  final DateTime waktu;
  final String keterangan;
}

/// Kunjungan sales ke outlet dari aplikasi Android: check-in & check-out
/// merekam waktu dan koordinat GPS sebagai bukti kehadiran.
class Kunjungan {
  Kunjungan({
    required this.kode,
    required this.sales,
    required this.outlet,
    required this.checkIn,
    this.checkOut,
    this.latIn,
    this.lngIn,
    this.latOut,
    this.lngOut,
    this.daerah = '',
    this.catatan = '',
    List<AktivitasKunjungan>? aktivitas,
  }) : aktivitas = aktivitas ?? [];

  final String kode;

  /// Nama sales dan nama outlet (pelanggan) yang dikunjungi.
  final String sales;
  final String outlet;
  final String daerah;
  final DateTime checkIn;
  final double? latIn, lngIn;

  /// Diisi saat check-out.
  DateTime? checkOut;
  double? latOut, lngOut;
  String catatan;
  final List<AktivitasKunjungan> aktivitas;

  /// Kunjungan sah minimal selama ini; check-out baru bisa setelahnya.
  static const durasiMinimum = Duration(minutes: 30);

  /// Sales harus berada dalam radius ini (meter) dari titik outlet untuk check-in.
  static const radiusOutlet = 100.0;

  /// Jarak check-out dari titik check-in yang dianggap janggal (meter).
  static const jarakMaksimum = radiusOutlet;

  /// Kunjungan yang belum check-out lebih dari ini dianggap lupa check-out.
  static const batasBerlangsung = Duration(hours: 8);

  bool get berlangsung => checkOut == null;
  Duration? get durasi => checkOut?.difference(checkIn);
  bool get adaGps => latIn != null && lngIn != null;

  /// Jarak antara titik check-in dan check-out dalam meter (null kalau tidak ada GPS).
  double? get jarakKeluarMasuk {
    if (!adaGps || latOut == null || lngOut == null) return null;
    return jarakMeter(latIn!, lngIn!, latOut!, lngOut!);
  }

  /// Sisa waktu sampai boleh check-out (nol kalau sudah boleh).
  Duration sisaSebelumCheckOut([DateTime? sekarang]) {
    final sisa = durasiMinimum - (sekarang ?? DateTime.now()).difference(checkIn);
    return sisa.isNegative ? Duration.zero : sisa;
  }

  /// Hal yang perlu dicek owner/admin untuk mencegah kunjungan fiktif.
  List<String> get peringatan {
    final hasil = <String>[];
    if (!adaGps) hasil.add('Tidak ada data GPS saat check-in');
    final d = durasi;
    if (d != null && d < durasiMinimum) hasil.add('Durasi kunjungan sangat singkat (${d.inMinutes} menit)');
    final j = jarakKeluarMasuk;
    if (j != null && j > jarakMaksimum) {
      hasil.add('Lokasi check-out ${j.round()} m dari lokasi check-in');
    }
    if (d == null && DateTime.now().difference(checkIn) > batasBerlangsung) {
      hasil.add('Belum check-out lebih dari 8 jam');
    }
    return hasil;
  }

  /// Berlangsung / Selesai / Perlu Dicek (ada peringatan).
  String get status => peringatan.isNotEmpty ? 'Perlu Dicek' : (berlangsung ? 'Berlangsung' : 'Selesai');

  /// Tautan Google Maps ke titik check-in (null kalau tidak ada GPS).
  String? get tautanPeta => adaGps ? 'https://www.google.com/maps?q=$latIn,$lngIn' : null;
}

/// Pesanan dari sales (taking order) yang diteruskan ke admin untuk diproses
/// menjadi penjualan.
class PesananSales {
  PesananSales({
    required this.kode,
    required this.tanggal,
    required this.sales,
    required this.outlet,
    required this.items,
    this.status = 'Baru',
    this.catatan = '',
    this.daerah = '',
    this.diskon = 0,
    this.kodeKunjungan,
    this.kodePenjualan,
    this.diprosesOleh,
  });

  static const statusList = ['Baru', 'Diproses', 'Dibatalkan'];

  /// Nomor pesanan; dengan Supabase diganti nomor dari database saat disimpan.
  String kode;
  final DateTime tanggal;
  final String sales;
  final String outlet;
  final String daerah;
  final List<ItemTransaksi> items;

  /// Baru -> Diproses (sudah jadi penjualan [kodePenjualan]) atau Dibatalkan.
  String status;
  final String catatan;

  /// Potongan seluruh pesanan dalam rupiah (di luar diskon per barang).
  final double diskon;

  /// Kunjungan tempat pesanan diambil (kosong kalau pesanan di luar kunjungan).
  final String? kodeKunjungan;
  String? kodePenjualan;
  String? diprosesOleh;

  bool get baru => status == 'Baru';
  double get subtotal => items.fold(0, (s, i) => s + i.subtotal);
  double get total => subtotal - diskon < 0 ? 0 : subtotal - diskon;
  int get jumlahQty => items.fold(0, (s, i) => s + i.qtyDasar);
}
