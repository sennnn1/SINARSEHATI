"""Memecah SQL Supabase Sinar Sehati menjadi satu file per halaman/menu web di
supabase/per_halaman/ dengan nama sesuai menu web (01_data_supplier.sql,
02_data_barang.sql, ..., 12_penagihan.sql).

File dijalankan berurutan dari nomor terkecil (00 dulu) karena halaman yang
belakangan memakai tabel halaman sebelumnya. Isi tetap sama dengan
jalankan_semua.sql (+ schema.sql), hanya dikelompokkan. Jalankan ulang setiap
kali file SQL sumber berubah:
    python tool/pecah_sql_per_halaman.py
"""

import re
from pathlib import Path

FOLDER = Path(__file__).resolve().parent.parent / 'supabase'
TUJUAN = FOLDER / 'per_halaman'

# Urutan sumber sama dengan tool/gabung_sql.py (schema.sql di depan).
SUMBER = ['schema.sql', 'pelanggan.sql', 'supplier.sql', 'transaksi.sql', 'pengguna.sql',
          'satuan_barang_ringkas.sql', 'pengaturan.sql', 'sales.sql', 'retur.sql',
          'penagihan.sql', 'realtime.sql']

# Nama file = nama menu di web. Urutan nomor = urutan menjalankan (menu yang
# tabelnya dipakai menu lain didahulukan, mis. Pengguna & Kunjungan Sales).
HALAMAN = [
    ('00_pengguna', 'Menu Pengguna (akun, role Owner/Admin/Sales, akses halaman) + fungsi dasar',
     ['pengguna', 'peran_saya', 'is_owner', 'buat_profil_pengguna', 'jaga_owner_terakhir',
      'set_diubah_pada', 'rls_auto_enable', 'akses_menu', 'buat_akun_pengguna', 'ganti_password_pengguna']),
    ('01_data_supplier', 'Menu Data Supplier', ['supplier']),
    ('02_data_barang', 'Menu Data Barang (barang, satuan, isi Kotak/Dus)', ['barang', 'isi_satuan']),
    ('03_data_pelanggan', 'Menu Data Pelanggan (titik lokasi & foto toko)',
     ['pelanggan', 'jaga_lokasi_pelanggan', 'foto-pelanggan', 'foto_pelanggan_unggah',
      'foto_pelanggan_ganti', 'foto_pelanggan_baca']),
    ('04_data_salesman', 'Menu Data Salesman',
     ['salesman', 'salesman_saya', 'buat_salesman_dari_pengguna', 'samakan_nama_salesman']),
    ('05_pesanan_pembelian', 'Menu Pesanan Pembelian',
     ['pesanan_pembelian', 'pesanan_pembelian_item', 'simpan_pesanan_pembelian', 'batalkan_pesanan_pembelian']),
    ('06_pembelian', 'Menu Pembelian (penerimaan barang dari supplier)', ['pembelian', 'pembelian_item']),
    ('07_penjualan', 'Menu Penjualan (faktur; fungsi simpan/hapus transaksi dipakai Pembelian juga)',
     ['penjualan', 'penjualan_item', 'simpan_transaksi', 'hapus_transaksi']),
    ('08_retur', 'Menu Retur (retur penjualan & pembelian)',
     ['retur_penjualan', 'retur_penjualan_item', 'retur_pembelian', 'retur_pembelian_item',
      'simpan_retur', 'hapus_retur']),
    ('09_stok_barang', 'Menu Stok Barang (kartu stok / mutasi, penyesuaian stok)',
     ['mutasi_stok', 'sesuaikan_stok']),
    ('10_kunjungan_sales', 'Menu Kunjungan Sales (check-in/out GPS, foto selfie)',
     ['kunjungan', 'kunjungan_aktivitas', 'check_in_kunjungan', 'check_out_kunjungan',
      'tambah_aktivitas_kunjungan', 'bantu_check_out_kunjungan', 'jarak_meter', 'foto-kunjungan',
      'foto_kunjungan_unggah', 'foto_kunjungan_ganti', 'foto_kunjungan_baca']),
    ('11_pesanan_sales', 'Menu Pesanan Sales',
     ['pesanan_penjualan', 'pesanan_penjualan_item', 'simpan_pesanan_penjualan', 'buka_pesanan']),
    ('12_penagihan', 'Menu Penagihan (piutang yang ditagih sales)',
     ['penagihan', 'nilai_piutang', 'sisa_tagihan', '_cek_lunas_penagihan', 'catat_penagihan',
      'periksa_penagihan']),
    ('13_pengaturan', 'Menu Pengaturan (profil toko & faktur)', ['pengaturan_toko']),
    ('14_realtime', 'Realtime: data dari HP sales langsung muncul di web (semua menu)', []),
]

