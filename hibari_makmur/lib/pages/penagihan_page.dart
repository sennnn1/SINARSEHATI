import 'package:flutter/material.dart';

import '../auth/auth_service.dart';
import '../data/app_state.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';
import 'pesanan_sales_page.dart' show LinkPenjualan;

/// Menu Penagihan: sales mencatat uang tagihan piutang dari pelanggan; Owner /
/// Admin menerima (menyetujui) atau menolak setorannya. Faktur otomatis Lunas
/// kalau tagihan yang disetujui sudah menutup nilainya.
class PenagihanPage extends StatefulWidget {
  const PenagihanPage({super.key});

  @override
  State<PenagihanPage> createState() => _PenagihanPageState();
}

class _PenagihanPageState extends State<PenagihanPage> {
  String status = 'Semua';
  String cari = '';

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final user = AuthScope.of(context).user;
    final admin = user != null && user.role != 'Sales';
    final pelangganFaktur = {for (final t in s.penjualan) t.kode: t.pihak};
    final q = cari.trim().toLowerCase();

    // Sales hanya melihat tagihannya sendiri (database juga membatasi).
    final sumber = [
      for (final p in s.penagihan)
        if (admin || p.sales == user?.nama) p,
    ];
    final data =
        [
          for (final p in sumber)
            if ((status == 'Semua' || p.status == status) &&
                (q.isEmpty ||
                    p.kode.toLowerCase().contains(q) ||
                    p.kodePenjualan.toLowerCase().contains(q) ||
                    p.sales.toLowerCase().contains(q) ||
                    (pelangganFaktur[p.kodePenjualan] ?? '').toLowerCase().contains(q)))
              p,
        ]..sort((a, b) {
          // Yang menunggu persetujuan di atas, lalu yang terbaru.
          if (a.menunggu != b.menunggu) return a.menunggu ? -1 : 1;
          return b.tanggal.compareTo(a.tanggal);
        });

