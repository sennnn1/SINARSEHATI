import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../auth/auth_service.dart';
import '../data/app_state.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import '../widgets/peta_kunjungan.dart';
import 'kunjungan_aksi.dart';

String _koordinat(double? lat, double? lng) =>
    lat == null || lng == null ? '-' : '${lat.toStringAsFixed(5)}, ${lng.toStringAsFixed(5)}';

/// Pemantauan Kunjungan Salesman: owner & admin melihat check-in / check-out,
/// durasi, lokasi GPS, dan aktivitas sales di outlet, lengkap dengan tanda
/// kunjungan yang perlu dicek (durasi terlalu singkat, lokasi janggal, dll.).
/// Sales melihat kunjungannya sendiri dan melakukan check-in / check-out di sini.
class KunjunganSalesPage extends StatefulWidget {
  const KunjunganSalesPage({super.key});

  /// Check-in / check-out hanya dari aplikasi Android sales; website hanya
  /// memantau. (Fungsi & database check-in tetap dipakai aplikasi Android.)
  static bool tampilkanCheckIn = !kIsWeb;

  @override
  State<KunjunganSalesPage> createState() => _KunjunganSalesPageState();
}

class _KunjunganSalesPageState extends State<KunjunganSalesPage> {
  static const semuaSales = 'Semua Sales';

  // Bawaan: 1 minggu terakhir; tanggal lain dipilih lewat tombol kalender.
  late DateTimeRange rentang = RentangTanggalBar.presetMingguan()['1 Minggu']!;
  String sales = semuaSales;
  String status = 'Semua';
  String cari = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final user = AuthScope.of(context).user;
    // Sales hanya melihat kunjungannya sendiri; check-in juga untuk Owner (uji coba).
    final lihatSemua = user?.role != 'Sales';
    final bisaKunjungan = KunjunganSalesPage.tampilkanCheckIn &&
        user != null &&
        (user.role == 'Sales' || user.role == 'Owner');
    final sumber = lihatSemua ? s.kunjungan : s.kunjungan.where((k) => k.sales == user?.nama).toList();
    final daftarSales = {for (final k in sumber) k.sales}.toList()..sort();
    if (sales != semuaSales && !daftarSales.contains(sales)) sales = semuaSales;
    final q = cari.toLowerCase();
    final data =
        sumber
            .where(
              (k) =>
                  dalamRentang(k.checkIn, rentang) &&
                  (sales == semuaSales || k.sales == sales) &&
                  (status == 'Semua' || k.status == status) &&
                  (q.isEmpty ||
                      k.outlet.toLowerCase().contains(q) ||
                      k.sales.toLowerCase().contains(q) ||
                      k.kode.toLowerCase().contains(q)),
            )
            .toList()
          ..sort((a, b) => b.checkIn.compareTo(a.checkIn));

    final perluCek = data.where((k) => k.peringatan.isNotEmpty).length;
    final salesAktif = {for (final k in data) k.sales}.length;

