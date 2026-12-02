import 'package:flutter/material.dart';

import '../auth/auth_service.dart';
import '../data/app_state.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../faktur/faktur_page.dart' show cetakFaktur;
import '../widgets/common.dart';
import 'transaksi_page.dart' show DetailTransaksiDialog, TransaksiFormDialog;

/// Daftar Pesanan Salesman: pesanan yang diambil sales di lapangan dan
/// diteruskan ke admin. Admin memproses pesanan menjadi penjualan (stok
/// berkurang) atau membatalkannya.
class PesananSalesPage extends StatefulWidget {
  const PesananSalesPage({super.key});

  @override
  State<PesananSalesPage> createState() => _PesananSalesPageState();
}

class _PesananSalesPageState extends State<PesananSalesPage> {
  static const semuaSales = 'Semua Sales';

  String cari = '';
  String status = 'Semua';
  String sales = semuaSales;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final user = AuthScope.of(context).user;
    // Sales hanya melihat pesanannya sendiri dan tidak memproses pesanan.
    final lihatSemua = user?.role != 'Sales';
    final sumber = lihatSemua ? s.pesananSales : s.pesananSales.where((p) => p.sales == user?.nama).toList();
    final daftarSales = {for (final p in sumber) p.sales}.toList()..sort();
    if (sales != semuaSales && !daftarSales.contains(sales)) sales = semuaSales;
    final q = cari.toLowerCase();
    final data = sumber
        .where((p) =>
            (status == 'Semua' || p.status == status) &&
            (sales == semuaSales || p.sales == sales) &&
            (q.isEmpty ||
                p.kode.toLowerCase().contains(q) ||
                p.outlet.toLowerCase().contains(q) ||
                p.sales.toLowerCase().contains(q)))
        .toList()
      ..sort((a, b) {
        // Pesanan baru di atas (perlu diproses), lalu terbaru dulu.
        if (a.baru != b.baru) return a.baru ? -1 : 1;
        return b.tanggal.compareTo(a.tanggal);
      });

