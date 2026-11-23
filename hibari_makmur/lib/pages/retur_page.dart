import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

/// Halaman Retur: daftar retur penjualan & pembelian beserta tombol Retur Baru.
class ReturPage extends StatefulWidget {
  const ReturPage({super.key});

  @override
  State<ReturPage> createState() => _ReturPageState();
}

class _ReturPageState extends State<ReturPage> {
  String cari = '';
  String jenis = 'Semua';

  static const _jenisList = ['Semua', 'Retur Penjualan', 'Retur Pembelian'];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final now = DateTime.now();
    final semua = [...s.retur]
      ..sort((a, b) {
        final c = b.tanggal.compareTo(a.tanggal);
        return c != 0 ? c : b.kode.compareTo(a.kode);
      });
    String pihak(Retur r) => s.cariTransaksi(r.kodeTransaksi, penjualan: r.penjualan)?.pihak ?? '-';
    final q = cari.toLowerCase();
    final data = semua
        .where((r) =>
            (jenis == 'Semua' || (jenis == 'Retur Penjualan') == r.penjualan) &&
            (q.isEmpty ||
                r.kode.toLowerCase().contains(q) ||
                r.kodeTransaksi.toLowerCase().contains(q) ||
                pihak(r).toLowerCase().contains(q)))
        .toList();
    final bulanIni = semua.where((r) => dalamRentang(r.tanggal, rentangBulan(now.year, now.month))).toList();
    double nilai(Iterable<Retur> l) => l.fold(0, (a, r) => a + r.nilai);
    final pjBulanIni = bulanIni.where((r) => r.penjualan);
    final pbBulanIni = bulanIni.where((r) => !r.penjualan);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Retur',
          subtitle: 'Catat barang yang dikembalikan pelanggan atau dikembalikan ke supplier',
          actions: [
            FilledButton.icon(
              onPressed: () => _returBaru(context),
              icon: const Icon(Icons.assignment_return_outlined),
              label: const Text('Retur Baru'),
            ),
          ],
        ),
        if (s.errorRetur != null)
          Container(
            margin: const EdgeInsets.only(bottom: 16),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: const Color(0xFFFEF2F2),
              border: Border.all(color: const Color(0xFFFECACA)),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(children: [
              const Icon(Icons.cloud_off_outlined, color: AppColors.red),
              const SizedBox(width: 10),
              Expanded(child: Text(s.errorRetur!, style: const TextStyle(color: AppColors.red))),
              TextButton(onPressed: s.muatTransaksiDariSupabase, child: const Text('Coba lagi')),
            ]),
          ),
        ResponsiveGrid(children: [
          StatTile(
            label: 'Retur Penjualan Bulan Ini',
            value: rupiah(nilai(pjBulanIni)),
            note: '${pjBulanIni.length} retur',
            icon: Icons.assignment_return_outlined,
            color: AppColors.orange,
          ),
          StatTile(
            label: 'Retur Pembelian Bulan Ini',
            value: rupiah(nilai(pbBulanIni)),
            note: '${pbBulanIni.length} retur',
            icon: Icons.local_shipping_outlined,
            color: AppColors.blue,
          ),
          StatTile(
            label: 'Barang Retur Tidak Masuk Stok',
            value: '${semua.where((r) => r.penjualan && !r.keStok).fold<int>(0, (a, r) => a + r.jumlahQty)}',
            note: 'rusak / tidak bisa dijual lagi',
            icon: Icons.broken_image_outlined,
            color: AppColors.red,
          ),
        ]),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Daftar Retur',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(spacing: 12, runSpacing: 12, children: [
                SearchBox(hint: 'Cari kode retur / faktur / nama', onChanged: (v) => setState(() => cari = v)),
                FilterDropdown(
                  width: 190,
                  value: jenis,
                  items: _jenisList,
                  onChanged: (v) => setState(() => jenis = v),
                ),
              ]),
              const SizedBox(height: 12),
              SimpleTable.builder(
                perPage: 15,
                emptyText: 'Belum ada retur',
                columns: [
                  kol('No'),
                  kol('Tanggal'),
                  kol('Kode'),
                  kol('Jenis'),
                  kol('Faktur'),
                  kol('Pelanggan / Supplier'),
                  kol('Qty', angka: true),
                  kol('Nilai', angka: true),
                  kol('Stok'),
                  kol('Aksi'),
                ],
                jumlah: data.length,
                baris: (i) {
                  final r = data[i];
                  return DataRow(cells: [
                    sel('${i + 1}'),
                    sel(tgl(r.tanggal)),
                    sel(r.kode),
                    sel(r.penjualan ? 'Penjualan' : 'Pembelian'),
                    sel(r.kodeTransaksi),
                    sel(pihak(r)),
                    sel('${r.jumlahQty}'),
                    sel(rupiah(r.nilai)),
                    sel(_keteranganStok(r), color: r.penjualan && !r.keStok ? AppColors.red : null),
                    DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                      AksiButton(
                        icon: Icons.visibility_outlined,
                        tooltip: 'Detail',
                        onPressed: () => showDialog(context: context, builder: (_) => DetailReturDialog(r: r)),
                      ),
                      AksiButton(
                        icon: Icons.delete_outline,
                        tooltip: 'Hapus',
                        color: AppColors.red,
                        onPressed: () => hapusRetur(context, r),
                      ),
                    ])),
                  ]);
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Future<void> _returBaru(BuildContext context) async {
    final pilih = await showDialog<({Transaksi t, bool penjualan})>(
      context: context,
      builder: (_) => const PilihFakturDialog(),
    );
    if (pilih == null || !context.mounted) return;
    await bukaFormRetur(context, pilih.t, penjualan: pilih.penjualan);
  }
}

