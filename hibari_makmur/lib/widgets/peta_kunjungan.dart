import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../models/models.dart';
import '../theme.dart';
import '../utils/format.dart';

/// Peta OpenStreetMap (gratis, tanpa kunci API) untuk titik kunjungan sales.
class Peta {
  /// false di tes otomatis supaya peta tidak mengunduh gambar dari internet.
  static bool muatUbin = true;

  /// Titik tengah bawaan kalau belum ada titik: Medan.
  static const pusatBawaan = LatLng(3.5952, 98.6722);

  static Widget ubin() => muatUbin
      ? TileLayer(
          urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
          userAgentPackageName: 'com.hibari.hibari_makmur',
          maxNativeZoom: 19,
        )
      : const SizedBox.shrink();

  static Widget atribusi() => const SimpleAttributionWidget(source: Text('OpenStreetMap'));

  static Color warnaStatus(Kunjungan k) => switch (k.status) {
    'Perlu Dicek' => AppColors.orange,
    'Berlangsung' => AppColors.blue,
    _ => AppColors.green,
  };

  static Widget penanda(Color warna, IconData ikon, {String? pesan, VoidCallback? onTap}) {
    final pin = GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: warna,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 4, offset: Offset(0, 1))],
        ),
        child: Icon(ikon, size: 16, color: Colors.white),
      ),
    );
    return pesan == null ? pin : Tooltip(message: pesan, child: pin);
  }
}

/// Peta semua kunjungan dalam filter halaman Kunjungan Sales. Setiap titik =
/// lokasi check-in; warna mengikuti status (hijau selesai, biru berlangsung,
/// oranye perlu dicek). Tekan titik untuk membuka detail kunjungan.
class PetaKunjungan extends StatelessWidget {
  const PetaKunjungan({super.key, required this.kunjungan, required this.onTap, this.tinggi = 360});

  final List<Kunjungan> kunjungan;
  final ValueChanged<Kunjungan> onTap;
  final double tinggi;

  @override
  Widget build(BuildContext context) {
    final ada = [
      for (final k in kunjungan)
        if (k.latIn != null && k.lngIn != null) k,
    ];
    final titik = [for (final k in ada) LatLng(k.latIn!, k.lngIn!)];
    const gerak = InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate);
    final kamera = titik.length >= 2
        ? MapOptions(
            initialCameraFit: CameraFit.coordinates(coordinates: titik, padding: const EdgeInsets.all(40), maxZoom: 16),
            interactionOptions: gerak,
          )
        : MapOptions(
            initialCenter: titik.isEmpty ? Peta.pusatBawaan : titik.first,
            initialZoom: titik.isEmpty ? 12 : 15,
            interactionOptions: gerak,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: tinggi,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(12),
            child: FlutterMap(
              // Kunci berubah saat daftar titik berubah supaya kamera menyesuaikan.
              key: ValueKey(Object.hashAll(titik)),
              options: kamera,
              children: [
                Peta.ubin(),
                MarkerLayer(
                  markers: [
                    for (final k in ada)
                      Marker(
                        point: LatLng(k.latIn!, k.lngIn!),
                        width: 30,
                        height: 30,
                        child: Peta.penanda(
                          Peta.warnaStatus(k),
                          Icons.storefront_rounded,
                          pesan: '${k.outlet}\n${k.sales} · ${tgl(k.checkIn)} ${jam(k.checkIn)} · ${k.status}',
                          onTap: () => onTap(k),
                        ),
                      ),
                  ],
                ),
                Peta.atribusi(),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _Keterangan(warna: AppColors.green, teks: 'Selesai'),
            _Keterangan(warna: AppColors.blue, teks: 'Berlangsung'),
            _Keterangan(warna: AppColors.orange, teks: 'Perlu dicek'),
            Text(
              ada.length == kunjungan.length
                  ? '${ada.length} titik check-in. Tekan titik untuk melihat detail.'
                  : '${ada.length} dari ${kunjungan.length} kunjungan punya titik GPS.',
              style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
            ),
          ],
        ),
      ],
    );
  }
}

/// Peta satu kunjungan: titik outlet (dengan radius check-in), check-in, dan
/// check-out.
class PetaSatuKunjungan extends StatelessWidget {
  const PetaSatuKunjungan({super.key, required this.k, this.outlet});

  final Kunjungan k;

  /// Pelanggan yang dikunjungi (untuk titik & radius outlet), kalau ada.
  final Kontak? outlet;

  @override
  Widget build(BuildContext context) {
    final o = outlet;
    final pOutlet = o != null && o.adaLokasi ? LatLng(o.lat!, o.lng!) : null;
    final pIn = k.latIn != null && k.lngIn != null ? LatLng(k.latIn!, k.lngIn!) : null;
    final pOut = k.latOut != null && k.lngOut != null ? LatLng(k.latOut!, k.lngOut!) : null;
    final titik = [?pOutlet, ?pIn, ?pOut];
    if (titik.isEmpty) return const SizedBox.shrink();
    final options = titik.length >= 2
        ? MapOptions(
            initialCameraFit: CameraFit.coordinates(coordinates: titik, padding: const EdgeInsets.all(50), maxZoom: 18),
          )
        : MapOptions(initialCenter: titik.first, initialZoom: 17);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 220,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: FlutterMap(
              options: options,
              children: [
                Peta.ubin(),
                if (pOutlet != null)
                  CircleLayer(
                    circles: [
                      CircleMarker(
                        point: pOutlet,
                        radius: Kunjungan.radiusOutlet,
                        useRadiusInMeter: true,
                        color: AppColors.brandGold.withValues(alpha: 0.15),
                        borderColor: AppColors.brandGold,
                        borderStrokeWidth: 1.5,
                      ),
                    ],
                  ),
                MarkerLayer(
                  markers: [
                    if (pOutlet != null)
                      Marker(
                        point: pOutlet,
                        width: 28,
                        height: 28,
                        child: Peta.penanda(
                          AppColors.brandGold,
                          Icons.storefront_rounded,
                          pesan: 'Titik outlet ${o!.nama}',
                        ),
                      ),
                    if (pIn != null)
                      Marker(
                        point: pIn,
                        width: 28,
                        height: 28,
                        child: Peta.penanda(AppColors.green, Icons.login_rounded, pesan: 'Check-in ${jam(k.checkIn)}'),
                      ),
                    if (pOut != null)
                      Marker(
                        point: pOut,
                        width: 28,
                        height: 28,
                        child: Peta.penanda(
                          AppColors.red,
                          Icons.logout_rounded,
                          pesan: 'Check-out ${jam(k.checkOut!)}',
                        ),
                      ),
                  ],
                ),
                Peta.atribusi(),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 14,
          runSpacing: 4,
          children: [
            if (pOutlet != null)
              _Keterangan(warna: AppColors.brandGold, teks: 'Outlet (radius ${Kunjungan.radiusOutlet.round()} m)'),
            if (pIn != null) _Keterangan(warna: AppColors.green, teks: 'Check-in'),
            if (pOut != null) _Keterangan(warna: AppColors.red, teks: 'Check-out'),
          ],
        ),
      ],
    );
  }
}

class _Keterangan extends StatelessWidget {
  const _Keterangan({required this.warna, required this.teks});

  final Color warna;
  final String teks;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: warna, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Text(teks, style: const TextStyle(fontSize: 12.5)),
    ],
  );
}