    final now = DateTime.now();
    final baru = sumber.where((p) => p.baru).toList();
    final diprosesBulanIni = sumber
        .where((p) => p.status == 'Diproses' && p.tanggal.year == now.year && p.tanggal.month == now.month)
        .length;
    final dibatalkan = sumber.where((p) => p.status == 'Dibatalkan').length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Pesanan Sales',
          subtitle: lihatSemua
              ? 'Proses pesanan dari sales menjadi penjualan'
              : 'Ambil pesanan outlet; admin akan memprosesnya menjadi penjualan',
          actions: [
            FilledButton.icon(
              onPressed: () => bukaPesananBaru(context),
              icon: const Icon(Icons.add),
              label: const Text('Pesanan Baru'),
            ),
            UnduhExcelButton(
              onPressed: () => unduhExcel(
                context,
                namaFile: 'Pesanan Sales ${tgl(now)}',
                judul: 'Pesanan Sales',
                subjudul: 'Dicetak ${tglBulan(now)}'
                    '${status == 'Semua' ? '' : ' · Status $status'}'
                    '${sales == semuaSales ? '' : ' · Sales $sales'}',
                header: ['Tanggal', 'Kode', 'Sales', 'Outlet', 'Daerah', 'Jumlah Item', 'Total', 'Status', 'No. Penjualan'],
                rows: [
                  for (final p in data)
                    [
                      tgl(p.tanggal),
                      p.kode,
                      p.sales,
                      p.outlet,
                      p.daerah,
                      p.items.length,
                      p.total,
                      p.status,
                      p.kodePenjualan ?? '-',
                    ],
                ],
                format: const {5: FormatKolom.angka, 6: FormatKolom.rupiah},
              ),
            ),
          ],
        ),
        if (s.errorSales != null)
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
              Expanded(child: Text(s.errorSales!, style: const TextStyle(color: AppColors.red))),
              TextButton(onPressed: s.muatSalesDariSupabase, child: const Text('Coba lagi')),
            ]),
          ),
        ResponsiveGrid(children: [
          StatTile(
            label: lihatSemua ? 'Menunggu Diproses' : 'Menunggu Admin',
            value: '${baru.length} pesanan',
            note: baru.isEmpty ? 'Semua sudah diproses' : rupiah(baru.fold<double>(0, (a, p) => a + p.total)),
            icon: Icons.pending_actions_outlined,
            color: baru.isEmpty ? AppColors.green : AppColors.blue,
          ),
          StatTile(
            label: 'Diproses Bulan Ini',
            value: '$diprosesBulanIni pesanan',
            icon: Icons.task_alt_outlined,
          ),
          StatTile(
            label: 'Dibatalkan',
            value: '$dibatalkan pesanan',
            icon: Icons.cancel_outlined,
            color: AppColors.red,
          ),
        ]),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Daftar Pesanan',
          icon: Icons.assignment_outlined,
          iconColor: AppColors.blue,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(spacing: 12, runSpacing: 12, children: [
                SearchBox(
                  hint: 'Cari kode / sales / outlet',
                  onChanged: (v) => setState(() => cari = v),
                ),
                FilterDropdown(
                  width: 170,
                  value: status,
                  items: const ['Semua', ...PesananSales.statusList],
                  onChanged: (v) => setState(() => status = v),
                ),
                if (lihatSemua)
                  FilterDropdown(
                    width: 190,
                    value: sales,
                    items: [semuaSales, ...daftarSales],
                    onChanged: (v) => setState(() => sales = v),
                  ),
              ]),
              const SizedBox(height: 12),
              SimpleTable.builder(
                perPage: 15,
                emptyText: sumber.isEmpty
                    ? 'Belum ada pesanan. Tekan Pesanan Baru untuk mengambil pesanan outlet.'
                    : 'Tidak ada pesanan yang cocok',
                columns: [
                  kol('No'),
                  kol('Kode'),
                  kol('Tanggal'),
                  kol('Sales'),
                  kol('Outlet'),
                  kol('Item', angka: true),
                  kol('Total', angka: true),
                  kol('Status'),
                  kol('No. Penjualan'),
                  kol('Aksi'),
                ],
                jumlah: data.length,
                baris: (i) {
                  final p = data[i];
                  return DataRow(cells: [
                    sel('${i + 1}'),
                    sel(p.kode),
                    sel(tgl(p.tanggal)),
                    sel(p.sales),
                    selPanjang(p.outlet, lebar: 220),
                    sel('${p.items.length}'),
                    sel(rupiah(p.total)),
                    DataCell(StatusBadge(p.status)),
                    // Tekan nomor penjualan (PJ...) untuk langsung membuka fakturnya.
                    p.kodePenjualan == null ? sel('-') : DataCell(LinkPenjualan(kode: p.kodePenjualan!)),
                    DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                      AksiButton(
                        icon: Icons.visibility_outlined,
                        tooltip: 'Detail Pesanan',
                        onPressed: () => bukaDetailPesanan(context, p),
                      ),
                      if (p.baru && lihatSemua) ...[
                        AksiButton(
                          icon: Icons.check_circle_outline,
                          tooltip: 'Proses jadi Penjualan',
                          color: AppColors.green,
                          onPressed: () => prosesPesananDialog(context, p),
                        ),
                        AksiButton(
                          icon: Icons.cancel_outlined,
                          tooltip: 'Batalkan Pesanan',
                          color: AppColors.red,
                          onPressed: () => batalkanPesananDialog(context, p),
                        ),
                      ],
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
}

/// Form pesanan baru. Kalau sales sedang berkunjung, outlet dan nomor kunjungannya
/// terisi otomatis sehingga pesanan tercatat atas kunjungan itu.
Future<void> bukaPesananBaru(BuildContext context) async {
  final s = AppScope.read(context);
  final user = AuthScope.read(context).user;
  final aktif = user == null ? null : s.kunjunganAktif(user.nama);
  final p = await showDialog<PesananSales>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        TransaksiFormDialog(penjualan: true, pesanan: true, outletAwal: aktif?.outlet, kodeKunjungan: aktif?.kode),
  );
  if (p == null || !context.mounted) return;
  toast(context, 'Pesanan ${p.kode} tersimpan (${rupiah(p.total)}) dan diteruskan ke admin.');
}

/// Membuka detail pesanan; tombol Proses / Batalkan di dalamnya dijalankan di sini
/// supaya konteksnya tetap hidup setelah dialog detail tertutup.
Future<void> bukaDetailPesanan(BuildContext context, PesananSales p) async {
  final aksi = await showDialog<String>(context: context, builder: (_) => DetailPesananDialog(p: p));
  if (!context.mounted) return;
  if (aksi == 'proses') await prosesPesananDialog(context, p);
  if (aksi == 'batal' && context.mounted) await batalkanPesananDialog(context, p);
}

Future<void> prosesPesananDialog(BuildContext context, PesananSales p) async {
  final s = AppScope.read(context);
  final oleh = AuthScope.read(context).user?.nama ?? '-';
  final hasil = await showDialog<({String status, DateTime? jatuhTempo, bool cetak})>(
      context: context, builder: (_) => _ProsesPesananDialog(p: p));
  if (hasil == null || !context.mounted) return;
  final err = await s.prosesPesanan(p, statusBayar: hasil.status, oleh: oleh, jatuhTempo: hasil.jatuhTempo);
  if (!context.mounted) return;
  final kode = p.kodePenjualan;
  toast(
    context,
    err ?? 'Pesanan ${p.kode} dikirim sebagai penjualan $kode',
    error: err != null,
    aksi: err != null || kode == null
        ? null
        : SnackBarAction(label: 'Lihat $kode', textColor: Colors.white, onPressed: () => bukaPenjualan(context, kode)),
  );
  // "Proses & Cetak": faktur penjualan langsung dicetak ke printer.
  if (err != null || kode == null || !hasil.cetak) return;
  final t = s.penjualan.where((t) => t.kode == kode).firstOrNull;
  if (t == null) return;
  try {
    await cetakFaktur(context, t, penjualan: true);
  } catch (e) {
    if (context.mounted) toast(context, 'Faktur belum bisa dicetak: $e', error: true);
  }
}

/// Membuka detail penjualan (faktur) dengan nomor [kode], mis. dari pesanan sales.
void bukaPenjualan(BuildContext context, String kode) {
  final t = AppScope.read(context).penjualan.where((t) => t.kode == kode).firstOrNull;
  if (t == null) {
    toast(context, 'Penjualan $kode belum termuat. Coba buka menu Penjualan.', error: true);
    return;
  }
  showDialog(context: context, builder: (_) => DetailTransaksiDialog(t: t, penjualan: true));
}

/// Nomor penjualan yang bisa ditekan untuk membuka fakturnya.
class LinkPenjualan extends StatelessWidget {
  const LinkPenjualan({super.key, required this.kode});

  final String kode;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => bukaPenjualan(context, kode),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          Text(
            kode,
            style: const TextStyle(
              color: AppColors.brand,
              fontWeight: FontWeight.w600,
              decoration: TextDecoration.underline,
              decorationColor: AppColors.brand,
            ),
          ),
          const SizedBox(width: 4),
          const Icon(Icons.open_in_new_rounded, size: 15, color: AppColors.brand),
        ]),
      ),
    );
  }
}

