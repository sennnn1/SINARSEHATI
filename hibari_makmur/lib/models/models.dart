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

/// [d] ditambah [bulan] bulan; tanggal dibatasi ke akhir bulan (31 Jan + 1 = 28/29 Feb),
/// sama seperti `tanggal + interval` di PostgreSQL.
DateTime tambahBulan(DateTime d, int bulan) {
  final awal = DateTime(d.year, d.month + bulan);
  final hariTerakhir = DateTime(awal.year, awal.month + 1, 0).day;
  return DateTime(awal.year, awal.month, d.day > hariTerakhir ? hariTerakhir : d.day);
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
    this.hppRata = 0,
    this.garansiBulan = 12,
    this.kodeSupplier,
  });

  String kode;

  /// Supplier utama barang ini (kode supplier); null = belum diatur.
  String? kodeSupplier;
  String nama;
  String kategori;
  String satuan;
  int stok;
  int minStok;

  /// Harga beli TERAKHIR & harga jual per [satuan] (satuan dasar: Pcs, Lusin, Kotak, dst).
  double hargaBeli;
  double hargaJual;

  /// Harga pokok rata-rata tertimbang (moving average) per satuan dasar.
  /// Dihitung ulang setiap pembelian:
  /// (stok lama × HPP lama + qty masuk × harga beli) ÷ (stok lama + qty masuk).
  /// Dipakai untuk nilai persediaan dan HPP penjualan (laba kotor).
  double hppRata;

  /// HPP yang dipakai: rata-rata, atau harga beli kalau barang belum punya HPP.
  double get hpp => hppRata > 0 ? hppRata : hargaBeli;

  /// Masa garansi barang dalam bulan sejak tanggal penjualan (0 = tanpa garansi).
  int garansiBulan;

  /// Isi satu Kotak / satu Dus dalam [satuan] dasar; 0 = tidak dijual per kotak/dus.
  /// Diisi dari Pack 1 / Pack 2 di price list (untuk barang per lusin sudah dibagi 12).
  int isiKotak;
  int isiDus;

  /// Nilai persediaan memakai HPP rata-rata.
  double get nilaiStok => stok * hpp;

  /// Pembelian [qtyDasar] dengan harga [hargaDasar] per satuan dasar: perbarui
  /// HPP rata-rata (dipanggil SEBELUM stok ditambah), sama seperti database.
  void catatPembelian(int qtyDasar, double hargaDasar) {
    final total = stok + qtyDasar;
    hppRata = stok > 0 && hpp > 0 && total > 0
        ? ((stok * hpp + qtyDasar * hargaDasar) / total * 100).round() / 100
        : (hargaDasar * 100).round() / 100;
    hargaBeli = hargaDasar;
  }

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
        hppRata: hppRata,
        garansiBulan: garansiBulan,
        kodeSupplier: kodeSupplier,
      );
}

/// Dipakai untuk Supplier maupun Pelanggan.
/// Pilihan termin pembayaran (hari): 0 = Kontan, 30 / 60 = Kredit.
const terminPembayaran = [0, 30, 60];

/// 0 -> "Kontan", 30 -> "Kredit 30 hari".
String teksTermin(int hari) => hari <= 0 ? 'Kontan' : 'Kredit $hari hari';

/// Diskon bertingkat, mis. "10+10+10" -> 27,1 (%). Angka tunggal "15" -> 15.
/// Null kalau ada bagian yang bukan angka atau lebih dari 100.
double? diskonBertingkat(String teks) {
  final t = teks.trim();
  if (t.isEmpty) return 0;
  var sisa = 1.0;
  for (final bagian in t.split('+')) {
    final b = bagian.trim();
    if (b.isEmpty) continue;
    final d = double.tryParse(b.replaceAll(',', '.'));
    if (d == null || d < 0 || d > 100) return null;
    sisa *= 1 - d / 100;
  }
  return ((1 - sisa) * 10000).round() / 100;
}

class Kontak {
  Kontak({
    required this.kode,
    required this.nama,
    this.telepon = '',
    this.alamat = '',
    this.daerah = '',
    this.lat,
    this.lng,
    this.termin = 0,
    this.fotoToko,
  });

