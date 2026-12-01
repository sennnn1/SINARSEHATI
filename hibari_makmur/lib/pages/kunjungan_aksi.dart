import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../data/app_state.dart';
import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';
import '../utils/foto.dart';
import '../utils/lokasi.dart';
import '../widgets/common.dart';
import 'pesanan_sales_page.dart' show bukaPesananBaru;

/// Mengambil lokasi GPS untuk dialog check-in/out dan menyimpan statusnya
/// (memuat, berhasil, gagal, atau lanjut tanpa GPS).
class LokasiController extends ChangeNotifier {
  LokasiController(this._ambil);

  final AmbilLokasi? _ambil;
  Koordinat? lokasi;
  String? error;
  bool memuat = false;

  /// Sales memilih lanjut tanpa GPS; kunjungannya nanti ditandai "Perlu Dicek".
  bool tanpaGps = false;
  bool _mati = false;

  bool get siap => lokasi != null || tanpaGps;

  /// Koordinat yang disimpan (kosong kalau tanpa GPS).
  Koordinat? get dipakai => tanpaGps ? null : lokasi;

  Future<void> ambil() async {
    final f = _ambil;
    if (f == null) {
      error = 'GPS tidak tersedia di perangkat ini.';
      notifyListeners();
      return;
    }
    memuat = true;
    error = null;
    notifyListeners();
    try {
      lokasi = await f();
    } on LokasiGagal catch (e) {
      lokasi = null;
      error = e.pesan;
    } catch (e) {
      lokasi = null;
      error = 'Tidak bisa mengambil lokasi: $e';
    }
    memuat = false;
    if (!_mati) notifyListeners();
  }

  void ubahTanpaGps(bool v) {
    tanpaGps = v;
    notifyListeners();
  }

  @override
  void dispose() {
    _mati = true;
    super.dispose();
  }
}

/// Kotak status lokasi GPS di dialog check-in / check-out.
class LokasiPanel extends StatelessWidget {
  const LokasiPanel({super.key, required this.gps, this.bolehTanpaGps = true});

  final LokasiController gps;

  /// False untuk check-in: lokasi wajib supaya jarak ke outlet bisa diperiksa.
  final bool bolehTanpaGps;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: gps,
      builder: (context, _) {
        final Color warna;
        final Widget isi;
        if (gps.memuat) {
          warna = AppColors.blue;
          isi = const Row(
            children: [
              SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2)),
              SizedBox(width: 10),
              Expanded(child: Text('Mengambil lokasi GPS...')),
            ],
          );
        } else if (gps.lokasi != null) {
          final l = gps.lokasi!;
          warna = AppColors.green;
          isi = Row(
            children: [
              const Icon(Icons.my_location, size: 20, color: AppColors.green),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Lokasi didapat: ${l.teks}${l.akurasi == null ? '' : '  (±${l.akurasi!.round()} m)'}',
                ),
              ),
              TextButton(onPressed: gps.ambil, child: const Text('Perbarui')),
            ],
          );
        } else {
          warna = const Color(0xFFB45309);
          isi = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.location_off_outlined, size: 20, color: Color(0xFFB45309)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      gps.error ?? 'Lokasi belum diambil.',
                      style: const TextStyle(color: Color(0xFF9A3412)),
                    ),
                  ),
                ],
              ),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  TextButton(onPressed: gps.ambil, child: const Text('Coba lagi')),
                  if (bolehTanpaGps)
                    InkWell(
                      onTap: () => gps.ubahTanpaGps(!gps.tanpaGps),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Checkbox(value: gps.tanpaGps, onChanged: (v) => gps.ubahTanpaGps(v ?? false)),
                          const Flexible(child: Text('Lanjut tanpa GPS (ditandai Perlu Dicek)')),
                        ],
                      ),
                    ),
                ],
              ),
            ],
          );
        }
        return Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: warna.withValues(alpha: 0.08),
            border: Border.all(color: warna.withValues(alpha: 0.3)),
            borderRadius: BorderRadius.circular(10),
          ),
          child: isi,
        );
      },
    );
  }
}

/// Check-in sales di outlet: pilih / ketik outlet, ambil lokasi GPS, simpan.
class CheckInDialog extends StatefulWidget {
  const CheckInDialog({super.key, required this.sales});

  final String sales;

