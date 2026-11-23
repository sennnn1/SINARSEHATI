import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Data Salesman: salesman toko beserta akun login aplikasi Android-nya.
/// Akun dengan role Sales yang disetujui otomatis tercatat di sini; Owner /
/// Admin melengkapi telepon, alamat, dan wilayah kunjungannya.
class SalesmanPage extends StatefulWidget {
  const SalesmanPage({super.key});

  @override
  State<SalesmanPage> createState() => _SalesmanPageState();
}

class _SalesmanPageState extends State<SalesmanPage> {
  static const semua = 'Semua Salesman';
  String cari = '';
  String pilih = semua;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final q = cari.toLowerCase();
    final daftarNama = [for (final x in s.salesman) x.nama]..sort();
    if (pilih != semua && !daftarNama.contains(pilih)) pilih = semua;
    final data = s.salesman
        .where((x) => pilih == semua || x.nama == pilih)
        .where((x) =>
            q.isEmpty ||
            x.kode.toLowerCase().contains(q) ||
            x.nama.toLowerCase().contains(q) ||
            x.daerah.toLowerCase().contains(q))
        .toList()
      ..sort((a, b) => a.kode.compareTo(b.kode));
    final now = DateTime.now();
    int kunjunganBulanIni(Salesman x) => s.kunjungan
        .where((k) => k.sales == x.nama && k.checkIn.year == now.year && k.checkIn.month == now.month)
        .length;
    int pesananBulanIni(Salesman x) => s.pesananSales
        .where((p) => p.sales == x.nama && p.tanggal.year == now.year && p.tanggal.month == now.month)
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Data Salesman',
          subtitle: 'Salesman yang melakukan kunjungan dan mengambil pesanan pelanggan',
          actions: [
            FilledButton.icon(
              onPressed: () => showDialog(context: context, builder: (_) => const SalesmanFormDialog()),
              icon: const Icon(Icons.add),
              label: const Text('Tambah Salesman'),
            ),
          ],
        ),
        if (s.errorSalesman != null)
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
              Expanded(child: Text(s.errorSalesman!, style: const TextStyle(color: AppColors.red))),
              TextButton(onPressed: s.muatSalesDariSupabase, child: const Text('Coba lagi')),
            ]),
          ),
        Container(
          margin: const EdgeInsets.only(bottom: 16),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.brandSoft, borderRadius: BorderRadius.circular(8)),
          child: const Row(children: [
            Icon(Icons.info_outline, color: AppColors.brand, size: 20),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Akun dengan role Sales yang sudah disetujui di menu Pengguna otomatis tercatat sebagai salesman. '
                'Lengkapi telepon, alamat, dan wilayah kunjungannya di sini.',
                style: TextStyle(fontSize: 13),
              ),
            ),
          ]),
        ),
        SectionCard(
          title: 'Daftar Salesman',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(spacing: 12, runSpacing: 12, children: [
                SearchBox(hint: 'Cari kode / nama / wilayah', onChanged: (v) => setState(() => cari = v)),
                // Pilihan cepat: daftar semua salesman yang ada.
                FilterDropdown(
                  width: 220,
                  value: pilih,
                  items: [semua, ...daftarNama],
                  onChanged: (v) => setState(() => pilih = v),
                ),
              ]),
              const SizedBox(height: 12),
              SimpleTable(
                emptyText: 'Belum ada salesman',
                columns: [
                  kol('Kode'),
                  kol('Nama'),
                  kol('Akun Login'),
                  kol('Telepon'),
                  kol('Wilayah'),
                  kol('Kunjungan Bulan Ini', angka: true),
                  kol('Pesanan Bulan Ini', angka: true),
                  kol('Status'),
                  kol('Aksi'),
                ],
                rows: [
                  for (final x in data)
                    DataRow(cells: [
                      sel(x.kode),
                      sel(x.nama, bold: true),
                      sel(x.email.isEmpty ? '-' : x.email, color: x.email.isEmpty ? AppColors.muted : null),
                      sel(x.telepon.isEmpty ? '-' : x.telepon),
                      sel(x.daerah.isEmpty ? '-' : x.daerah),
                      sel('${kunjunganBulanIni(x)}'),
                      sel('${pesananBulanIni(x)}'),
                      DataCell(StatusBadge(x.aktif ? 'Aktif' : 'Nonaktif')),
                      DataCell(AksiButton(
                        icon: Icons.edit_outlined,
                        tooltip: 'Ubah',
                        onPressed: () => showDialog(context: context, builder: (_) => SalesmanFormDialog(salesman: x)),
                      )),
                    ]),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class SalesmanFormDialog extends StatefulWidget {
  const SalesmanFormDialog({super.key, this.salesman});

  final Salesman? salesman;

  @override
  State<SalesmanFormDialog> createState() => _SalesmanFormDialogState();
}

class _SalesmanFormDialogState extends State<SalesmanFormDialog> {
  final _form = GlobalKey<FormState>();
  late final nama = TextEditingController(text: widget.salesman?.nama);
  late final telepon = TextEditingController(text: widget.salesman?.telepon);
  late final alamat = TextEditingController(text: widget.salesman?.alamat);
  late final daerah = TextEditingController(text: widget.salesman?.daerah);
  late bool aktif = widget.salesman?.aktif ?? true;
  String? error;
  bool menyimpan = false;

  bool get edit => widget.salesman != null;

  @override
  void dispose() {
    for (final c in [nama, telepon, alamat, daerah]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _simpan(AppState s) async {
    if (!_form.currentState!.validate()) return;
    final lama = widget.salesman;
    final x = Salesman(
      kode: lama?.kode ?? s.kodeSalesmanBaru,
      nama: nama.text.trim(),
      telepon: telepon.text.trim(),
      alamat: alamat.text.trim(),
      daerah: s.rapikanDaerah(daerah.text),
      aktif: aktif,
      idPengguna: lama?.idPengguna,
      email: lama?.email ?? '',
    );
    setState(() {
      menyimpan = true;
      error = null;
    });
    final e = await s.simpanSalesman(x, baru: !edit);
    if (!mounted) return;
    if (e != null) {
      setState(() {
        menyimpan = false;
        error = e;
      });
      return;
    }
    Navigator.pop(context);
    toast(context, '${x.nama} tersimpan');
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.read(context);
    return FormDialog(
      title: edit ? 'Ubah Salesman — ${widget.salesman!.kode}' : 'Tambah Salesman — ${s.kodeSalesmanBaru}',
      error: error,
      menyimpan: menyimpan,
      onSave: () => _simpan(s),
      child: Form(
        key: _form,
        child: Column(children: [
          TextFormField(
            controller: nama,
            inputFormatters: [LengthLimitingTextInputFormatter(100)],
            decoration: const InputDecoration(labelText: 'Nama Salesman'),
            validator: (v) => (v ?? '').trim().isEmpty ? 'Wajib diisi' : null,
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: telepon,
            inputFormatters: [LengthLimitingTextInputFormatter(20)],
            keyboardType: TextInputType.phone,
            decoration: const InputDecoration(labelText: 'Telepon'),
          ),
          const SizedBox(height: 12),
          TextFormField(
            controller: alamat,
            minLines: 1,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Alamat'),
          ),
          const SizedBox(height: 12),
          SaranField(
            controller: daerah,
            saran: () => {...s.daerahTerpakai, ...AppState.daerahSaran},
            label: 'Wilayah Kunjungan',
            hint: 'mis. Banda Aceh',
            icon: Icons.place_outlined,
          ),
          const SizedBox(height: 8),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: aktif,
            onChanged: (v) => setState(() => aktif = v),
            title: const Text('Aktif'),
            subtitle: const Text('Salesman nonaktif tidak bisa check-in maupun mengambil pesanan.'),
          ),
          if (edit && (widget.salesman!.email.isNotEmpty))
            Align(
              alignment: Alignment.centerLeft,
              child: Text('Akun login: ${widget.salesman!.email}',
                  style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
            ),
        ]),
      ),
    );
  }
}
