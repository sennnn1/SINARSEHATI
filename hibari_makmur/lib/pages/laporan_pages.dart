import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import 'dashboard_page.dart' show produkTerlaris;
import 'transaksi_page.dart' show DetailTransaksiDialog;

// ============================================================ Laporan Periodik
class LaporanPeriodikPage extends StatefulWidget {
  const LaporanPeriodikPage({super.key});

  @override
  State<LaporanPeriodikPage> createState() => _LaporanPeriodikPageState();
}

class _LaporanPeriodikPageState extends State<LaporanPeriodikPage> {
  DateTimeRange rentang = rentangTahun(DateTime.now().year);

  /// Bulan yang diklik di tabel; transaksinya tampil di bawah tabel.
  DateTimeRange? bulanDipilih;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);

    // Daftar bulan yang tercakup dalam rentang, mulai dari bulan transaksi
    // pertama (web mulai dipakai) sampai bulan ini; bulan sebelum ada data
    // atau yang belum terjadi tidak ditampilkan.
    final sekarang = DateTime.now();
    final semuaTrx = [...s.penjualan, ...s.pembelian];
    final pertama = semuaTrx.isEmpty
        ? DateTime(sekarang.year, sekarang.month)
        : semuaTrx.map((t) => t.tanggal).reduce((a, b) => a.isBefore(b) ? a : b);
    final awalData = DateTime(pertama.year, pertama.month);
    final bulanIni = DateTime(sekarang.year, sekarang.month);
    final bulan = <DateTimeRange>[];
    var d = DateTime(rentang.start.year, rentang.start.month);
    if (d.isBefore(awalData)) d = awalData;
    while (!d.isAfter(rentang.end) && !d.isAfter(bulanIni)) {
      final r = rentangBulan(d.year, d.month);
      bulan.add(
        DateTimeRange(
          start: r.start.isBefore(rentang.start) ? rentang.start : r.start,
          end: r.end.isAfter(rentang.end) ? rentang.end : r.end,
        ),
      );
      d = DateTime(d.year, d.month + 1);
    }

    final baris = [
      for (final b in bulan)
        (
          label: '${namaBulan[b.start.month - 1]} ${b.start.year}',
          pendek: bulanPendek[b.start.month - 1],
          rentang: b,
          pj: s.totalDalam(s.penjualan, b),
          pb: s.totalDalam(s.pembelian, b),
          laba: s.labaKotorDalam(b),
          nPj: s.dalam(s.penjualan, b).length,
          nPb: s.dalam(s.pembelian, b).length,
        ),
    ];
    final totPj = baris.fold<double>(0, (a, b) => a + b.pj);
    final totPb = baris.fold<double>(0, (a, b) => a + b.pb);
    final totLaba = baris.fold<double>(0, (a, b) => a + b.laba);
    final totN = baris.fold<int>(0, (a, b) => a + b.nPj + b.nPb);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Laporan Periodik',
          subtitle: 'Ringkasan penjualan, pembelian, dan laba per bulan',
          actions: [
            UnduhExcelButton(
              onPressed: () => unduhExcel(
                context,
                namaFile: 'Laporan Periodik ${tgl(rentang.start)} sd ${tgl(rentang.end)}',
                judul: 'Laporan Periodik',
                subjudul: 'Periode ${tglBulan(rentang.start)} – ${tglBulan(rentang.end)}',
                header: ['Bulan', 'Penjualan', 'Pembelian', 'Laba Kotor', 'Trx Penjualan', 'Trx Pembelian'],
                rows: [
                  for (final b in baris) [b.label, b.pj, b.pb, b.laba, b.nPj, b.nPb],
                  [
                    'TOTAL',
                    totPj,
                    totPb,
                    totLaba,
                    baris.fold<int>(0, (a, b) => a + b.nPj),
                    baris.fold<int>(0, (a, b) => a + b.nPb),
                  ],
                ],
                format: const {
                  1: FormatKolom.rupiah,
                  2: FormatKolom.rupiah,
                  3: FormatKolom.rupiah,
                  4: FormatKolom.angka,
                  5: FormatKolom.angka,
                },
              ),
            ),
          ],
        ),
        RentangTanggalBar(value: rentang, onChanged: (r) => setState(() => rentang = r)),
        const SizedBox(height: 16),
        ResponsiveGrid(
          children: [
            StatTile(label: 'Total Penjualan', value: rupiah(totPj), icon: Icons.trending_up),
            StatTile(
              label: 'Total Pembelian',
              value: rupiah(totPb),
              icon: Icons.shopping_cart_outlined,
              color: AppColors.blue,
            ),
            StatTile(
              label: 'Laba Kotor',
              value: rupiah(totLaba),
              icon: Icons.savings_outlined,
              color: AppColors.orange,
              note: totPj == 0 ? null : 'Margin ${(totLaba / totPj * 100).toStringAsFixed(1)}%',
            ),
            StatTile(label: 'Jumlah Transaksi', value: '$totN', icon: Icons.receipt_long, color: AppColors.red),
          ],
        ),
        const SizedBox(height: 16),
        if (baris.length <= 24)
          SectionCard(
            title: 'Grafik per Bulan',
            trailing: const Wrap(
              spacing: 16,
              children: [
                LegendDot(color: AppColors.green, label: 'Penjualan'),
                LegendDot(color: AppColors.blue, label: 'Pembelian'),
                LegendDot(color: AppColors.orange, label: 'Laba Kotor'),
              ],
            ),
            child: GroupedBarChart(
              labels: [for (final b in baris) b.pendek],
              series: [
                [for (final b in baris) b.pj],
                [for (final b in baris) b.pb],
                [for (final b in baris) b.laba < 0 ? 0 : b.laba],
              ],
              colors: const [AppColors.green, AppColors.blue, AppColors.orange],
            ),
          ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Rincian per Bulan',
          trailing: const Text('Klik bulan untuk melihat transaksinya',
              style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
          child: SimpleTable(
            columns: [
              kol('Bulan'),
              kol('Trx Jual', angka: true),
              kol('Penjualan', angka: true),
              kol('Trx Beli', angka: true),
              kol('Pembelian', angka: true),
              kol('Laba Kotor', angka: true),
            ],
            rows: [
              for (final b in baris)
                DataRow(
                  selected: bulanDipilih != null && DateUtils.isSameDay(bulanDipilih!.start, b.rentang.start),
                  onSelectChanged: (_) => setState(() => bulanDipilih = b.rentang),
                  cells: [
                    DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(b.label, style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.w600)),
                      const SizedBox(width: 4),
                      const Icon(Icons.chevron_right_rounded, size: 18, color: AppColors.brand),
                    ])),
                    sel('${b.nPj}'),
                    sel(rupiah(b.pj)),
                    sel('${b.nPb}'),
                    sel(rupiah(b.pb)),
                    sel(rupiah(b.laba), color: b.laba < 0 ? AppColors.red : AppColors.green),
                  ],
                ),
              DataRow(
                color: const WidgetStatePropertyAll(Color(0xFFF9FAFB)),
                cells: [
                  sel('TOTAL', bold: true),
                  sel('${baris.fold<int>(0, (a, b) => a + b.nPj)}', bold: true),
                  sel(rupiah(totPj), bold: true),
                  sel('${baris.fold<int>(0, (a, b) => a + b.nPb)}', bold: true),
                  sel(rupiah(totPb), bold: true),
                  sel(rupiah(totLaba), bold: true),
                ],
              ),
            ],
          ),
        ),
        if (bulanDipilih != null) ...[
          const SizedBox(height: 16),
          _TransaksiBulan(
            rentang: bulanDipilih!,
            onTutup: () => setState(() => bulanDipilih = null),
          ),
        ],
      ],
    );
  }
}