String _keteranganStok(Retur r) {
  if (!r.penjualan) return 'Stok berkurang';
  return r.keStok ? 'Masuk stok' : 'Tidak masuk stok';
}

/// Membuka form retur untuk faktur [t]; menampilkan pesan setelah tersimpan.
Future<void> bukaFormRetur(BuildContext context, Transaksi t, {required bool penjualan}) async {
  if (!t.items.indexed.any((e) => t.sisaRetur(e.$1) > 0)) {
    toast(context, 'Semua barang di ${t.kode} sudah diretur.', error: true);
    return;
  }
  final r = await showDialog<Retur>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ReturFormDialog(t: t, penjualan: penjualan),
  );
  if (r == null || !context.mounted) return;
  toast(context, 'Retur ${r.kode} tersimpan (${rupiah(r.nilai)}). Total ${t.kode} sekarang ${rupiah(t.total)}.');
}

Future<void> hapusRetur(BuildContext context, Retur r) async {
  final ok = await konfirmasi(
      context,
      'Hapus retur ${r.kode}? Nilai faktur ${r.kodeTransaksi} kembali seperti sebelum retur'
      '${!r.penjualan || r.keStok ? ' dan stok barang dikembalikan' : ''}.');
  if (!ok || !context.mounted) return;
  final e = await AppScope.read(context).hapusRetur(r);
  if (!context.mounted) return;
  toast(context, e ?? '${r.kode} dihapus', error: e != null);
}

/// Memilih jenis retur dan faktur asalnya.
class PilihFakturDialog extends StatefulWidget {
  const PilihFakturDialog({super.key});

  @override
  State<PilihFakturDialog> createState() => _PilihFakturDialogState();
}

class _PilihFakturDialogState extends State<PilihFakturDialog> {
  bool penjualan = true;
  String cari = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final q = cari.toLowerCase();
    final daftar = [...(penjualan ? s.penjualan : s.pembelian)]
        .where((t) => q.isEmpty || t.kode.toLowerCase().contains(q) || t.pihak.toLowerCase().contains(q))
        .toList()
      ..sort((a, b) {
        final c = b.tanggal.compareTo(a.tanggal);
        return c != 0 ? c : b.kode.compareTo(a.kode);
      });
    return AlertDialog(
      title: const Text('Retur Baru — Pilih Faktur'),
      content: SizedBox(
        width: 560,
        height: 440,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: true, label: Text('Retur Penjualan'), icon: Icon(Icons.person_outline)),
              ButtonSegment(value: false, label: Text('Retur Pembelian'), icon: Icon(Icons.local_shipping_outlined)),
            ],
            selected: {penjualan},
            onSelectionChanged: (v) => setState(() => penjualan = v.first),
          ),
          const SizedBox(height: 12),
          SearchBox(
            width: double.infinity,
            hint: penjualan ? 'Cari nomor faktur / pelanggan' : 'Cari nomor faktur / supplier',
            onChanged: (v) => setState(() => cari = v),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: daftar.isEmpty
                ? const Center(child: Text('Faktur tidak ditemukan', style: TextStyle(color: AppColors.muted)))
                : ListView.separated(
                    itemCount: daftar.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final t = daftar[i];
                      return ListTile(
                        dense: true,
                        title: Text('${t.kode} · ${t.pihak}'),
                        subtitle: Text('${tgl(t.tanggal)} · ${t.items.length} barang'
                            '${t.adaRetur ? ' · sudah diretur ${rupiah(t.nilaiRetur)}' : ''}'),
                        trailing: Text(rupiah(t.total), style: const TextStyle(fontWeight: FontWeight.w600)),
                        onTap: () => Navigator.pop(context, (t: t, penjualan: penjualan)),
                      );
                    },
                  ),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal'))],
    );
  }
}