Future<void> batalkanPesananDialog(BuildContext context, PesananSales p) async {
  final s = AppScope.read(context);
  final oleh = AuthScope.read(context).user?.nama ?? '-';
  final ya = await konfirmasi(
    context,
    'Batalkan pesanan ${p.kode} dari ${p.sales} untuk ${p.outlet}? Stok barang tidak berubah.',
    tombol: 'Batalkan Pesanan',
  );
  if (!ya || !context.mounted) return;
  final err = await s.batalkanPesanan(p, oleh: oleh);
  if (!context.mounted) return;
  toast(context, err ?? 'Pesanan ${p.kode} dibatalkan', error: err != null);
}

/// Kekurangan stok untuk memenuhi pesanan (dalam satuan dasar), per barang.
List<({String nama, int butuh, int stok, String satuan})> _kekuranganStok(AppState s, PesananSales p) {
  final butuh = <String, int>{};
  for (final i in p.items) {
    butuh[i.kodeBarang] = (butuh[i.kodeBarang] ?? 0) + i.qtyDasar;
  }
  final hasil = <({String nama, int butuh, int stok, String satuan})>[];
  for (final e in butuh.entries) {
    final b = s.cariBarang(e.key);
    if (b == null) {
      hasil.add((nama: '${e.key} (tidak ada di data barang)', butuh: e.value, stok: 0, satuan: ''));
    } else if (b.stok < e.value) {
      hasil.add((nama: b.nama, butuh: e.value, stok: b.stok, satuan: b.satuan));
    }
  }
  return hasil;
}

class _ProsesPesananDialog extends StatefulWidget {
  const _ProsesPesananDialog({required this.p});

  final PesananSales p;

  @override
  State<_ProsesPesananDialog> createState() => _ProsesPesananDialogState();
}