  /// Foto toko pelanggan (lokasi file di Supabase Storage, bucket
  /// `foto-pelanggan`); diambil saat mendaftarkan pelanggan. Null = belum ada.
  String? fotoToko;

  /// Termin pembayaran bawaan (hari): 0 = Kontan, 30 / 60 = Kredit. Terisi
  /// otomatis di form transaksi saat pelanggan/supplier ini dipilih.
  int termin;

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
    this.garansiSampai,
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

  /// HPP rata-rata per [satuan] saat transaksi (untuk menghitung laba kotor).
  double hargaPokok;

  /// Tanggal terakhir garansi (khusus penjualan); null = tanpa garansi.
  DateTime? garansiSampai;

  /// Status garansi pada tanggal [pada] (default hari ini); null = tanpa garansi.
  bool? garansiBerlaku([DateTime? pada]) {
    final g = garansiSampai;
    if (g == null) return null;
    final h = pada ?? DateTime.now();
    return !DateTime(h.year, h.month, h.day).isAfter(g);
  }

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
    this.jatuhTempo,
    this.kodePesanan,
    this.dicetakPada,
  });

  String kode;
  final DateTime tanggal;

  /// Waktu faktur pertama kali dicetak. Faktur yang sudah dicetak tidak boleh
  /// dihapus begitu saja: perlu persetujuan Owner.
  DateTime? dicetakPada;
  bool get sudahDicetak => dicetakPada != null;

  /// Batas pelunasan kalau status Piutang / Hutang (null kalau lunas saat dibuat).
  final DateTime? jatuhTempo;

  /// Nomor pesanan asal: pesanan penjualan dari salesman (penjualan grosir /
  /// pengiriman) atau pesanan pembelian ke supplier (penerimaan). Null = langsung.
  final String? kodePesanan;

  /// Belum lunas dan sudah melewati jatuh tempo.
  bool jatuhTempoLewat([DateTime? hari]) {
    final j = jatuhTempo;
    if (lunas || j == null) return false;
    final h = hari ?? DateTime.now();
    return DateTime(h.year, h.month, h.day).isAfter(j);
  }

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

  /// Retur yang merujuk ke faktur ini; nilainya mengurangi [total].
  final List<Retur> retur = [];

  bool get lunas => status == 'Lunas';

  /// Lama kredit dalam hari (0 = kontan), dari selisih jatuh tempo & tanggal.
  int get terminHari => jatuhTempo == null ? 0 : jatuhTempo!.difference(tanggal).inDays;

  /// "Kontan" atau "Kredit 30 hari" (tercetak di faktur).
  String get teksPembayaran => teksTermin(terminHari);

  /// Jumlah subtotal barang (sudah dikurangi diskon per barang).
  double get subtotal => items.fold(0, (s, i) => s + i.subtotal);
  double get diskonBarang => items.fold(0, (s, i) => s + i.nilaiDiskon);
  double get totalDiskon => diskonBarang + diskon;
  bool get adaDiskon => totalDiskon > 0;

  /// Total seperti tercetak di faktur, sebelum retur.
  double get totalFaktur => subtotal - diskon < 0 ? 0 : subtotal - diskon;
  double get nilaiRetur => retur.fold(0, (s, r) => s + r.nilai);
  bool get adaRetur => retur.isNotEmpty;

  /// Total setelah dikurangi retur; dipakai untuk piutang/hutang dan laporan.
  double get total => totalFaktur - nilaiRetur < 0 ? 0 : totalFaktur - nilaiRetur;

  /// Bagian [totalFaktur] milik satu barang: potongan faktur dibagi rata
  /// sebanding subtotal tiap barang.
  double porsiTotal(ItemTransaksi i) => subtotal == 0 ? 0 : i.subtotal / subtotal * totalFaktur;

  /// Nilai satu satuan [i] setelah semua diskon; dasar nilai retur.
  double nilaiPerSatuan(ItemTransaksi i) => i.qty == 0 ? 0 : porsiTotal(i) / i.qty;

  Iterable<ItemRetur> _returItem(int urutan, {bool hanyaKeStok = false}) => [
        for (final r in retur)
          if (!hanyaKeStok || r.keStok)
            for (final x in r.items)
              if (x.urutan == urutan) x,
      ];

  /// Qty [items]\[urutan] yang sudah diretur (dalam satuan faktur).
  int qtyRetur(int urutan) => _returItem(urutan).fold(0, (s, x) => s + x.qty);
  int sisaRetur(int urutan) => items[urutan].qty - qtyRetur(urutan);

  /// [porsiTotal] dikurangi nilai retur barang itu (laporan per barang/daerah).
  double porsiBersih(ItemTransaksi i) =>
      porsiTotal(i) - _returItem(items.indexOf(i)).fold<double>(0, (s, x) => s + x.nilai);
  int qtyDasarBersih(ItemTransaksi i) => (i.qty - qtyRetur(items.indexOf(i))) * i.isi;

  /// HPP barang yang benar-benar keluar: barang retur yang masuk stok lagi tidak
  /// dihitung, barang retur rusak (tidak masuk stok) tetap jadi biaya.
  double hppItem(ItemTransaksi i) =>
      (i.qty - _returItem(items.indexOf(i), hanyaKeStok: true).fold<int>(0, (s, x) => s + x.qty)) * i.hargaPokok;
  double get hpp => items.fold(0, (s, i) => s + hppItem(i));
  double get labaKotor => total - hpp;
  int get jumlahQty => items.fold(0, (s, i) => s + i.qty);
}

