"""Membuat ERD Sinar Sehati (sesuai skema revisi di folder supabase/) dalam dua bentuk:
  * docs/erd_sinar_sehati.png      gambar siap tempel ke skripsi
  * docs/erd_sinar_sehati.drawio   bisa dibuka & diedit di app.diagrams.net

Jalankan ulang setiap kali struktur tabel berubah:
    python tool/buat_erd.py
"""

from pathlib import Path
from xml.sax.saxutils import escape

from PIL import Image, ImageDraw, ImageFont

TS = 'TIMESTAMPTZ'

# (nama tabel, [(kunci, kolom, tipe)]); kunci: 'PK', 'FK', 'PK,FK' atau ''
TABEL = {
    'pengguna': [('PK,FK', 'id', 'UUID'), ('', 'email', 'VARCHAR(150)'), ('', 'nama', 'VARCHAR(100)'),
                 ('', 'role', 'VARCHAR(10)'), ('', 'aktif', 'BOOLEAN'), ('', 'dibuat_pada', TS),
                 ('', 'diubah_pada', TS)],
    'barang': [('PK', 'kode', 'VARCHAR(20)'), ('', 'nama', 'VARCHAR(150)'), ('', 'kategori', 'VARCHAR(50)'),
               ('', 'satuan', 'VARCHAR(20)'), ('', 'stok', 'INTEGER'), ('', 'min_stok', 'INTEGER'),
               ('', 'harga_beli', 'NUMERIC(14,2)'), ('', 'hpp_rata', 'NUMERIC(14,2)'),
               ('', 'harga_jual', 'NUMERIC(14,2)'), ('', 'isi_kotak', 'SMALLINT'), ('', 'isi_dus', 'SMALLINT'),
               ('', 'garansi_bulan', 'SMALLINT'), ('', 'grup', 'VARCHAR(100)'), ('', 'item', 'VARCHAR(100)'),
               ('', 'isi_pack_1', 'SMALLINT'), ('', 'isi_pack_2', 'SMALLINT'), ('', 'catatan', 'TEXT'),
               ('', 'halaman', 'SMALLINT'), ('', 'no_urut', 'SMALLINT'), ('', 'dibuat_pada', TS),
               ('', 'diubah_pada', TS)],
    'pelanggan': [('PK', 'kode', 'VARCHAR(10)'), ('', 'nama', 'VARCHAR(100)'), ('', 'telepon', 'VARCHAR(20)'),
                  ('', 'alamat', 'TEXT'), ('', 'daerah', 'VARCHAR(50)'), ('', 'lat', 'DOUBLE PRECISION'),
                  ('', 'lng', 'DOUBLE PRECISION'), ('', 'dibuat_pada', TS), ('', 'diubah_pada', TS)],
    'supplier': [('PK', 'kode', 'VARCHAR(10)'), ('', 'nama', 'VARCHAR(100)'), ('', 'telepon', 'VARCHAR(20)'),
                 ('', 'alamat', 'TEXT'), ('', 'daerah', 'VARCHAR(50)'), ('', 'dibuat_pada', TS),
                 ('', 'diubah_pada', TS)],
    'penjualan': [('PK', 'kode', 'VARCHAR(10)'), ('', 'tanggal', 'DATE'), ('FK', 'kode_pelanggan', 'VARCHAR(10)'),
                  ('', 'status', 'VARCHAR(10)'), ('', 'catatan', 'TEXT'), ('', 'daerah', 'VARCHAR(50)'),
                  ('', 'diskon', 'NUMERIC(14,2)'), ('FK', 'dibuat_oleh', 'UUID'), ('', 'dibuat_pada', TS),
                  ('', 'diubah_pada', TS)],
    'penjualan_item': [('PK', 'id', 'BIGINT'), ('FK', 'kode_penjualan', 'VARCHAR(10)'), ('', 'urutan', 'SMALLINT'),
                       ('FK', 'kode_barang', 'VARCHAR(20)'), ('', 'satuan', 'VARCHAR(20)'), ('', 'isi', 'SMALLINT'),
                       ('', 'qty', 'INTEGER'), ('', 'harga', 'NUMERIC(14,2)'), ('', 'diskon', 'NUMERIC(5,2)'),
                       ('', 'harga_pokok', 'NUMERIC(14,2)'), ('', 'garansi_sampai', 'DATE')],
    'pembelian': [('PK', 'kode', 'VARCHAR(10)'), ('', 'tanggal', 'DATE'), ('FK', 'kode_supplier', 'VARCHAR(10)'),
                  ('', 'status', 'VARCHAR(10)'), ('', 'catatan', 'TEXT'), ('', 'daerah', 'VARCHAR(50)'),
                  ('', 'diskon', 'NUMERIC(14,2)'), ('FK', 'dibuat_oleh', 'UUID'), ('', 'dibuat_pada', TS),
                  ('', 'diubah_pada', TS)],
    'pembelian_item': [('PK', 'id', 'BIGINT'), ('FK', 'kode_pembelian', 'VARCHAR(10)'), ('', 'urutan', 'SMALLINT'),
                       ('FK', 'kode_barang', 'VARCHAR(20)'), ('', 'satuan', 'VARCHAR(20)'), ('', 'isi', 'SMALLINT'),
                       ('', 'qty', 'INTEGER'), ('', 'harga', 'NUMERIC(14,2)'), ('', 'diskon', 'NUMERIC(5,2)')],
    'mutasi_stok': [('PK', 'id', 'BIGINT'), ('', 'tanggal', TS), ('FK', 'kode_barang', 'VARCHAR(20)'),
                    ('', 'perubahan', 'INTEGER'), ('', 'stok_akhir', 'INTEGER'), ('', 'keterangan', 'VARCHAR(255)'),
                    ('FK', 'dibuat_oleh', 'UUID')],
    'kunjungan': [('PK', 'kode', 'VARCHAR(10)'), ('FK', 'sales_id', 'UUID'), ('FK', 'kode_pelanggan', 'VARCHAR(10)'),
                  ('', 'check_in', TS), ('', 'check_out', TS), ('', 'lat_in', 'DOUBLE PRECISION'),
                  ('', 'lng_in', 'DOUBLE PRECISION'), ('', 'lat_out', 'DOUBLE PRECISION'),
                  ('', 'lng_out', 'DOUBLE PRECISION'), ('', 'catatan', 'TEXT'), ('', 'dibuat_pada', TS)],
    'kunjungan_aktivitas': [('PK', 'id', 'BIGINT'), ('FK', 'kode_kunjungan', 'VARCHAR(10)'), ('', 'waktu', TS),
                            ('', 'keterangan', 'TEXT')],
    'pesanan_sales': [('PK', 'kode', 'VARCHAR(10)'), ('FK', 'sales_id', 'UUID'),
                      ('FK', 'kode_pelanggan', 'VARCHAR(10)'), ('', 'tanggal', TS), ('', 'status', 'VARCHAR(10)'),
                      ('', 'catatan', 'TEXT'), ('', 'diskon', 'NUMERIC(14,2)'), ('FK', 'kode_kunjungan', 'VARCHAR(10)'),
                      ('FK', 'kode_penjualan', 'VARCHAR(10)'), ('FK', 'diproses_oleh', 'UUID'),
                      ('', 'dibuat_pada', TS), ('', 'diubah_pada', TS)],
    'pesanan_sales_item': [('PK', 'id', 'BIGINT'), ('FK', 'kode_pesanan', 'VARCHAR(10)'), ('', 'urutan', 'SMALLINT'),
                           ('FK', 'kode_barang', 'VARCHAR(20)'), ('', 'satuan', 'VARCHAR(20)'),
                           ('', 'isi', 'SMALLINT'), ('', 'qty', 'INTEGER'), ('', 'harga', 'NUMERIC(14,2)'),
                           ('', 'diskon', 'NUMERIC(5,2)')],
    'pengaturan_toko': [('PK', 'id', 'SMALLINT'), ('', 'nama', 'VARCHAR(100)'), ('', 'alamat', 'TEXT'),
                        ('', 'telepon', 'VARCHAR(20)'), ('', 'email', 'VARCHAR(150)'), ('', 'faktur', 'JSONB'),
                        ('', 'diubah_pada', TS)],
    'retur_penjualan': [('PK', 'kode', 'VARCHAR(10)'), ('FK', 'kode_penjualan', 'VARCHAR(10)'),
                        ('', 'tanggal', 'DATE'), ('', 'ke_stok', 'BOOLEAN'), ('', 'catatan', 'TEXT'),
                        ('FK', 'dibuat_oleh', 'UUID'), ('', 'dibuat_pada', TS)],
    'retur_penjualan_item': [('PK', 'id', 'BIGINT'), ('FK', 'kode_retur', 'VARCHAR(10)'),
                             ('FK', 'id_penjualan_item', 'BIGINT'), ('', 'qty', 'INTEGER'),
                             ('', 'harga', 'NUMERIC(14,2)')],
    'retur_pembelian': [('PK', 'kode', 'VARCHAR(10)'), ('FK', 'kode_pembelian', 'VARCHAR(10)'),
                        ('', 'tanggal', 'DATE'), ('', 'catatan', 'TEXT'), ('FK', 'dibuat_oleh', 'UUID'),
                        ('', 'dibuat_pada', TS)],
    'retur_pembelian_item': [('PK', 'id', 'BIGINT'), ('FK', 'kode_retur', 'VARCHAR(10)'),
                             ('FK', 'id_pembelian_item', 'BIGINT'), ('', 'qty', 'INTEGER'),
                             ('', 'harga', 'NUMERIC(14,2)')],
}