  @override
  State<CheckInDialog> createState() => _CheckInDialogState();
}

class _CheckInDialogState extends State<CheckInDialog> {
  final outlet = TextEditingController();
  final daerah = TextEditingController();
  final catatan = TextEditingController();
  late final LokasiController gps = LokasiController(AppScope.read(context).ambilLokasi)..ambil();
  String? error;
  bool menyimpan = false;

  /// Foto wajib saat check-in: selfie sales (foto toko ada di Data Pelanggan).
  Uint8List? fotoSelfie;
  bool memotret = false;

  @override
  void initState() {
    super.initState();
    outlet.addListener(() => setState(() {}));
  }

  Future<void> _foto({required bool selfie}) async {
    final ambil = AppScope.read(context).ambilFoto;
    if (ambil == null) return setState(() => error = 'Kamera tidak tersedia di perangkat ini.');
    setState(() {
      memotret = true;
      error = null;
    });
    try {
      final f = await ambil(selfie: selfie);
      if (!mounted) return;
      setState(() => fotoSelfie = f);
    } on FotoGagal catch (e) {
      if (mounted) setState(() => error = e.pesan);
    } catch (e) {
      if (mounted) setState(() => error = 'Foto tidak bisa diambil: $e');
    }
    if (mounted) setState(() => memotret = false);
  }

  @override
  void dispose() {
    outlet.dispose();
    daerah.dispose();
    catatan.dispose();
    gps.dispose();
    super.dispose();
  }

  Kontak? _kontak(AppState s) {
    final nama = outlet.text.trim().toLowerCase();
    if (nama.isEmpty) return null;
    return s.pelanggan.where((k) => k.nama.toLowerCase() == nama).firstOrNull;
  }

  Future<void> _simpan() async {
    final s = AppScope.read(context);
    final nama = outlet.text.trim();
    if (nama.isEmpty) return setState(() => error = 'Pilih atau ketik nama outlet.');
    if (gps.memuat) return setState(() => error = 'Tunggu sampai lokasi GPS selesai diambil.');
    final kontak = _kontak(s);
    final tolak = AppState.cekLokasiCheckIn(kontak, gps.lokasi);
    if (tolak != null) return setState(() => error = tolak);
    if (fotoSelfie == null) return setState(() => error = 'Ambil foto selfie dulu.');
    setState(() {
      menyimpan = true;
      error = null;
    });
    final namaOutlet = kontak?.nama ?? nama;
    final e = await s.checkIn(
      sales: widget.sales,
      outlet: namaOutlet,
      kodePelanggan: kontak?.kode,
      daerah: kontak?.daerah ?? s.rapikanDaerah(daerah.text),
      lokasi: gps.lokasi,
      catatan: catatan.text.trim(),
      fotoSelfie: fotoSelfie,
    );
    if (!mounted) return;
    if (e != null) {
      setState(() {
        menyimpan = false;
        error = e;
      });
      return;
    }
    Navigator.pop(context, namaOutlet);
  }