/// Semua transaksi (penjualan & pembelian) dalam satu bulan dari Laporan Periodik.
class _TransaksiBulan extends StatefulWidget {
  const _TransaksiBulan({required this.rentang, required this.onTutup});

  final DateTimeRange rentang;
  final VoidCallback onTutup;

  @override
  State<_TransaksiBulan> createState() => _TransaksiBulanState();
}

class _TransaksiBulanState extends State<_TransaksiBulan> {
  String jenis = 'Semua';
  String cari = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final r = widget.rentang;
    final data = [
      if (jenis != 'Pembelian') for (final t in s.dalam(s.penjualan, r)) (t: t, pj: true),
      if (jenis != 'Penjualan') for (final t in s.dalam(s.pembelian, r)) (t: t, pj: false),
    ].where((e) => cocokTransaksi(s, e.t, cari, penjualan: e.pj)).toList()
      ..sort((a, b) {
        final c = a.t.tanggal.compareTo(b.t.tanggal);
        return c != 0 ? c : a.t.kode.compareTo(b.t.kode);
      });
    final totPj = data.where((e) => e.pj).fold<double>(0, (a, e) => a + e.t.total);
    final totPb = data.where((e) => !e.pj).fold<double>(0, (a, e) => a + e.t.total);

    return SectionCard(
      title: 'Transaksi ${namaBulan[r.start.month - 1]} ${r.start.year} (${data.length})',
      icon: Icons.receipt_long,
      trailing: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
        FilterDropdown(
          width: 150,
          value: jenis,
          items: const ['Semua', 'Penjualan', 'Pembelian'],
          onChanged: (v) => setState(() => jenis = v),
        ),
        IconButton(tooltip: 'Tutup', onPressed: widget.onTutup, icon: const Icon(Icons.close)),
      ]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SearchBox(
          hint: 'Cari kode / pelanggan / supplier / barang',
          onChanged: (v) => setState(() => cari = v),
        ),
        const SizedBox(height: 12),
        Wrap(spacing: 16, runSpacing: 4, children: [
          if (jenis != 'Pembelian') Text('Penjualan: ${rupiah(totPj)}', style: const TextStyle(color: AppColors.green)),
          if (jenis != 'Penjualan') Text('Pembelian: ${rupiah(totPb)}', style: const TextStyle(color: AppColors.blue)),
        ]),
        const SizedBox(height: 8),
        SimpleTable(
          perPage: 25,
          emptyText: 'Tidak ada transaksi pada bulan ini',
          columns: [
            kol('No'),
            kol('Tanggal'),
            kol('Jenis'),
            kol('Kode'),
            kol('Pelanggan / Supplier'),
            kol('Item', angka: true),
            kol('Total', angka: true),
            kol('Status'),
            kol('Aksi'),
          ],
          rows: [
            for (final (i, e) in data.indexed)
              DataRow(cells: [
                sel('${i + 1}'),
                sel(tgl(e.t.tanggal)),
                sel(e.pj ? 'Penjualan' : 'Pembelian', color: e.pj ? AppColors.green : AppColors.blue),
                sel(e.t.kode),
                selPanjang(e.t.pihak, lebar: 220),
                sel('${e.t.items.length}'),
                sel(rupiah(e.t.total)),
                DataCell(StatusBadge(e.t.status)),
                DataCell(AksiButton(
                  icon: Icons.visibility_outlined,
                  tooltip: 'Detail',
                  color: AppColors.blue,
                  onPressed: () => showDialog(
                    context: context,
                    builder: (_) => DetailTransaksiDialog(t: e.t, penjualan: e.pj),
                  ),
                )),
              ]),
          ],
        ),
      ]),
    );
  }
}

