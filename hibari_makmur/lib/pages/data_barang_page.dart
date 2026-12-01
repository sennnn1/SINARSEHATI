import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../auth/auth_service.dart';
import '../data/app_state.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../widgets/common.dart';

class DataBarangPage extends StatefulWidget {
  const DataBarangPage({super.key});

  @override
  State<DataBarangPage> createState() => _DataBarangPageState();
}

class _DataBarangPageState extends State<DataBarangPage> {
  static const semuaSupplier = 'Semua Supplier';
  String cari = '';
  String kategori = 'Semua Kategori';
  String supplier = semuaSupplier;

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final q = cari.toLowerCase();
    // Supplier tiap barang diambil dari riwayat pembelian / pesanan pembelian.
    final supPerBarang = s.supplierPerBarang;
    final daftarSupplier = [for (final k in s.supplier) k.nama]..sort();
    if (supplier != semuaSupplier && !daftarSupplier.contains(supplier)) supplier = semuaSupplier;
    final data =
        s.barang
            .where(
              (b) =>
                  (kategori == 'Semua Kategori' || b.kategori == kategori) &&
                  (supplier == semuaSupplier || (supPerBarang[b.kode]?.contains(supplier) ?? false)) &&
                  (q.isEmpty || b.nama.toLowerCase().contains(q) || b.kode.toLowerCase().contains(q)),
            )
            .toList()
          ..sort((a, b) => a.kode.compareTo(b.kode));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PageHeader(
          title: 'Data Barang',
          subtitle: 'Kelola master data barang, harga, dan batas minimum stok',
          actions: [
            FilledButton.icon(
              onPressed: () => _form(context),
              icon: const Icon(Icons.add),
              label: const Text('Tambah Barang'),
            ),
          ],
        ),
        SectionCard(
          title: 'Daftar Barang (${data.length})',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SearchBox(hint: 'Cari kode / nama barang', onChanged: (v) => setState(() => cari = v)),
                  FilterDropdown(
                    width: 230,
                    value: kategori,
                    items: const ['Semua Kategori', ...AppState.kategoriList],
                    onChanged: (v) => setState(() => kategori = v),
                  ),
                  FilterDropdown(
                    width: 230,
                    value: supplier,
                    items: [semuaSupplier, ...daftarSupplier],
                    onChanged: (v) => setState(() => supplier = v),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (s.memuatBarang) const LinearProgressIndicator(),
              SimpleTable.builder(
                perPage: 15,
                columns: [
                  kol('No'),
                  kol('Kode'),
                  kol('Nama Barang'),
                  kol('Kategori'),
                  kol('Satuan'),
                  kol('Isi Kotak', angka: true),
                  kol('Isi Dus', angka: true),
                  kol('Supplier'),
                  kol('Harga Beli', angka: true),
                  kol('Harga Jual', angka: true),
                  kol('Stok', angka: true),
                  kol('Min.', angka: true),
                  kol('Aksi'),
                ],
                jumlah: data.length,
                baris: (i) {
                  final b = data[i];
                  return DataRow(
                    cells: [
                      sel('${i + 1}'),
                      sel(b.kode),
                      selPanjang(b.nama),
                      sel(b.kategori),
                      sel(b.satuan),
                      // Isi per Kotak / Dus dalam satuan dasar; '-' kalau tidak dijual per kotak/dus.
                      sel(b.isiKotak > 1 ? '${b.isiKotak} ${b.satuan}' : '-'),
                      sel(b.isiDus > 1 ? '${b.isiDus} ${b.satuan}' : '-'),
                      selPanjang((supPerBarang[b.kode]?.toList() ?? const ['-']).join(', '), lebar: 160),
                      sel(rupiah(b.hargaBeli)),
                      sel(rupiah(b.hargaJual)),
                      sel('${b.stok}', color: b.stok <= b.minStok ? AppColors.red : null),
                      sel('${b.minStok}'),
                      DataCell(
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            AksiButton(
                              icon: Icons.edit_outlined,
                              tooltip: 'Ubah',
                              color: AppColors.blue,
                              onPressed: () => _form(context, b),
                            ),
                            AksiButton(
                              icon: Icons.delete_outline,
                              tooltip: 'Hapus',
                              color: AppColors.red,
                              onPressed: () async {
                                if (!await konfirmasi(context, 'Hapus barang ${b.nama}?')) return;
                                s.hapusBarang(b.kode);
                                if (context.mounted) toast(context, '${b.nama} dihapus');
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

  void _form(BuildContext context, [Barang? b]) {
    showDialog(
      context: context,
      builder: (_) => BarangFormDialog(barang: b),
    );
  }
}

class BarangFormDialog extends StatefulWidget {
  const BarangFormDialog({super.key, this.barang});

  final Barang? barang;

  @override
  State<BarangFormDialog> createState() => _BarangFormDialogState();
}

class _BarangFormDialogState extends State<BarangFormDialog> {
  final _form = GlobalKey<FormState>();
  late final kode = TextEditingController(text: widget.barang?.kode);
  late final nama = TextEditingController(text: widget.barang?.nama);
  late final beli = TextEditingController(text: widget.barang?.hargaBeli.round().toString());
  late final jual = TextEditingController(text: teksRibuan(widget.barang?.hargaJual ?? 0));
  late final stok = TextEditingController(text: '${widget.barang?.stok ?? 0}');
  late final minStok = TextEditingController(text: '${widget.barang?.minStok ?? 10}');
  late final isiKotak = TextEditingController(text: _isi(widget.barang?.isiKotak));
  late final isiDus = TextEditingController(text: _isi(widget.barang?.isiDus));
  late final garansi = TextEditingController(text: '${widget.barang?.garansiBulan ?? 12}');

  static String _isi(int? n) => n == null || n <= 0 ? '' : '$n';
  late String kategori = widget.barang?.kategori ?? AppState.kategoriList.first;
  late String? kodeSupplier = widget.barang?.kodeSupplier;
  late String satuan = widget.barang?.satuan ?? AppState.satuanList.first;

  bool get edit => widget.barang != null;

  /// Jumlah barang yang sudah disimpan lewat "Simpan & Tambah Lagi".
  int ditambahkan = 0;
  final _fokusNama = FocusNode();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!edit && kode.text.isEmpty) kode.text = AppScope.read(context).kodeBarangBaru;
  }

  @override
  void dispose() {
    for (final c in [kode, nama, beli, jual, stok, minStok, isiKotak, isiDus, garansi]) {
      c.dispose();
    }
    _fokusNama.dispose();
    super.dispose();
  }

  String? _wajib(String? v) => (v == null || v.trim().isEmpty) ? 'Wajib diisi' : null;

  Widget _isiField(TextEditingController c, String nama, {required bool enabled}) => TextFormField(
    controller: c,
    enabled: enabled,
    inputFormatters: hanyaAngka,
    decoration: InputDecoration(
      labelText: 'Isi per $nama (opsional)',
      suffixText: satuan,
      helperText: enabled ? 'mis. 1 $nama = 12 $satuan; kosongkan kalau tidak ada' : 'Sudah jadi satuan dasar',
      helperMaxLines: 2,
    ),
    validator: (v) {
      final n = int.tryParse(v ?? '') ?? 0;
      if ((v ?? '').isNotEmpty && n == 1) return 'Isi harus lebih dari 1';
      if (n > 32767) return 'Maksimal 32.767'; // kolom SMALLINT
      return null;
    },
  );

  @override
  Widget build(BuildContext context) {
    final s = AppScope.read(context);
    Widget dua(Widget a, Widget b) => Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: a),
          const SizedBox(width: 12),
          Expanded(child: b),
        ],
      ),
    );

    return FormDialog(
      title: edit
          ? 'Ubah Barang'
          : ditambahkan == 0
          ? 'Tambah Barang'
          : 'Tambah Barang ($ditambahkan sudah disimpan)',
      maxWidth: 600,
      onSave: () => _simpan(s),
      // Menambah banyak barang: form tetap terbuka untuk barang berikutnya.
      onSimpanSaja: edit ? null : () => _simpan(s, lagi: true),
      labelSimpanSaja: 'Simpan & Tambah Lagi',
      child: _isiForm(s, dua),
    );
  }

  void _simpan(AppState s, {bool lagi = false}) {
    if (!_form.currentState!.validate()) return;
    final b = Barang(
      kode: kode.text.trim().toUpperCase(),
      nama: nama.text.trim(),
      kategori: kategori,
      satuan: satuan,
      kodeSupplier: kodeSupplier,
      // Barang lama: stok berubah lewat stokBaru di bawah supaya tercatat di kartu stok.
      stok: edit ? widget.barang!.stok : int.tryParse(stok.text) ?? 0,
      minStok: int.tryParse(minStok.text) ?? 0,
      hargaBeli: parseAngka(beli.text),
      hargaJual: parseAngka(jual.text),
      isiKotak: int.tryParse(isiKotak.text) ?? 0,
      isiDus: int.tryParse(isiDus.text) ?? 0,
      // HPP rata-rata dihitung sistem dari pembelian, tidak diisi manual.
      hppRata: widget.barang?.hppRata ?? parseAngka(beli.text),
      garansiBulan: int.tryParse(garansi.text) ?? 0,
    );
    s.simpanBarang(b, kodeLama: widget.barang?.kode, stokBaru: edit ? int.tryParse(stok.text) ?? 0 : null);
    if (!lagi) {
      Navigator.pop(context);
      toast(context, '${b.nama} tersimpan');
      return;
    }
    // Kosongkan isian khusus barang; supplier, kategori, satuan, minimal
    // stok, dan garansi tetap seperti barang sebelumnya.
    setState(() {
      ditambahkan++;
      kode.text = s.kodeBarangBaru;
      for (final c in [nama, jual, isiKotak, isiDus]) {
        c.clear();
      }
      stok.text = '0';
    });
    _fokusNama.requestFocus();
    toast(context, '${b.nama} tersimpan. Lanjut isi barang berikutnya.');
  }

  Widget _isiForm(AppState s, Widget Function(Widget, Widget) dua) {
    return Form(
      key: _form,
      child: Column(
        children: [
          dua(
            KodeField(
              controller: kode,
              maxLength: 20, // VARCHAR(20)
              label: 'Kode Barang',
              dataLama: edit,
              bolehDisetujui: AuthScope.read(context).user?.role == 'Owner',
              validator: (v) {
                final e = _wajib(v);
                if (e != null) return e;
                final k = v!.trim().toUpperCase();
                if (k != widget.barang?.kode && s.cariBarang(k) != null) return 'Kode sudah dipakai';
                return null;
              },
            ),
            TextFormField(
              controller: nama,
              focusNode: _fokusNama,
              inputFormatters: [LengthLimitingTextInputFormatter(150)], // VARCHAR(150)
              decoration: const InputDecoration(labelText: 'Nama Barang'),
              validator: _wajib,
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            // Ketik nama / kode supplier, lalu pilih dari daftar yang muncul.
            child: Autocomplete<Kontak>(
              initialValue: TextEditingValue(
                text: s.supplier.where((k) => k.kode == kodeSupplier).map((k) => k.nama).firstOrNull ?? '',
              ),
              displayStringForOption: (k) => k.nama,
              optionsBuilder: (v) {
                final q = v.text.trim().toLowerCase();
                final daftar = [...s.supplier]..sort((a, b) => a.nama.compareTo(b.nama));
                return daftar
                    .where((k) => q.isEmpty || k.nama.toLowerCase().contains(q) || k.kode.toLowerCase().contains(q))
                    .take(30);
              },
              optionsViewBuilder: (context, onSelected, options) => Align(
                alignment: Alignment.topLeft,
                child: Material(
                  elevation: 4,
                  borderRadius: BorderRadius.circular(10),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 260, maxWidth: 520),
                    child: ListView(padding: EdgeInsets.zero, shrinkWrap: true, children: [
                      for (final k in options)
                        ListTile(
                          dense: true,
                          leading: const Icon(Icons.local_shipping_outlined, size: 18),
                          title: Text(k.nama),
                          subtitle: Text([k.kode, if (k.daerah.isNotEmpty) k.daerah].join(' · ')),
                          onTap: () => onSelected(k),
                        ),
                    ]),
                  ),
                ),
              ),
              onSelected: (k) => setState(() => kodeSupplier = k.kode),
              fieldViewBuilder: (context, controller, focus, onSubmit) => TextFormField(
                controller: controller,
                focusNode: focus,
                onFieldSubmitted: (_) => onSubmit(),
                // Isian dikosongkan = supplier utama belum diatur; nama yang
                // diketik lengkap (tanpa memilih) tetap dikenali.
                onChanged: (v) {
                  final t = v.trim().toLowerCase();
                  kodeSupplier = t.isEmpty
                      ? null
                      : s.supplier.where((k) => k.nama.toLowerCase() == t).map((k) => k.kode).firstOrNull ??
                          kodeSupplier;
                  if (t.isEmpty) setState(() {});
                },
                validator: (v) {
                  final t = (v ?? '').trim().toLowerCase();
                  if (t.isEmpty) return null;
                  return s.supplier.any((k) => k.nama.toLowerCase() == t) ? null : 'Pilih supplier dari daftar';
                },
                decoration: const InputDecoration(
                  labelText: 'Supplier Utama',
                  hintText: 'Ketik nama supplier, mis. Sejati Jaya',
                  helperText: 'Supplier tempat barang ini biasa dibeli (boleh dikosongkan)',
                  suffixIcon: Icon(Icons.search, size: 20),
                ),
              ),
            ),
          ),
          dua(
            DropdownButtonFormField<String>(
              initialValue: kategori,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Kategori'),
              items: [for (final k in AppState.kategoriList) DropdownMenuItem(value: k, child: Text(k))],
              onChanged: (v) => kategori = v ?? kategori,
            ),
            DropdownButtonFormField<String>(
              initialValue: satuan,
              decoration: const InputDecoration(
                labelText: 'Satuan Dasar',
                helperText: 'Satuan stok & harga (Pcs, Lusin, Kotak, ...)',
              ),
              items: [
                for (final k in {...AppState.satuanList, satuan}) DropdownMenuItem(value: k, child: Text(k)),
              ],
              onChanged: (v) => setState(() => satuan = v ?? satuan),
            ),
          ),
          dua(
            // Harga beli tidak diisi di sini: tercatat otomatis dari pesanan
            // pembelian / penerimaan barang (harga beli terakhir).
            InputDecorator(
              decoration: InputDecoration(
                labelText: 'Harga Beli per $satuan',
                helperText: 'Otomatis dari pembelian terakhir',
                filled: true,
                fillColor: AppColors.bg,
                suffixIcon: const Icon(Icons.lock_outline, size: 16),
              ),
              child: Text(parseAngka(beli.text) > 0 ? rupiah(parseAngka(beli.text)) : 'Belum ada pembelian'),
            ),
            TextFormField(
              controller: jual,
              inputFormatters: formatRupiah,
              decoration: InputDecoration(labelText: 'Harga Jual per $satuan', prefixText: 'Rp '),
              validator: (v) {
                final e = _wajib(v);
                if (e != null) return e;
                final hBeli = parseAngka(beli.text);
                if (hBeli > 0 && parseAngka(v!) < hBeli) return 'Harga jual di bawah harga beli';
                return null;
              },
            ),
          ),
          dua(
            TextFormField(
              controller: stok,
              // Mengubah stok barang yang sudah ada = penyesuaian stok (khusus Pemilik).
              readOnly: edit && AuthScope.read(context).user?.role != 'Owner',
              inputFormatters: hanyaAngka,
              decoration: InputDecoration(
                labelText: edit ? 'Stok' : 'Stok Awal',
                suffixText: satuan,
                helperText: edit ? 'Perubahan stok dicatat di riwayat mutasi' : null,
              ),
            ),
            TextFormField(
              controller: minStok,
              inputFormatters: hanyaAngka,
              decoration: const InputDecoration(labelText: 'Minimal Stok'),
              validator: _wajib,
            ),
          ),
          // Kotak / Dus: beli atau jual per kotak/dus, stok tetap dihitung dalam satuan dasar.
          dua(
            _isiField(isiKotak, 'Kotak', enabled: satuan != 'Kotak'),
            _isiField(isiDus, 'Dus', enabled: satuan != 'Dus'),
          ),
          dua(
            TextFormField(
              controller: garansi,
              inputFormatters: hanyaAngka,
              decoration: const InputDecoration(
                labelText: 'Masa Garansi',
                suffixText: 'bulan',
                helperText: 'Dihitung dari tanggal penjualan; 0 = tanpa garansi',
                helperMaxLines: 2,
              ),
              validator: (v) => (int.tryParse(v ?? '') ?? 0) > 120 ? 'Maksimal 120 bulan' : null,
            ),
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'HPP Rata-rata',
                helperText: 'Dihitung otomatis dari pembelian (rata-rata tertimbang)',
                helperMaxLines: 2,
              ),
              child: Text(
                edit
                    ? '${rupiah(widget.barang!.hpp)} per ${widget.barang!.satuan}'
                    : 'Dihitung setelah pembelian pertama',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