class _ProsesPesananDialogState extends State<_ProsesPesananDialog> {
  // Pilihan awal mengikuti pembayaran yang dipilih sales (bisa diubah Admin).
  late String statusBayar = widget.p.termin > 0 ? 'Piutang' : 'Lunas';
  late DateTime jatuhTempo =
      DateUtils.dateOnly(DateTime.now()).add(Duration(days: widget.p.termin > 0 ? widget.p.termin : 30));

  void _selesai({required bool cetak}) => Navigator.pop(
      context, (status: statusBayar, jatuhTempo: statusBayar == 'Lunas' ? null : jatuhTempo, cetak: cetak));

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final kurang = _kekuranganStok(AppScope.read(context), p);
    return AlertDialog(
      icon: const Icon(Icons.task_alt_outlined, color: AppColors.green, size: 32),
      title: Text('Proses ${p.kode}'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Pesanan ${p.sales} untuk ${p.outlet} (${p.items.length} barang, ${rupiah(p.total)}) '
                'akan dikirim sebagai transaksi penjualan (nomor pesanan ikut dicatat) dan stok barang berkurang.',
              ),
              const SizedBox(height: 12),
              // Daftar barang yang dipesan, supaya bisa dicek sebelum diproses / dicetak.
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.border),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(children: [
                  for (final (n, i) in p.items.indexed)
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        border: n == 0 ? null : const Border(top: BorderSide(color: AppColors.border)),
                      ),
                      child: Row(children: [
                        Expanded(child: Text(i.namaBarang, style: const TextStyle(fontWeight: FontWeight.w500))),
                        const SizedBox(width: 10),
                        Text('${i.qty} ${i.satuan}', style: const TextStyle(color: AppColors.muted)),
                        const SizedBox(width: 14),
                        SizedBox(width: 110, child: Text(rupiah(i.subtotal), textAlign: TextAlign.right)),
                      ]),
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.border))),
                    child: Row(children: [
                      const Expanded(child: Text('Total', style: TextStyle(fontWeight: FontWeight.w700))),
                      Text(rupiah(p.total), style: const TextStyle(fontWeight: FontWeight.w700)),
                    ]),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              // Pembayaran mengikuti pilihan sales di aplikasi; Admin cukup
              // memastikan lalu menekan Proses.
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: statusBayar == 'Lunas' ? const Color(0xFFECFDF3) : const Color(0xFFFFF7ED),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(children: [
                  Icon(
                    statusBayar == 'Lunas' ? Icons.payments_outlined : Icons.schedule,
                    color: statusBayar == 'Lunas' ? AppColors.green : AppColors.orange,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      statusBayar == 'Lunas'
                          ? 'Pembayaran dari sales: Kontan → penjualan Lunas'
                          : 'Pembayaran dari sales: ${teksTermin(p.termin)} → Piutang, '
                              'jatuh tempo ${tgl(jatuhTempo)} (masuk menu Penagihan)',
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ]),
              ),
              if (kurang.isNotEmpty) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF7ED),
                    border: Border.all(color: const Color(0xFFFED7AA)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    const Row(children: [
                      Icon(Icons.warning_amber_rounded, size: 18, color: Color(0xFFB45309)),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text('Stok tidak cukup. Tambah stok dulu lewat menu Pembelian.',
                            style: TextStyle(color: Color(0xFF9A3412), fontWeight: FontWeight.w600)),
                      ),
                    ]),
                    const SizedBox(height: 6),
                    for (final k in kurang)
                      Text('• ${k.nama}: butuh ${angka(k.butuh)}, stok ${angka(k.stok)} ${k.satuan}',
                          style: const TextStyle(color: Color(0xFF9A3412), fontSize: 13)),
                  ]),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        OutlinedButton.icon(
          onPressed: kurang.isEmpty ? () => _selesai(cetak: false) : null,
          icon: const Icon(Icons.local_shipping_outlined, size: 18),
          label: const Text('Proses saja'),
        ),
        FilledButton.icon(
          onPressed: kurang.isEmpty ? () => _selesai(cetak: true) : null,
          icon: const Icon(Icons.print_outlined, size: 18),
          label: const Text('Proses & Cetak Faktur'),
        ),
      ],
    );
  }
}

/// Detail Pesanan Salesman: data pesanan, daftar barang beserta ketersediaan
/// stok, dan tombol untuk memproses atau membatalkan pesanan.
class DetailPesananDialog extends StatelessWidget {
  const DetailPesananDialog({super.key, required this.p});

