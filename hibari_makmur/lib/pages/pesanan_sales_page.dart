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
        // Pesanan baru / pending di atas (perlu diproses), lalu terbaru dulu.
        if (a.menunggu != b.menunggu) return a.menunggu ? -1 : 1;
        return b.tanggal.compareTo(a.tanggal);
      });

    final now = DateTime.now();
    final baru = sumber.where((p) => p.baru).toList();
    final diprosesBulanIni = sumber
        .where((p) => p.status == 'Diproses' && p.tanggal.year == now.year && p.tanggal.month == now.month)
        .length;
    final dibatalkan = sumber.where((p) => p.status == 'Dibatalkan').length;
    // Pesanan yang ditunda Admin, terlama dulu supaya tidak terlupa.
    final pending = sumber.where((p) => p.pending).toList()..sort((a, b) => a.tanggal.compareTo(b.tanggal));
    final tokoPending = {for (final p in pending) p.outlet};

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
            label: 'Pending',
            value: '${pending.length} pesanan',
            note: pending.isEmpty ? 'Tidak ada yang ditunda' : '${tokoPending.length} toko menunggu',
            icon: Icons.hourglass_top_rounded,
            color: AppColors.orange,
          ),
          StatTile(
            label: 'Dibatalkan',
            value: '$dibatalkan pesanan',
            icon: Icons.cancel_outlined,
            color: AppColors.red,
          ),
        ]),
        const SizedBox(height: 16),
        if (pending.isNotEmpty) ...[
          DaftarPending(pending: pending, bolehProses: lihatSemua),
          const SizedBox(height: 16),
        ],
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
                      if (p.menunggu && lihatSemua) ...[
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
  if (aksi == 'pending' && context.mounted) await pendingPesananDialog(context, p);
  if (aksi == 'batal' && context.mounted) await batalkanPesananDialog(context, p);
}

Future<void> prosesPesananDialog(BuildContext context, PesananSales p) async {
  final s = AppScope.read(context);
  final oleh = AuthScope.read(context).user?.nama ?? '-';
  final hasil = await showDialog<
          ({String status, DateTime? jatuhTempo, bool cetak, bool pending, List<int> pendingPosisi, String alasan})>(
      context: context, builder: (_) => _ProsesPesananDialog(p: p));
  if (hasil == null || !context.mounted) return;
  if (hasil.pending) {
    await pendingPesananDialog(context, p);
    return;
  }
  final err = await denganLoading(
      context,
      'Memproses pesanan ${p.kode}...',
      () => s.prosesPesanan(p,
          statusBayar: hasil.status,
          oleh: oleh,
          jatuhTempo: hasil.jatuhTempo,
          pendingPosisi: hasil.pendingPosisi,
          alasanPending: hasil.alasan));
  if (!context.mounted) return;
  final kode = p.kodePenjualan;
  final kodePending = s.pesananPendingTerakhir;
  toast(
    context,
    err ??
        'Pesanan ${p.kode} dikirim sebagai penjualan $kode'
            '${kodePending == null ? '' : '; ${hasil.pendingPosisi.length} barang dipending ke $kodePending'}',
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

/// Menunda pesanan (Pending) dengan alasan, mis. stok kosong. Alasan awal
/// diisi otomatis dari barang yang stoknya kurang.
Future<void> pendingPesananDialog(BuildContext context, PesananSales p) async {
  final s = AppScope.read(context);
  final oleh = AuthScope.read(context).user?.nama ?? '-';
  final kurang = _kekuranganStok(s, p);
  final awal = p.alasanPending.isNotEmpty
      ? p.alasanPending
      : kurang.isEmpty
          ? ''
          : 'Stok kurang: ${kurang.map((k) => k.nama).join(', ')}';
  final alasan = await showDialog<String>(
    context: context,
    builder: (_) => _AlasanPendingDialog(p: p, awal: awal),
  );
  if (alasan == null || !context.mounted) return;
  final err = await s.pendingPesanan(p, alasan: alasan, oleh: oleh);
  if (!context.mounted) return;
  toast(context, err ?? 'Pesanan ${p.kode} (${p.outlet}) ditunda / pending', error: err != null);
}

class _AlasanPendingDialog extends StatefulWidget {
  const _AlasanPendingDialog({required this.p, required this.awal});

  final PesananSales p;
  final String awal;

  @override
  State<_AlasanPendingDialog> createState() => _AlasanPendingDialogState();
}

class _AlasanPendingDialogState extends State<_AlasanPendingDialog> {
  late final alasan = TextEditingController(text: widget.awal);

  @override
  void dispose() {
    alasan.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    return AlertDialog(
      icon: const Icon(Icons.hourglass_top_rounded, color: AppColors.orange, size: 32),
      title: Text('Pending ${p.kode}'),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Pesanan ${p.outlet} (${rupiah(p.total)}) ditunda dulu. Stok belum berkurang; '
              'pesanan bisa diproses atau dibatalkan nanti dari daftar Pesanan Pending.'),
          const SizedBox(height: 12),
          TextField(
            controller: alasan,
            autofocus: true,
            maxLength: 200,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Alasan pending',
              hintText: 'mis. Stok kosong, menunggu barang datang',
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: AppColors.orange),
          onPressed: () => Navigator.pop(context, alasan.text.trim()),
          icon: const Icon(Icons.hourglass_top_rounded, size: 18),
          label: const Text('Simpan Pending'),
        ),
      ],
    );
  }
}