/// Barang yang diretur dari satu baris faktur.
class ItemRetur {
  ItemRetur({
    required this.urutan,
    required this.kodeBarang,
    required this.namaBarang,
    required this.satuan,
    required this.qty,
    required this.harga,
    this.isi = 1,
    this.hargaPokok = 0,
  });

  /// Indeks baris barang di [Transaksi.items] faktur asal.
  final int urutan;
  final String kodeBarang;
  final String namaBarang;

  /// Satuan faktur (mis. Dus); [qty] dan [harga] dalam satuan ini.
  final String satuan;
  final int qty;
  final int isi;

  /// Nilai per satuan setelah diskon barang dan diskon faktur.
  final double harga;
  final double hargaPokok;

  int get qtyDasar => qty * isi;
  double get nilai => qty * harga;
}

/// Retur penjualan (pelanggan mengembalikan barang) atau retur pembelian
/// (barang dikembalikan ke supplier). Selalu merujuk ke satu faktur asal.
class Retur {
  Retur({
    required this.kode,
    required this.penjualan,
    required this.kodeTransaksi,
    required this.tanggal,
    required this.items,
    this.keStok = true,
    this.catatan = '',
  });

  String kode;
  final bool penjualan;
  final String kodeTransaksi;
  final DateTime tanggal;
  final List<ItemRetur> items;

  /// Retur penjualan: barang masuk stok lagi (false = rusak). Retur pembelian selalu mengurangi stok.
  final bool keStok;

  /// Alasan retur.
  final String catatan;

  double get nilai => items.fold(0, (s, i) => s + i.nilai);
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
    this.aksesMenu,
  });

  String username;
  String nama;
  String email;
  String role;
  bool aktif;

  /// Halaman yang diatur Owner khusus untuk orang ini; null = bawaan role.
  List<String>? aksesMenu;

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

  /// Faktur selalu dicetak SEKALI. Rangkap 3 dibuat oleh kertas NCR di
  /// printer dot matrix (sekali cetak langsung jadi 3 lapis).
  /// - Tidak       : tanpa keterangan lembar.
  /// - NCR 3 ply   : keterangan warna tiap lapis (putih/merah/kuning) di kaki faktur.
  /// Nilai lama '3 lembar' (mencetak 3 salinan) diperlakukan sama dengan NCR.
  static const rangkapList = ['Tidak', 'NCR 3 ply'];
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
    this.fotoToko,
    this.fotoSelfie,
    List<AktivitasKunjungan>? aktivitas,
  }) : aktivitas = aktivitas ?? [];

  final String kode;

  /// Lokasi file foto toko & foto selfie sales yang diambil saat check-in
  /// (di Supabase Storage, bucket `foto-kunjungan`). Null untuk kunjungan lama.
  final String? fotoToko;
  final String? fotoSelfie;
  bool get adaFoto => fotoToko != null || fotoSelfie != null;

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
  static const durasiMinimum = Duration(minutes: 10);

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