  final PesananSales p;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.read(context);
    final bolehProses = p.baru && AuthScope.read(context).user?.role != 'Sales';
    Widget info(String label, Widget nilai) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 110, child: Text(label, style: const TextStyle(color: AppColors.muted))),
            Expanded(child: Align(alignment: Alignment.centerLeft, child: nilai)),
          ]),
        );
    Widget ringkas(String label, String nilai) => Padding(
          padding: const EdgeInsets.only(bottom: 2),
          child: Row(children: [
            const Spacer(),
            Text('$label  ', style: const TextStyle(color: AppColors.muted)),
            Text(nilai),
          ]),
        );
    final adaDiskonBarang = p.items.any((i) => i.diskon > 0);
    final diskonBarang = p.items.fold<double>(0, (a, i) => a + i.nilaiDiskon);

    return AlertDialog(
      title: Row(children: [
        Flexible(child: Text('Pesanan ${p.kode}')),
        const SizedBox(width: 10),
        StatusBadge(p.status),
      ]),
      content: SizedBox(
        width: 680,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              info('Tanggal', Text('${tglBulan(p.tanggal)}, ${jam(p.tanggal)}')),
              info('Sales', Text(p.sales, style: const TextStyle(fontWeight: FontWeight.w600))),
              info('Outlet', Text(p.daerah.isEmpty ? p.outlet : '${p.outlet} · ${p.daerah}')),
              info('Pembayaran', Text(teksTermin(p.termin))),
              if (p.kodeKunjungan != null) info('Kunjungan', Text(p.kodeKunjungan!)),
              if (p.kodePenjualan != null) info('Penjualan', LinkPenjualan(kode: p.kodePenjualan!)),
              if (p.diprosesOleh != null && !p.baru) info('Diproses oleh', Text(p.diprosesOleh!)),
              if (p.catatan.isNotEmpty) info('Catatan', Text(p.catatan)),
              const SizedBox(height: 12),
              SimpleTable(
                columns: [
                  kol('Kode'),
                  kol('Nama Barang'),
                  kol('Qty', angka: true),
                  kol('Harga Satuan', angka: true),
                  if (adaDiskonBarang) kol('Disc', angka: true),
                  kol('Subtotal', angka: true),
                  if (p.baru) kol('Stok'),
                ],
                rows: [
                  for (final i in p.items)
                    DataRow(cells: [
                      sel(i.kodeBarang),
                      selPanjang(i.namaBarang, lebar: 220),
                      sel(i.isi > 1
                          ? '${i.qty} ${i.satuan} (${angka(i.qtyDasar)} ${i.satuanDasar})'
                          : '${i.qty} ${i.satuan}'),
                      sel(rupiah(i.hargaDasar)),
                      if (adaDiskonBarang) sel(i.diskon > 0 ? persen(i.diskon) : '-'),
                      sel(rupiah(i.subtotal)),
                      if (p.baru) _selStok(s, i),
                    ]),
                ],
              ),
              const Divider(),
              if (diskonBarang > 0 || p.diskon > 0) ...[
                ringkas('Subtotal', rupiah(p.subtotal + diskonBarang)),
                if (diskonBarang > 0) ringkas('Diskon barang', '−${rupiah(diskonBarang)}'),
                if (p.diskon > 0) ringkas('Diskon pesanan', '−${rupiah(p.diskon)}'),
              ],
              Row(children: [
                const Spacer(),
                const Text('Total  ', style: TextStyle(fontWeight: FontWeight.w600)),
                Text(rupiah(p.total), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
              ]),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup')),
        if (bolehProses) ...[
          TextButton(
            style: TextButton.styleFrom(foregroundColor: AppColors.red),
            onPressed: () => Navigator.pop(context, 'batal'),
            child: const Text('Batalkan Pesanan'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, 'proses'),
            icon: const Icon(Icons.check, size: 18),
            label: const Text('Proses'),
          ),
        ],
      ],
    );
  }

  /// "Cukup" / "Kurang (stok 8)" untuk barang pesanan yang belum diproses.
  static DataCell _selStok(AppState s, ItemTransaksi i) {
    final b = s.cariBarang(i.kodeBarang);
    if (b == null) return sel('Tidak ada', color: AppColors.red);
    return b.stok >= i.qtyDasar
        ? sel('Cukup (${angka(b.stok)})', color: AppColors.green)
        : sel('Kurang (${angka(b.stok)})', color: AppColors.red, bold: true);
  }
}