/// Form retur untuk satu faktur: qty retur per barang, tanggal, alasan, dan
/// (retur penjualan) apakah barang masuk stok lagi.
class ReturFormDialog extends StatefulWidget {
  const ReturFormDialog({super.key, required this.t, required this.penjualan});

  final Transaksi t;
  final bool penjualan;

  @override
  State<ReturFormDialog> createState() => _ReturFormDialogState();
}

class _ReturFormDialogState extends State<ReturFormDialog> {
  late final qty = [for (final _ in widget.t.items) TextEditingController()];
  final alasan = TextEditingController();
  DateTime tanggal = DateUtils.dateOnly(DateTime.now());
  bool keStok = true;
  bool menyimpan = false;
  String? error;

  Transaksi get t => widget.t;

  @override
  void dispose() {
    for (final c in qty) {
      c.dispose();
    }
    alasan.dispose();
    super.dispose();
  }

  int _qty(int i) => int.tryParse(qty[i].text) ?? 0;

  List<ItemRetur> get _items => [
        for (final (i, it) in t.items.indexed)
          if (_qty(i) > 0)
            ItemRetur(
              urutan: i,
              kodeBarang: it.kodeBarang,
              namaBarang: it.namaBarang,
              satuan: it.satuan,
              qty: _qty(i),
              isi: it.isi,
              harga: t.nilaiPerSatuan(it),
              hargaPokok: it.hargaPokok,
            ),
      ];

  Future<void> _simpan() async {
    final r = Retur(
      kode: '',
      penjualan: widget.penjualan,
      kodeTransaksi: t.kode,
      tanggal: tanggal,
      items: _items,
      keStok: widget.penjualan ? keStok : true,
      catatan: alasan.text.trim(),
    );
    setState(() {
      menyimpan = true;
      error = null;
    });
    final e = await AppScope.read(context).tambahRetur(t, r);
    if (!mounted) return;
    if (e != null) {
      setState(() {
        menyimpan = false;
        error = e;
      });
      return;
    }
    Navigator.pop(context, r);
  }

  @override
  Widget build(BuildContext context) {
    final nilai = _items.fold<double>(0, (a, x) => a + x.nilai);
    return FormDialog(
      title: '${widget.penjualan ? 'Retur Penjualan' : 'Retur Pembelian'} — ${t.kode}',
      maxWidth: 760,
      menyimpan: menyimpan,
      error: error,
      labelSimpan: 'Simpan Retur',
      ikonSimpan: Icons.assignment_return_outlined,
      onSave: _simpan,
      footer: Text('Nilai retur ini: ${rupiah(nilai)}',
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('${widget.penjualan ? 'Pelanggan' : 'Supplier'}: ${t.pihak} · Faktur ${tgl(t.tanggal)} · '
            'Total ${rupiah(t.total)}',
            style: const TextStyle(color: AppColors.muted)),
        const SizedBox(height: 12),
        SizedBox(
          width: 220,
          child: DateField(label: 'Tanggal Retur', value: tanggal, onChanged: (d) => setState(() => tanggal = d)),
        ),
        const SizedBox(height: 12),
        _Ringkasan(t: t, nilaiIni: nilai, penjualan: widget.penjualan),
        const SizedBox(height: 12),
        const Text('Barang yang diretur', style: TextStyle(fontWeight: FontWeight.w700)),
        const Text('Isi jumlah hanya pada barang yang dikembalikan; barang yang dikosongkan tidak ikut diretur.',
            style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
        const SizedBox(height: 6),
        for (final (i, it) in t.items.indexed) _baris(i, it),
        const SizedBox(height: 8),
        if (widget.penjualan)
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: keStok,
            onChanged: (v) => setState(() => keStok = v),
            title: const Text('Barang masuk stok lagi'),
            subtitle: Text(keStok
                ? 'Barang masih bagus dan bisa dijual lagi; stok bertambah.'
                : 'Barang rusak / tidak bisa dijual; stok tidak bertambah dan tetap dihitung sebagai biaya (HPP).'),
          )
        else
          const Text('Stok barang akan berkurang karena barang dikirim kembali ke supplier.',
              style: TextStyle(color: AppColors.muted)),
        const SizedBox(height: 8),
        TextField(
          controller: alasan,
          decoration: const InputDecoration(labelText: 'Alasan retur', hintText: 'mis. barang cacat, salah kirim'),
        ),
      ]),
    );
  }

  Widget _baris(int i, ItemTransaksi it) {
    final sisa = t.sisaRetur(i);
    final sudah = t.qtyRetur(i);
    final lebih = _qty(i) > sisa;
    final sub = _qty(i) * t.nilaiPerSatuan(it);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${it.kodeBarang} · ${it.namaBarang}', maxLines: 2, overflow: TextOverflow.ellipsis),
            Text(
              'Dibeli ${it.qty} ${it.satuan}${sudah > 0 ? ' · sudah diretur $sudah' : ''} · '
              '${rupiah(t.nilaiPerSatuan(it))}/${it.satuan}',
              style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
            ),
          ]),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 110,
          child: Text(
            _qty(i) > 0 ? rupiah(sub) : '-',
            textAlign: TextAlign.right,
            style: TextStyle(fontWeight: _qty(i) > 0 ? FontWeight.w700 : null, color: AppColors.muted),
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 130,
          child: TextField(
            controller: qty[i],
            enabled: sisa > 0,
            keyboardType: TextInputType.number,
            inputFormatters: hanyaAngka,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Qty retur',
              hintText: sisa > 0 ? 'maks. $sisa' : 'habis',
              suffixText: it.satuan,
              errorText: lebih ? 'maks. $sisa' : null,
            ),
          ),
        ),
      ]),
    );
  }
}