/// Salesman toko. Login ke aplikasi Android memakai akun pengguna (role Sales);
/// data dirinya (telepon, alamat, wilayah) dikelola di menu Data Salesman.
class Salesman {
  Salesman({
    required this.kode,
    required this.nama,
    this.telepon = '',
    this.alamat = '',
    this.daerah = '',
    this.aktif = true,
    this.idPengguna,
    this.email = '',
  });

  String kode;
  String nama;
  String telepon;
  String alamat;

  /// Wilayah kunjungan, mis. Banda Aceh.
  String daerah;
  bool aktif;

  /// Akun login (tabel pengguna); null kalau belum punya akun.
  String? idPengguna;
  String email;
}

/// Pesanan pembelian ke supplier (langkah 1 alur pembelian). Stok belum
/// berubah sampai barang diterima (dicatat sebagai pembelian / penerimaan).
class PesananPembelian {
  PesananPembelian({
    required this.kode,
    required this.tanggal,
    required this.supplier,
    required this.items,
    this.status = 'Dipesan',
    this.catatan = '',
    this.kodePembelian,
    this.diskon = 0,
  });

  static const statusList = ['Dipesan', 'Diterima', 'Dibatalkan'];

  /// Potongan seluruh pesanan dalam rupiah (di luar diskon per barang).
  final double diskon;

  String kode;
  final DateTime tanggal;
  final String supplier;

  /// Qty dalam satuan pesanan; harga = perkiraan harga beli per satuan pesanan.
  final List<ItemTransaksi> items;
  String status;
  final String catatan;

  /// Nomor penerimaan (pembelian) saat barang sudah diterima.
  String? kodePembelian;

  bool get dipesan => status == 'Dipesan';
  double get subtotal => items.fold(0, (s, i) => s + i.subtotal);
  double get total => subtotal - diskon < 0 ? 0 : subtotal - diskon;
}

/// Pesanan dari salesman (taking order) yang diteruskan ke admin untuk diproses
/// menjadi penjualan (pengiriman).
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
    this.termin = 0,
    this.alasanPending = '',
    this.kodePesananAsal,
  });

  /// Pesanan pending ini pecahan dari pesanan [kodePesananAsal] (sebagian
  /// barang dipending saat pesanan asal diproses).
  final String? kodePesananAsal;

  /// Baru -> Diproses / Dibatalkan, atau ditunda dulu (Pending, mis. stok
  /// belum ada) lalu diproses / dibatalkan belakangan.
  static const statusList = ['Baru', 'Pending', 'Diproses', 'Dibatalkan'];

  /// Alasan Admin menunda pesanan (status Pending), mis. "Stok kosong".
  String alasanPending;

  /// Pembayaran yang disepakati sales dengan outlet (hari): 0 = Kontan,
  /// 30 / 60 = Kredit. Jadi pilihan awal saat Admin memproses pesanan.
  final int termin;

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
  bool get pending => status == 'Pending';

  /// Masih bisa diproses atau dibatalkan Admin (Baru atau Pending).
  bool get menunggu => baru || pending;
  double get subtotal => items.fold(0, (s, i) => s + i.subtotal);
  double get total => subtotal - diskon < 0 ? 0 : subtotal - diskon;
  int get jumlahQty => items.fold(0, (s, i) => s + i.qtyDasar);
}

/// Tagihan piutang yang dicatat sales (atau Admin) untuk satu faktur
/// penjualan. Piutang baru berkurang setelah Owner/Admin menyetujuinya.
class Penagihan {
  Penagihan({
    required this.kode,
    required this.kodePenjualan,
    required this.sales,
    required this.tanggal,
    required this.jumlah,
    this.metode = 'Tunai',
    this.catatan = '',
    this.status = 'Menunggu',
    this.diperiksaPada,
  });

  static const metodeList = ['Tunai', 'Transfer', 'Giro'];

  final String kode;
  final String kodePenjualan;

  /// Nama sales penagih; '-' kalau dicatat langsung oleh Admin.
  final String sales;
  final DateTime tanggal;
  final double jumlah;
  final String metode;
  final String catatan;

  /// Menunggu (belum diperiksa), Disetujui, atau Ditolak.
  String status;
  DateTime? diperiksaPada;

  bool get menunggu => status == 'Menunggu';
  bool get disetujui => status == 'Disetujui';
}
