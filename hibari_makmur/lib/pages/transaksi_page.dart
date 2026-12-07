import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../auth/auth_service.dart';
import '../data/app_state.dart';
import '../faktur/faktur_page.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'retur_page.dart';

/// Halaman Pembelian (penjualan: false) atau Penjualan (penjualan: true).
class TransaksiPage extends StatefulWidget {
  const TransaksiPage({super.key, required this.penjualan});

  final bool penjualan;

  @override
  State<TransaksiPage> createState() => _TransaksiPageState();
}

class _TransaksiPageState extends State<TransaksiPage> {
  String cari = '';
  String status = 'Semua';
  String daerah = 'Semua Daerah';

  /// Filter sales penjualan: semua, salah satu sales, atau penjualan langsung.
  static const semuaSales = 'Semua Sales';
  static const tanpaSales = 'Langsung (tanpa sales)';
  String sales = semuaSales;

  bool get pj => widget.penjualan;
  String get belumLunas => pj ? 'Piutang' : 'Hutang';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final now = DateTime.now();
    final semua = [...(pj ? s.penjualan : s.pembelian)]
      ..sort((a, b) {
        final c = b.tanggal.compareTo(a.tanggal);
        return c != 0 ? c : b.kode.compareTo(a.kode);
      });
    final q = cari.toLowerCase();
    String daerahDari(Transaksi t) => s.daerahTransaksi(t, penjualan: pj);
    final daftarDaerah = {for (final t in semua) daerahDari(t)}.toList()..sort();
    if (daerah != 'Semua Daerah' && !daftarDaerah.contains(daerah)) daerah = 'Semua Daerah';
    // Sales yang mengambil pesanan asal tiap penjualan.
    final salesDari = {for (final t in semua) t.kode: pj ? s.salesPenjualan(t)?.nama : null};
    final daftarSales = {for (final n in salesDari.values) ?n}.toList()..sort();
    if (sales != semuaSales && sales != tanpaSales && !daftarSales.contains(sales)) sales = semuaSales;
    final data = semua
        .where(
          (t) =>
              (status == 'Semua' || t.status == status) &&
              (daerah == 'Semua Daerah' || daerahDari(t) == daerah) &&
              (!pj ||
                  sales == semuaSales ||
                  (sales == tanpaSales ? salesDari[t.kode] == null : salesDari[t.kode] == sales)) &&
              (q.isEmpty ||
                  t.kode.toLowerCase().contains(q) ||
                  t.pihak.toLowerCase().contains(q) ||
                  (pj && s.teksSalesPenjualan(t).toLowerCase().contains(q)) ||
                  daerahDari(t).toLowerCase().contains(q)),
        )
        .toList();
    final bulanIni = s.dalam(semua, rentangBulan(now.year, now.month)).toList();
    final belum = semua.where((t) => !t.lunas).toList();
    final bolehRetur = AuthScope.of(context).bolehUbahBarang;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: pj ? 'Penjualan' : 'Pembelian',
          subtitle: pj
              ? 'Catat transaksi penjualan barang ke pelanggan'
              : 'Catat penerimaan barang dari supplier (dari pesanan pembelian atau langsung)',
          actions: [
            FilledButton.icon(
              onPressed: () => _tambah(context),
              icon: const Icon(Icons.add),
              label: const Text('Transaksi Baru'),
            ),
          ],
        ),
        if (s.errorTransaksi != null)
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
                  child: Text(s.errorTransaksi!, style: const TextStyle(color: AppColors.red)),
                ),
                TextButton(onPressed: s.muatTransaksiDariSupabase, child: const Text('Coba lagi')),
              ],
            ),
          ),
        ResponsiveGrid(
          children: [
            StatTile(
              label: 'Transaksi Bulan Ini',
              value: '${bulanIni.length}',
              icon: Icons.receipt_long_outlined,
              color: AppColors.blue,
            ),
            StatTile(
              label: 'Total Bulan Ini',
              value: rupiah(bulanIni.fold<double>(0, (a, t) => a + t.total)),
              icon: Icons.payments_outlined,
            ),
            StatTile(
              label: pj ? 'Piutang (belum dibayar)' : 'Hutang (belum dibayar)',
              value: rupiah(belum.fold<double>(0, (a, t) => a + t.total)),
              note: '${belum.length} transaksi',
              icon: Icons.schedule,
              color: AppColors.orange,
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: pj ? 'Daftar Penjualan' : 'Daftar Pembelian',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SearchBox(
                    hint: pj ? 'Cari kode / pelanggan / sales / daerah' : 'Cari kode / supplier / daerah',
                    onChanged: (v) => setState(() => cari = v),
                  ),
                  FilterDropdown(
                    width: 170,
                    value: status,
                    items: ['Semua', 'Lunas', belumLunas],
                    onChanged: (v) => setState(() => status = v),
                  ),
                  FilterDropdown(
                    width: 190,
                    value: daerah,
                    items: ['Semua Daerah', ...daftarDaerah],
                    onChanged: (v) => setState(() => daerah = v),
                  ),
                  if (pj)
                    FilterDropdown(
                      width: 220,
                      value: sales,
                      items: [semuaSales, ...daftarSales, tanpaSales],
                      onChanged: (v) => setState(() => sales = v),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              SimpleTable.builder(
                perPage: 15,
                columns: [
                  kol('No'),
                  kol('Tanggal'),
                  kol('Kode'),
                  kol(pj ? 'Pelanggan' : 'Supplier'),
                  if (pj) kol('Sales'),
                  kol('Daerah'),
                  kol('Item', angka: true),
                  kol('Total', angka: true),
                  kol('Status'),
                  kol('Aksi'),
                ],
                jumlah: data.length,
                baris: (i) {
                  final t = data[i];
                  return DataRow(
                    cells: [
                      sel('${i + 1}'),
                      sel(tgl(t.tanggal)),
                      sel(t.kode),
                      sel(t.pihak),
                      // Kode & nama sales dari pesanan asal; "Langsung" kalau dibuat admin.
                      if (pj)
                        sel(s.teksSalesPenjualan(t), color: salesDari[t.kode] == null ? AppColors.muted : null),
                      sel(daerahDari(t)),
                      sel('${t.items.length}'),
                      DataCell(
                        t.adaRetur
                            ? Tooltip(
                                message: 'Faktur ${rupiah(t.totalFaktur)} − retur ${rupiah(t.nilaiRetur)}',
                                child: Text(
                                  '${rupiah(t.total)} (retur)',
                                  style: const TextStyle(color: AppColors.orange),
                                ),
                              )
                            : Text(rupiah(t.total)),
                      ),
                      DataCell(_StatusJatuhTempo(t)),
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AksiButton(
                              icon: t.sudahDicetak ? Icons.print : Icons.print_outlined,
                              tooltip: t.sudahDicetak
                                  ? 'Cetak ulang (dicetak ${tgl(t.dicetakPada!)})'
                                  : 'Cetak Faktur',
                              color: AppColors.brand,
                              // Cetak ulang langsung ke printer, tanpa halaman pengaturan.
                              onPressed: () => _cetakUlang(context, t),
                            ),
                            AksiButton(
                              icon: Icons.visibility_outlined,
                              tooltip: 'Detail',
                              onPressed: () => showDialog(
                                context: context,
                                builder: (_) => DetailTransaksiDialog(t: t, penjualan: pj),
                              ),
                            ),
                            if (bolehRetur)
                              AksiButton(
                                icon: Icons.assignment_return_outlined,
                                tooltip: 'Retur',
                                color: AppColors.orange,
                                onPressed: () => bukaFormRetur(context, t, penjualan: pj),
                              ),
                            if (!t.lunas)
                              AksiButton(
                                icon: Icons.check_circle_outline,
                                tooltip: 'Tandai Lunas',
                                color: AppColors.green,
                                onPressed: () {
                                  s.ubahStatus(t, 'Lunas');
                                  toast(context, '${t.kode} ditandai lunas');
                                },
                              ),
                            AksiButton(
                              icon: t.sudahDicetak ? Icons.lock_outline : Icons.delete_outline,
                              tooltip: t.sudahDicetak ? 'Sudah dicetak — hapus perlu persetujuan Owner' : 'Hapus',
                              color: AppColors.red,
                              onPressed: () async {
                                final owner = AuthScope.read(context).user?.role == 'Owner';
                                if (t.sudahDicetak && !owner) {
                                  toast(
                                    context,
                                    'Faktur ${t.kode} sudah dicetak, jadi tidak bisa dihapus. '
                                    'Minta persetujuan Owner.',
                                    error: true,
                                  );
                                  return;
                                }
                                final ok = await konfirmasi(
                                  context,
                                  t.sudahDicetak
                                      ? 'Faktur ${t.kode} SUDAH DICETAK pada ${tgl(t.dicetakPada!)} '
                                          '${jam(t.dicetakPada!)}. Sebagai Owner, setujui penghapusan? '
                                          'Stok barang akan dikembalikan seperti semula.'
                                      : 'Hapus transaksi ${t.kode}? Stok barang akan dikembalikan seperti semula.',
                                  tombol: t.sudahDicetak ? 'Setujui & Hapus' : 'Hapus',
                                );
                                if (!ok) return;
                                final e = await s.hapusTransaksi(t, isPenjualan: pj);
                                if (!context.mounted) return;
                                toast(context, e ?? '${t.kode} dihapus', error: e != null);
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

  Future<void> _cetakUlang(BuildContext context, Transaksi t) async {
    try {
      await cetakFaktur(context, t, penjualan: pj);
    } catch (e) {
      if (context.mounted) toast(context, 'Faktur belum bisa dicetak: $e', error: true);
    }
  }

  Future<void> _tambah(BuildContext context) async {
    final hasil = await showDialog<HasilTransaksi>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TransaksiFormDialog(penjualan: pj),
    );
    if (hasil == null || !context.mounted) return;
    final daftar = hasil.daftar;
    toast(
      context,
      daftar.length == 1
          ? 'Transaksi ${daftar.single.kode} tersimpan (${rupiah(daftar.single.total)})'
          : '${daftar.length} pembelian tersimpan: ${daftar.map((t) => '${t.kode} (${t.pihak})').join(', ')}',
    );
    if (!hasil.cetak) return;
    for (final t in daftar) {
      if (!context.mounted) return;
      try {
        await cetakFaktur(context, t, penjualan: pj);
      } catch (e) {
        // Transaksi tetap tersimpan; faktur bisa dicetak ulang dari tombol printer.
        if (context.mounted) toast(context, 'Faktur belum bisa dicetak: $e', error: true);
      }
    }
  }
}

/// Status bayar; yang belum lunas menampilkan jatuh temponya (merah kalau lewat).
class _StatusJatuhTempo extends StatelessWidget {
  const _StatusJatuhTempo(this.t);

  final Transaksi t;

  @override
  Widget build(BuildContext context) {
    final j = t.jatuhTempo;
    if (t.lunas || j == null) return StatusBadge(t.status);
    final lewat = t.jatuhTempoLewat();
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StatusBadge(t.status),
        const SizedBox(height: 2),
        Text(
          '${lewat ? 'Lewat' : 'Tempo'} ${tgl(j)}',
          style: TextStyle(
            fontSize: 11.5,
            color: lewat ? AppColors.red : AppColors.muted,
            fontWeight: lewat ? FontWeight.w600 : FontWeight.normal,
          ),
        ),
      ],
    );
  }
}

/// Hasil form transaksi: transaksi yang tersimpan dan apakah fakturnya langsung dicetak.
/// Hasil form transaksi: satu transaksi, atau beberapa kalau pembelian berisi
/// barang dari beberapa supplier (dipecah per supplier).
typedef HasilTransaksi = ({List<Transaksi> daftar, bool cetak});

/// Angka persen boleh memakai koma, mis. "2,5" (bukan pemisah ribuan).
double parsePersen(String s) => double.tryParse(s.replaceAll(',', '.').trim()) ?? 0;

/// Input persen: angka dengan satu koma/titik desimal.
final _formatPersen = [FilteringTextInputFormatter.allow(RegExp(r'^\d{0,3}([.,]\d{0,2})?'))];

/// Input diskon barang: persen tunggal atau bertingkat, mis. "10+10+10".
final _formatDiskonBertingkat = [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,+]'))];

class _BarisItem {
  String? kode;

  /// Satuan yang dipilih (mis. Dus); null = satuan dasar barang.
  String? satuan;

  /// Isi satu [satuan] dalam satuan dasar, mis. 1 Dus = 36 Bh.
  int isi = 1;
  final qty = TextEditingController(text: '1');

  /// Harga selalu per satuan dasar (per buah / per lusin), walaupun qty dalam Dus.
  final harga = TextEditingController();
  final diskon = TextEditingController();

  /// Penerimaan barang: false kalau barang ini ternyata tidak datang (tidak
  /// ikut dicatat sebagai pembelian dan tidak menambah stok).
  bool datang = true;

  /// Pembelian / pesanan pembelian: supplier barang di baris ini (satu form
  /// boleh berisi barang dari beberapa supplier; disimpan terpisah per supplier).
  String? supplier;
  final supCtrl = TextEditingController();
  final supFocus = FocusNode();

  int get q => int.tryParse(qty.text) ?? 0;
  int get qDasar => q * isi;
  double get h => parseAngka(harga.text);
  /// Diskon efektif (%), mis. "10+10+10" = 27,1%. Null kalau isiannya salah.
  double? get dValid => diskonBertingkat(diskon.text);
  double get d => dValid ?? 0;
  bool get bertingkat => diskon.text.contains('+');
  double get bruto => datang ? qDasar * h : 0;
  double get subtotal => bruto * (1 - d.clamp(0, 100) / 100);

  void dispose() {
    qty.dispose();
    harga.dispose();
    diskon.dispose();
    supCtrl.dispose();
    supFocus.dispose();
  }
}

/// Form penjualan/pembelian. Dengan [pesanan] true, form yang sama dipakai sales
/// untuk mengambil pesanan outlet (disimpan sebagai pesanan Baru, stok belum
/// berubah sampai admin memprosesnya). Dengan [pesananPembelian] true, form
/// dipakai admin untuk memesan barang ke supplier. [dariPesanan] mengisi form
/// penerimaan barang (pembelian) dari pesanan pembelian.
class TransaksiFormDialog extends StatefulWidget {
  const TransaksiFormDialog({
    super.key,
    required this.penjualan,
    this.pesanan = false,
    this.pesananPembelian = false,
    this.dariPesanan,
    this.outletAwal,
    this.kodeKunjungan,
  });

  final bool penjualan;
  final bool pesanan;
  final bool pesananPembelian;
  final PesananPembelian? dariPesanan;

  /// Outlet yang sudah terisi (mis. tempat sales sedang berkunjung) dan nomor
  /// kunjungannya, supaya pesanan tercatat atas kunjungan itu.
  final String? outletAwal;
  final String? kodeKunjungan;

  @override
  State<TransaksiFormDialog> createState() => _TransaksiFormDialogState();
}

class _TransaksiFormDialogState extends State<TransaksiFormDialog> {
  DateTime tanggal = DateUtils.dateOnly(DateTime.now());
  String? pihak;

  /// Termin pembayaran (hari): 0 = Kontan (lunas), 30 / 60 = Kredit
  /// (piutang/hutang dengan jatuh tempo tanggal + termin).
  int termin = 0;
  String get status => termin == 0 ? 'Lunas' : (pj ? 'Piutang' : 'Hutang');
  DateTime get jatuhTempo => tanggal.add(Duration(days: termin));
  final catatan = TextEditingController();
  final daerah = TextEditingController();
  final diskonFaktur = TextEditingController();

  /// Kolom pelanggan/supplier; dipegang di sini supaya bisa diisi otomatis
  /// saat barang dipilih di form pembelian.
  late final pihakCtrl = TextEditingController(text: widget.outletAwal ?? widget.dariPesanan?.supplier ?? '');
  final pihakFocus = FocusNode();

  /// Diskon faktur diisi dalam persen ('%') atau rupiah ('Rp').
  String modeDiskon = '%';
  final rows = <_BarisItem>[_BarisItem()];
  String? error;
  bool menyimpan = false;

  bool get pj => widget.penjualan;
  bool get pesanan => widget.pesanan;
  bool get pesananBeli => widget.pesananPembelian;

  /// Pembelian langsung & pesanan pembelian: supplier dipilih per baris barang
  /// (bisa beberapa supplier), lalu disimpan terpisah per supplier.
  /// Penerimaan dari pesanan tetap satu supplier.
  bool get banyakSupplier => !pj && !pesanan && widget.dariPesanan == null;

  /// Status pembayaran & jatuh tempo hanya untuk transaksi (bukan pesanan).
  bool get adaPembayaran => !pesanan && !pesananBeli;
  bool _awalDiisi = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final outlet = widget.outletAwal ?? widget.dariPesanan?.supplier;
    if (!_awalDiisi && outlet != null) {
      _awalDiisi = true;
      pihak = outlet;
      daerah.text = AppScope.read(context).cariKontak(!pj, outlet)?.daerah ?? '';
      // Penerimaan dari pesanan pembelian: barang & qty mengikuti pesanan (bisa diubah).
      termin = AppScope.read(context).cariKontak(!pj, outlet)?.termin ?? 0;
      final pp = widget.dariPesanan;
      if (pp != null) {
        rows
          ..clear()
          ..addAll([
            for (final i in pp.items)
              _BarisItem()
                ..kode = i.kodeBarang
                ..satuan = i.isi > 1 ? i.satuan : null
                ..isi = i.isi
                ..qty.text = '${i.qty}'
                ..harga.text = teksRibuan(i.harga / i.isi)
                ..diskon.text = i.diskon > 0 ? _teksAngka(i.diskon) : '',
            _BarisItem(),
          ]);
        if (pp.diskon > 0) {
          modeDiskon = 'Rp';
          diskonFaktur.text = teksRibuan(pp.diskon);
        }
      }
    }
  }

  @override
  void dispose() {
    for (final r in rows) {
      r.dispose();
    }
    catatan.dispose();
    daerah.dispose();
    diskonFaktur.dispose();
    pihakCtrl.dispose();
    pihakFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final kode = pj ? s.kodePenjualanBaru : s.kodePembelianBaru;
    final daftarPihak = (pj ? s.pelanggan : s.supplier).map((e) => e.nama).toList();
    // Layar sempit (HP): kolom isian memenuhi lebar dialog, bukan lebar tetap.
    final sempit = MediaQuery.sizeOf(context).width < 600;
    double lebar(double w) => sempit ? double.infinity : w;
    final subtotal = rows.fold<double>(0, (a, r) => a + r.subtotal);
    final potongan = _potongan(subtotal);
    final total = subtotal - potongan;
    final bruto = rows.fold<double>(0, (a, r) => a + r.bruto);
    final hemat = bruto - total;
    // Banyak supplier: jumlah nomor pesanan/pembelian yang akan dibuat.
    final jumlahSupplier = {
      for (final r in rows)
        if (r.kode != null && r.supplier != null) r.supplier,
    }.length;
    // Harga terisi otomatis dari Data Barang dan bisa diubah Owner/Admin;
    // Sales tetap memakai harga jual dari Data Barang.
    final bolehUbahHarga = AuthScope.of(context).bolehUbahBarang;

    return FormDialog(
      // Dengan database, nomor final dibuat saat disimpan (bisa beda kalau ada
      // kasir lain yang menyimpan lebih dulu).
      title: pesanan
          ? 'Pesanan Baru — ${s.kodePesananBaru}'
          : pesananBeli
          ? 'Pesanan Pembelian Baru — ${s.kodePesananPembelianBaru}'
          : widget.dariPesanan != null
          ? 'Penerimaan Barang — $kode (pesanan ${widget.dariPesanan!.kode})'
          : '${pj ? 'Penjualan' : 'Pembelian'} Baru — $kode',
      maxWidth: banyakSupplier ? 1000 : 860,
      error: error,
      menyimpan: menyimpan,
      // Transaksi disimpan dulu, lalu dialog cetak faktur langsung terbuka.
      labelSimpan: pesanan || pesananBeli ? 'Simpan Pesanan' : 'Simpan & Cetak',
      ikonSimpan: pesanan || pesananBeli ? Icons.save_outlined : Icons.print_outlined,
      onSave: () => _simpan(s, kode),
      // Transaksi: "Simpan" saja atau "Simpan & Cetak" faktur.
      onSimpanSaja: adaPembayaran ? () => _simpan(s, kode, cetak: false) : null,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (hemat > 0)
            Text(
              'Subtotal ${rupiah(bruto)} · Diskon −${rupiah(hemat)}',
              style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
            ),
          Text(
            'Total: ${rupiah(total)}',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700, color: AppColors.brand),
          ),
          if (banyakSupplier && jumlahSupplier > 1)
            Text(
              'Disimpan jadi $jumlahSupplier ${pesananBeli ? 'pesanan' : 'pembelian'} (satu per supplier)',
              style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
            ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              // Pesanan sales memakai waktu saat disimpan, jadi tanggal tidak diisi.
              if (!pesanan)
                SizedBox(
                  width: lebar(200),
                  child: DateField(label: 'Tanggal', value: tanggal, onChanged: (d) => setState(() => tanggal = d)),
                ),
              if (!banyakSupplier)
                SizedBox(
                  width: lebar(280),
                  // Bisa diketik untuk mencari; daftar muncul saat kolom diklik.
                  child: Autocomplete<String>(
                    textEditingController: pihakCtrl,
                    focusNode: pihakFocus,
                    optionsBuilder: (v) {
                      final q = v.text.trim().toLowerCase();
                      return daftarPihak.where((p) => p.toLowerCase().contains(q)).take(30);
                    },
                    onSelected: (v) => _pilihPihak(s, v),
                    fieldViewBuilder: (context, controller, focus, onSubmit) => TextField(
                      controller: controller,
                      focusNode: focus,
                      onSubmitted: (_) => onSubmit(),
                      // Nama yang diketik lengkap (tanpa memilih dari daftar) tetap dianggap dipilih.
                      onChanged: (v) {
                        final q = v.trim().toLowerCase();
                        final cocok = daftarPihak.where((p) => p.toLowerCase() == q).firstOrNull;
                        if (cocok != pihak) _pilihPihak(s, cocok);
                      },
                      decoration: InputDecoration(
                        labelText: pesanan ? 'Outlet / Pelanggan' : (pj ? 'Pelanggan' : 'Supplier'),
                        hintText: 'Ketik nama ${pesanan ? 'outlet' : (pj ? 'pelanggan' : 'supplier')}',
                        suffixIcon: const Icon(Icons.search, size: 20),
                      ),
                    ),
                  ),
                ),
              // Banyak supplier: daerah diambil dari data masing-masing supplier.
              if (!pesananBeli && !banyakSupplier)
                SizedBox(
                  width: lebar(200),
                  // Terisi otomatis dari daerah pelanggan; bisa diubah (mis. pelanggan UMUM).
                  child: SaranField(
                    controller: daerah,
                    saran: () => {...s.daerahTerpakai, ...AppState.daerahSaran},
                    label: 'Daerah',
                    hint: 'mis. Banda Aceh',
                    icon: Icons.place_outlined,
                  ),
                ),
              // Pesanan sales juga memilih pembayaran; Admin memakainya saat memproses.
              if (adaPembayaran || pesanan)
                SizedBox(
                  width: lebar(200),
                  child: DropdownButtonFormField<int>(
                    key: ValueKey('termin-$termin'),
                    isExpanded: true,
                    initialValue: terminPembayaran.contains(termin) ? termin : 0,
                    decoration: InputDecoration(
                      labelText: 'Pembayaran',
                      // Kredit: jatuh tempo dihitung otomatis dari tanggal transaksi.
                      helperText: pesanan
                          ? (termin == 0 ? 'Outlet bayar kontan' : 'Outlet bayar kredit $termin hari')
                          : termin == 0
                          ? 'Lunas saat transaksi'
                          : 'Jatuh tempo ${tgl(jatuhTempo)}',
                    ),
                    items: [
                      for (final h in terminPembayaran) DropdownMenuItem(value: h, child: Text(teksTermin(h))),
                    ],
                    onChanged: (v) => setState(() => termin = v ?? 0),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 20),
          const Text('Daftar Barang', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          // Baris kosong baru muncul otomatis setelah barang di baris terakhir dipilih.
          for (final (i, r) in rows.indexed) _baris(s, i, r, bolehUbahHarga),
          if (!bolehUbahHarga)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  const Icon(Icons.lock_outline, size: 15, color: AppColors.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      pj
                          ? 'Harga mengikuti harga jual di Data Barang dan tidak dapat diubah oleh Sales.'
                          : 'Harga mengikuti harga beli di data barang.',
                      style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
          if (pesananBeli)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 15, color: AppColors.muted),
                  SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      'Harga & diskon di pesanan adalah perkiraan; saat barang diterima bisa disesuaikan '
                      'dengan nota supplier.',
                      style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: lebar(240),
                  child: TextField(
                    controller: diskonFaktur,
                    inputFormatters: modeDiskon == '%' ? _formatPersen : formatRupiah,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(
                      labelText: 'Diskon Faktur',
                      hintText: 'opsional',
                      prefixText: modeDiskon == 'Rp' ? 'Rp ' : null,
                      suffixText: modeDiskon == '%' ? '%' : null,
                      helperText: potongan > 0 ? 'Potongan ${rupiah(potongan)}' : null,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: '%', label: Text('%')),
                    ButtonSegment(value: 'Rp', label: Text('Rp')),
                  ],
                  selected: {modeDiskon},
                  onSelectionChanged: (v) => setState(() {
                    modeDiskon = v.first;
                    diskonFaktur.clear();
                  }),
                ),
              ],
            ),
          const SizedBox(height: 12),
          TextField(
            controller: catatan,
            decoration: const InputDecoration(labelText: 'Catatan (opsional)'),
          ),
        ],
      ),
    );
  }

  /// Memilih pelanggan/supplier; daerah & termin pembayarannya ikut terisi
  /// otomatis (masih bisa diubah).
  void _pilihPihak(AppState s, String? nama) {
    final k = nama == null ? null : s.cariKontak(!pj, nama);
    setState(() {
      pihak = nama;
      if (k != null) termin = k.termin;
    });
    final d = k?.daerah ?? '';
    if (d.isNotEmpty) daerah.text = d;
  }

  /// 27.1 -> "27,1"; 10 -> "10".
  static String _teksAngka(double v) =>
      v == v.roundToDouble() ? '${v.round()}' : v.toString().replaceAll('.', ',');

  /// Potongan faktur dalam rupiah dari isian diskon faktur.
  double _potongan(double subtotal) {
    final n = modeDiskon == '%'
        ? subtotal * parsePersen(diskonFaktur.text).clamp(0, 100) / 100
        : parseAngka(diskonFaktur.text);
    return n.clamp(0, subtotal).roundToDouble();
  }

  static String _labelBarang(Barang b) => '${b.kode} — ${b.nama}';

  /// Barang yang bisa dipilih di form. Penjualan dan pembelian / pesanan
  /// pembelian (supplier per baris): semua barang. Penerimaan dari pesanan:
  /// hanya barang supplier pesanan itu (supplier utama di Data Barang atau
  /// pernah dibeli dari dia).
  List<Barang> _barangPilihan(AppState s) {
    final sup = pihak;
    if (pj || banyakSupplier || sup == null) return s.barang;
    final per = s.supplierPerBarang;
    return [for (final b in s.barang) if (per[b.kode]?.contains(sup) ?? false) b];
  }

  /// Supplier barang [b]: supplier utama di Data Barang, atau yang pernah memasoknya.
  static String? _supplierBarang(AppState s, Barang b) =>
      s.supplier.where((k) => k.kode == b.kodeSupplier).firstOrNull?.nama ??
      s.supplierPerBarang[b.kode]?.firstOrNull;

  Widget _baris(AppState s, int i, _BarisItem r, bool bolehUbahHarga) {
    final b = r.kode == null ? null : s.cariBarang(r.kode!);
    // Pembelian: hanya barang yang dijual supplier terpilih.
    final daftar = _barangPilihan(s);

    // Kolom cari (bukan dropdown) supaya ribuan barang tidak dimuat
    // sekaligus; hanya 30 hasil teratas yang ditampilkan.
    final barang = Autocomplete<Barang>(
      initialValue: TextEditingValue(text: b == null ? '' : _labelBarang(b)),
      displayStringForOption: _labelBarang,
      optionsBuilder: (v) {
        final q = v.text.trim().toLowerCase();
        final hasil = q.isEmpty
            ? daftar
            : daftar.where((e) => e.kode.toLowerCase().contains(q) || e.nama.toLowerCase().contains(q));
        return hasil.take(30);
      },
      onSelected: (b) {
        setState(() {
          r.kode = b.kode;
          r.satuan = b.satuan;
          r.isi = 1;
          r.harga.text = teksRibuan(pj ? b.hargaJual : b.hargaBeli);
          if (identical(r, rows.last)) rows.add(_BarisItem());
          // Supplier baris terisi otomatis dari barangnya (masih bisa diganti).
          if (banyakSupplier) {
            final nama = _supplierBarang(s, b);
            if (nama != null) {
              r.supplier = nama;
              r.supCtrl.text = nama;
            }
          }
        });
      },
      fieldViewBuilder: (context, controller, focus, onSubmit) => TextField(
        controller: controller,
        focusNode: focus,
        onSubmitted: (_) => onSubmit(),
        onChanged: (v) {
          if (b != null && v != _labelBarang(b)) setState(() => r.kode = null);
        },
        decoration: InputDecoration(
          labelText: 'Barang ${i + 1}',
          hintText: 'Ketik kode / nama barang',
          helperMaxLines: 2,
          helperText: b == null
              ? (pj || banyakSupplier
                  ? null
                  : pihak == null
                  ? 'Pilih barang, supplier terisi otomatis'
                  : daftar.isEmpty
                  ? 'Supplier ini belum punya daftar barang (atur di Data Supplier)'
                  : null)
              : 'Stok: ${angka(b.stok)} ${b.satuan}${b.stokDalamDus() == null ? '' : ' (${b.stokDalamDus()})'}',
        ),
      ),
    );
    final daftarSupplier = [for (final k in s.supplier) k.nama];
    final supplierField = !banyakSupplier
        ? null
        : Autocomplete<String>(
            textEditingController: r.supCtrl,
            focusNode: r.supFocus,
            optionsBuilder: (v) {
              final q = v.text.trim().toLowerCase();
              return daftarSupplier.where((p) => p.toLowerCase().contains(q)).take(30);
            },
            onSelected: (v) => setState(() => r.supplier = v),
            fieldViewBuilder: (context, controller, focus, onSubmit) => TextField(
              controller: controller,
              focusNode: focus,
              onSubmitted: (_) => onSubmit(),
              // Nama yang diketik lengkap tetap dianggap dipilih.
              onChanged: (v) {
                final q = v.trim().toLowerCase();
                final cocok = daftarSupplier.where((p) => p.toLowerCase() == q).firstOrNull;
                if (cocok != r.supplier) setState(() => r.supplier = cocok);
              },
              decoration: InputDecoration(
                labelText: 'Supplier',
                hintText: 'Ketik supplier',
                errorText: b != null && r.supplier == null ? 'Pilih supplier' : null,
              ),
            ),
          );
    final satuan = b == null ? null : r.satuan ?? b.satuan;
    final isi = b == null ? 1 : b.isiSatuan(satuan!);
    // Barang yang punya Kotak/Dus: satuan dipilih langsung di kolom Qty.
    final pilihSatuan = b == null || b.satuanTersedia.length < 2
        ? null
        : DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: satuan,
              isDense: true,
              borderRadius: BorderRadius.circular(10),
              style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.w600, fontSize: 14),
              items: [for (final st in b.satuanTersedia) DropdownMenuItem(value: st.nama, child: Text(st.nama))],
              onChanged: (v) => setState(() {
                // Harga tetap per satuan dasar; jumlah = qty × isi × harga.
                r.satuan = v;
                r.isi = b.isiSatuan(v!);
              }),
            ),
          );
    final qty = TextField(
      controller: r.qty,
      inputFormatters: hanyaAngka,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: 'Qty',
        suffixText: pilihSatuan == null ? b?.satuan : null,
        suffixIcon: pilihSatuan == null ? null : Padding(padding: const EdgeInsets.only(right: 8), child: pilihSatuan),
        suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
      ),
      onChanged: (_) => setState(() {}),
    );
    final harga = TextField(
      controller: r.harga,
      readOnly: !bolehUbahHarga,
      inputFormatters: formatRupiah,
      keyboardType: TextInputType.number,
      decoration: InputDecoration(
        labelText: b == null ? 'Harga' : 'Harga / ${b.satuan}',
        prefixText: 'Rp ',
        fillColor: bolehUbahHarga ? null : AppColors.bg,
        suffixIcon: bolehUbahHarga ? null : const Icon(Icons.lock_outline, size: 16),
      ),
      onChanged: (_) => setState(() {}),
    );
    final diskon = TextField(
      controller: r.diskon,
      inputFormatters: _formatDiskonBertingkat,
      keyboardType: TextInputType.text,
      decoration: InputDecoration(
        labelText: 'Disc %',
        hintText: '10+10',
        helperText: r.bertingkat && r.dValid != null ? '= ${persen(r.d)}' : null,
        errorText: r.dValid == null ? 'maks. 100' : null,
      ),
      onChanged: (_) => setState(() {}),
    );
    final subtotal = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          rupiah(r.subtotal),
          textAlign: TextAlign.right,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        if (r.d > 0 && r.bruto > 0)
          Text(
            rupiah(r.bruto),
            style: const TextStyle(color: AppColors.muted, fontSize: 11.5, decoration: TextDecoration.lineThrough),
          ),
      ],
    );
    final hapus = IconButton(
      tooltip: 'Hapus baris',
      // Baris kosong terakhir (tempat mengisi barang berikutnya) tidak perlu dihapus.
      onPressed: identical(r, rows.last) && r.kode == null
          ? null
          : () => setState(() {
              rows.removeAt(i).dispose();
              if (rows.isEmpty || rows.last.kode != null) rows.add(_BarisItem());
            }),
      icon: const Icon(Icons.delete_outline, color: AppColors.red),
    );

    // Penerimaan barang dari pesanan: tombol hapus menandai barang tidak datang
    // (baris tetap terlihat, dicoret), tekan lagi untuk membatalkan.
    final penerimaan = widget.dariPesanan != null && r.kode != null;
    final aksiBaris = !penerimaan
        ? hapus
        : IconButton(
            tooltip: r.datang ? 'Barang tidak datang' : 'Batal (barang datang)',
            onPressed: () => setState(() => r.datang = !r.datang),
            icon: Icon(r.datang ? Icons.delete_outline : Icons.undo, color: r.datang ? AppColors.red : AppColors.green),
          );

    // Keterangan di bawah baris: isi dus & perhitungannya, dan peringatan stok kurang.
    final stokKurang = pj && b != null && r.qDasar > b.stok;
    final info = penerimaan && !r.datang
        ? const Padding(
            padding: EdgeInsets.only(top: 6),
            child: _InfoChip(
              icon: Icons.cancel_outlined,
              teks: 'Barang tidak datang: tidak dicatat dan stok tidak bertambah',
              peringatan: true,
            ),
          )
        : b == null || (isi <= 1 && !stokKurang)
        ? null
        : Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (isi > 1)
                  _InfoChip(
                    icon: Icons.inventory_2_outlined,
                    teks:
                        '${angka(r.q)} $satuan = ${angka(r.qDasar)} ${b.satuan}'
                        '  ·  ${angka(r.qDasar)} × ${rupiah(r.h)} = ${rupiah(r.bruto)}',
                    keterangan: b.keteranganIsi(satuan!),
                  ),
                if (stokKurang)
                  _InfoChip(
                    icon: Icons.warning_amber_rounded,
                    teks: 'Stok tidak cukup: tersedia ${angka(b.stok)} ${b.satuan}',
                    peringatan: true,
                  ),
              ],
            ),
          );

    return Padding(
      key: ObjectKey(r),
      padding: const EdgeInsets.only(bottom: 12),
      child: LayoutBuilder(
        builder: (context, c) {
          // Layar sempit: barang di atas, lalu qty + harga, lalu diskon + subtotal + hapus.
          if (c.maxWidth < 600) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                barang,
                if (supplierField != null) ...[const SizedBox(height: 10), supplierField],
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: qty),
                    const SizedBox(width: 8),
                    Expanded(child: harga),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    SizedBox(width: 110, child: diskon),
                    const SizedBox(width: 12),
                    Expanded(child: subtotal),
                    aksiBaris,
                  ],
                ),
                ?info,
              ],
            );
          }
          final baris = Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 5, child: barang),
              if (supplierField != null) ...[
                const SizedBox(width: 8),
                Expanded(flex: 4, child: supplierField),
              ],
              const SizedBox(width: 8),
              Expanded(flex: 3, child: qty),
              const SizedBox(width: 8),
              Expanded(flex: 3, child: harga),
              const SizedBox(width: 8),
              Expanded(flex: 2, child: diskon),
              const SizedBox(width: 8),
              Expanded(
                flex: 3,
                child: Padding(padding: const EdgeInsets.only(top: 12), child: subtotal),
              ),
              aksiBaris,
            ],
          );
          final konten = info == null ? baris : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [baris, info]);
          // Barang yang tidak datang tampil pudar.
          return penerimaan && !r.datang ? Opacity(opacity: 0.45, child: konten) : konten;
        },
      ),
    );
  }

  Future<void> _simpan(AppState s, String kode, {bool cetak = true}) async {
    final bolehUbahHarga = AuthScope.read(context).bolehUbahBarang;
    String? err;
    final items = <ItemTransaksi>[];
    // Banyak supplier: barang dikelompokkan per supplier (urutan tetap).
    final perSupplier = <String, List<ItemTransaksi>>{};
    if (adaPembayaran && status != 'Lunas' && jatuhTempo.isBefore(tanggal)) {
      err = 'Jatuh tempo tidak boleh sebelum tanggal transaksi.';
    }
    if (pihak == null && !banyakSupplier) {
      err = pesanan
          ? 'Pilih outlet dari daftar pelanggan. Outlet baru ditambahkan lewat check-in atau menu Data Pelanggan.'
          : 'Pilih ${pj ? 'pelanggan' : 'supplier'} terlebih dahulu.';
    }
    if (widget.dariPesanan != null && rows.every((r) => r.kode == null || !r.datang)) {
      err = 'Tidak ada barang yang datang. Batalkan tanda hapus pada barang yang diterima.';
    }
    for (final r in rows) {
      if (r.kode == null || !r.datang) continue;
      final b = s.cariBarang(r.kode!);
      if (b == null) continue;
      final isi = b.isiSatuan(r.satuan ?? b.satuan);
      // Harga di form per satuan dasar; disimpan per satuan transaksi (mis. per Dus = × isi).
      // Penjualan selalu memakai harga jual dari data barang.
      final harga = (bolehUbahHarga ? r.h : (pj ? b.hargaJual : b.hargaBeli)) * isi;
      if (r.q <= 0) err ??= 'Jumlah ${b.nama} harus lebih dari 0.';
      if (harga <= 0) err ??= 'Harga ${b.nama} belum diisi.';
      if (r.dValid == null) err ??= 'Diskon ${b.nama} salah. Isi persen, mis. 10 atau 10+10+10 (maks. 100).';
      if (banyakSupplier && r.supplier == null) err ??= 'Pilih supplier untuk ${b.nama}.';
      final item = ItemTransaksi(
          kodeBarang: b.kode,
          namaBarang: b.nama,
          satuan: isi > 1 ? r.satuan! : b.satuan,
          qty: r.q,
          harga: harga,
          diskon: r.d,
          isi: isi,
          satuanDasar: b.satuan,
          hargaPokok: b.hpp * isi,
        );
      items.add(item);
      if (banyakSupplier && r.supplier != null) perSupplier.putIfAbsent(r.supplier!, () => []).add(item);
    }
    if (items.isEmpty) err ??= 'Tambahkan minimal satu barang.';
    final subtotal = items.fold<double>(0, (a, i) => a + i.subtotal);
    if (modeDiskon == '%' && parsePersen(diskonFaktur.text) > 100) {
      err ??= 'Diskon faktur tidak boleh lebih dari 100%.';
    }
    if (modeDiskon == 'Rp' && parseAngka(diskonFaktur.text) > subtotal) {
      err ??= 'Diskon faktur melebihi subtotal (${rupiah(subtotal)}).';
    }
    if (err != null) {
      setState(() => error = err);
      return;
    }

    if (pesanan) {
      final p = PesananSales(
        kode: s.kodePesananBaru,
        tanggal: DateTime.now(),
        sales: AuthScope.read(context).user?.nama ?? '-',
        outlet: pihak!,
        daerah: s.rapikanDaerah(daerah.text),
        items: items,
        catatan: catatan.text.trim(),
        diskon: _potongan(subtotal),
        kodeKunjungan: widget.kodeKunjungan,
        termin: termin,
      );
      setState(() {
        menyimpan = true;
        error = null;
      });
      final e = await s.simpanPesananBaru(p);
      if (!mounted) return;
      if (e != null) {
        setState(() {
          menyimpan = false;
          error = e;
        });
        return;
      }
      Navigator.pop(context, p);
      return;
    }

    if (banyakSupplier) {
      await _simpanPerSupplier(s, perSupplier, subtotal, cetak: cetak);
      return;
    }

    if (pesananBeli) {
      final p = PesananPembelian(
        kode: s.kodePesananPembelianBaru,
        tanggal: tanggal,
        supplier: pihak!,
        items: items,
        catatan: catatan.text.trim(),
        diskon: _potongan(subtotal),
      );
      setState(() {
        menyimpan = true;
        error = null;
      });
      final e = await s.simpanPesananPembelian(p);
      if (!mounted) return;
      if (e != null) {
        setState(() {
          menyimpan = false;
          error = e;
        });
        return;
      }
      Navigator.pop(context, p);
      return;
    }

    final t = Transaksi(
      kode: kode,
      tanggal: tanggal,
      pihak: pihak!,
      items: items,
      status: status,
      catatan: catatan.text.trim(),
      daerah: s.rapikanDaerah(daerah.text),
      diskon: _potongan(subtotal),
      jatuhTempo: status == 'Lunas' ? null : jatuhTempo,
      kodePesanan: widget.dariPesanan?.kode,
    );
    setState(() {
      menyimpan = true;
      error = null;
    });
    final e = await (pj ? s.tambahPenjualan(t) : s.tambahPembelian(t));
    if (!mounted) return;
    if (e != null) {
      setState(() {
        menyimpan = false;
        error = e;
      });
      return;
    }
    Navigator.pop(context, (daftar: [t], cetak: cetak));
  }

  /// Pembelian / pesanan pembelian berisi barang beberapa supplier: disimpan
  /// satu nomor per supplier. Diskon faktur dibagi: persen berlaku untuk tiap
  /// nomor, rupiah dibagi sebanding subtotalnya. Kalau satu supplier gagal,
  /// yang sudah tersimpan dikeluarkan dari form dan errornya ditampilkan.
  Future<void> _simpanPerSupplier(
    AppState s,
    Map<String, List<ItemTransaksi>> perSupplier,
    double subtotal, {
    required bool cetak,
  }) async {
    final potongan = _potongan(subtotal);
    final grup = perSupplier.entries.toList();
    var sisaPotongan = potongan;
    final diskonGrup = <double>[
      for (final (i, g) in grup.indexed)
        if (i == grup.length - 1)
          sisaPotongan
        else
          () {
            final sub = g.value.fold<double>(0, (a, it) => a + it.subtotal);
            final d = subtotal == 0 ? 0.0 : (potongan * sub / subtotal).roundToDouble();
            sisaPotongan -= d;
            return d;
          }(),
    ];

    setState(() {
      menyimpan = true;
      error = null;
    });
    final pesananTersimpan = <PesananPembelian>[];
    final pembelianTersimpan = <Transaksi>[];
    final supplierTersimpan = <String>{};
    String? gagal;
    for (final (i, g) in grup.indexed) {
      final String? e;
      if (pesananBeli) {
        final p = PesananPembelian(
          kode: s.kodePesananPembelianBaru,
          tanggal: tanggal,
          supplier: g.key,
          items: g.value,
          catatan: catatan.text.trim(),
          diskon: diskonGrup[i],
        );
        e = await s.simpanPesananPembelian(p);
        if (e == null) pesananTersimpan.add(p);
      } else {
        final t = Transaksi(
          kode: s.kodePembelianBaru,
          tanggal: tanggal,
          pihak: g.key,
          items: g.value,
          status: status,
          catatan: catatan.text.trim(),
          daerah: s.rapikanDaerah(s.cariKontak(true, g.key)?.daerah ?? ''),
          diskon: diskonGrup[i],
          jatuhTempo: status == 'Lunas' ? null : jatuhTempo,
        );
        e = await s.tambahPembelian(t);
        if (e == null) pembelianTersimpan.add(t);
      }
      if (e != null) {
        gagal = 'Gagal menyimpan untuk ${g.key}: $e';
        break;
      }
      supplierTersimpan.add(g.key);
    }
    if (!mounted) return;

    if (gagal == null) {
      if (pesananBeli) {
        Navigator.pop(context, pesananTersimpan);
      } else {
        Navigator.pop(context, (daftar: pembelianTersimpan, cetak: cetak));
      }
      return;
    }
    // Sebagian sudah tersimpan: barangnya dikeluarkan dari form supaya tidak dobel.
    final kodeTersimpan = [
      for (final p in pesananTersimpan) p.kode,
      for (final t in pembelianTersimpan) t.kode,
    ];
    setState(() {
      menyimpan = false;
      for (final r in [...rows]) {
        if (r.kode != null && supplierTersimpan.contains(r.supplier)) {
          rows.remove(r);
          r.dispose();
        }
      }
      if (rows.isEmpty || rows.last.kode != null) rows.add(_BarisItem());
      error = kodeTersimpan.isEmpty ? gagal : 'Sudah tersimpan: ${kodeTersimpan.join(', ')}. $gagal';
    });
  }
}