// ================================================ Laporan Penjualan / Pembelian
class LaporanTransaksiPage extends StatefulWidget {
  const LaporanTransaksiPage({super.key, required this.penjualan});

  final bool penjualan;

  @override
  State<LaporanTransaksiPage> createState() => _LaporanTransaksiPageState();
}

class _LaporanTransaksiPageState extends State<LaporanTransaksiPage> {
  DateTimeRange rentang = rentangBulan(DateTime.now().year, DateTime.now().month);
  String status = 'Semua';
  String daerah = 'Semua Daerah';
  String cari = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final pj = widget.penjualan;
    final data =
        s
            .dalam(pj ? s.penjualan : s.pembelian, rentang)
            .where(
              (t) =>
                  (status == 'Semua' || t.status == status) &&
                  (daerah == 'Semua Daerah' || s.daerahTransaksi(t, penjualan: pj) == daerah) &&
                  cocokTransaksi(s, t, cari, penjualan: pj),
            )
            .toList()
          ..sort((a, b) => a.tanggal.compareTo(b.tanggal));
    final daftarDaerah = {
      for (final t in s.dalam(pj ? s.penjualan : s.pembelian, rentang)) s.daerahTransaksi(t, penjualan: pj),
    }.toList()
      ..sort();
    final total = data.fold<double>(0, (a, t) => a + t.total);
    final diskon = data.fold<double>(0, (a, t) => a + t.totalDiskon);
    final lunas = data.where((t) => t.lunas).fold<double>(0, (a, t) => a + t.total);
    final labelPihak = pj ? 'Pelanggan' : 'Supplier';