/// Menu Transaksi > Pesanan Pending: semua pesanan sales yang ditunda,
/// per toko, supaya Admin tahu barang apa yang masih harus dikirim.
class PesananPendingPage extends StatefulWidget {
  const PesananPendingPage({super.key});

  @override
  State<PesananPendingPage> createState() => _PesananPendingPageState();
}

class _PesananPendingPageState extends State<PesananPendingPage> {
  String cari = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final user = AuthScope.of(context).user;
    final lihatSemua = user?.role != 'Sales';
    final q = cari.toLowerCase();
    final semua = s.pesananSales.where((p) => p.pending && (lihatSemua || p.sales == user?.nama)).toList()
      ..sort((a, b) => a.tanggal.compareTo(b.tanggal));
    final data = semua
        .where((p) =>
            q.isEmpty ||
            p.kode.toLowerCase().contains(q) ||
            p.outlet.toLowerCase().contains(q) ||
            p.sales.toLowerCase().contains(q) ||
            p.items.any((i) => i.namaBarang.toLowerCase().contains(q)))
        .toList();
    final toko = {for (final p in semua) p.outlet};
    final jumlahBarang = semua.fold<int>(0, (a, p) => a + p.items.length);
    final now = DateTime.now();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Pesanan Pending',
          subtitle: 'Pesanan sales yang ditunda (mis. stok kosong) dan toko yang masih menunggu',
          actions: [
            UnduhExcelButton(
              onPressed: () => unduhExcel(
                context,
                namaFile: 'Pesanan Pending ${tgl(now)}',
                judul: 'Pesanan Pending',
                subjudul: 'Dicetak ${tglBulan(now)}',
                header: ['Tanggal', 'Kode', 'Asal Pesanan', 'Toko / Outlet', 'Daerah', 'Sales', 'Barang', 'Total', 'Alasan'],
                rows: [
                  for (final p in data)
                    [
                      tgl(p.tanggal),
                      p.kode,
                      p.kodePesananAsal ?? '-',
                      p.outlet,
                      p.daerah,
                      p.sales,
                      p.items.map((x) => '${x.namaBarang} (${x.qty} ${x.satuan})').join(', '),
                      p.total,
                      p.alasanPending,
                    ],
                ],
                format: const {7: FormatKolom.rupiah},
              ),
            ),
          ],
        ),
        ResponsiveGrid(children: [
          StatTile(
            label: 'Pesanan Pending',
            value: '${semua.length} pesanan',
            note: rupiah(semua.fold<double>(0, (a, p) => a + p.total)),
            icon: Icons.hourglass_top_rounded,
            color: AppColors.orange,
          ),
          StatTile(
            label: 'Toko Menunggu',
            value: '${toko.length} toko',
            icon: Icons.storefront_outlined,
            color: AppColors.blue,
          ),
          StatTile(
            label: 'Barang Dipending',
            value: '$jumlahBarang barang',
            icon: Icons.inventory_2_outlined,
          ),
        ]),
        const SizedBox(height: 16),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SizedBox(
            width: 360,
            child: TextField(
              onChanged: (v) => setState(() => cari = v),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Cari kode / toko / sales / barang',
                isDense: true,
              ),
            ),
          ),
        ),
        if (data.isEmpty)
          SectionCard(
            title: 'Pesanan Pending (0)',
            icon: Icons.hourglass_top_rounded,
            iconColor: AppColors.orange,
            child: const Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text('Tidak ada pesanan yang dipending', style: TextStyle(color: AppColors.muted)),
              ),
            ),
          )
        else
          DaftarPending(pending: data, bolehProses: lihatSemua),
      ],
    );
  }
}

