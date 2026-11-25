import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';

import '../auth/auth_service.dart';
import '../utils/foto.dart';
import '../utils/lokasi.dart';
import 'kunjungan_aksi.dart' show FotoTokoDialog, KotakFoto;

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';

/// Halaman Data Supplier (supplier: true) atau Data Pelanggan (supplier: false).
class KontakPage extends StatefulWidget {
  const KontakPage({super.key, required this.supplier});

  final bool supplier;

  @override
  State<KontakPage> createState() => _KontakPageState();
}

class _KontakPageState extends State<KontakPage> {
  String cari = '';
  String daerah = 'Semua Daerah';
  int tahun = DateTime.now().year;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final sup = widget.supplier;
    final label = sup ? 'Supplier' : 'Pelanggan';
    final transaksi = sup ? s.pembelian : s.penjualan;
    final now = DateTime.now();
    // Dikelompokkan sekali per nama, supaya tiap baris tidak menyaring ulang
    // semua transaksi.
    final perPihak = <String, List<Transaksi>>{};
    for (final t in transaksi) {
      (perPihak[t.pihak] ??= []).add(t);
    }
    final q = cari.toLowerCase();
    final semua = sup ? s.supplier : s.pelanggan;
    final daftarDaerah = {
      for (final k in semua) k.daerah.trim().isEmpty ? AppState.tanpaDaerah : k.daerah.trim(),
    }.toList()..sort();
    if (daerah != 'Semua Daerah' && !daftarDaerah.contains(daerah)) daerah = 'Semua Daerah';
    final data = semua
        .where(
          (k) =>
              (daerah == 'Semua Daerah' ||
                  (k.daerah.trim().isEmpty ? AppState.tanpaDaerah : k.daerah.trim()) == daerah) &&
              (q.isEmpty ||
                  k.nama.toLowerCase().contains(q) ||
                  k.kode.toLowerCase().contains(q) ||
                  k.daerah.toLowerCase().contains(q) ||
                  k.telepon.contains(q)),
        )
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Data $label',
          subtitle: sup ? 'Daftar pemasok barang' : 'Daftar pelanggan toko',
          actions: [
            FilledButton.icon(
              onPressed: () => showDialog(
                context: context,
                builder: (_) => KontakFormDialog(supplier: sup),
              ),
              icon: const Icon(Icons.add),
              label: Text('Tambah $label'),
            ),
          ],
        ),
        if ((sup ? s.errorSupplier : s.errorPelanggan) != null)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              border: Border.all(color: const Color(0xFFFECACA)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                const Icon(Icons.cloud_off_outlined, color: AppColors.red),
                const SizedBox(width: 10),
                Expanded(
                  child: Text((sup ? s.errorSupplier : s.errorPelanggan)!, style: const TextStyle(color: AppColors.red)),
                ),
                TextButton(
                  onPressed: sup ? s.muatSupplierDariSupabase : s.muatPelangganDariSupabase,
                  child: const Text('Coba lagi'),
                ),
              ],
            ),
          ),
        SectionCard(
          title: 'Daftar $label (${data.length})',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SearchBox(hint: 'Cari kode / nama / daerah / telepon', onChanged: (v) => setState(() => cari = v)),
                  FilterDropdown(
                    width: 190,
                    value: daerah,
                    items: ['Semua Daerah', ...daftarDaerah],
                    onChanged: (v) => setState(() => daerah = v),
                  ),
                  FilterDropdown(
                    width: 160,
                    value: 'Tahun $tahun',
                    items: [for (final y in s.tahunTersedia) 'Tahun $y'],
                    onChanged: (v) => setState(() => tahun = int.parse(v.split(' ').last)),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SimpleTable.builder(
                perPage: 15,
                columns: [
                  kol('No'),
                  kol('Kode'),
                  kol('Nama $label'),
                  kol('Daerah'),
                  kol('Pembayaran'),
                  if (!sup) kol('Lokasi'),
                  kol('Telepon'),
                  kol('Alamat'),
                  kol('Belanja ${bulanPendek[now.month - 1]}', angka: true),
                  kol('Total $tahun', angka: true),
                  kol('Trx $tahun', angka: true),
                  kol(sup ? 'Hutang' : 'Piutang', angka: true),
                  kol('Aksi'),
                ],
                jumlah: data.length,
                baris: (i) {
                  final k = data[i];
                  final trx = perPihak[k.nama] ?? const <Transaksi>[];
                  final setahun = trx.where((t) => t.tanggal.year == tahun).toList();
                  final bulanIni = trx
                      .where((t) => t.tanggal.year == now.year && t.tanggal.month == now.month)
                      .fold<double>(0, (a, t) => a + t.total);
                  // Piutang dikurangi tagihan yang sudah diterima (menu Penagihan).
                  final belum = trx.where((t) => !t.lunas).fold<double>(0, (a, t) => a + s.sisaPiutang(t));
                  return DataRow(
                    cells: [
                      sel('${i + 1}'),
                      sel(k.kode),
                      selPanjang(k.nama, lebar: 170),
                      sel(k.daerah.isEmpty ? '-' : k.daerah),
                      sel(teksTermin(k.termin)),
                      if (!sup)
                        sel(k.adaLokasi ? 'Ada' : 'Belum',
                            color: k.adaLokasi ? AppColors.green : AppColors.orange),
                      sel(k.telepon.isEmpty ? '-' : k.telepon),
                      selPanjang(k.alamat.isEmpty ? '-' : k.alamat, lebar: 150),
                      sel(rupiah(bulanIni)),
                      sel(rupiah(setahun.fold<double>(0, (a, t) => a + t.total)), bold: true),
                      sel('${setahun.length}'),
                      sel(rupiah(belum), color: belum > 0 ? AppColors.orange : null),
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AksiButton(
                              icon: Icons.bar_chart_rounded,
                              tooltip: 'Rincian belanja per bulan',
                              color: AppColors.brand,
                              onPressed: () => showDialog(
                                context: context,
                                builder: (_) => RincianBelanjaDialog(kontak: k, supplier: sup, tahunAwal: tahun),
                              ),
                            ),
                            if (!sup)
                              AksiButton(
                                icon: k.fotoToko == null ? Icons.add_a_photo_outlined : Icons.photo_outlined,
                                tooltip: k.fotoToko == null ? 'Belum ada foto toko' : 'Foto toko',
                                color: k.fotoToko == null ? AppColors.muted : AppColors.brand,
                                onPressed: () => showDialog(
                                  context: context,
                                  builder: (_) => FotoTokoDialog(kontak: k),
                                ),
                              ),
                            if (sup)
                              AksiButton(
                                icon: Icons.inventory_2_outlined,
                                tooltip: 'Barang yang dijual supplier ini',
                                color: AppColors.orange,
                                onPressed: () => showDialog(
                                  context: context,
                                  builder: (_) => BarangSupplierDialog(supplier: k),
                                ),
                              ),
                            AksiButton(
                              icon: Icons.edit_outlined,
                              tooltip: 'Ubah',
                              color: AppColors.blue,
                              onPressed: () => showDialog(
                                context: context,
                                builder: (_) => KontakFormDialog(supplier: sup, kontak: k),
                              ),
                            ),
                            if (AuthScope.of(context).bolehUbahBarang)
                            AksiButton(
                              icon: Icons.delete_outline,
                              tooltip: 'Hapus',
                              color: AppColors.red,
                              onPressed: () async {
                                // Dicek dulu supaya tidak perlu menunggu penolakan dari database.
                                final alasan = s.alasanTidakBisaDihapus(sup, k);
                                if (alasan != null) return toast(context, alasan, error: true);
                                if (!await konfirmasi(context, 'Hapus $label ${k.nama}?')) return;
                                final err = await s.hapusKontak(sup, k.kode);
                                if (context.mounted) toast(context, err ?? '${k.nama} dihapus', error: err != null);
                              },
                            ),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Berapa banyak satu pelanggan (atau supplier) berbelanja: per bulan dalam
/// setahun, total setahun, rata-rata per bulan, dan bulan tertinggi.
class RincianBelanjaDialog extends StatefulWidget {
  const RincianBelanjaDialog({super.key, required this.kontak, required this.supplier, required this.tahunAwal});

  final Kontak kontak;
  final bool supplier;
  final int tahunAwal;

  @override
  State<RincianBelanjaDialog> createState() => _RincianBelanjaDialogState();
}

class _RincianBelanjaDialogState extends State<RincianBelanjaDialog> {
  late int tahun = widget.tahunAwal;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final trx = (widget.supplier ? s.pembelian : s.penjualan)
        .where((t) => t.pihak == widget.kontak.nama && t.tanggal.year == tahun)
        .toList();
    final perBulan = List<double>.filled(12, 0);
    final jumlah = List<int>.filled(12, 0);
    for (final t in trx) {
      perBulan[t.tanggal.month - 1] += t.total;
      jumlah[t.tanggal.month - 1]++;
    }
    final total = perBulan.fold<double>(0, (a, b) => a + b);
    final now = DateTime.now();
    // Rata-rata dihitung dari bulan yang sudah berjalan (tahun ini) atau 12 bulan.
    final nBulan = tahun == now.year ? now.month : 12;
    var tertinggi = 0;
    for (var m = 1; m < 12; m++) {
      if (perBulan[m] > perBulan[tertinggi]) tertinggi = m;
    }

    return Dialog(
      insetPadding: const EdgeInsets.all(16),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Rincian Belanja — ${widget.kontak.nama}',
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
                    ),
                  ),
                  FilterDropdown(
                    width: 150,
                    value: 'Tahun $tahun',
                    items: [for (final y in s.tahunTersedia) 'Tahun $y'],
                    onChanged: (v) => setState(() => tahun = int.parse(v.split(' ').last)),
                  ),
                  IconButton(onPressed: () => Navigator.pop(context), icon: const Icon(Icons.close)),
                ],
              ),
              const Divider(),
              const SizedBox(height: 8),
              ResponsiveGrid(
                children: [
                  StatTile(
                    label: 'Total Belanja $tahun',
                    value: rupiah(total),
                    note: '${trx.length} transaksi',
                    icon: Icons.payments_outlined,
                    color: AppColors.green,
                  ),
                  StatTile(
                    label: 'Rata-rata per Bulan',
                    value: rupiah(total / nBulan),
                    note: 'dari $nBulan bulan',
                    icon: Icons.calendar_month_outlined,
                    color: AppColors.blue,
                  ),
                  StatTile(
                    label: 'Bulan Tertinggi',
                    value: total == 0 ? '-' : namaBulan[tertinggi],
                    note: total == 0 ? 'belum ada transaksi' : rupiah(perBulan[tertinggi]),
                    icon: Icons.trending_up_rounded,
                    color: AppColors.orange,
                  ),
                ],
              ),
              const SizedBox(height: 16),
              GroupedBarChart(labels: bulanPendek, series: [perBulan], colors: const [AppColors.green], height: 220),
              const SizedBox(height: 16),
              SimpleTable(
                columns: [kol('Bulan'), kol('Jml Trx', angka: true), kol('Total Belanja', angka: true)],
                rows: [
                  for (var m = 0; m < 12; m++)
                    DataRow(
                      cells: [
                        sel('${namaBulan[m]} $tahun'),
                        sel('${jumlah[m]}'),
                        sel(rupiah(perBulan[m]), bold: perBulan[m] > 0),
                      ],
                    ),
                  DataRow(
                    color: const WidgetStatePropertyAll(Color(0xFFF9FAFB)),
                    cells: [sel('TOTAL', bold: true), sel('${trx.length}', bold: true), sel(rupiah(total), bold: true)],
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class KontakFormDialog extends StatefulWidget {
  const KontakFormDialog({super.key, required this.supplier, this.kontak});

  final bool supplier;
  final Kontak? kontak;

  @override
  State<KontakFormDialog> createState() => _KontakFormDialogState();
}

class _KontakFormDialogState extends State<KontakFormDialog> {
  final _form = GlobalKey<FormState>();
  late final kode = TextEditingController(text: widget.kontak?.kode);
  late final nama = TextEditingController(text: widget.kontak?.nama);
  late final telepon = TextEditingController(text: widget.kontak?.telepon);
  late final alamat = TextEditingController(text: widget.kontak?.alamat);
  late String daerah = widget.kontak?.daerah ?? '';
  late int termin = widget.kontak?.termin ?? 0;

  /// Titik lokasi outlet ("lat, lng" atau tautan Google Maps), khusus pelanggan.
  late final lokasi = TextEditingController(
      text: widget.kontak?.adaLokasi ?? false
          ? Koordinat(widget.kontak!.lat!, widget.kontak!.lng!).teks
          : '');
  bool mengambilLokasi = false;
  String? errorLokasi;

  /// Foto toko baru (khusus pelanggan). Wajib saat Sales mendaftarkan
  /// pelanggan baru dari aplikasi Android.
  Uint8List? fotoToko;
  String? errorFoto;
  bool memotret = false;

  bool get wajibFoto =>
      !widget.supplier &&
      widget.kontak == null &&
      !kIsWeb &&
      AuthScope.read(context).user?.role == 'Sales';

  Future<void> _ambilFotoToko() async {
    final ambil = AppScope.read(context).ambilFoto;
    if (ambil == null) return setState(() => errorFoto = 'Kamera tidak tersedia di perangkat ini.');
    setState(() {
      memotret = true;
      errorFoto = null;
    });
    try {
      final f = await ambil(selfie: false);
      if (mounted) setState(() => fotoToko = f);
    } on FotoGagal catch (e) {
      if (mounted) setState(() => errorFoto = e.pesan);
    } catch (e) {
      if (mounted) setState(() => errorFoto = 'Foto tidak bisa diambil: $e');
    }
    if (mounted) setState(() => memotret = false);
  }

  Future<void> _lokasiSaya() async {
    final ambil = AppScope.read(context).ambilLokasi;
    if (ambil == null) return setState(() => errorLokasi = 'GPS tidak tersedia di perangkat ini.');
    setState(() {
      mengambilLokasi = true;
      errorLokasi = null;
    });
    try {
      final l = await ambil();
      lokasi.text = l.teks;
    } on LokasiGagal catch (e) {
      errorLokasi = e.pesan;
    } catch (e) {
      errorLokasi = 'Tidak bisa mengambil lokasi: $e';
    }
    if (mounted) setState(() => mengambilLokasi = false);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.kontak == null && kode.text.isEmpty) {
      kode.text = AppScope.read(context).kodeKontakBaru(widget.supplier);
    }
  }

  @override
  void dispose() {
    for (final c in [kode, nama, telepon, alamat, lokasi]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.read(context);
    final label = widget.supplier ? 'Supplier' : 'Pelanggan';
    final list = widget.supplier ? s.supplier : s.pelanggan;
    // Owner/Admin bebas mengatur titik lokasi. Sales (yang datang ke toko) hanya
    // boleh mengisi titik lewat GPS untuk pelanggan baru / yang titiknya masih
    // kosong; titik yang sudah ada tidak bisa ia ubah (juga dijaga di database).
    final bolehAturLokasi = AuthScope.read(context).bolehUbahBarang;
    final bolehIsiGps = bolehAturLokasi || !(widget.kontak?.adaLokasi ?? false);
    return FormDialog(
      title: '${widget.kontak == null ? 'Tambah' : 'Ubah'} $label',
      onSave: () {
        if (!_form.currentState!.validate()) return;
        if (wajibFoto && fotoToko == null) {
          setState(() => errorFoto = 'Ambil foto toko dulu.');
          return;
        }
        final titik = widget.supplier ? null : bacaKoordinat(lokasi.text);
        final k = Kontak(
          kode: kode.text.trim().toUpperCase(),
          nama: nama.text.trim(),
          telepon: telepon.text.trim(),
          alamat: alamat.text.trim(),
          daerah: s.rapikanDaerah(daerah),
          lat: bolehIsiGps ? titik?.lat : widget.kontak?.lat,
          lng: bolehIsiGps ? titik?.lng : widget.kontak?.lng,
          termin: termin,
          fotoToko: widget.kontak?.fotoToko,
        );
        s.simpanKontak(widget.supplier, k, kodeLama: widget.kontak?.kode, fotoToko: fotoToko);
        Navigator.pop(context);
        toast(context, '${k.nama} tersimpan');
      },
      child: Form(
        key: _form,
        child: Column(
          children: [
            KodeField(
              controller: kode,
              maxLength: 10,
              label: 'Kode',
              dataLama: widget.kontak != null,
              bolehDisetujui: AuthScope.read(context).user?.role == 'Owner',
              validator: (v) {
                final k = (v ?? '').trim().toUpperCase();
                if (k.isEmpty) return 'Wajib diisi';
                if (k != widget.kontak?.kode && list.any((e) => e.kode == k)) return 'Kode sudah dipakai';
                return null;
              },
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: nama,
              textCapitalization: TextCapitalization.characters,
              decoration: InputDecoration(labelText: 'Nama $label'),
              validator: (v) => (v ?? '').trim().isEmpty ? 'Wajib diisi' : null,
            ),
            const SizedBox(height: 12),
            // Bisa pilih dari saran atau ketik daerah baru.
            Autocomplete<String>(
              initialValue: TextEditingValue(text: daerah),
              optionsBuilder: (v) {
                final q = v.text.trim().toLowerCase();
                final pilihan = {...s.daerahTerpakai, ...AppState.daerahSaran};
                return pilihan.where((d) => d.toLowerCase().contains(q)).take(20);
              },
              onSelected: (v) => daerah = v,
              fieldViewBuilder: (context, controller, focus, onSubmit) => TextFormField(
                controller: controller,
                focusNode: focus,
                onFieldSubmitted: (_) => onSubmit(),
                onChanged: (v) => daerah = v,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Daerah / Kota',
                  hintText: 'mis. Banda Aceh, Medan',
                  suffixIcon: Icon(Icons.place_outlined, size: 20),
                ),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: terminPembayaran.contains(termin) ? termin : 0,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Pembayaran',
                helperText: 'Terisi otomatis saat membuat transaksi',
              ),
              items: [for (final h in terminPembayaran) DropdownMenuItem(value: h, child: Text(teksTermin(h)))],
              onChanged: (v) => setState(() => termin = v ?? 0),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: telepon,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Telepon'),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: alamat,
              maxLines: 2,
              decoration: const InputDecoration(labelText: 'Alamat'),
            ),
            if (!widget.supplier) ...[
              const SizedBox(height: 12),
              TextFormField(
                controller: lokasi,
                readOnly: !bolehAturLokasi,
                decoration: InputDecoration(
                  labelText: 'Titik lokasi outlet',
                  hintText: 'mis. 5.54830, 95.32380',
                  helperText: bolehAturLokasi
                      ? 'Tempel koordinat / tautan Google Maps, atau pakai lokasi Anda saat berada di outlet. '
                          'Sales hanya bisa check-in dalam radius ${Kunjungan.radiusOutlet.round()} m dari titik ini.'
                      : bolehIsiGps
                          ? 'Tekan "Pakai lokasi saya sekarang" saat Anda berada di outlet ini.'
                          : 'Titik sudah terdaftar. Hanya Owner/Admin yang bisa mengubahnya.',
                  helperMaxLines: 3,
                  errorText: errorLokasi,
                  errorMaxLines: 3,
                  prefixIcon: const Icon(Icons.location_on_outlined, size: 20),
                ),
                validator: (v) => (v ?? '').trim().isEmpty || bacaKoordinat(v!) != null
                    ? null
                    : 'Format tidak dikenali. Contoh: 5.54830, 95.32380',
              ),
              if (bolehIsiGps)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: mengambilLokasi ? null : _lokasiSaya,
                    icon: mengambilLokasi
                        ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.my_location, size: 18),
                    label: const Text('Pakai lokasi saya sekarang'),
                  ),
                ),
              // Foto toko pelanggan baru; pelanggan lama diganti lewat tombol
              // foto di tabel Data Pelanggan.
              if (widget.kontak == null) ...[
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    wajibFoto ? 'Foto toko (wajib)' : 'Foto toko (opsional)',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ),
                const SizedBox(height: 6),
                Align(
                  alignment: Alignment.centerLeft,
                  child: SizedBox(
                    width: 200,
                    child: KotakFoto(
                      label: 'Foto Toko',
                      ikon: Icons.storefront_outlined,
                      foto: fotoToko,
                      onAmbil: memotret ? null : _ambilFotoToko,
                    ),
                  ),
                ),
                if (errorFoto != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(errorFoto!, style: const TextStyle(color: AppColors.red, fontSize: 12.5)),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

/// Daftar barang yang dijual satu supplier. Barang bisa ditambahkan dari awal
/// (sebelum ada pembelian) supaya form pembelian langsung memuat barang
/// supplier ini. Disimpan sebagai Supplier Utama di Data Barang; barang yang
/// pernah dibeli dari supplier ini juga ikut tampil.
class BarangSupplierDialog extends StatefulWidget {
  const BarangSupplierDialog({super.key, required this.supplier});

  final Kontak supplier;

  @override
  State<BarangSupplierDialog> createState() => _BarangSupplierDialogState();
}

class _BarangSupplierDialogState extends State<BarangSupplierDialog> {
  String cari = '';

  /// Mengganti kunci Autocomplete supaya kolom tambah kosong lagi.
  int _versi = 0;

  void _atur(AppState s, Barang b, String? kodeSupplier) {
    s.simpanBarang(b.copy()..kodeSupplier = kodeSupplier);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final sup = widget.supplier;
    final boleh = AuthScope.of(context).bolehUbahBarang;
    final beli = {for (final r in s.barangDariSupplier(sup.nama)) r.kode: r};
    final namaSupplier = {for (final k in s.supplier) k.kode: k.nama};
    final q = cari.trim().toLowerCase();
    final data = [
      for (final b in s.barang)
        if (b.kodeSupplier == sup.kode || beli.containsKey(b.kode)) b,
    ]..sort((a, b) => a.kode.compareTo(b.kode));
    final tampil = [
      for (final b in data)
        if (q.isEmpty || b.kode.toLowerCase().contains(q) || b.nama.toLowerCase().contains(q)) b,
    ];
    String label(Barang b) => '${b.kode} — ${b.nama}';

    return AlertDialog(
      title: Text('Barang dari ${sup.nama}'),
      content: SizedBox(
        width: 820,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(
              '${data.length} barang dijual supplier ini. Barang di daftar ini otomatis muncul saat '
              'membuat Pesanan Pembelian / Pembelian dari ${sup.nama}.',
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (boleh)
                SizedBox(
                  width: 380,
                  child: Autocomplete<Barang>(
                    key: ValueKey(_versi),
                    displayStringForOption: label,
                    optionsBuilder: (v) {
                      final t = v.text.trim().toLowerCase();
                      if (t.isEmpty) return const Iterable<Barang>.empty();
                      return s.barang
                          .where((b) =>
                              b.kodeSupplier != sup.kode &&
                              (b.kode.toLowerCase().contains(t) || b.nama.toLowerCase().contains(t)))
                          .take(30);
                    },
                    optionsViewBuilder: (context, onSelected, options) => Align(
                      alignment: Alignment.topLeft,
                      child: Material(
                        elevation: 4,
                        borderRadius: BorderRadius.circular(10),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxHeight: 280, maxWidth: 380),
                          child: ListView(padding: EdgeInsets.zero, shrinkWrap: true, children: [
                            for (final b in options)
                              ListTile(
                                dense: true,
                                title: Text(label(b)),
                                subtitle: namaSupplier[b.kodeSupplier] == null
                                    ? null
                                    : Text('Sekarang: ${namaSupplier[b.kodeSupplier]}'),
                                onTap: () => onSelected(b),
                              ),
                          ]),
                        ),
                      ),
                    ),
                    onSelected: (b) {
                      _atur(s, b, sup.kode);
                      setState(() => _versi++);
                      toast(context, '${b.nama} ditambahkan ke ${sup.nama}');
                    },
                    fieldViewBuilder: (context, controller, focus, onSubmit) => TextField(
                      controller: controller,
                      focusNode: focus,
                      onSubmitted: (_) => onSubmit(),
                      decoration: const InputDecoration(
                        labelText: 'Tambah barang',
                        hintText: 'Ketik kode / nama barang',
                        prefixIcon: Icon(Icons.add, size: 20),
                      ),
                    ),
                  ),
                ),
              SearchBox(hint: 'Cari di daftar ini', onChanged: (v) => setState(() => cari = v)),
            ]),
            const SizedBox(height: 12),
            SimpleTable(
              perPage: 10,
              emptyText: 'Belum ada barang untuk supplier ini. Tambahkan lewat kolom "Tambah barang".',
              columns: [
                kol('Kode'),
                kol('Nama Barang'),
                kol('Satuan'),
                kol('Total Dibeli', angka: true),
                kol('Harga Terakhir', angka: true),
                kol('Terakhir Beli'),
                if (boleh) kol('Aksi'),
              ],
              rows: [
                for (final b in tampil)
                  DataRow(cells: [
                    sel(b.kode),
                    selPanjang(b.nama, lebar: 240),
                    sel(b.satuan),
                    sel(beli[b.kode] == null ? '-' : '${angka(beli[b.kode]!.qty)} ${b.satuan}'),
                    sel(beli[b.kode] == null ? '-' : rupiah(beli[b.kode]!.hargaTerakhir)),
                    sel(beli[b.kode] == null ? '-' : tgl(beli[b.kode]!.terakhir)),
                    if (boleh)
                      DataCell(b.kodeSupplier == sup.kode
                          ? AksiButton(
                              icon: Icons.link_off,
                              tooltip: 'Keluarkan dari supplier ini',
                              color: AppColors.red,
                              onPressed: () {
                                _atur(s, b, null);
                                toast(context, '${b.nama} dikeluarkan dari ${sup.nama}');
                              },
                            )
                          : const Tooltip(
                              message: 'Dari riwayat pembelian',
                              child: Icon(Icons.history, size: 18, color: AppColors.muted),
                            )),
                  ]),
              ],
            ),
          ]),
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
    );
  }
}