    final rekap = <String, ({int n, double total})>{};
    for (final t in data) {
      final r = rekap[t.pihak];
      rekap[t.pihak] = (n: (r?.n ?? 0) + 1, total: (r?.total ?? 0) + t.total);
    }
    final rekapList = rekap.entries.toList()..sort((a, b) => b.value.total.compareTo(a.value.total));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: pj ? 'Laporan Penjualan' : 'Laporan Pembelian',
          subtitle: 'Daftar transaksi ${pj ? 'penjualan' : 'pembelian'} pada periode terpilih',
          actions: [
            UnduhExcelButton(
              onPressed: () => unduhExcel(
                context,
                namaFile:
                    '${pj ? 'Laporan Penjualan' : 'Laporan Pembelian'} '
                    '${tgl(rentang.start)} sd ${tgl(rentang.end)}',
                judul: pj ? 'Laporan Penjualan' : 'Laporan Pembelian',
                subjudul:
                    'Periode ${tglBulan(rentang.start)} – ${tglBulan(rentang.end)}'
                    '${status == 'Semua' ? '' : ' · Status $status'}'
                    '${daerah == 'Semua Daerah' ? '' : ' · Daerah $daerah'}'
                    '${cari.trim().isEmpty ? '' : ' · Pencarian "${cari.trim()}"'}',
                header: ['Tanggal', 'No. Faktur', labelPihak, 'Daerah', 'Jumlah Item', 'Diskon', 'Total', 'Status', if (pj) 'Sales'],
                rows: [
                  for (final t in data)
                    [
                      tgl(t.tanggal),
                      t.kode,
                      t.pihak,
                      s.daerahTransaksi(t, penjualan: pj),
                      t.items.length,
                      t.totalDiskon,
                      t.total,
                      t.status,
                      if (pj) s.teksSalesPenjualan(t),
                    ],
                ],
                format: const {4: FormatKolom.angka, 5: FormatKolom.rupiah, 6: FormatKolom.rupiah},
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            RentangTanggalBar(value: rentang, onChanged: (r) => setState(() => rentang = r)),
            FilterDropdown(
              width: 160,
              value: status,
              items: ['Semua', 'Lunas', pj ? 'Piutang' : 'Hutang'],
              onChanged: (v) => setState(() => status = v),
            ),
            FilterDropdown(
              width: 190,
              value: daftarDaerah.contains(daerah) ? daerah : 'Semua Daerah',
              items: ['Semua Daerah', ...daftarDaerah],
              onChanged: (v) => setState(() => daerah = v),
            ),
            SearchBox(
              hint: pj ? 'Cari kode / pelanggan / sales / barang' : 'Cari kode / supplier / barang',
              onChanged: (v) => setState(() => cari = v),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ResponsiveGrid(
          children: [
            StatTile(
              label: 'Jumlah Transaksi',
              value: '${data.length}',
              icon: Icons.receipt_long,
              color: AppColors.blue,
            ),
            StatTile(
              label: 'Total ${pj ? 'Penjualan' : 'Pembelian'}',
              value: rupiah(total),
              note: diskon > 0 ? 'Diskon ${pj ? 'diberikan' : 'diterima'} ${rupiah(diskon)}' : null,
              icon: Icons.payments_outlined,
            ),
            StatTile(label: 'Sudah Lunas', value: rupiah(lunas), icon: Icons.check_circle_outline),
            StatTile(
              label: pj ? 'Piutang' : 'Hutang',
              value: rupiah(total - lunas),
              icon: Icons.schedule,
              color: AppColors.orange,
            ),
          ],
        ),
        const SizedBox(height: 16),
        // Daftar transaksi selebar halaman supaya semua kolom (sampai Status)
        // terlihat tanpa digeser; rekap & barang terlaris di bawahnya.
        SectionCard(
          title: 'Daftar Transaksi',
          trailing: const Text('Klik baris untuk detail', style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
          child: SimpleTable(
            perPage: 20,
            emptyText: 'Tidak ada transaksi pada periode ini',
            columns: [
              kol('No'),
              kol('Tanggal'),
              kol('Kode'),
              kol(labelPihak),
              if (pj) kol('Sales'),
              if (diskon > 0) kol('Diskon', angka: true),
              kol('Total', angka: true),
              kol('Status'),
            ],
            rows: [
              for (final (i, t) in data.indexed)
                DataRow(
                  // Klik baris untuk melihat rincian faktur.
                  onSelectChanged: (_) => showDialog(
                    context: context,
                    builder: (_) => DetailTransaksiDialog(t: t, penjualan: pj),
                  ),
                  cells: [
                    sel('${i + 1}'),
                    sel(tgl(t.tanggal)),
                    sel(t.kode),
                    sel(t.pihak),
                    if (pj) sel(s.teksSalesPenjualan(t), color: s.salesPenjualan(t) == null ? AppColors.muted : null),
                    if (diskon > 0)
                      sel(t.adaDiskon ? '-${rupiah(t.totalDiskon)}' : '-',
                          color: t.adaDiskon ? AppColors.orange : null),
                    sel(rupiah(t.total)),
                    DataCell(StatusBadge(t.status)),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Builder(builder: (context) {
          final rekap = SectionCard(
            title: 'Rekap per $labelPihak',
            child: SimpleTable(
              columns: [kol(labelPihak), kol('Trx', angka: true), kol('Total', angka: true)],
              rows: [
                for (final e in rekapList)
                  DataRow(cells: [sel(e.key), sel('${e.value.n}'), sel(rupiah(e.value.total))]),
              ],
            ),
          );
          if (!pj) return rekap;
          return TwoColumn(
            left: rekap,
            right: SectionCard(
              title: 'Barang Terlaris',
              icon: Icons.leaderboard_rounded,
              child: SimpleTable(
                columns: [kol('Nama Barang'), kol('Terjual', angka: true), kol('Pendapatan', angka: true)],
                rows: [
                  for (final p in produkTerlaris(data).take(10))
                    DataRow(cells: [sel(p.nama), sel('${p.qty} ${p.satuan}'), sel(rupiah(p.pendapatan))]),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

// ================================================================ Laporan Stok
class LaporanStokPage extends StatefulWidget {
  const LaporanStokPage({super.key});

  @override
  State<LaporanStokPage> createState() => _LaporanStokPageState();
}

class _LaporanStokPageState extends State<LaporanStokPage> {
  String kategori = 'Semua Kategori';
  String cari = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final q = cari.trim().toLowerCase();
    final data = s.barang
        .where((b) =>
            (kategori == 'Semua Kategori' || b.kategori == kategori) &&
            (q.isEmpty || b.kode.toLowerCase().contains(q) || b.nama.toLowerCase().contains(q)))
        .toList()
      ..sort((a, b) => a.kode.compareTo(b.kode));
    final totalNilai = data.fold<double>(0, (a, b) => a + b.nilaiStok);
    final potensiJual = data.fold<double>(0, (a, b) => a + b.stok * b.hargaJual);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Laporan Stok',
          subtitle: 'Posisi stok dan nilai persediaan per ${tglBulan(DateTime.now())}',
          actions: [
            UnduhExcelButton(
              onPressed: () => unduhExcel(
                context,
                namaFile: 'Laporan Stok ${tgl(DateTime.now())}',
                judul: 'Laporan Stok',
                subjudul:
                    'Per ${tglBulan(DateTime.now())}'
                    '${kategori == 'Semua Kategori' ? '' : ' · Kategori $kategori'}'
                    '${q.isEmpty ? '' : ' · Pencarian "${cari.trim()}"'}',
                header: ['Kode', 'Nama Barang', 'Kategori', 'Stok', 'Satuan', 'Harga Beli', 'Nilai Stok', 'Status'],
                rows: [
                  for (final b in data)
                    [b.kode, b.nama, b.kategori, b.stok, b.satuan, b.hargaBeli, b.nilaiStok, b.statusStok],
                ],
                format: const {3: FormatKolom.angka, 5: FormatKolom.rupiah, 6: FormatKolom.rupiah},
              ),
            ),
          ],
        ),
        Wrap(spacing: 12, runSpacing: 12, children: [
          FilterDropdown(
            width: 240,
            value: kategori,
            items: const ['Semua Kategori', ...AppState.kategoriList],
            onChanged: (v) => setState(() => kategori = v),
          ),
          SearchBox(hint: 'Cari kode / nama barang', onChanged: (v) => setState(() => cari = v)),
        ]),
        const SizedBox(height: 16),
        ResponsiveGrid(
          children: [
            StatTile(
              label: 'Jenis Barang',
              value: '${data.length}',
              icon: Icons.category_outlined,
              color: AppColors.blue,
            ),
            StatTile(
              label: 'Total Unit',
              value: angka(data.fold<int>(0, (a, b) => a + b.stok)),
              icon: Icons.inventory_2_outlined,
            ),
            StatTile(
              label: 'Nilai Persediaan (harga beli)',
              value: rupiah(totalNilai),
              icon: Icons.account_balance_wallet_outlined,
              color: AppColors.orange,
            ),
            StatTile(
              label: 'Potensi Penjualan (harga jual)',
              value: rupiah(potensiJual),
              icon: Icons.sell_outlined,
              color: AppColors.red,
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Rincian Persediaan',
          child: SimpleTable.builder(
            perPage: 20,
            columns: [
              kol('No'),
              kol('Kode'),
              kol('Nama Barang'),
              kol('Kategori'),
              kol('Stok', angka: true),
              kol('Satuan'),
              kol('Harga Beli', angka: true),
              kol('Nilai Stok', angka: true),
              kol('Status'),
            ],
            // Baris terakhir adalah TOTAL.
            jumlah: data.length + 1,
            baris: (i) {
              if (i == data.length) return _barisTotal(data, totalNilai);
              final b = data[i];
              return DataRow(
                cells: [
                  sel('${i + 1}'),
                  sel(b.kode),
                  selPanjang(b.nama),
                  sel(b.kategori),
                  sel('${b.stok}'),
                  sel(b.satuan),
                  sel(rupiah(b.hargaBeli)),
                  sel(rupiah(b.nilaiStok)),
                  DataCell(StatusBadge(b.statusStok)),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  DataRow _barisTotal(List<Barang> data, double totalNilai) => DataRow(
    color: const WidgetStatePropertyAll(Color(0xFFF9FAFB)),
    cells: [
      sel(''),
      sel(''),
      sel('TOTAL', bold: true),
      sel(''),
      sel(angka(data.fold<int>(0, (a, b) => a + b.stok)), bold: true),
      sel(''),
      sel(''),
      sel(rupiah(totalNilai), bold: true),
      sel(''),
    ],
  );
}

/// Pencarian di laporan: kode faktur, pelanggan/supplier, daerah, sales
/// (penjualan), serta kode / nama barang di dalam transaksi. [cari] kosong =
/// semua cocok.
bool cocokTransaksi(AppState s, Transaksi t, String cari, {required bool penjualan}) {
  final q = cari.trim().toLowerCase();
  if (q.isEmpty) return true;
  bool ada(String v) => v.toLowerCase().contains(q);
  return ada(t.kode) ||
      ada(t.pihak) ||
      ada(s.daerahTransaksi(t, penjualan: penjualan)) ||
      (penjualan && ada(s.teksSalesPenjualan(t))) ||
      (t.kodePesanan != null && ada(t.kodePesanan!)) ||
      t.items.any((i) => ada(i.kodeBarang) || ada(i.namaBarang));
}