# ------------------------------------------------------------------ Tata letak
W, HEAD, ROW = 360, 34, 27
KIRI = 120                                   # celah di kiri kolom pertama
GUTTER = [190, 210, 250, 230, 270, 110]      # lebar celah sesudah kolom ke-i
KOL_X = [40 + KIRI]
for g in GUTTER[:-1]:
    KOL_X.append(KOL_X[-1] + W + g)
# Kiri: sisi pembelian; tengah: barang & pengguna; kanan: sisi penjualan & sales.
POSISI = {  # tabel: (kolom, y)
    'supplier': (0, 250), 'pembelian': (0, 560), 'retur_pembelian': (0, 960),
    'pengaturan_toko': (0, 1260),
    'pembelian_item': (1, 560), 'retur_pembelian_item': (1, 990),
    'barang': (2, 250), 'mutasi_stok': (2, 940), 'pengguna': (2, 1250),
    'penjualan_item': (3, 610), 'retur_penjualan_item': (3, 1010),
    'penjualan': (4, 560), 'retur_penjualan': (4, 960), 'pelanggan': (4, 1280),
    'pesanan_sales_item': (5, 250), 'pesanan_sales': (5, 600), 'kunjungan': (5, 1030),
    'kunjungan_aktivitas': (5, 1430),
}
BAWAH = 1640  # lajur mendatar di bawah semua tabel (untuk relasi yang melintasi kolom)

