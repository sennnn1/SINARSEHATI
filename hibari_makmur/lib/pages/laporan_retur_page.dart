import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'retur_page.dart' show DetailReturDialog;

/// Laporan Retur Penjualan (penjualan: true) atau Laporan Retur Pembelian
/// (penjualan: false) pada periode terpilih, berdasarkan tanggal retur.
class LaporanReturPage extends StatefulWidget {
  const LaporanReturPage({super.key, required this.penjualan});

  final bool penjualan;

  @override
  State<LaporanReturPage> createState() => _LaporanReturPageState();
}

class _LaporanReturPageState extends State<LaporanReturPage> {
  DateTimeRange rentang = rentangBulan(DateTime.now().year, DateTime.now().month);
  String stok = 'Semua';
  String cari = '';

  static const _stokList = ['Semua', 'Masuk stok', 'Tidak masuk stok'];

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final pj = widget.penjualan;
    final judul = pj ? 'Laporan Retur Penjualan' : 'Laporan Retur Pembelian';
    final labelPihak = pj ? 'Pelanggan' : 'Supplier';
    String pihak(Retur r) => s.cariTransaksi(r.kodeTransaksi, penjualan: pj)?.pihak ?? '-';

    // Cari: no. retur, no. faktur, pelanggan/supplier, alasan, atau barang.
    final q = cari.trim().toLowerCase();
    bool cocok(Retur r) {
      if (q.isEmpty) return true;
      bool ada(String v) => v.toLowerCase().contains(q);
      return ada(r.kode) ||
          ada(r.kodeTransaksi) ||
          ada(pihak(r)) ||
          ada(r.catatan) ||
          r.items.any((i) => ada(i.kodeBarang) || ada(i.namaBarang));
    }

    final data = s.retur
        .where((r) =>
            r.penjualan == pj &&
            dalamRentang(r.tanggal, rentang) &&
            (!pj || stok == 'Semua' || (stok == 'Masuk stok') == r.keStok) &&
            cocok(r))
        .toList()
      ..sort((a, b) {
        final c = a.tanggal.compareTo(b.tanggal);
        return c != 0 ? c : a.kode.compareTo(b.kode);
      });
    final nilai = data.fold<double>(0, (a, r) => a + r.nilai);
    final rusak = data.where((r) => pj && !r.keStok).fold<double>(0, (a, r) => a + r.nilai);
    // Pembanding: total faktur (sebelum retur) pada periode yang sama.
    final totalFaktur = s.dalam(pj ? s.penjualan : s.pembelian, rentang).fold<double>(0, (a, t) => a + t.totalFaktur);
    final rasio = totalFaktur == 0 ? 0.0 : nilai / totalFaktur * 100;

    final rekap = <String, ({int n, double nilai})>{};
    for (final r in data) {
      final p = pihak(r);
      final x = rekap[p];
      rekap[p] = (n: (x?.n ?? 0) + 1, nilai: (x?.nilai ?? 0) + r.nilai);
    }
    final rekapList = rekap.entries.toList()..sort((a, b) => b.value.nilai.compareTo(a.value.nilai));