/// Keterangan kecil di bawah baris barang (isi dus, stok kurang).
class _InfoChip extends StatelessWidget {
  const _InfoChip({required this.icon, required this.teks, this.keterangan, this.peringatan = false});

  final IconData icon;
  final String teks;
  final String? keterangan;
  final bool peringatan;

  @override
  Widget build(BuildContext context) {
    final warna = peringatan ? const Color(0xFFB45309) : AppColors.brand;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: peringatan ? const Color(0xFFFFF7ED) : AppColors.brandSoft,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 16, color: warna),
          const SizedBox(width: 6),
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: teks,
                    style: TextStyle(color: warna, fontWeight: FontWeight.w600),
                  ),
                  if (keterangan != null)
                    TextSpan(
                      text: '   ($keterangan)',
                      style: const TextStyle(color: AppColors.muted),
                    ),
                ],
              ),
              style: const TextStyle(fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}

class DetailTransaksiDialog extends StatelessWidget {
  const DetailTransaksiDialog({super.key, required this.t, required this.penjualan});

  final Transaksi t;
  final bool penjualan;

  /// "Masih Berlaku" / "Kedaluwarsa" beserta tanggal akhir garansi.
  static DataCell _selGaransi(ItemTransaksi i) {
    final berlaku = i.garansiBerlaku();
    if (berlaku == null) return sel('-', color: AppColors.muted);
    return DataCell(
      Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            berlaku ? 'Masih Berlaku' : 'Kedaluwarsa',
            style: TextStyle(fontWeight: FontWeight.w600, color: berlaku ? AppColors.green : AppColors.red),
          ),
          Text('s.d. ${tgl(i.garansiSampai!)}', style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Widget info(String k, Widget v) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(k, style: const TextStyle(color: AppColors.muted)),
          ),
          v,
        ],
      ),
    );
    Widget ringkas(String k, String v) => Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          const Spacer(),
          Text('$k  ', style: const TextStyle(color: AppColors.muted)),
          Text(v),
        ],
      ),
    );
    final adaDiskonBarang = t.items.any((i) => i.diskon > 0);
    // Garansi dihitung dari tanggal penjualan + masa garansi barang (BAB 1: 1 tahun).
    final adaGaransi = penjualan && t.items.any((i) => i.garansiSampai != null);
    return AlertDialog(
      title: Text('Detail ${t.kode}'),
      content: SizedBox(
        width: adaGaransi ? 800 : 640,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              info('Tanggal', Text(tglBulan(t.tanggal))),
              info(penjualan ? 'Pelanggan' : 'Supplier', Text(t.pihak)),
              if (penjualan) info('Sales', Text(AppScope.read(context).teksSalesPenjualan(t))),
              info('Daerah', Text(AppScope.read(context).daerahTransaksi(t, penjualan: penjualan))),
              info('Status', StatusBadge(t.status)),
              if (t.jatuhTempo != null && !t.lunas)
                info(
                  'Jatuh Tempo',
                  Text(
                    tglBulan(t.jatuhTempo!) + (t.jatuhTempoLewat() ? '  (sudah lewat)' : ''),
                    style: TextStyle(color: t.jatuhTempoLewat() ? AppColors.red : null),
                  ),
                ),
              if (t.kodePesanan != null) info(penjualan ? 'No. Pesanan' : 'Pesanan Pembelian', Text(t.kodePesanan!)),
              if (t.catatan.isNotEmpty) info('Catatan', Flexible(child: Text(t.catatan))),
              const SizedBox(height: 12),
              SimpleTable(
                columns: [
                  kol('Kode'),
                  kol('Nama Barang'),
                  kol('Qty', angka: true),
                  kol('Harga Satuan', angka: true),
                  if (adaDiskonBarang) kol('Disc', angka: true),
                  kol('Subtotal', angka: true),
                  if (adaGaransi) kol('Garansi'),
                ],
                rows: [
                  for (final i in t.items)
                    DataRow(
                      cells: [
                        sel(i.kodeBarang),
                        sel(i.namaBarang),
                        sel(
                          i.isi > 1
                              ? '${i.qty} ${i.satuan} (${angka(i.qtyDasar)} ${i.satuanDasar})'
                              : '${i.qty} ${i.satuan}',
                        ),
                        sel(rupiah(i.hargaDasar)),
                        if (adaDiskonBarang) sel(i.diskon > 0 ? persen(i.diskon) : '-'),
                        sel(rupiah(i.subtotal)),
                        if (adaGaransi) _selGaransi(i),
                      ],
                    ),
                ],
              ),
              const Divider(),
              if (t.adaDiskon) ...[
                ringkas('Subtotal', rupiah(t.subtotal + t.diskonBarang)),
                if (t.diskonBarang > 0) ringkas('Diskon barang', '−${rupiah(t.diskonBarang)}'),
                if (t.diskon > 0) ringkas('Diskon faktur', '−${rupiah(t.diskon)}'),
              ],
              if (t.adaRetur) ...[
                ringkas('Total faktur', rupiah(t.totalFaktur)),
                for (final r in t.retur)
                  ringkas(
                    'Retur ${r.kode} (${tgl(r.tanggal)}${r.penjualan && !r.keStok ? ', tidak masuk stok' : ''})',
                    '−${rupiah(r.nilai)}',
                  ),
              ],
              Row(
                children: [
                  const Spacer(),
                  Text(
                    t.adaRetur ? 'Total setelah retur  ' : 'Total  ',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(rupiah(t.total), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
                ],
              ),
              if (penjualan)
                Align(
                  alignment: Alignment.centerRight,
                  child: Text('Laba kotor: ${rupiah(t.labaKotor)}', style: const TextStyle(color: AppColors.muted)),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup')),
        FilledButton.icon(
          onPressed: () async {
            // Konteks navigator tetap hidup setelah dialog detail ditutup.
            final nav = Navigator.of(context);
            final ctx = nav.context;
            nav.pop();
            try {
              await cetakFaktur(ctx, t, penjualan: penjualan);
            } catch (e) {
              if (ctx.mounted) toast(ctx, 'Faktur belum bisa dicetak: $e', error: true);
            }
          },
          icon: const Icon(Icons.print_outlined, size: 18),
          label: const Text('Cetak Faktur'),
        ),
      ],
    );
  }
}
