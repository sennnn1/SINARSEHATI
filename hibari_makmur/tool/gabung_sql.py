"""Menggabungkan file SQL Supabase menjadi supabase/jalankan_semua.sql (urutan sudah benar),
supaya cukup disalin, ditempel, dan dijalankan sekali di SQL Editor Supabase.

Jalankan ulang setiap kali salah satu file di bawah berubah:
    python tool/gabung_sql.py

Tidak termasuk schema.sql + seed_barang.sql (tabel barang & 1.597 barang, cukup sekali di awal)
dan sales_contoh.sql (data contoh, opsional).
Database lama (sebelum revisi tipe data & FOREIGN KEY): jalankan dulu perbaikan_skema.sql.
"""

from pathlib import Path

URUTAN = [
    ('pelanggan.sql', 'Tabel pelanggan & hak akses'),
    ('supplier.sql', 'Tabel supplier, peran_saya()'),
    ('transaksi.sql', 'Transaksi, item, kartu stok, fungsi simpan/hapus transaksi'),
    ('pengguna.sql', 'Pengguna (role & status akun), hak akses barang & hapus pelanggan'),
    ('satuan_barang_ringkas.sql', 'Satuan Bh/Lusin/Pasang dan isi Kotak/Dus dari price list'),
    ('pengaturan.sql', 'Profil toko & pengaturan faktur'),
    ('sales.sql', 'Kunjungan & pesanan sales, fungsi check-in/out dan simpan pesanan'),
    ('retur.sql', 'Retur penjualan & pembelian, fungsi simpan/hapus retur'),
    ('penagihan.sql', 'Penagihan piutang oleh sales & persetujuan Admin'),
    ('realtime.sql', 'Supabase Realtime untuk tabel yang dipantau web'),
]


def main():
    folder = Path(__file__).resolve().parent.parent / 'supabase'
    bagian = [
        '-- SEMUA SQL SUPABASE SINAR SEHATI, URUTAN SUDAH BENAR.',
        '-- Dibuat otomatis oleh tool/gabung_sql.py; jangan diubah langsung, ubah file aslinya.',
        '-- Cara pakai: salin SELURUH isi file ini -> SQL Editor Supabase -> Run.',
        '-- Aman dijalankan ulang. Hasil yang tampil di akhir adalah daftar pengguna.',
        '-- Belum termasuk: schema.sql + seed_barang.sql (sekali di awal) dan sales_contoh.sql (opsional).',
        '-- Database lama (sebelum revisi tipe data & FOREIGN KEY): jalankan perbaikan_skema.sql DULU.',
        '',
    ]
    for i, (nama, ket) in enumerate(URUTAN, 1):
        isi = (folder / nama).read_text(encoding='utf-8').strip()
        bagian += [
            '',
            '-- ' + '=' * 76,
            f'-- {i}. {nama}: {ket}',
            '-- ' + '=' * 76,
            '',
            isi,
        ]
    # Daftar pengguna di akhir supaya hasilnya terlihat di SQL Editor.
    bagian += [
        '',
        '-- ' + '=' * 76,
        '-- Cek hasil: pastikan ada minimal satu Owner yang aktif.',
        '-- ' + '=' * 76,
        "-- Supaya API Supabase langsung mengenali kolom & fungsi baru.",
        "notify pgrst, 'reload schema';",
        '',
        'select email, role, aktif from public.pengguna order by dibuat_pada;',
        '',
    ]
    tujuan = folder / 'jalankan_semua.sql'
    tujuan.write_text('\n'.join(bagian), encoding='utf-8')
    print(f'{tujuan} ({sum(1 for _ in tujuan.open(encoding="utf-8"))} baris)')


if __name__ == '__main__':
    main()