    final perBarang = <String, _BarangRetur>{};
    for (final r in data) {
      for (final i in r.items) {
        final b = perBarang.putIfAbsent(i.kodeBarang, () => _BarangRetur(i.namaBarang, s.cariBarang(i.kodeBarang)?.satuan ?? i.satuan));
        b.qty += i.qtyDasar;
        b.nilai += i.nilai;
      }
    }
    final barangList = perBarang.values.toList()..sort((a, b) => b.qty.compareTo(a.qty));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: judul,
          subtitle: pj
              ? 'Barang yang dikembalikan pelanggan pada periode terpilih'
              : 'Barang yang dikembalikan ke supplier pada periode terpilih',
          actions: [
            UnduhExcelButton(
              onPressed: () => unduhExcel(
                context,
                namaFile: '$judul ${tgl(rentang.start)} sd ${tgl(rentang.end)}',
                judul: judul,
                subjudul: 'Periode ${tglBulan(rentang.start)} – ${tglBulan(rentang.end)}'
                    '${pj && stok != 'Semua' ? ' · $stok' : ''}'
                    '${q.isEmpty ? '' : ' · Pencarian "${cari.trim()}"'}',
                header: ['Tanggal', 'No. Retur', 'No. Faktur', labelPihak, 'Jumlah Barang', 'Nilai Retur', 'Stok', 'Alasan'],
                rows: [
                  for (final r in data)
                    [tgl(r.tanggal), r.kode, r.kodeTransaksi, pihak(r), r.jumlahQty, r.nilai, _stok(r), r.catatan],
                ],
                format: const {4: FormatKolom.angka, 5: FormatKolom.rupiah},
              ),
            ),
          ],
        ),
        if (s.errorRetur != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(s.errorRetur!, style: const TextStyle(color: AppColors.red)),
          ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            RentangTanggalBar(value: rentang, onChanged: (r) => setState(() => rentang = r)),
            if (pj)
              FilterDropdown(
                width: 190,
                value: stok,
                items: _stokList,
                onChanged: (v) => setState(() => stok = v),
              ),
            SearchBox(
              hint: 'Cari no. retur / faktur / $labelPihak / barang'.replaceFirst(labelPihak, labelPihak.toLowerCase()),
              onChanged: (v) => setState(() => cari = v),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ResponsiveGrid(
          children: [
            StatTile(
              label: 'Jumlah Retur',
              value: '${data.length}',
              note: '${data.fold<int>(0, (a, r) => a + r.jumlahQty)} barang',
              icon: Icons.assignment_return_outlined,
              color: AppColors.blue,
            ),
            StatTile(
              label: 'Nilai Retur',
              value: rupiah(nilai),
              note: pj ? 'mengurangi penjualan & piutang' : 'mengurangi pembelian & hutang',
              icon: Icons.payments_outlined,
              color: AppColors.orange,
            ),
            StatTile(
              label: pj ? 'Rasio Retur Penjualan' : 'Rasio Retur Pembelian',
              value: persen(double.parse(rasio.toStringAsFixed(1))),
              note: 'dari ${rupiah(totalFaktur)} faktur periode ini',
              icon: Icons.percent,
            ),
            if (pj)
              StatTile(
                label: 'Retur Tidak Masuk Stok',
                value: rupiah(rusak),
                note: 'barang rusak, tetap jadi biaya (HPP)',
                icon: Icons.broken_image_outlined,
                color: AppColors.red,
              ),
          ],
        ),
        const SizedBox(height: 16),
        TwoColumn(
          leftFlex: 3,
          rightFlex: 2,
          left: SectionCard(
            title: 'Daftar Retur',
            trailing: const Text('Klik baris untuk detail', style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
            child: SimpleTable(
              perPage: 20,
              emptyText: 'Tidak ada retur pada periode ini',
              columns: [
                kol('No'),
                kol('Tanggal'),
                kol('Kode'),
                kol('Faktur'),
                kol(labelPihak),
                kol('Qty', angka: true),
                kol('Nilai', angka: true),
                if (pj) kol('Stok'),
                kol('Alasan'),
              ],
              rows: [
                for (final (i, r) in data.indexed)
                  DataRow(
                      // Klik baris untuk melihat rincian barang yang diretur.
                      onSelectChanged: (_) => showDialog(context: context, builder: (_) => DetailReturDialog(r: r)),
                      cells: [
                    sel('${i + 1}'),
                    sel(tgl(r.tanggal)),
                    sel(r.kode),
                    sel(r.kodeTransaksi),
                    sel(pihak(r)),
                    sel('${r.jumlahQty}'),
                    sel(rupiah(r.nilai)),
                    if (pj) sel(_stok(r), color: r.keStok ? null : AppColors.red),
                    selPanjang(r.catatan.isEmpty ? '-' : r.catatan, lebar: 200),
                  ]),
              ],
            ),
          ),
          right: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionCard(
                title: 'Rekap per $labelPihak',
                child: SimpleTable(
                  emptyText: 'Belum ada data',
                  columns: [kol(labelPihak), kol('Retur', angka: true), kol('Nilai', angka: true)],
                  rows: [
                    for (final e in rekapList)
                      DataRow(cells: [sel(e.key), sel('${e.value.n}'), sel(rupiah(e.value.nilai))]),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Barang Paling Sering Diretur',
                icon: Icons.leaderboard_rounded,
                child: SimpleTable(
                  emptyText: 'Belum ada data',
                  columns: [kol('Nama Barang'), kol('Qty', angka: true), kol('Nilai', angka: true)],
                  rows: [
                    for (final b in barangList.take(10))
                      DataRow(cells: [selPanjang(b.nama, lebar: 180), sel('${b.qty} ${b.satuan}'), sel(rupiah(b.nilai))]),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  static String _stok(Retur r) => !r.penjualan ? 'Stok berkurang' : (r.keStok ? 'Masuk stok' : 'Tidak masuk stok');
}

class _BarangRetur {
  _BarangRetur(this.nama, this.satuan);

  final String nama;
  final String satuan;
  int qty = 0;
  double nilai = 0;
}