/// Nominal faktur, retur sebelumnya, retur yang sedang diisi, dan sisanya.
class _Ringkasan extends StatelessWidget {
  const _Ringkasan({required this.t, required this.nilaiIni, required this.penjualan});

  final Transaksi t;
  final double nilaiIni;
  final bool penjualan;

  @override
  Widget build(BuildContext context) {
    final sesudah = t.total - nilaiIni;
    Widget kotak(String label, String nilai, {Color? warna}) => Container(
          width: 170,
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.bg,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: const TextStyle(color: AppColors.muted, fontSize: 12)),
            const SizedBox(height: 2),
            Text(nilai, style: TextStyle(fontWeight: FontWeight.w700, color: warna)),
          ]),
        );
    return Wrap(spacing: 8, runSpacing: 8, children: [
      kotak('Total faktur', rupiah(t.totalFaktur)),
      if (t.nilaiRetur > 0) kotak('Sudah diretur sebelumnya', '-${rupiah(t.nilaiRetur)}', warna: AppColors.orange),
      kotak('Retur ini', nilaiIni > 0 ? '-${rupiah(nilaiIni)}' : rupiah(0), warna: AppColors.red),
      kotak(penjualan ? 'Nilai penjualan setelah retur' : 'Nilai pembelian setelah retur', rupiah(sesudah),
          warna: AppColors.green),
    ]);
  }
}

class DetailReturDialog extends StatelessWidget {
  const DetailReturDialog({super.key, required this.r});

  final Retur r;

  @override
  Widget build(BuildContext context) {
    final t = AppScope.read(context).cariTransaksi(r.kodeTransaksi, penjualan: r.penjualan);
    Widget info(String k, String v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 120, child: Text(k, style: const TextStyle(color: AppColors.muted))),
            Expanded(child: Text(v)),
          ]),
        );
    return AlertDialog(
      title: Text('Detail ${r.kode}'),
      content: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            info('Jenis', r.penjualan ? 'Retur Penjualan' : 'Retur Pembelian'),
            info('Tanggal', tglBulan(r.tanggal)),
            info('Faktur', r.kodeTransaksi),
            if (t != null) info(r.penjualan ? 'Pelanggan' : 'Supplier', t.pihak),
            info('Stok', _keteranganStok(r)),
            if (r.catatan.isNotEmpty) info('Alasan', r.catatan),
            const SizedBox(height: 12),
            SimpleTable(
              columns: [
                kol('Kode'),
                kol('Nama Barang'),
                kol('Qty', angka: true),
                kol('Nilai/Satuan', angka: true),
                kol('Subtotal', angka: true),
              ],
              rows: [
                for (final i in r.items)
                  DataRow(cells: [
                    sel(i.kodeBarang),
                    sel(i.namaBarang),
                    sel('${i.qty} ${i.satuan}'),
                    sel(rupiah(i.harga)),
                    sel(rupiah(i.nilai)),
                  ]),
              ],
            ),
            const Divider(),
            Row(children: [
              const Spacer(),
              const Text('Nilai retur  ', style: TextStyle(fontWeight: FontWeight.w600)),
              Text(rupiah(r.nilai), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
            ]),
          ]),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
    );
  }
}
