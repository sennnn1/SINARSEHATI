import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../faktur/faktur_page.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'transaksi_page.dart' show HasilTransaksi, TransaksiFormDialog;

/// Pesanan Pembelian (alur pembelian langkah 1): admin memesan barang ke
/// supplier. Stok belum berubah sampai barang diterima; tombol "Terima Barang"
/// membuka form penerimaan (pembelian) yang sudah terisi dari pesanan.
class PesananPembelianPage extends StatefulWidget {
  const PesananPembelianPage({super.key});

  @override
  State<PesananPembelianPage> createState() => _PesananPembelianPageState();
}

class _PesananPembelianPageState extends State<PesananPembelianPage> {
  String cari = '';
  String status = 'Semua';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final q = cari.toLowerCase();
    final data = s.pesananPembelian
        .where((p) =>
            (status == 'Semua' || p.status == status) &&
            (q.isEmpty || p.kode.toLowerCase().contains(q) || p.supplier.toLowerCase().contains(q)))
        .toList()
      ..sort((a, b) {
        // Yang masih dipesan (menunggu barang datang) di atas, lalu terbaru.
        if (a.dipesan != b.dipesan) return a.dipesan ? -1 : 1;
        final c = b.tanggal.compareTo(a.tanggal);
        return c != 0 ? c : b.kode.compareTo(a.kode);
      });
    final menunggu = s.pesananPembelian.where((p) => p.dipesan).toList();
    final now = DateTime.now();
    final diterimaBulanIni = s.pesananPembelian
        .where((p) => p.status == 'Diterima' && p.tanggal.year == now.year && p.tanggal.month == now.month)
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Pesanan Pembelian',
          subtitle: 'Pesan barang ke supplier, lalu catat penerimaan saat barang datang',
          actions: [
            FilledButton.icon(
              onPressed: () => _pesananBaru(context),
              icon: const Icon(Icons.add),
              label: const Text('Pesanan Baru'),
            ),
          ],
        ),
        if (s.errorPesananPembelian != null)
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
              Expanded(child: Text(s.errorPesananPembelian!, style: const TextStyle(color: AppColors.red))),
              TextButton(onPressed: s.muatTransaksiDariSupabase, child: const Text('Coba lagi')),
            ]),
          ),
        ResponsiveGrid(children: [
          StatTile(
            label: 'Menunggu Barang Datang',
            value: '${menunggu.length}',
            note: rupiah(menunggu.fold<double>(0, (a, p) => a + p.total)),
            icon: Icons.pending_actions_outlined,
            color: AppColors.blue,
          ),
          StatTile(
            label: 'Diterima Bulan Ini',
            value: '$diterimaBulanIni',
            icon: Icons.inventory_outlined,
            color: AppColors.green,
          ),
          StatTile(
            label: 'Dibatalkan',
            value: '${s.pesananPembelian.where((p) => p.status == 'Dibatalkan').length}',
            icon: Icons.cancel_outlined,
            color: AppColors.red,
          ),
        ]),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Daftar Pesanan Pembelian',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(spacing: 12, runSpacing: 12, children: [
                SearchBox(hint: 'Cari kode / supplier', onChanged: (v) => setState(() => cari = v)),
                FilterDropdown(
                  width: 170,
                  value: status,
                  items: const ['Semua', ...PesananPembelian.statusList],
                  onChanged: (v) => setState(() => status = v),
                ),
              ]),
              const SizedBox(height: 12),
              SimpleTable.builder(
                perPage: 15,
                emptyText: 'Belum ada pesanan pembelian',
                columns: [
                  kol('No'),
                  kol('Tanggal'),
                  kol('Kode'),
                  kol('Supplier'),
                  kol('Item', angka: true),
                  kol('Perkiraan Total', angka: true),
                  kol('Status'),
                  kol('Penerimaan'),
                  kol('Aksi'),
                ],
                jumlah: data.length,
                baris: (i) {
                  final p = data[i];
                  return DataRow(cells: [
                    sel('${i + 1}'),
                    sel(tgl(p.tanggal)),
                    sel(p.kode),
                    sel(p.supplier),
                    sel('${p.items.length}'),
                    sel(rupiah(p.total)),
                    DataCell(StatusBadge(p.status)),
                    sel(p.kodePembelian ?? '-', color: p.kodePembelian == null ? AppColors.muted : null),
                    DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                      AksiButton(
                        icon: Icons.visibility_outlined,
                        tooltip: 'Detail',
                        onPressed: () async {
                          final terima = await showDialog<bool>(
                              context: context, builder: (_) => _DetailPesananPembelian(p: p));
                          if (terima == true && context.mounted) await terimaBarang(context, p);
                        },
                      ),
                      if (p.dipesan) ...[
                        AksiButton(
                          icon: Icons.move_to_inbox_outlined,
                          tooltip: 'Terima Barang',
                          color: AppColors.green,
                          onPressed: () => terimaBarang(context, p),
                        ),
                        AksiButton(
                          icon: Icons.cancel_outlined,
                          tooltip: 'Batalkan',
                          color: AppColors.red,
                          onPressed: () => _batalkan(context, p),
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

  Future<void> _pesananBaru(BuildContext context) async {
    final daftar = await showDialog<List<PesananPembelian>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const TransaksiFormDialog(penjualan: false, pesananPembelian: true),
    );
    if (daftar == null || daftar.isEmpty || !context.mounted) return;
    toast(
      context,
      '${daftar.length == 1 ? 'Pesanan' : '${daftar.length} pesanan'} '
      '${daftar.map((p) => '${p.kode} ke ${p.supplier}').join(', ')} tersimpan. '
      'Stok bertambah saat barang diterima.',
    );
  }

  Future<void> _batalkan(BuildContext context, PesananPembelian p) async {
    final s = AppScope.read(context);
    final ya = await konfirmasi(context, 'Batalkan pesanan ${p.kode} ke ${p.supplier}?', tombol: 'Batalkan Pesanan');
    if (!ya || !context.mounted) return;
    final err = await s.batalkanPesananPembelian(p);
    if (!context.mounted) return;
    toast(context, err ?? 'Pesanan ${p.kode} dibatalkan', error: err != null);
  }
}

/// Membuka form penerimaan barang (pembelian) yang terisi dari pesanan [p].
/// Qty / harga bisa disesuaikan dengan barang yang benar-benar datang.
Future<void> terimaBarang(BuildContext context, PesananPembelian p) async {
  final hasil = await showDialog<HasilTransaksi>(
    context: context,
    barrierDismissible: false,
    builder: (_) => TransaksiFormDialog(penjualan: false, dariPesanan: p),
  );
  if (hasil == null || !context.mounted) return;
  final t = hasil.daftar.single;
  toast(context, 'Barang pesanan ${p.kode} diterima sebagai pembelian ${t.kode}; stok bertambah.');
  if (!hasil.cetak) return;
  try {
    await cetakFaktur(context, t, penjualan: false);
  } catch (e) {
    if (context.mounted) toast(context, 'Faktur belum bisa dicetak: $e', error: true);
  }
}

class _DetailPesananPembelian extends StatelessWidget {
  const _DetailPesananPembelian({required this.p});

  final PesananPembelian p;

  @override
  Widget build(BuildContext context) {
    Widget info(String k, Widget v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [
            SizedBox(width: 130, child: Text(k, style: const TextStyle(color: AppColors.muted))),
            Flexible(child: v),
          ]),
        );
    return AlertDialog(
      title: Text('Pesanan Pembelian ${p.kode}'),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              info('Tanggal', Text(tglBulan(p.tanggal))),
              info('Supplier', Text(p.supplier)),
              info('Status', StatusBadge(p.status)),
              if (p.kodePembelian != null) info('Penerimaan', Text(p.kodePembelian!)),
              if (p.catatan.isNotEmpty) info('Catatan', Text(p.catatan)),
              const SizedBox(height: 12),
              SimpleTable(
                columns: [
                  kol('Kode'),
                  kol('Nama Barang'),
                  kol('Qty', angka: true),
                  kol('Perkiraan Harga', angka: true),
                  kol('Subtotal', angka: true),
                ],
                rows: [
                  for (final i in p.items)
                    DataRow(cells: [
                      sel(i.kodeBarang),
                      sel(i.namaBarang),
                      sel(i.isi > 1 ? '${i.qty} ${i.satuan} (${angka(i.qtyDasar)} ${i.satuanDasar})' : '${i.qty} ${i.satuan}'),
                      sel(rupiah(i.harga)),
                      sel(rupiah(i.subtotal)),
                    ]),
                ],
              ),
              const Divider(),
              Align(
                alignment: Alignment.centerRight,
                child: Text('Perkiraan total ${rupiah(p.total)}',
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup')),
        if (p.dipesan)
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, true),
            icon: const Icon(Icons.move_to_inbox_outlined, size: 18),
            label: const Text('Terima Barang'),
          ),
      ],
    );
  }
}