# (induk, kolom PK, anak, kolom FK, label, jalur)
# jalur: None = otomatis (kolom bersebelahan / sekolom), 'kiri'/'kanan' untuk tabel sekolom,
#        ('lajur', y) = lewat lajur mendatar y (melintasi kolom di antaranya)
RELASI = [
    # Pembelian
    ('supplier', 'kode', 'pembelian', 'kode_supplier', 'memasok', 'kiri'),
    ('pembelian', 'kode', 'pembelian_item', 'kode_pembelian', 'memiliki', None),
    ('pembelian', 'kode', 'retur_pembelian', 'kode_pembelian', 'diretur', 'kiri'),
    ('retur_pembelian', 'kode', 'retur_pembelian_item', 'kode_retur', 'memiliki', None),
    ('pembelian_item', 'id', 'retur_pembelian_item', 'id_pembelian_item', 'diretur', 'kanan'),
    # Barang
    ('barang', 'kode', 'pembelian_item', 'kode_barang', 'dibeli', None),
    ('barang', 'kode', 'penjualan_item', 'kode_barang', 'dijual', None),
    ('barang', 'kode', 'mutasi_stok', 'kode_barang', 'dicatat', 'kiri'),
    ('barang', 'kode', 'pesanan_sales_item', 'kode_barang', 'dipesan', ('lajur', 205)),
    # Penjualan
    ('penjualan', 'kode', 'penjualan_item', 'kode_penjualan', 'memiliki', None),
    ('penjualan', 'kode', 'retur_penjualan', 'kode_penjualan', 'diretur', 'kiri'),
    ('retur_penjualan', 'kode', 'retur_penjualan_item', 'kode_retur', 'memiliki', None),
    ('penjualan_item', 'id', 'retur_penjualan_item', 'id_penjualan_item', 'diretur', 'kanan'),
    ('pelanggan', 'kode', 'penjualan', 'kode_pelanggan', 'membeli', 'kiri'),
    ('penjualan', 'kode', 'pesanan_sales', 'kode_penjualan', 'hasil proses', None),
    # Sales
    ('pelanggan', 'kode', 'pesanan_sales', 'kode_pelanggan', 'memesan', None),
    ('pelanggan', 'kode', 'kunjungan', 'kode_pelanggan', 'dikunjungi', None),
    ('pesanan_sales', 'kode', 'pesanan_sales_item', 'kode_pesanan', 'memiliki', 'kanan'),
    ('kunjungan', 'kode', 'pesanan_sales', 'kode_kunjungan', 'menghasilkan', 'kanan'),
    ('kunjungan', 'kode', 'kunjungan_aktivitas', 'kode_kunjungan', 'memiliki', 'kanan'),
    # Pengguna (pencatat transaksi & sales)
    ('pengguna', 'id', 'mutasi_stok', 'dibuat_oleh', 'mengubah', 'kiri'),
    ('pengguna', 'id', 'pembelian', 'dibuat_oleh', 'mencatat', ('lajur', BAWAH)),
    ('pengguna', 'id', 'retur_pembelian', 'dibuat_oleh', 'mencatat', ('lajur', BAWAH + 22)),
    ('pengguna', 'id', 'penjualan', 'dibuat_oleh', 'mencatat', ('lajur', BAWAH + 44)),
    ('pengguna', 'id', 'retur_penjualan', 'dibuat_oleh', 'mencatat', ('lajur', BAWAH + 66)),
    ('pengguna', 'id', 'kunjungan', 'sales_id', 'melakukan', ('lajur', BAWAH + 88)),
    ('pengguna', 'id', 'pesanan_sales', 'sales_id', 'mengambil', ('lajur', BAWAH + 110)),
    ('pengguna', 'id', 'pesanan_sales', 'diproses_oleh', 'memproses', ('lajur', BAWAH + 132)),
]