/// Daftar khusus pesanan yang ditunda: toko mana, barang apa, dan alasannya.
class DaftarPending extends StatelessWidget {
  const DaftarPending({super.key, required this.pending, required this.bolehProses});

  final List<PesananSales> pending;
  final bool bolehProses;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    return SectionCard(
      title: 'Pesanan Pending (${pending.length})',
      icon: Icons.hourglass_top_rounded,
      iconColor: AppColors.orange,
      child: SimpleTable(
        columns: [
          kol('No'),
          kol('Kode'),
          kol('Tanggal'),
          kol('Toko / Outlet'),
          kol('Sales'),
          kol('Barang'),
          kol('Total', angka: true),
          kol('Alasan'),
          kol('Lama'),
          kol('Aksi'),
        ],
        rows: [
          for (final (i, p) in pending.indexed)
            DataRow(cells: [
              sel('${i + 1}'),
              sel(p.kodePesananAsal == null ? p.kode : '${p.kode} (dari ${p.kodePesananAsal})'),
              sel(tgl(p.tanggal)),
              selPanjang(p.daerah.isEmpty ? p.outlet : '${p.outlet} · ${p.daerah}', lebar: 200),
              sel(p.sales),
              selPanjang(p.items.map((x) => '${x.namaBarang} (${x.qty} ${x.satuan})').join(', '), lebar: 260),
              sel(rupiah(p.total)),
              selPanjang(p.alasanPending.isEmpty ? '-' : p.alasanPending, lebar: 200),
              sel('${DateUtils.dateOnly(now).difference(DateUtils.dateOnly(p.tanggal)).inDays} hari'),
              DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                AksiButton(
                  icon: Icons.visibility_outlined,
                  tooltip: 'Detail Pesanan',
                  onPressed: () => bukaDetailPesanan(context, p),
                ),
                if (bolehProses) ...[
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
            ]),
        ],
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
List<({String nama, int butuh, int stok, String satuan})> _kekuranganStok(AppState s, PesananSales p,
    [Iterable<ItemTransaksi>? items]) {
  final butuh = <String, int>{};
  for (final i in items ?? p.items) {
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

  /// Urutan barang yang dicentang untuk dipending (tidak ikut dijual sekarang).
  final dipending = <int>{};
  final alasan = TextEditingController();
  bool _alasanDiubah = false;

  @override
  void initState() {
    super.initState();
    // Barang yang stoknya kurang langsung dicentang Pending, asal masih ada
    // barang lain yang bisa diproses.
    final s = AppScope.read(context);
    final p = widget.p;
    final kurang = [
      for (final (n, i) in p.items.indexed)
        if (_kekuranganStok(s, p, [i]).isNotEmpty) n,
    ];
    if (kurang.isNotEmpty && kurang.length < p.items.length) dipending.addAll(kurang);
    _isiAlasan();
  }

  @override
  void dispose() {
    alasan.dispose();
    super.dispose();
  }

  /// Alasan awal: barang terpilih yang stoknya kurang (selama belum diketik sendiri).
  void _isiAlasan() {
    if (_alasanDiubah) return;
    final s = AppScope.read(context);
    final kurang = _kekuranganStok(s, widget.p, [for (final n in dipending) widget.p.items[n]]);
    alasan.text = kurang.isEmpty ? '' : 'Stok kurang: ${kurang.map((k) => k.nama).join(', ')}';
  }

  void _centang(int n, bool ya) => setState(() {
        ya ? dipending.add(n) : dipending.remove(n);
        _isiAlasan();
      });

  void _selesai({required bool cetak, bool pending = false}) => Navigator.pop(context, (
        status: statusBayar,
        jatuhTempo: statusBayar == 'Lunas' ? null : jatuhTempo,
        cetak: cetak,
        pending: pending,
        pendingPosisi: pending ? const <int>[] : (dipending.toList()..sort()),
        alasan: alasan.text.trim(),
      ));

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final diproses = [for (final (n, i) in p.items.indexed) if (!dipending.contains(n)) i];
    final kurang = _kekuranganStok(AppScope.read(context), p, diproses);
    final sebagian = dipending.isNotEmpty && diproses.isNotEmpty;
    final bisaProses = kurang.isEmpty && diproses.isNotEmpty;
    final totalPending = [for (final n in dipending) p.items[n]].fold<double>(0, (a, i) => a + i.subtotal);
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
              const Text('Centang barang yang mau dipending (dikirim nanti); sisanya diproses sekarang.',
                  style: TextStyle(color: AppColors.muted, fontSize: 13)),
              const SizedBox(height: 6),
              // Daftar barang yang dipesan, supaya bisa dicek sebelum diproses / dicetak.
              Container(
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.border),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Column(children: [
                  for (final (n, i) in p.items.indexed)
                    Container(
                      padding: const EdgeInsets.only(left: 4, right: 12, top: 2, bottom: 2),
                      decoration: BoxDecoration(
                        color: dipending.contains(n) ? const Color(0xFFFFF7ED) : null,
                        border: n == 0 ? null : const Border(top: BorderSide(color: AppColors.border)),
                      ),
                      child: Row(children: [
                        Tooltip(
                          message: 'Pending barang ini',
                          child: Checkbox(
                            value: dipending.contains(n),
                            activeColor: AppColors.orange,
                            onChanged: (v) => _centang(n, v ?? false),
                          ),
                        ),
                        Expanded(
                          child: Text.rich(TextSpan(children: [
                            TextSpan(text: i.namaBarang, style: const TextStyle(fontWeight: FontWeight.w500)),
                            if (dipending.contains(n))
                              const TextSpan(
                                  text: '  · Pending',
                                  style: TextStyle(color: AppColors.orange, fontWeight: FontWeight.w700, fontSize: 12)),
                          ])),
                        ),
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
              if (dipending.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF7ED),
                    border: Border.all(color: const Color(0xFFFED7AA)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text(
                      diproses.isEmpty
                          ? 'Semua barang dicentang: tekan "Pending" untuk menunda seluruh pesanan.'
                          : '${dipending.length} barang (${rupiah(totalPending)}) dipisah jadi pesanan Pending baru; '
                              '${diproses.length} barang lainnya diproses sekarang.',
                      style: const TextStyle(color: Color(0xFF9A3412), fontWeight: FontWeight.w600),
                    ),
                    if (sebagian) ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: alasan,
                        maxLength: 200,
                        onChanged: (_) => _alasanDiubah = true,
                        decoration: const InputDecoration(
                          labelText: 'Alasan pending',
                          hintText: 'mis. Stok kosong, menunggu barang datang',
                          isDense: true,
                        ),
                      ),
                    ],
                  ]),
                ),
              ],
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
                        child: Text('Stok tidak cukup. Centang barang ini untuk dipending, atau tambah stok lewat Pembelian.',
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
        // Pending: pesanan ditunda (mis. stok belum ada), bisa diproses nanti.
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.orange,
            side: const BorderSide(color: AppColors.orange),
          ),
          onPressed: () => _selesai(cetak: false, pending: true),
          icon: const Icon(Icons.hourglass_top_rounded, size: 18),
          label: Text(p.pending ? 'Ubah Pending' : (sebagian ? 'Pending Semua' : 'Pending')),
        ),
        OutlinedButton.icon(
          onPressed: bisaProses ? () => _selesai(cetak: false) : null,
          icon: const Icon(Icons.local_shipping_outlined, size: 18),
          label: Text(sebagian ? 'Proses sisanya' : 'Proses saja'),
        ),
        FilledButton.icon(
          onPressed: bisaProses ? () => _selesai(cetak: true) : null,
          icon: const Icon(Icons.print_outlined, size: 18),
          label: Text(sebagian ? 'Proses sisanya & Cetak' : 'Proses & Cetak Faktur'),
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
    final bolehProses = p.menunggu && AuthScope.read(context).user?.role != 'Sales';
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
              if (p.diprosesOleh != null && !p.baru) info(p.pending ? 'Dipending oleh' : 'Diproses oleh', Text(p.diprosesOleh!)),
              if (p.pending)
                info('Alasan pending',
                    Text(p.alasanPending.isEmpty ? '-' : p.alasanPending, style: const TextStyle(color: AppColors.orange))),
              if (p.kodePesananAsal != null) info('Sisa dari pesanan', Text(p.kodePesananAsal!)),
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
                  if (p.menunggu) kol('Stok'),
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
                      if (p.menunggu) _selStok(s, i),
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
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.orange,
              side: const BorderSide(color: AppColors.orange),
            ),
            onPressed: () => Navigator.pop(context, 'pending'),
            icon: const Icon(Icons.hourglass_top_rounded, size: 18),
            label: Text(p.pending ? 'Ubah Pending' : 'Pending'),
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