# File yang seluruh isinya milik satu halaman.
FILE_TETAP = {'schema.sql': 2, 'satuan_barang_ringkas.sql': 2, 'pengaturan.sql': 13,
              'penagihan.sql': 12, 'realtime.sql': 14}
# Halaman cadangan kalau sebuah perintah tidak menyebut nama yang dikenal.
FILE_CADANGAN = {'pelanggan.sql': 3, 'supplier.sql': 1, 'transaksi.sql': 7, 'pengguna.sql': 0,
                 'sales.sql': 11, 'retur.sql': 8}

NAMA = {}
for i, (_, _, nama) in enumerate(HALAMAN):
    for n in nama:
        NAMA[n] = i
POLA_NAMA = re.compile(r"(?<![A-Za-z0-9_])(" + '|'.join(sorted(map(re.escape, NAMA), key=len, reverse=True))
                       + r")(?![A-Za-z0-9_])")
POLA_FUNGSI = re.compile(r'^\s*(?:create\s+or\s+replace|create|drop)\s+function\s+(?:if\s+exists\s+)?public\.(\w+)',
                         re.I | re.M)
POLA_HAK_FUNGSI = re.compile(r'^\s*(?:grant|revoke)\b.*?\bon\s+function\s+public\.(\w+)', re.I | re.S)


def pecah_perintah(teks):
    """Memecah SQL menjadi perintah utuh (komentar di atasnya ikut), memperhatikan $$...$$."""
    hasil, buf, dalam_dolar = [], [], False
    for baris in teks.splitlines():
        buf.append(baris)
        tanpa_komentar = baris.split('--')[0] if not dalam_dolar else baris
        dalam_dolar ^= tanpa_komentar.count('$$') % 2 == 1
        if not dalam_dolar and tanpa_komentar.rstrip().endswith(';'):
            hasil.append('\n'.join(buf).strip('\n'))
            buf = []
    sisa = '\n'.join(buf).strip()
    if sisa:
        hasil.append(sisa)
    return hasil


def tanpa_komentar(perintah):
    return '\n'.join(b for b in perintah.splitlines() if not b.lstrip().startswith('--'))


def halaman_untuk(perintah, file):
    if file in FILE_TETAP:
        return FILE_TETAP[file]
    isi = tanpa_komentar(perintah)
    if not isi.strip():
        return None  # hanya komentar
    m = POLA_FUNGSI.search(isi) or POLA_HAK_FUNGSI.search(isi)
    if m and m.group(1) in NAMA:
        return NAMA[m.group(1)]
    disebut = [NAMA[n] for n in POLA_NAMA.findall(isi.split('$$')[0] if '$$' in isi else isi)]
    if disebut:
        return max(disebut)  # halaman paling akhir yang dipakai, supaya tabelnya sudah ada
    return FILE_CADANGAN.get(file, 0)


def main():
    kelompok = [[] for _ in HALAMAN]
    for file in SUMBER:
        teks = (FOLDER / file).read_text(encoding='utf-8')
        komentar_tertunda = []
        for p in pecah_perintah(teks):
            h = halaman_untuk(p, file)
            if h is None:
                komentar_tertunda.append(p)
                continue
            blok = '\n'.join(komentar_tertunda + [p])
            komentar_tertunda = []
            kelompok[h].append((file, blok))
    TUJUAN.mkdir(exist_ok=True)
    for lama in TUJUAN.glob('*.sql'):
        lama.unlink()
    for i, ((nama, judul, _), isi) in enumerate(zip(HALAMAN, kelompok)):
        baris = [
            f'-- {judul.upper()}',
            '-- Dibuat otomatis oleh tool/pecah_sql_per_halaman.py dari file SQL di supabase/;',
            '-- ubah file aslinya lalu jalankan ulang tool tersebut. Aman dijalankan ulang.',
            '-- Database baru: jalankan file per_halaman berurutan mulai 00. Isi semua file',
            '-- ini sama dengan jalankan_semua.sql + schema.sql.',
            '',
        ]
        file_lalu = None
        for file, blok in isi:
            if file != file_lalu:
                baris += ['', f'-- ---------------------------------------------- dari {file}']
                file_lalu = file
            baris += [blok, '']
        if i == len(HALAMAN) - 1 or any('notify pgrst' in b for _, b in isi):
            pass
        (TUJUAN / f'{nama}.sql').write_text('\n'.join(baris).rstrip() + "\n\nnotify pgrst, 'reload schema';\n",
                                            encoding='utf-8')
        print(f'{nama}.sql  ({sum(b.count(chr(10)) + 1 for _, b in isi)} baris, {len(isi)} perintah)')


if __name__ == '__main__':
    main()