def tinggi(t):
    return HEAD + ROW * len(TABEL[t])


def x_tabel(t):
    return KOL_X[POSISI[t][0]]


def y_baris(t, kolom):
    for i, (_, k, _) in enumerate(TABEL[t]):
        if k == kolom:
            return POSISI[t][1] + HEAD + ROW * i + ROW / 2
    raise KeyError((t, kolom))


def celah(i):
    """Rentang x celah sesudah kolom i (-1 = sebelum kolom 0)."""
    if i < 0:
        return 40, KOL_X[0]
    kiri = KOL_X[i] + W
    return kiri, kiri + GUTTER[i]


# -------------------------------------------------------------------- Jalur
def rancang_jalur():
    """Setiap relasi -> daftar titik (titik pertama di induk, terakhir di anak) + celah yang dipakai."""
    rancangan = []
    for induk, pk, anak, fk, label, jalur in RELASI:
        ci, ca = POSISI[induk][0], POSISI[anak][0]
        yi, ya = y_baris(induk, pk), y_baris(anak, fk)
        if ci == ca:
            g = ci - 1 if jalur == 'kiri' else ci
            sisi = x_tabel(induk) if jalur == 'kiri' else x_tabel(induk) + W
            rancangan.append(dict(r=(induk, anak, label), segmen=[(g, yi, ya)],
                                  ujung=((sisi, yi), (sisi, ya)), lajur=None))
            continue
        kanan = ca > ci
        xi = x_tabel(induk) + (W if kanan else 0)
        xa = x_tabel(anak) + (0 if kanan else W)
        gi = ci if kanan else ci - 1
        ga = ca - 1 if kanan else ca
        if gi == ga:
            rancangan.append(dict(r=(induk, anak, label), segmen=[(gi, yi, ya)],
                                  ujung=((xi, yi), (xa, ya)), lajur=None))
        else:
            ly = jalur[1]
            rancangan.append(dict(r=(induk, anak, label), segmen=[(gi, yi, ly), (ga, ly, ya)],
                                  ujung=((xi, yi), (xa, ya)), lajur=ly))
    # Bagi posisi x lajur tegak di setiap celah supaya tidak saling menimpa.
    per_celah = {}
    for n, r in enumerate(rancangan):
        for s, (g, y1, y2) in enumerate(r['segmen']):
            per_celah.setdefault(g, []).append((min(y1, y2), n, s))
    posisi_x = {}
    for g, daftar in per_celah.items():
        a, b = celah(g)
        daftar.sort()
        langkah = (b - a) / (len(daftar) + 1)
        for k, (_, n, s) in enumerate(daftar):
            posisi_x[(n, s)] = a + langkah * (k + 1)
    for n, r in enumerate(rancangan):
        (x0, y0), (x1, y1) = r['ujung']
        titik = [(x0, y0)]
        if len(r['segmen']) == 1:
            cx = posisi_x[(n, 0)]
            titik += [(cx, y0), (cx, y1)]
        else:
            c1, c2 = posisi_x[(n, 0)], posisi_x[(n, 1)]
            titik += [(c1, y0), (c1, r['lajur']), (c2, r['lajur']), (c2, y1)]
        titik.append((x1, y1))
        r['titik'] = titik
    return rancangan