    final menunggu = sumber.where((p) => p.menunggu).toList();
    final now = DateTime.now();
    final masukBulanIni = sumber
        .where((p) => p.disetujui && p.tanggal.year == now.year && p.tanggal.month == now.month)
        .fold<double>(0, (a, p) => a + p.jumlah);
    final totalPiutang = s.penjualan.fold<double>(0, (a, t) => a + s.sisaPiutang(t));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Penagihan',
          subtitle: admin
              ? 'Tagihan piutang dari sales; terima setorannya supaya piutang berkurang'
              : 'Catat uang tagihan dari pelanggan; Admin akan memeriksa setorannya',
          actions: [
            FilledButton.icon(
              onPressed: () => showDialog(context: context, builder: (_) => const CatatPenagihanDialog()),
              icon: const Icon(Icons.add),
              label: const Text('Catat Penagihan'),
            ),
          ],
        ),
        if (s.errorPenagihan != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(s.errorPenagihan!, style: const TextStyle(color: AppColors.red)),
          ),
        ResponsiveGrid(
          children: [
            StatTile(
              label: 'Menunggu Persetujuan',
              value: '${menunggu.length} tagihan',
              icon: Icons.hourglass_top_rounded,
              color: AppColors.orange,
              note: rupiah(menunggu.fold<double>(0, (a, p) => a + p.jumlah)),
            ),
            StatTile(label: 'Diterima Bulan Ini', value: rupiah(masukBulanIni), icon: Icons.payments_outlined),
            StatTile(
              label: 'Sisa Piutang',
              value: rupiah(totalPiutang),
              icon: Icons.receipt_long_outlined,
              color: AppColors.blue,
              note: '${s.fakturBelumLunas.length} faktur bisa ditagih',
            ),
          ],
        ),
        const SizedBox(height: 16),
        // Faktur kredit langsung muncul di sini setelah penjualan disimpan,
        // jadi tidak perlu dicari dulu: tinggal tekan Tagih.
        _DaftarPiutang(cari: cari),
        const SizedBox(height: 16),
        SectionCard(
          title: 'Riwayat Penagihan (${data.length})',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SearchBox(hint: 'Cari kode / faktur / pelanggan / sales', onChanged: (v) => setState(() => cari = v)),
                  FilterDropdown(
                    width: 190,
                    value: status,
                    items: const ['Semua', 'Menunggu', 'Disetujui', 'Ditolak'],
                    onChanged: (v) => setState(() => status = v),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              SimpleTable.builder(
                perPage: 15,
                emptyText: sumber.isEmpty
                    ? 'Belum ada penagihan. Tekan Catat Penagihan saat menerima uang dari pelanggan.'
                    : 'Tidak ada penagihan yang cocok',
                columns: [
                  kol('No'),
                  kol('Kode'),
                  kol('Tanggal'),
                  kol('Sales'),
                  kol('Pelanggan'),
                  kol('Faktur'),
                  kol('Jumlah', angka: true),
                  kol('Metode'),
                  kol('Status'),
                  if (admin) kol('Aksi'),
                ],
                jumlah: data.length,
                baris: (i) {
                  final p = data[i];
                  return DataRow(
                    cells: [
                      sel('${i + 1}'),
                      sel(p.kode),
                      sel('${tgl(p.tanggal)} ${jam(p.tanggal)}'),
                      sel(p.sales),
                      selPanjang(pelangganFaktur[p.kodePenjualan] ?? '-', lebar: 180),
                      DataCell(LinkPenjualan(kode: p.kodePenjualan)),
                      sel(rupiah(p.jumlah), bold: true),
                      sel(p.metode),
                      DataCell(Tooltip(message: p.catatan.isEmpty ? '' : p.catatan, child: StatusBadge(p.status))),
                      if (admin)
                        DataCell(
                          p.menunggu
                              ? Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    AksiButton(
                                      icon: Icons.check_circle_outline,
                                      tooltip: 'Terima setoran',
                                      color: AppColors.green,
                                      onPressed: () => _periksa(context, p, true),
                                    ),
                                    AksiButton(
                                      icon: Icons.cancel_outlined,
                                      tooltip: 'Tolak',
                                      color: AppColors.red,
                                      onPressed: () => _periksa(context, p, false),
                                    ),
                                  ],
                                )
                              : Text(
                                  p.diperiksaPada == null ? '-' : 'Diperiksa ${tgl(p.diperiksaPada!)}',
                                  style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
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

  Future<void> _periksa(BuildContext context, Penagihan p, bool setuju) async {
    final ok = await konfirmasi(
      context,
      setuju
          ? 'Terima setoran ${p.kode} sebesar ${rupiah(p.jumlah)} untuk faktur ${p.kodePenjualan}? '
                'Piutang faktur ini akan berkurang.'
          : 'Tolak tagihan ${p.kode} sebesar ${rupiah(p.jumlah)}?',
      tombol: setuju ? 'Terima' : 'Tolak',
    );
    if (!ok || !context.mounted) return;
    final err = await AppScope.read(context).periksaPenagihan(p, setuju);
    if (!context.mounted) return;
    toast(context, err ?? (setuju ? 'Setoran ${p.kode} diterima' : 'Tagihan ${p.kode} ditolak'), error: err != null);
  }
}

/// Form mencatat tagihan: pilih pelanggan, pilih faktur yang masih Piutang,
/// isi jumlah yang diterima (boleh sebagian / cicilan).
class CatatPenagihanDialog extends StatefulWidget {
  const CatatPenagihanDialog({super.key, this.fakturAwal});

  /// Faktur yang langsung terpilih (dari tombol Tagih di daftar piutang).
  final Transaksi? fakturAwal;

  @override
  State<CatatPenagihanDialog> createState() => _CatatPenagihanDialogState();
}

class _CatatPenagihanDialogState extends State<CatatPenagihanDialog> {
  late String? pelanggan = widget.fakturAwal?.pihak;
  late Transaksi? faktur = widget.fakturAwal;
  final jumlah = TextEditingController();
  bool _awal = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final f = widget.fakturAwal;
    if (!_awal && f != null) {
      _awal = true;
      jumlah.text = teksRibuan(AppScope.read(context).sisaTagihan(f));
    }
  }

  final catatan = TextEditingController();
  String metode = Penagihan.metodeList.first;
  String? error;
  bool menyimpan = false;

  @override
  void dispose() {
    jumlah.dispose();
    catatan.dispose();
    super.dispose();
  }

  Future<void> _simpan() async {
    final s = AppScope.read(context);
    final user = AuthScope.read(context).user;
    final t = faktur;
    if (t == null) return setState(() => error = 'Pilih faktur yang ditagih.');
    final n = parseAngka(jumlah.text);
    setState(() {
      menyimpan = true;
      error = null;
    });
    final e = await s.catatPenagihan(
      t: t,
      jumlah: n,
      sales: user?.nama ?? '-',
      admin: user != null && user.role != 'Sales',
      metode: metode,
      catatan: catatan.text.trim(),
    );
    if (!mounted) return;
    if (e != null) {
      setState(() {
        menyimpan = false;
        error = e;
      });
      return;
    }
    Navigator.pop(context);
    toast(context, 'Penagihan ${t.kode} sebesar ${rupiah(n)} tercatat');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final admin = AuthScope.of(context).user?.role != 'Sales';
    final belum = s.fakturBelumLunas;
    final daftarPelanggan = {for (final t in belum) t.pihak}.toList()..sort();
    final fakturPelanggan = [
      for (final t in belum)
        if (t.pihak == pelanggan) t,
    ]..sort((a, b) => a.tanggal.compareTo(b.tanggal));
    final t = faktur;

    return FormDialog(
      title: 'Catat Penagihan',
      maxWidth: 620,
      error: error,
      menyimpan: menyimpan,
      labelSimpan: 'Simpan Tagihan',
      ikonSimpan: Icons.save_outlined,
      onSave: _simpan,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Autocomplete<String>(
            initialValue: TextEditingValue(text: pelanggan ?? ''),
            optionsBuilder: (v) {
              final q = v.text.trim().toLowerCase();
              return daftarPelanggan.where((p) => p.toLowerCase().contains(q)).take(30);
            },
            onSelected: (v) => setState(() {
              pelanggan = v;
              faktur = null;
              jumlah.clear();
            }),
            fieldViewBuilder: (context, controller, focus, onSubmit) => TextField(
              controller: controller,
              focusNode: focus,
              onSubmitted: (_) => onSubmit(),
              decoration: InputDecoration(
                labelText: 'Pelanggan',
                hintText: 'Ketik nama pelanggan yang punya piutang',
                helperText: '${daftarPelanggan.length} pelanggan masih punya piutang',
                suffixIcon: const Icon(Icons.search, size: 20),
              ),
            ),
          ),
          if (pelanggan != null) ...[
            const SizedBox(height: 16),
            const Text('Pilih faktur', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            if (fakturPelanggan.isEmpty)
              const Text('Tidak ada faktur yang bisa ditagih.', style: TextStyle(color: AppColors.muted)),
            RadioGroup<String>(
              groupValue: t?.kode,
              onChanged: (kode) => setState(() {
                final f = fakturPelanggan.firstWhere((e) => e.kode == kode);
                faktur = f;
                jumlah.text = teksRibuan(s.sisaTagihan(f));
              }),
              child: Column(
                children: [
                  for (final f in fakturPelanggan)
                    RadioListTile<String>(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: f.kode,
                      title: Text('${f.kode} · ${tgl(f.tanggal)}'),
                      subtitle: Text(
                        'Total ${rupiah(f.total)} · sisa ditagih ${rupiah(s.sisaTagihan(f))}'
                        '${f.jatuhTempo == null ? '' : ' · jatuh tempo ${tgl(f.jatuhTempo!)}'}',
                        style: TextStyle(color: f.jatuhTempoLewat() ? AppColors.red : AppColors.muted),
                      ),
                    ),
                ],
              ),
            ),
          ],
          if (t != null) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: 260,
                  child: TextField(
                    controller: jumlah,
                    inputFormatters: formatRupiah,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'Jumlah diterima',
                      prefixText: 'Rp ',
                      helperText: 'Maks. ${rupiah(s.sisaTagihan(t))} (boleh dicicil)',
                    ),
                  ),
                ),
                SizedBox(
                  width: 200,
                  child: DropdownButtonFormField<String>(
                    initialValue: metode,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Metode'),
                    items: [for (final m in Penagihan.metodeList) DropdownMenuItem(value: m, child: Text(m))],
                    onChanged: (v) => setState(() => metode = v ?? metode),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              controller: catatan,
              decoration: const InputDecoration(labelText: 'Catatan (opsional)'),
            ),
            const SizedBox(height: 8),
            Text(
              admin
                  ? 'Dicatat oleh Admin/Owner: langsung diterima dan mengurangi piutang.'
                  : 'Tagihan menunggu persetujuan Admin setelah uangnya disetor ke toko.',
              style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
            ),
          ],
        ],
      ),
    );
  }
}

/// Semua faktur penjualan kredit yang belum lunas, jatuh tempo terdekat di
/// atas. Tekan Tagih untuk langsung mencatat penagihan faktur itu.
class _DaftarPiutang extends StatefulWidget {
  const _DaftarPiutang({required this.cari});

  final String cari;

  @override
  State<_DaftarPiutang> createState() => _DaftarPiutangState();
}

class _DaftarPiutangState extends State<_DaftarPiutang> {
  static const semua = 'Semua Piutang';
  static const lewat = 'Lewat Jatuh Tempo';
  String filter = semua;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final q = widget.cari.trim().toLowerCase();
    final data = [
      for (final t in s.penjualan)
        if (!t.lunas &&
            s.sisaPiutang(t) > 0.5 &&
            (filter == semua || t.jatuhTempoLewat()) &&
            (q.isEmpty || t.kode.toLowerCase().contains(q) || t.pihak.toLowerCase().contains(q)))
          t,
    ]..sort((a, b) => (a.jatuhTempo ?? a.tanggal).compareTo(b.jatuhTempo ?? b.tanggal));
    final total = data.fold<double>(0, (a, t) => a + s.sisaPiutang(t));

    return SectionCard(
      title: 'Piutang Belum Lunas (${data.length})',
      trailing: Text('Sisa ${rupiah(total)}', style: const TextStyle(fontWeight: FontWeight.w700)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: FilterDropdown(
              width: 210,
              value: filter,
              items: const [semua, lewat],
              onChanged: (v) => setState(() => filter = v),
            ),
          ),
          const SizedBox(height: 12),
          SimpleTable.builder(
            perPage: 10,
            emptyText: 'Tidak ada piutang. Penjualan kredit akan otomatis muncul di sini.',
            columns: [
              kol('Faktur'),
              kol('Tanggal'),
              kol('Pelanggan'),
              kol('Jatuh Tempo'),
              kol('Total', angka: true),
              kol('Sudah Ditagih', angka: true),
              kol('Sisa Piutang', angka: true),
              kol('Aksi'),
            ],
            jumlah: data.length,
            baris: (i) {
              final t = data[i];
              final telat = t.jatuhTempoLewat();
              final masuk = t.total - s.sisaPiutang(t);
              final menunggu = s.tagihanFaktur(t.kode).where((p) => p.menunggu).fold<double>(0, (a, p) => a + p.jumlah);
              final bisaDitagih = s.sisaTagihan(t) > 0.5;
              return DataRow(
                cells: [
                  DataCell(LinkPenjualan(kode: t.kode)),
                  sel(tgl(t.tanggal)),
                  selPanjang(t.pihak, lebar: 180),
                  sel(
                    t.jatuhTempo == null ? '-' : '${tgl(t.jatuhTempo!)}${telat ? ' (lewat)' : ''}',
                    color: telat ? AppColors.red : null,
                    bold: telat,
                  ),
                  sel(rupiah(t.total)),
                  sel(menunggu > 0 ? '${rupiah(masuk)} (+${rupiah(menunggu)} menunggu)' : rupiah(masuk)),
                  sel(rupiah(s.sisaPiutang(t)), bold: true, color: AppColors.orange),
                  DataCell(
                    bisaDitagih
                        ? FilledButton.tonalIcon(
                            onPressed: () => showDialog(
                              context: context,
                              builder: (_) => CatatPenagihanDialog(fakturAwal: t),
                            ),
                            icon: const Icon(Icons.payments_outlined, size: 16),
                            label: const Text('Tagih'),
                          )
                        : const Text('Menunggu persetujuan', style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