    // Rekap per sales untuk periode & filter terpilih.
    final rekap = <String, List<Kunjungan>>{};
    for (final k in data) {
      rekap.putIfAbsent(k.sales, () => []).add(k);
    }
    final rekapList = rekap.entries.toList()..sort((a, b) => b.value.length.compareTo(a.value.length));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Kunjungan Sales',
          subtitle: 'Pantau kehadiran, durasi, lokasi GPS, dan aktivitas sales di outlet',
          actions: [
            // Peta lokasi check-in semua kunjungan dalam filter, dibuka saat ditekan.
            OutlinedButton.icon(
              onPressed: () => showDialog(
                context: context,
                builder: (_) => _PetaDialog(kunjungan: data),
              ),
              icon: const Icon(Icons.map_outlined, size: 18),
              label: const Text('Peta'),
            ),
            UnduhExcelButton(
              onPressed: () => unduhExcel(
                context,
                namaFile: 'Kunjungan Sales ${tgl(rentang.start)} sd ${tgl(rentang.end)}',
                judul: 'Kunjungan Sales',
                subjudul:
                    'Periode ${tglBulan(rentang.start)} – ${tglBulan(rentang.end)}'
                    '${sales == semuaSales ? '' : ' · Sales $sales'}',
                header: [
                  'Tanggal', 'Kode', 'Sales', 'Outlet', 'Daerah', 'Check-in', 'Check-out', //
                  'Durasi (menit)', 'Koordinat Check-in', 'Status', 'Catatan Pengecekan',
                ],
                rows: [
                  for (final k in data)
                    [
                      tgl(k.checkIn),
                      k.kode,
                      k.sales,
                      k.outlet,
                      k.daerah,
                      jam(k.checkIn),
                      k.checkOut == null ? '-' : jam(k.checkOut!),
                      k.durasi?.inMinutes ?? 0,
                      _koordinat(k.latIn, k.lngIn),
                      k.status,
                      k.peringatan.join('; '),
                    ],
                ],
                format: const {7: FormatKolom.angka},
              ),
            ),
          ],
        ),
        if (bisaKunjungan) ...[KunjunganSayaCard(nama: user.nama), const SizedBox(height: 16)],
        if (s.errorSales != null)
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
                  child: Text(s.errorSales!, style: const TextStyle(color: AppColors.red)),
                ),
                TextButton(onPressed: s.muatSalesDariSupabase, child: const Text('Coba lagi')),
              ],
            ),
          ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            RentangTanggalBar(
              value: rentang,
              presets: RentangTanggalBar.presetMingguan(),
              onChanged: (r) => setState(() => rentang = r),
            ),
            if (lihatSemua)
              FilterDropdown(
                width: 190,
                value: sales,
                items: [semuaSales, ...daftarSales],
                onChanged: (v) => setState(() => sales = v),
              ),
            FilterDropdown(
              width: 170,
              value: status,
              items: const ['Semua', 'Berlangsung', 'Selesai', 'Perlu Dicek'],
              onChanged: (v) => setState(() => status = v),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ResponsiveGrid(
          children: [
            StatTile(
              label: 'Jumlah Kunjungan',
              value: '${data.length}',
              icon: Icons.storefront_outlined,
              color: AppColors.blue,
            ),
            StatTile(label: 'Sales Aktif', value: '$salesAktif sales', icon: Icons.badge_outlined),
            StatTile(
              label: 'Outlet Dikunjungi',
              value: '${{for (final k in data) k.outlet}.length} outlet',
              icon: Icons.storefront_outlined,
              color: AppColors.brand,
            ),
            StatTile(
              label: 'Perlu Dicek',
              value: '$perluCek kunjungan',
              note: perluCek == 0 ? 'Tidak ada yang janggal' : 'Durasi, lokasi, atau GPS janggal',
              icon: Icons.fact_check_outlined,
              color: perluCek == 0 ? AppColors.green : AppColors.orange,
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Daftar Kunjungan',
          icon: Icons.place_outlined,
          iconColor: AppColors.blue,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SearchBox(hint: 'Cari kode / sales / outlet', onChanged: (v) => setState(() => cari = v)),
              const SizedBox(height: 12),
              SimpleTable.builder(
                perPage: 15,
                emptyText: sumber.isEmpty
                    ? 'Belum ada data kunjungan. Sales mencatatnya lewat Check-in saat tiba di outlet.'
                    : 'Tidak ada kunjungan pada periode ini',
                columns: [
                  kol('No'),
                  kol('Tanggal'),
                  kol('Sales'),
                  kol('Outlet'),
                  kol('Masuk'),
                  kol('Keluar'),
                  kol('Durasi'),
                  kol('Status'),
                  kol('Aksi'),
                ],
                jumlah: data.length,
                baris: (i) {
                  final k = data[i];
                  return DataRow(
                    cells: [
                      sel('${i + 1}'),
                      sel(tgl(k.checkIn)),
                      sel(k.sales),
                      // Tekan nama toko untuk melihat foto selfie sales saat check-in.
                      DataCell(
                        Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(
                            k.adaFoto ? Icons.photo_camera_outlined : Icons.storefront_outlined,
                            size: 16,
                            color: k.adaFoto ? AppColors.brand : AppColors.muted,
                          ),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 200,
                            child: Text(
                              k.outlet,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(color: AppColors.brand, fontWeight: FontWeight.w600),
                            ),
                          ),
                        ]),
                        onTap: () => showDialog(context: context, builder: (_) => FotoKunjunganDialog(k: k)),
                      ),
                      sel(jam(k.checkIn)),
                      sel(k.checkOut == null ? '-' : jam(k.checkOut!)),
                      sel(teksDurasi(k.durasi)),
                      DataCell(StatusBadge(k.status)),
                      DataCell(Row(mainAxisSize: MainAxisSize.min, children: [
                        AksiButton(
                          icon: Icons.visibility_outlined,
                          tooltip: 'Detail Kunjungan',
                          onPressed: () => showDialog(
                            context: context,
                            builder: (_) => DetailKunjunganDialog(k: k),
                          ),
                        ),
                        // Owner/Admin membantu check-out sales yang sudah jauh dari outlet.
                        if (lihatSemua && k.berlangsung)
                          AksiButton(
                            icon: Icons.logout_rounded,
                            tooltip: 'Bantu Check-out (tanpa batas radius)',
                            color: AppColors.orange,
                            onPressed: () => _bantuCheckOut(context, k, user!.nama),
                          ),
                      ])),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
        if (lihatSemua) ...[
          const SizedBox(height: 16),
          SectionCard(
            title: 'Rekap per Sales',
            icon: Icons.groups_outlined,
            child: SimpleTable(
              emptyText: 'Tidak ada kunjungan pada periode ini',
              columns: [
                kol('Sales'),
                kol('Kunjungan', angka: true),
                kol('Outlet Berbeda', angka: true),
                kol('Perlu Dicek', angka: true),
              ],
              rows: [
                for (final e in rekapList)
                  DataRow(
                    cells: [
                      sel(e.key, bold: true),
                      sel('${e.value.length}'),
                      sel('${{for (final k in e.value) k.outlet}.length}'),
                      sel(
                        '${e.value.where((k) => k.peringatan.isNotEmpty).length}',
                        color: e.value.any((k) => k.peringatan.isNotEmpty) ? AppColors.orange : null,
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _bantuCheckOut(BuildContext context, Kunjungan k, String oleh) async {
    final alasan = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Bantu Check-out ${k.kode}'),
        content: SizedBox(
          width: 420,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${k.sales} di ${k.outlet}, check-in ${jam(k.checkIn)}.'),
            const SizedBox(height: 8),
            const Text(
              'Kunjungan ditutup sekarang tanpa cek jarak ke outlet. Kunjungan diberi catatan '
              '"dibantu check-out" supaya tetap bisa dicek.',
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: alasan,
              decoration:
                  const InputDecoration(labelText: 'Alasan', hintText: 'mis. sales lupa check-out, sudah 10 km'),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Batal')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Check-out')),
        ],
      ),
    );
    final teks = alasan.text.trim();
    alasan.dispose();
    if (ok != true || !context.mounted) return;
    final e = await AppScope.read(context).bantuCheckOut(k, oleh: oleh, alasan: teks);
    if (!context.mounted) return;
    toast(context, e ?? 'Kunjungan ${k.kode} sudah di-check-out', error: e != null);
  }
}

class DetailKunjunganDialog extends StatelessWidget {
  const DetailKunjunganDialog({super.key, required this.k});

  final Kunjungan k;

  @override
  Widget build(BuildContext context) {
    Widget info(String label, Widget nilai) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 100,
            child: Text(label, style: const TextStyle(color: AppColors.muted)),
          ),
          Expanded(
            child: Align(alignment: Alignment.centerLeft, child: nilai),
          ),
        ],
      ),
    );
    final peringatan = k.peringatan;
    final peta = k.tautanPeta;
    return AlertDialog(
      title: Text('Kunjungan ${k.kode}'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              info('Sales', Text(k.sales, style: const TextStyle(fontWeight: FontWeight.w600))),
              info('Outlet', Text(k.daerah.isEmpty ? k.outlet : '${k.outlet} · ${k.daerah}')),
              info('Tanggal', Text(tglBulan(k.checkIn))),
              info('Check-in', Text('${jam(k.checkIn)}  (${_koordinat(k.latIn, k.lngIn)})')),
              info(
                'Check-out',
                Text(
                  k.checkOut == null
                      ? 'Belum check-out'
                      : '${jam(k.checkOut!)}  (${_koordinat(k.latOut, k.lngOut)})',
                ),
              ),
              info('Durasi', Text(teksDurasi(k.durasi))),
              info('Status', StatusBadge(k.status)),
              const SizedBox(height: 12),
              _PetaLipat(k: k),
              const SizedBox(height: 12),
              SizedBox(width: 260, child: FotoKunjungan(path: k.fotoSelfie, label: 'Foto Selfie')),
              if (peringatan.isNotEmpty) ...[
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFF7ED),
                    border: Border.all(color: const Color(0xFFFED7AA)),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final p in peringatan)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(Icons.warning_amber_rounded, size: 18, color: Color(0xFFB45309)),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(p, style: const TextStyle(color: Color(0xFF9A3412))),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              if (k.catatan.isNotEmpty) ...[const SizedBox(height: 8), info('Catatan', Text(k.catatan))],
              const SizedBox(height: 16),
              const Text('Aktivitas', style: TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              if (k.aktivitas.isEmpty)
                const Text('Tidak ada aktivitas tercatat.', style: TextStyle(color: AppColors.muted))
              else
                for (final a in k.aktivitas)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          margin: const EdgeInsets.only(top: 5, right: 10),
                          width: 9,
                          height: 9,
                          decoration: const BoxDecoration(color: AppColors.brand, shape: BoxShape.circle),
                        ),
                        SizedBox(
                          width: 52,
                          child: Text(jam(a.waktu), style: const TextStyle(color: AppColors.muted)),
                        ),
                        Expanded(child: Text(a.keterangan)),
                      ],
                    ),
                  ),
            ],
          ),
        ),
      ),
      actions: [
        if (peta != null)
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: peta));
              if (context.mounted) toast(context, 'Tautan peta disalin. Tempel di browser untuk membukanya.');
            },
            icon: const Icon(Icons.map_outlined, size: 18),
            label: const Text('Salin Tautan Peta'),
          ),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup')),
      ],
    );
  }
}