# ---------------------------------------------------------------------- PNG
S = 2  # skala gambar (tajam saat dicetak)
HITAM, ABU, GARIS = (34, 34, 34), (85, 85, 85), (51, 51, 51)
EMAS, KEPALA, BIRU = (180, 83, 9), (217, 217, 217), (218, 232, 252)
LABEL = (90, 90, 90)


def huruf(ukuran, tebal=False):
    nama = 'arialbd.ttf' if tebal else 'arial.ttf'
    return ImageFont.truetype(f'C:/Windows/Fonts/{nama}', int(ukuran * S))


def gambar_png(rancangan, tujuan):
    lebar = KOL_X[-1] + W + GUTTER[-1]
    tinggi_img = max([POSISI[t][1] + tinggi(t) for t in TABEL]
                     + [y for _, _, _, _, _, j in RELASI if isinstance(j, tuple) for y in [j[1]]]) + 60
    img = Image.new('RGB', (int(lebar * S), int(tinggi_img * S)), 'white')
    d = ImageDraw.Draw(img)
    p = lambda v: v * S  # noqa: E731

    # Judul & keterangan
    judul = 'Entity Relationship Diagram Sistem Informasi Pembelian, Penjualan, Persediaan dan Salesman di Toko Sinar Sehati'
    f = huruf(30, True)
    d.text((p(lebar / 2), p(40)), judul, font=f, fill=HITAM, anchor='mm')
    f = huruf(17)
    fb = huruf(17, True)
    x, y = 300, 95
    for teks, warna, tebal in [('Keterangan:', HITAM, True), ('   PK', EMAS, True), (' Primary Key', HITAM, False),
                               ('      FK', EMAS, True), (' Foreign Key', HITAM, False),
                               ('      TIMESTAMPTZ = TIMESTAMP WITH TIME ZONE', HITAM, False)]:
        fnt = fb if tebal else f
        d.text((p(x), p(y)), teks, font=fnt, fill=warna, anchor='lm')
        x += d.textlength(teks, font=fnt) / S
    x += 40
    d.line([p(x + 30), p(y), p(x + 90), p(y)], fill=GARIS, width=S * 2)
    penanda(d, (x + 30, y), 'kanan', satu=True)
    penanda(d, (x + 90, y), 'kiri', satu=False)
    d.text((p(x + 105), p(y)), ': relasi FOREIGN KEY, satu (1) ke banyak (0..N)', font=f, fill=HITAM, anchor='lm')

    # Garis relasi (di bawah tabel)
    for r in rancangan:
        pts = [(p(a), p(b)) for a, b in r['titik']]
        d.line(pts, fill=GARIS, width=int(1.6 * S), joint='curve')
        (x0, y0), (x1, y1) = r['titik'][0], r['titik'][-1]
        penanda(d, (x0, y0), 'kanan' if r['titik'][1][0] > x0 else 'kiri', satu=True)
        penanda(d, (x1, y1), 'kiri' if r['titik'][-2][0] < x1 else 'kanan', satu=False)

    # Tabel
    fj, fk, fn, ft = huruf(16, True), huruf(14, True), huruf(14.5), huruf(14)
    for t, kolom in TABEL.items():
        x0, y0 = x_tabel(t), POSISI[t][1]
        d.rectangle([p(x0), p(y0), p(x0 + W), p(y0 + tinggi(t))], fill='white', outline=GARIS, width=S * 2)
        d.rectangle([p(x0), p(y0), p(x0 + W), p(y0 + HEAD)], fill=BIRU if t == 'pengguna' else KEPALA,
                    outline=GARIS, width=S * 2)
        d.text((p(x0 + W / 2), p(y0 + HEAD / 2)), t, font=fj, fill=HITAM, anchor='mm')
        for i, (kunci, nama, tipe) in enumerate(kolom):
            yy = y0 + HEAD + ROW * i
            if i % 2 == 0:
                d.rectangle([p(x0 + 1), p(yy), p(x0 + W - 1), p(yy + ROW)], fill=(249, 249, 249))
            tengah = yy + ROW / 2
            if kunci:
                d.text((p(x0 + 8), p(tengah)), kunci, font=fk, fill=EMAS, anchor='lm')
            d.text((p(x0 + 62), p(tengah)), nama, font=fk if 'PK' in kunci else fn, fill=HITAM, anchor='lm')
            d.text((p(x0 + 200), p(tengah)), tipe, font=ft, fill=ABU, anchor='lm')
        d.rectangle([p(x0), p(y0), p(x0 + W), p(y0 + tinggi(t))], outline=GARIS, width=S * 2)

    # Label relasi di tengah lajur tegak pertama
    fl = huruf(13.5, True)
    for r in rancangan:
        pts = r['titik']
        tegak = [(pts[i], pts[i + 1]) for i in range(len(pts) - 1) if pts[i][0] == pts[i + 1][0]]
        (ax, ay), (bx, by) = max(tegak, key=lambda s: abs(s[0][1] - s[1][1]))
        tx, ty = ax, (ay + by) / 2
        teks = r['r'][2]
        lw = d.textlength(teks, font=fl) / S
        d.rectangle([p(tx - lw / 2 - 4), p(ty - 10), p(tx + lw / 2 + 4), p(ty + 10)], fill='white')
        d.text((p(tx), p(ty)), teks, font=fl, fill=LABEL, anchor='mm')
    img.save(tujuan, dpi=(300, 300))