  @override
  Widget build(BuildContext context) {
    final s = AppScope.of(context);
    final kontak = _kontak(s);
    final baru = outlet.text.trim().isNotEmpty && kontak == null;
    return FormDialog(
      title: 'Check-in Kunjungan',
      maxWidth: 520,
      error: error,
      menyimpan: menyimpan,
      labelSimpan: 'Check-in',
      ikonSimpan: Icons.login,
      onSave: _simpan,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SaranField(
            controller: outlet,
            saran: () => s.pelanggan.map((k) => k.nama).where((n) => n != 'UMUM'),
            label: 'Outlet yang dikunjungi',
            hint: 'Ketik nama outlet / pelanggan',
            icon: Icons.storefront_outlined,
          ),
          if (kontak != null && kontak.daerah.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                'Pelanggan terdaftar · ${kontak.daerah}',
                style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
              ),
            ),
          if (baru) ...[
            const SizedBox(height: 12),
            SaranField(
              controller: daerah,
              saran: () => {...s.daerahTerpakai, ...AppState.daerahSaran},
              label: 'Daerah outlet baru',
              hint: 'mis. Banda Aceh',
              icon: Icons.place_outlined,
            ),
            const Padding(
              padding: EdgeInsets.only(top: 6, left: 4),
              child: Text(
                'Outlet baru akan ditambahkan ke Data Pelanggan dengan titik lokasi Anda saat ini.',
                style: TextStyle(color: AppColors.muted, fontSize: 12.5),
              ),
            ),
          ],
          const SizedBox(height: 16),
          LokasiPanel(gps: gps, bolehTanpaGps: false),
          // Jarak ke titik outlet: check-in hanya bisa dalam radius 100 m.
          if (kontak != null)
            ListenableBuilder(
              listenable: gps,
              builder: (context, _) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _JarakOutlet(outlet: kontak, lokasi: gps.lokasi),
                // Outlet lama tanpa titik: sales yang sedang di sana boleh mendaftarkannya.
                if (!kontak.adaLokasi && gps.lokasi != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: OutlinedButton.icon(
                      onPressed: () => setState(() {
                        kontak
                          ..lat = gps.lokasi!.lat
                          ..lng = gps.lokasi!.lng;
                        s.simpanKontak(false, kontak);
                        error = null;
                      }),
                      icon: const Icon(Icons.add_location_alt_outlined, size: 18),
                      label: const Text('Jadikan lokasi saya titik outlet ini'),
                    ),
                  ),
              ]),
            ),
          const SizedBox(height: 16),
          const Text('Foto selfie wajib', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: 200,
              child: KotakFoto(
                label: 'Foto Selfie',
                ikon: Icons.face_outlined,
                foto: fotoSelfie,
                onAmbil: memotret ? null : () => _foto(selfie: true),
              ),
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: catatan,
            decoration: const InputDecoration(labelText: 'Catatan (opsional)'),
          ),
        ],
      ),
    );
  }
}

/// Kotak foto di form: pratinjau + tombol ambil / ulangi.
class KotakFoto extends StatelessWidget {
  const KotakFoto({super.key, required this.label, required this.ikon, required this.foto, required this.onAmbil});

  final String label;
  final IconData ikon;
  final Uint8List? foto;
  final VoidCallback? onAmbil;

  @override
  Widget build(BuildContext context) {
    final f = foto;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      AspectRatio(
        aspectRatio: 1,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: AppColors.bg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: f == null ? AppColors.orange : AppColors.green),
          ),
          child: f == null
              ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                  Icon(ikon, size: 36, color: AppColors.muted),
                  const SizedBox(height: 4),
                  Text('$label belum ada', style: const TextStyle(color: AppColors.muted, fontSize: 12)),
                ])
              : Image.memory(f, fit: BoxFit.cover),
        ),
      ),
      const SizedBox(height: 6),
      OutlinedButton.icon(
        onPressed: onAmbil,
        icon: const Icon(Icons.photo_camera_outlined, size: 18),
        label: Text(f == null ? 'Ambil $label' : 'Ulangi'),
      ),
    ]);
  }
}

/// Satu foto kunjungan yang diunduh dari penyimpanan (Supabase Storage).
class FotoKunjungan extends StatefulWidget {
  const FotoKunjungan({super.key, required this.path, required this.label});

  final String? path;
  final String label;

  @override
  State<FotoKunjungan> createState() => _FotoKunjunganState();
}

class _FotoKunjunganState extends State<FotoKunjungan> {
  late Future<Uint8List?> _foto = _muat();

  Future<Uint8List?> _muat() async {
    final p = widget.path;
    if (p == null) return null;
    return AppScope.read(context).unduhFotoKunjungan(p);
  }

  @override
  void didUpdateWidget(FotoKunjungan old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) _foto = _muat();
  }

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(widget.label, style: const TextStyle(fontWeight: FontWeight.w600)),
      const SizedBox(height: 6),
      AspectRatio(
        // Ditampilkan mendatar (landscape) di website.
        aspectRatio: 4 / 3,
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(10)),
          child: FutureBuilder<Uint8List?>(
            future: _foto,
            builder: (context, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final f = snap.data;
              if (snap.hasError || f == null) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(
                      widget.path == null
                          ? 'Tidak ada foto (kunjungan sebelum foto diwajibkan)'
                          : 'Foto tidak bisa dimuat',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                    ),
                  ),
                );
              }
              return InteractiveViewer(child: Image.memory(f, fit: BoxFit.cover, width: double.infinity));
            },
          ),
        ),
      ),
    ]);
  }
}