/// Dialog peta semua kunjungan dalam filter. Tekan titik untuk detailnya.
class _PetaDialog extends StatelessWidget {
  const _PetaDialog({required this.kunjungan});

  final List<Kunjungan> kunjungan;

  @override
  Widget build(BuildContext context) {
    final tinggi = (MediaQuery.sizeOf(context).height * 0.6).clamp(260.0, 560.0);
    return AlertDialog(
      title: const Text('Peta Kunjungan'),
      content: SizedBox(
        width: 900,
        child: PetaKunjungan(
          kunjungan: kunjungan,
          tinggi: tinggi,
          onTap: (k) => showDialog(context: context, builder: (_) => DetailKunjunganDialog(k: k)),
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
    );
  }
}

/// Peta satu kunjungan di detail, baru tampil setelah tombol Lihat Peta ditekan.
class _PetaLipat extends StatefulWidget {
  const _PetaLipat({required this.k});

  final Kunjungan k;

  @override
  State<_PetaLipat> createState() => _PetaLipatState();
}

class _PetaLipatState extends State<_PetaLipat> {
  bool buka = false;

  @override
  Widget build(BuildContext context) {
    final k = widget.k;
    if (!k.adaGps) return const SizedBox.shrink();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: () => setState(() => buka = !buka),
          icon: Icon(buka ? Icons.expand_less_rounded : Icons.map_outlined, size: 18),
          label: Text(buka ? 'Tutup Peta' : 'Lihat Peta'),
        ),
      ),
      if (buka) ...[
        const SizedBox(height: 8),
        PetaSatuKunjungan(
          k: k,
          outlet: AppScope.read(context).pelanggan.where((p) => p.nama == k.outlet).firstOrNull,
        ),
      ],
    ]);
  }
}