def penanda(d, titik, arah, satu):
    """Notasi crow's foot. arah = ke mana garis keluar dari tabel."""
    x, y = titik
    k = 1 if arah == 'kanan' else -1
    w = int(1.6 * S)
    if satu:  # satu dan hanya satu: dua garis tegak
        for dx in (10, 16):
            d.line([(x + k * dx) * S, (y - 7) * S, (x + k * dx) * S, (y + 7) * S], fill=GARIS, width=w)
    else:  # nol atau banyak: kaki gagak + lingkaran
        for dy in (-8, 0, 8):
            d.line([x * S, (y + dy) * S, (x + k * 14) * S, y * S], fill=GARIS, width=w)
        cx = x + k * 21
        d.ellipse([(cx - 5) * S, (y - 5) * S, (cx + 5) * S, (y + 5) * S], fill='white', outline=GARIS, width=w)


# ------------------------------------------------------------------- drawio
def tulis_drawio(rancangan, tujuan):
    sel = []
    nid = [1]

    def baru():
        nid[0] += 1
        return f'c{nid[0]}'

    id_baris = {}
    gaya_teks = ('shape=partialRectangle;connectable=0;fillColor=none;top=0;left=0;bottom=0;right=0;'
                 'overflow=hidden;whiteSpace=wrap;html=1;fontSize=11;')
    for t, kolom in TABEL.items():
        tid = baru()
        warna = '#dae8fc' if t == 'pengguna' else '#d9d9d9'
        sel.append(f'<mxCell id="{tid}" value="{t}" style="shape=table;startSize={HEAD};container=1;collapsible=0;'
                   f'childLayout=tableLayout;fixedRows=1;rowLines=0;fontStyle=1;align=center;resizeLast=1;html=1;'
                   f'fillColor={warna};strokeColor=#333333;fontSize=13;" vertex="1" parent="1">'
                   f'<mxGeometry x="{x_tabel(t)}" y="{POSISI[t][1]}" width="{W}" height="{tinggi(t)}" '
                   f'as="geometry"/></mxCell>')
        for i, (kunci, nama, tipe) in enumerate(kolom):
            rid = baru()
            id_baris[(t, nama)] = rid
            sel.append(f'<mxCell id="{rid}" value="" style="shape=tableRow;horizontal=0;startSize=0;swimlaneHead=0;'
                       f'swimlaneBody=0;fillColor=none;collapsible=0;dropTarget=0;points=[[0,0.5],[1,0.5]];'
                       f'portConstraint=eastwest;top=0;left=0;right=0;bottom=0;strokeColor=#333333;html=1;" '
                       f'vertex="1" parent="{tid}"><mxGeometry y="{HEAD + ROW * i}" width="{W}" height="{ROW}" '
                       f'as="geometry"/></mxCell>')
            for nilai, x, lebar, gaya in [
                (kunci, 0, 55, 'fontStyle=1;fontColor=#b45309;'),
                (nama, 55, 145, 'align=left;spacingLeft=4;' + ('fontStyle=1;' if 'PK' in kunci else '')),
                (tipe, 200, W - 200, 'align=left;spacingLeft=4;fontColor=#555555;'),
            ]:
                sel.append(f'<mxCell id="{baru()}" value="{escape(nilai)}" style="{gaya_teks}{gaya}" vertex="1" '
                           f'parent="{rid}"><mxGeometry x="{x}" width="{lebar}" height="{ROW}" as="geometry">'
                           f'<mxRectangle width="{lebar}" height="{ROW}" as="alternateBounds"/></mxGeometry></mxCell>')
    for r, (induk, pk, anak, fk, label, _) in zip(rancangan, RELASI):
        titik = ''.join(f'<mxPoint x="{x}" y="{y}"/>' for x, y in r['titik'][1:-1])
        sel.append(f'<mxCell id="{baru()}" value="{escape(label)}" style="edgeStyle=orthogonalEdgeStyle;fontSize=11;'
                   f'html=1;endArrow=ERzeroToMany;startArrow=ERmandOne;endFill=0;startFill=0;rounded=0;'
                   f'strokeColor=#333333;fontColor=#555555;labelBackgroundColor=#ffffff;" edge="1" parent="1" '
                   f'source="{id_baris[(induk, pk)]}" target="{id_baris[(anak, fk)]}"><mxGeometry relative="1" '
                   f'as="geometry"><Array as="points">{titik}</Array></mxGeometry></mxCell>')
    isi = ('<?xml version="1.0" encoding="UTF-8"?>\n<mxfile host="app.diagrams.net" type="device">\n'
           '  <diagram id="erd-sinar-sehati" name="ERD Sinar Sehati">\n'
           '    <mxGraphModel grid="1" gridSize="10" guides="1" connect="1" arrows="1" page="0" math="0" shadow="0">\n'
           '      <root>\n        <mxCell id="0"/>\n        <mxCell id="1" parent="0"/>\n        '
           + '\n        '.join(sel) + '\n      </root>\n    </mxGraphModel>\n  </diagram>\n</mxfile>\n')
    Path(tujuan).write_text(isi, encoding='utf-8')


if __name__ == '__main__':
    docs = Path(__file__).resolve().parent.parent / 'docs'
    rancangan = rancang_jalur()
    gambar_png(rancangan, docs / 'erd_sinar_sehati.png')
    tulis_drawio(rancangan, docs / 'erd_sinar_sehati.drawio')
    print('ERD dibuat:', docs / 'erd_sinar_sehati.png', 'dan', docs / 'erd_sinar_sehati.drawio')