/// Foto toko & selfie sales dari satu kunjungan (dibuka dengan menekan nama toko).
class FotoKunjunganDialog extends StatelessWidget {
  const FotoKunjunganDialog({super.key, required this.k});

  final Kunjungan k;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(k.outlet),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text('${k.sales} · check-in ${tgl(k.checkIn)} ${jam(k.checkIn)} · ${k.kode}',
                style: const TextStyle(color: AppColors.muted)),
            const SizedBox(height: 12),
            FotoKunjungan(path: k.fotoSelfie, label: 'Foto Selfie Sales'),
          ]),
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup'))],
    );
  }
}

/// Check-out dari kunjungan yang sedang berlangsung.
class CheckOutDialog extends StatefulWidget {
  const CheckOutDialog({super.key, required this.kunjungan});

  final Kunjungan kunjungan;

  @override
  State<CheckOutDialog> createState() => _CheckOutDialogState();
}

class _CheckOutDialogState extends State<CheckOutDialog> {
  final catatan = TextEditingController();
  late final LokasiController gps = LokasiController(AppScope.read(context).ambilLokasi)..ambil();
  String? error;
  bool menyimpan = false;

  @override
  void dispose() {
    catatan.dispose();
    gps.dispose();
    super.dispose();
  }

  Future<void> _simpan() async {
    final s = AppScope.read(context);
    if (gps.memuat) return setState(() => error = 'Tunggu sampai lokasi GPS selesai diambil.');
    if (!gps.siap) {
      return setState(() => error = 'Lokasi belum didapat. Coba lagi, atau pilih lanjut tanpa GPS.');
    }
    setState(() {
      menyimpan = true;
      error = null;
    });
    final e = await s.checkOut(widget.kunjungan, lokasi: gps.dipakai, catatan: catatan.text.trim());
    if (!mounted) return;
    if (e != null) {
      setState(() {
        menyimpan = false;
        error = e;
      });
      return;
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.kunjungan;
    final lama = DateTime.now().difference(k.checkIn);
    return FormDialog(
      title: 'Check-out Kunjungan',
      maxWidth: 520,
      error: error,
      menyimpan: menyimpan,
      labelSimpan: 'Check-out',
      ikonSimpan: Icons.logout,
      onSave: _simpan,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(k.outlet, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            'Check-in ${jam(k.checkIn)} · berjalan ${teksDurasi(lama)}',
            style: const TextStyle(color: AppColors.muted),
          ),
          const SizedBox(height: 16),
          LokasiPanel(gps: gps),
          const SizedBox(height: 12),
          TextField(
            controller: catatan,
            maxLines: 2,
            decoration: const InputDecoration(labelText: 'Catatan akhir kunjungan (opsional)'),
          ),
        ],
      ),
    );
  }
}

/// Mencatat aktivitas selama kunjungan, mis. "Menawarkan produk baru".
class AktivitasDialog extends StatefulWidget {
  const AktivitasDialog({super.key, required this.kunjungan});

  final Kunjungan kunjungan;

  @override
  State<AktivitasDialog> createState() => _AktivitasDialogState();
}

class _AktivitasDialogState extends State<AktivitasDialog> {
  static const saran = [
    'Cek stok di rak outlet',
    'Menawarkan produk baru',
    'Menagih pembayaran',
    'Bertemu pemilik outlet',
  ];

  final teks = TextEditingController();
  String? error;
  bool menyimpan = false;

  @override
  void dispose() {
    teks.dispose();
    super.dispose();
  }

  Future<void> _simpan() async {
    final s = AppScope.read(context);
    if (teks.text.trim().isEmpty) return setState(() => error = 'Tulis aktivitasnya terlebih dahulu.');
    setState(() {
      menyimpan = true;
      error = null;
    });
    final e = await s.tambahAktivitas(widget.kunjungan, teks.text.trim());
    if (!mounted) return;
    if (e != null) {
      setState(() {
        menyimpan = false;
        error = e;
      });
      return;
    }
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    return FormDialog(
      title: 'Catat Aktivitas',
      maxWidth: 480,
      error: error,
      menyimpan: menyimpan,
      onSave: _simpan,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: teks,
            autofocus: true,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Aktivitas',
              hintText: 'mis. Menawarkan batu grinda baru',
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final t in saran)
                ActionChip(label: Text(t), onPressed: () => setState(() => teks.text = t)),
            ],
          ),
        ],
      ),
    );
  }
}

