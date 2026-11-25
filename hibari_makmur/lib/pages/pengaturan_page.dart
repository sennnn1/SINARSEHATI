import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../faktur/faktur_page.dart';
import '../models/models.dart';
import '../theme.dart';
import '../widgets/common.dart';

class PengaturanPage extends StatefulWidget {
  const PengaturanPage({super.key});

  @override
  State<PengaturanPage> createState() => _PengaturanPageState();
}

class _PengaturanPageState extends State<PengaturanPage> {
  final _form = GlobalKey<FormState>();
  final nama = TextEditingController();
  final alamat = TextEditingController();
  final telepon = TextEditingController();
  final email = TextEditingController();
  /// Profil yang terakhir dimasukkan ke form. Kalau profil di state berganti
  /// (mis. selesai dimuat dari Supabase), form diisi ulang supaya tidak
  /// menyimpan profil bawaan menimpa data di database.
  ProfilToko? _sumber;

  /// Data yang sudah tersimpan terkunci; tekan Edit dulu untuk mengubah.
  bool ubahProfil = false;
  bool ubahFaktur = false;

  void _isiForm(ProfilToko p) {
    _sumber = p;
    nama.text = p.nama;
    alamat.text = p.alamat;
    telepon.text = p.telepon;
    email.text = p.email;
  }

  @override
  void dispose() {
    for (final c in [nama, alamat, telepon, email]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    if (!identical(s.profil, _sumber)) _isiForm(s.profil);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PageHeader(title: 'Pengaturan', subtitle: 'Profil toko dan pengelolaan data aplikasi'),
        if (s.errorPengaturan != null)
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
              Expanded(child: Text(s.errorPengaturan!, style: const TextStyle(color: AppColors.red))),
              TextButton(onPressed: s.muatPengaturanDariSupabase, child: const Text('Coba lagi')),
            ]),
          ),
        TwoColumn(
          left: SectionCard(
            title: 'Profil Toko',
            icon: Icons.storefront_outlined,
            trailing: ubahProfil
                ? null
                : OutlinedButton.icon(
                    onPressed: () => setState(() => ubahProfil = true),
                    icon: const Icon(Icons.edit_outlined, size: 18),
                    label: const Text('Edit'),
                  ),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextFormField(
                    controller: nama,
                    readOnly: !ubahProfil,
                    decoration: const InputDecoration(labelText: 'Nama Toko'),
                    validator: (v) => (v ?? '').trim().isEmpty ? 'Wajib diisi' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: alamat,
                    readOnly: !ubahProfil,
                    maxLines: 2,
                    decoration: const InputDecoration(labelText: 'Alamat'),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(controller: telepon, readOnly: !ubahProfil, decoration: const InputDecoration(labelText: 'Telepon')),
                  const SizedBox(height: 12),
                  TextFormField(controller: email, readOnly: !ubahProfil, decoration: const InputDecoration(labelText: 'Email')),
                  if (ubahProfil) ...[
                    const SizedBox(height: 16),
                    Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
                      TextButton(
                        onPressed: () => setState(() {
                          _isiForm(s.profil);
                          ubahProfil = false;
                        }),
                        child: const Text('Batal'),
                      ),
                      FilledButton.icon(
                        onPressed: () {
                          if (!_form.currentState!.validate()) return;
                          s.simpanProfil(ProfilToko(
                            nama: nama.text.trim(),
                            alamat: alamat.text.trim(),
                            telepon: telepon.text.trim(),
                            email: email.text.trim(),
                          ));
                          setState(() => ubahProfil = false);
                          toast(context, 'Profil toko disimpan');
                        },
                        icon: const Icon(Icons.save_outlined, size: 18),
                        label: const Text('Simpan Profil'),
                      ),
                    ]),
                  ],
                ],
              ),
            ),
          ),
          right: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SectionCard(
                title: 'Faktur',
                icon: Icons.receipt_long,
                iconColor: AppColors.brand,
                trailing: Wrap(spacing: 8, runSpacing: 8, children: [
                  OutlinedButton.icon(
                    onPressed: s.penjualan.isEmpty
                        ? null
                        : () {
                            final terbaru = [...s.penjualan]..sort((a, b) => b.kode.compareTo(a.kode));
                            bukaFaktur(context, terbaru.first, penjualan: true);
                          },
                    icon: const Icon(Icons.visibility_outlined, size: 18),
                    label: const Text('Lihat Contoh'),
                  ),
                  ubahFaktur
                      ? FilledButton.icon(
                          onPressed: () {
                            setState(() => ubahFaktur = false);
                            toast(context, 'Pengaturan faktur disimpan');
                          },
                          icon: const Icon(Icons.check, size: 18),
                          label: const Text('Selesai'),
                        )
                      : OutlinedButton.icon(
                          onPressed: () => setState(() => ubahFaktur = true),
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          label: const Text('Edit'),
                        ),
                ]),
                // Terkunci sampai tombol Edit ditekan (perubahan tersimpan otomatis).
                child: AbsorbPointer(
                  absorbing: !ubahFaktur,
                  child: Opacity(
                    opacity: ubahFaktur ? 1 : 0.6,
                    child: PengaturanFakturPanel(state: s, scroll: false),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Kategori & Satuan',
                icon: Icons.label_outline,
                iconColor: AppColors.blue,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Kategori barang', style: TextStyle(color: AppColors.muted)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final k in AppState.kategoriList)
                        Chip(
                          avatar: CircleAvatar(backgroundColor: AppColors.kategori[k]),
                          label: Text(k),
                        ),
                    ]),
                    const SizedBox(height: 12),
                    const Text('Satuan', style: TextStyle(color: AppColors.muted)),
                    const SizedBox(height: 6),
                    Wrap(spacing: 6, runSpacing: 6, children: [
                      for (final k in AppState.satuanList) Chip(label: Text(k)),
                    ]),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              SectionCard(
                title: 'Data Aplikasi',
                icon: Icons.storage_outlined,
                iconColor: AppColors.orange,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${s.barang.length} barang · ${s.penjualan.length} penjualan · '
                      '${s.pembelian.length} pembelian · ${s.pelanggan.length} pelanggan · '
                      '${s.supplier.length} supplier',
                      style: const TextStyle(color: AppColors.muted),
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'Data saat ini masih disimpan di memori (data contoh) dan akan kembali '
                      'seperti semula saat aplikasi dibuka ulang.',
                      style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                    ),
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(foregroundColor: AppColors.red),
                        onPressed: () async {
                          final ok = await konfirmasi(
                            context,
                            'Kembalikan semua data ke data contoh? Perubahan yang sudah dibuat akan hilang.',
                            tombol: 'Reset',
                          );
                          if (!ok) return;
                          s.muatDataContoh();
                          if (context.mounted) {
                            _isiForm(s.profil);
                            toast(context, 'Data dikembalikan ke data contoh');
                          }
                        },
                        icon: const Icon(Icons.restart_alt),
                        label: const Text('Reset ke Data Contoh'),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