/// "Jarak ke outlet: 35 m" (hijau, dalam radius) atau peringatan merah.
class _JarakOutlet extends StatelessWidget {
  const _JarakOutlet({required this.outlet, required this.lokasi});

  final Kontak outlet;
  final Koordinat? lokasi;

  @override
  Widget build(BuildContext context) {
    final String teks;
    final bool aman;
    if (!outlet.adaLokasi) {
      teks = 'Outlet ini belum punya titik lokasi. Kalau Anda sedang di outlet, daftarkan titiknya.';
      aman = false;
    } else if (lokasi == null) {
      return const SizedBox.shrink();
    } else {
      final jarak = jarakMeter(lokasi!.lat, lokasi!.lng, outlet.lat!, outlet.lng!).round();
      aman = jarak <= Kunjungan.radiusOutlet;
      teks = aman
          ? 'Jarak ke outlet: $jarak m (dalam radius ${Kunjungan.radiusOutlet.round()} m)'
          : 'Jarak ke outlet: $jarak m. Terlalu jauh, mendekat dulu (maks. ${Kunjungan.radiusOutlet.round()} m).';
    }
    final warna = aman ? AppColors.green : AppColors.red;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(aman ? Icons.check_circle_outline : Icons.block, size: 18, color: warna),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              teks,
              style: TextStyle(color: warna, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// Kartu "Kunjungan Saya" di halaman Kunjungan Sales: check-in, catat aktivitas,
/// ambil pesanan, dan check-out.
class KunjunganSayaCard extends StatefulWidget {
  const KunjunganSayaCard({super.key, required this.nama});

  final String nama;

  @override
  State<KunjunganSayaCard> createState() => _KunjunganSayaCardState();
}

class _KunjunganSayaCardState extends State<KunjunganSayaCard> {
  /// Memperbarui durasi dan hitung mundur check-out tiap 30 detik.
  late final Timer _detak = Timer.periodic(const Duration(seconds: 30), (_) {
    if (mounted) setState(() {});
  });

  @override
  void initState() {
    super.initState();
    _detak;
  }

  @override
  void dispose() {
    _detak.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final nama = widget.nama;
    final s = AppScope.of(context);
    final k = s.kunjunganAktif(nama);
    final lama = k == null ? null : DateTime.now().difference(k.checkIn);
    final sisa = k?.sisaSebelumCheckOut() ?? Duration.zero;

    Future<void> checkIn() async {
      final outlet = await showDialog<String>(
        context: context,
        builder: (_) => CheckInDialog(sales: nama),
      );
      if (outlet != null && context.mounted) toast(context, 'Check-in di $outlet berhasil.');
    }

    Future<void> checkOut() async {
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => CheckOutDialog(kunjungan: k!),
      );
      if (ok == true && context.mounted) {
        toast(context, 'Check-out berhasil. Durasi kunjungan ${teksDurasi(k!.durasi)}.');
      }
    }

    Future<void> aktivitas() async {
      final ok = await showDialog<bool>(
        context: context,
        builder: (_) => AktivitasDialog(kunjungan: k!),
      );
      if (ok == true && context.mounted) toast(context, 'Aktivitas dicatat.');
    }

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: (k == null ? AppColors.blue : AppColors.green).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  k == null ? Icons.pin_drop_outlined : Icons.directions_walk,
                  color: k == null ? AppColors.blue : AppColors.green,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      k == null ? 'Kunjungan Saya' : 'Sedang berkunjung di ${k.outlet}',
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      k == null
                          ? 'Belum check-in. Tekan Check-in saat tiba di outlet.'
                          : 'Check-in ${jam(k.checkIn)} · berjalan ${teksDurasi(lama)} · ${k.aktivitas.length} aktivitas'
                                '${k.adaGps ? '' : ' · tanpa GPS'}',
                      style: const TextStyle(color: AppColors.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (k == null)
                FilledButton.icon(
                  onPressed: checkIn,
                  icon: const Icon(Icons.login, size: 18),
                  label: const Text('Check-in'),
                )
              else ...[
                OutlinedButton.icon(
                  onPressed: aktivitas,
                  icon: const Icon(Icons.edit_note, size: 18),
                  label: const Text('Catat Aktivitas'),
                ),
                OutlinedButton.icon(
                  onPressed: () => bukaPesananBaru(context),
                  icon: const Icon(Icons.add_shopping_cart, size: 18),
                  label: const Text('Ambil Pesanan'),
                ),
                // Check-out baru bisa setelah 10 menit (syarat kunjungan sah).
                FilledButton.icon(
                  onPressed: sisa > Duration.zero ? null : checkOut,
                  icon: const Icon(Icons.logout, size: 18),
                  label: Text(
                    sisa > Duration.zero ? 'Check-out (${sisa.inMinutes + 1} menit lagi)' : 'Check-out',
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Foto toko seorang pelanggan (dari Data Pelanggan). Pelanggan lama tanpa
/// foto memakai foto toko dari kunjungan terakhir kalau ada.
class FotoTokoPelanggan extends StatefulWidget {
  const FotoTokoPelanggan({super.key, required this.kontak});

  final Kontak kontak;

  @override
  State<FotoTokoPelanggan> createState() => _FotoTokoPelangganState();
}

class _FotoTokoPelangganState extends State<FotoTokoPelanggan> {
  late Future<Uint8List?> _foto = AppScope.read(context).unduhFotoToko(widget.kontak);
  String? _path;

  @override
  Widget build(BuildContext context) {
    AppScope.of(context);
    if (_path != widget.kontak.fotoToko) {
      _path = widget.kontak.fotoToko;
      _foto = AppScope.read(context).unduhFotoToko(widget.kontak);
    }
    return AspectRatio(
      aspectRatio: 4 / 3,
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(color: AppColors.bg, borderRadius: BorderRadius.circular(10)),
        child: FutureBuilder<Uint8List?>(
          future: _foto,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            final f = snap.data;
            if (snap.hasError || f == null) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.storefront_outlined, size: 40, color: AppColors.muted),
                    const SizedBox(height: 6),
                    Text(
                      snap.hasError ? 'Foto tidak bisa dimuat' : 'Belum ada foto toko',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
                    ),
                  ]),
                ),
              );
            }
            return InteractiveViewer(child: Image.memory(f, fit: BoxFit.cover, width: double.infinity));
          },
        ),
      ),
    );
  }
}

/// Dialog foto toko pelanggan; foto bisa diambil / diganti dari sini.
class FotoTokoDialog extends StatefulWidget {
  const FotoTokoDialog({super.key, required this.kontak});

  final Kontak kontak;

  @override
  State<FotoTokoDialog> createState() => _FotoTokoDialogState();
}

class _FotoTokoDialogState extends State<FotoTokoDialog> {
  bool menyimpan = false;
  String? error;

  Future<void> _ganti() async {
    final s = AppScope.read(context);
    final ambil = s.ambilFoto;
    if (ambil == null) return setState(() => error = 'Kamera tidak tersedia di perangkat ini.');
    setState(() {
      menyimpan = true;
      error = null;
    });
    try {
      final f = await ambil(selfie: false);
      final e = await s.simpanFotoToko(widget.kontak, f);
      if (mounted) setState(() => error = e);
    } on FotoGagal catch (e) {
      if (mounted) setState(() => error = e.pesan);
    } catch (e) {
      if (mounted) setState(() => error = 'Foto tidak bisa diambil: $e');
    }
    if (mounted) setState(() => menyimpan = false);
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.kontak;
    return AlertDialog(
      title: Text('Foto Toko — ${k.nama}'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
            Text(
              [k.kode, if (k.daerah.isNotEmpty) k.daerah, if (k.alamat.isNotEmpty) k.alamat].join(' · '),
              style: const TextStyle(color: AppColors.muted),
            ),
            const SizedBox(height: 12),
            FotoTokoPelanggan(kontak: k),
            if (error != null) ...[
              const SizedBox(height: 8),
              Text(error!, style: const TextStyle(color: AppColors.red)),
            ],
          ]),
        ),
      ),
      actions: [
        OutlinedButton.icon(
          onPressed: menyimpan ? null : _ganti,
          icon: menyimpan
              ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.photo_camera_outlined, size: 18),
          label: Text(k.fotoToko == null ? 'Ambil Foto Toko' : 'Ganti Foto'),
        ),
        FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Tutup')),
      ],
    );
  }
}
