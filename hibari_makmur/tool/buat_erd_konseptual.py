"""ERD KONSEPTUAL Sinar Sehati (notasi Chen): entitas, relasi, dan kardinalitas.

Berbeda dengan ERD fisik (buat_erd.py) yang menampilkan semua kolom & foreign key,
diagram ini hanya memodelkan konsep: entitas (persegi), relasi (belah ketupat,
kata kerja), dan kardinalitas (1, N, M). Rincian atribut ada di tabel struktur.
Relasi M:N (mis. Penjualan berisi Barang) menjadi tabel *_item di tahap fisik.

    python tool/buat_erd_konseptual.py   ->  docs/erd_konseptual.png
"""

from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

S = 3                       # skala gambar (tajam saat dicetak)
CW, RH = 285, 175           # jarak antar kolom / baris grid
X0, Y0 = 170, 300           # posisi kolom 0 / baris 0
EW, EH = 236, 72            # ukuran kotak entitas
DW, DH = 176, 84            # ukuran belah ketupat relasi
HITAM, GARIS, ABU = (30, 30, 30), (45, 45, 45), (95, 95, 95)
ISI_E, ISI_D = (222, 235, 250), (255, 243, 214)


def X(c):
    return X0 + c * CW


def Y(r):
    return Y0 + r * RH


# Entitas: nama -> (kolom, baris)
ENTITAS = {
    'Pengguna': (4, 0), 'Salesman': (6, 0), 'Kunjungan': (8, 0), 'Aktivitas\nKunjungan': (10, 0),
    'Pesanan\nPembelian': (2, 2), 'Pesanan\nPenjualan': (6, 2),
    'Supplier': (0, 3), 'Pelanggan': (8, 3),
    'Pembelian\n(Penerimaan)': (2, 4), 'Barang': (4, 4), 'Penjualan\n(Pengiriman)': (6, 4),
    'Retur\nPembelian': (2, 6), 'Retur\nPenjualan': (6, 6),
    'Mutasi Stok': (4, 7.9), 'Pengaturan\nToko': (0, 7.9),
}


def e(nama):
    c, r = ENTITAS[nama]
    return X(c), Y(r)


def sisi(nama, arah, geser=0):
    """Titik di sisi kotak entitas: 'atas', 'bawah', 'kiri', 'kanan' (+ geser sepanjang sisi)."""
    x, y = e(nama)
    return {'atas': (x + geser, y - EH / 2), 'bawah': (x + geser, y + EH / 2),
            'kiri': (x - EW / 2, y + geser), 'kanan': (x + EW / 2, y + geser)}[arah]


def sudut(c, r, arah):
    """Sudut belah ketupat relasi di grid (c, r)."""
    x, y = X(c), Y(r)
    return {'atas': (x, y - DH / 2), 'bawah': (x, y + DH / 2), 'kiri': (x - DW / 2, y), 'kanan': (x + DW / 2, y)}[arah]


def jalur(*titik):
    """Garis siku: antar titik berurutan; titik (x, None) / (None, y) melanjutkan sumbu sebelumnya."""
    hasil = [titik[0]]
    for t in titik[1:]:
        px, py = hasil[-1]
        hasil.append((px if t[0] is None else t[0], py if t[1] is None else t[1]))
    return hasil


# Relasi: (label, (c, r) belah ketupat, [jalur dari entitas A ke ketupat], kardinalitas A,
#          [jalur dari entitas B ke ketupat], kardinalitas B)
RELASI = []


def relasi(label, pos, jalur_a, kard_a, jalur_b, kard_b):
    RELASI.append((label, pos, jalur_a, kard_a, jalur_b, kard_b))


# --- akun & salesman
relasi('memiliki\nakun', (5, 0), [sisi('Pengguna', 'kanan'), sudut(5, 0, 'kiri')], '1',
       [sisi('Salesman', 'kiri'), sudut(5, 0, 'kanan')], '1')
relasi('melakukan', (7, 0), [sisi('Salesman', 'kanan'), sudut(7, 0, 'kiri')], '1',
       [sisi('Kunjungan', 'kiri'), sudut(7, 0, 'kanan')], 'N')
relasi('memiliki', (9, 0), [sisi('Kunjungan', 'kanan'), sudut(9, 0, 'kiri')], '1',
       [sisi('Aktivitas\nKunjungan', 'kiri'), sudut(9, 0, 'kanan')], 'N')
relasi('mencatat', (6, 1), [sisi('Salesman', 'bawah'), sudut(6, 1, 'atas')], '1',
       [sisi('Pesanan\nPenjualan', 'atas'), sudut(6, 1, 'bawah')], 'N')
relasi('memproses', (5, 1.5), jalur(sisi('Pengguna', 'bawah'), (None, Y(1.5)), sudut(5, 1.5, 'kiri')), '1',
       jalur(sisi('Pesanan\nPenjualan', 'atas', -100), (None, Y(1.5)), sudut(5, 1.5, 'kanan')), 'N')
relasi('menghasilkan', (7, 1.5), jalur(sisi('Kunjungan', 'bawah', -100), (None, Y(1.5)), sudut(7, 1.5, 'kanan')),
       '1', jalur(sisi('Pesanan\nPenjualan', 'atas', 100), (None, Y(1.5)), sudut(7, 1.5, 'kiri')), 'N')
relasi('dikunjungi', (8, 1.5), [sisi('Pelanggan', 'atas'), sudut(8, 1.5, 'bawah')], '1',
       [sisi('Kunjungan', 'bawah'), sudut(8, 1.5, 'atas')], 'N')

# --- pelanggan & penjualan
relasi('memesan', (7, 3), [sisi('Pelanggan', 'kiri'), sudut(7, 3, 'kanan')], '1',
       jalur(sisi('Pesanan\nPenjualan', 'bawah', 100), (None, Y(3)), sudut(7, 3, 'kiri')), 'N')
relasi('membeli', (7, 4), jalur(sisi('Pelanggan', 'bawah'), (None, Y(4)), sudut(7, 4, 'kanan')), '1',
       [sisi('Penjualan\n(Pengiriman)', 'kanan'), sudut(7, 4, 'kiri')], 'N')
relasi('dikirim', (6, 3), [sisi('Pesanan\nPenjualan', 'bawah'), sudut(6, 3, 'atas')], '1',
       [sisi('Penjualan\n(Pengiriman)', 'atas'), sudut(6, 3, 'bawah')], '1')
relasi('diretur', (6, 5), [sisi('Penjualan\n(Pengiriman)', 'bawah'), sudut(6, 5, 'atas')], '1',
       [sisi('Retur\nPenjualan', 'atas'), sudut(6, 5, 'bawah')], 'N')

# --- supplier & pembelian
relasi('dipesan\nke', (1, 2), jalur(sisi('Supplier', 'atas'), (None, Y(2)), sudut(1, 2, 'kiri')), '1',
       [sisi('Pesanan\nPembelian', 'kiri'), sudut(1, 2, 'kanan')], 'N')
relasi('memasok', (1, 4), jalur(sisi('Supplier', 'bawah'), (None, Y(4)), sudut(1, 4, 'kiri')), '1',
       [sisi('Pembelian\n(Penerimaan)', 'kiri'), sudut(1, 4, 'kanan')], 'N')
relasi('diterima', (2, 3), [sisi('Pesanan\nPembelian', 'bawah'), sudut(2, 3, 'atas')], '1',
       [sisi('Pembelian\n(Penerimaan)', 'atas'), sudut(2, 3, 'bawah')], 'N')
relasi('diretur', (2, 5), [sisi('Pembelian\n(Penerimaan)', 'bawah'), sudut(2, 5, 'atas')], '1',
       [sisi('Retur\nPembelian', 'atas'), sudut(2, 5, 'bawah')], 'N')

# --- barang (M:N dengan semua dokumen transaksi)
for (c, r, dok, label) in [(3, 2, 'Pesanan\nPembelian', 'berisi'), (3, 4, 'Pembelian\n(Penerimaan)', 'berisi'),
                           (3, 6, 'Retur\nPembelian', 'mengembalikan'), (5, 2, 'Pesanan\nPenjualan', 'berisi'),
                           (5, 4, 'Penjualan\n(Pengiriman)', 'berisi'), (5, 6, 'Retur\nPenjualan', 'mengembalikan')]:
    kiri = c < 4
    dok_sisi = sisi(dok, 'kanan' if kiri else 'kiri')
    sudut_dok = sudut(c, r, 'kiri' if kiri else 'kanan')
    sudut_brg = sudut(c, r, 'kanan' if kiri else 'kiri')
    if r == 4:
        jalur_brg = [sisi('Barang', 'kiri' if kiri else 'kanan'), sudut_brg]
    else:
        geser = (-40 if r < 4 else -100) * (1 if kiri else -1)
        sisi_brg = sisi('Barang', 'atas' if r < 4 else 'bawah', geser)
        jalur_brg = jalur(sisi_brg, (None, Y(r)), sudut_brg)
    relasi(label, (c, r), [dok_sisi, sudut_dok], 'M', jalur_brg, 'N')

relasi('dicatat', (4, 6.6), [sisi('Barang', 'bawah'), sudut(4, 6.6, 'atas')], '1',
       [sisi('Mutasi Stok', 'atas'), sudut(4, 6.6, 'bawah')], 'N')


def gambar(tujuan):
    lebar = X(10) + EW / 2 + 70
    tinggi = Y(7.9) + EH / 2 + 160
    img = Image.new('RGB', (int(lebar * S), int(tinggi * S)), 'white')
    d = ImageDraw.Draw(img)
    p = lambda pts: [(a * S, b * S) for a, b in pts]  # noqa: E731
    huruf = lambda n, b=False: ImageFont.truetype(  # noqa: E731
        f"C:/Windows/Fonts/{'arialbd' if b else 'arial'}.ttf", int(n * S))

    d.text((lebar / 2 * S, 50 * S), 'ERD Konseptual Sistem Informasi Toko Sinar Sehati',
           font=huruf(34, True), fill=HITAM, anchor='mm')

    # Keterangan
    fk = huruf(17)
    x, y = 260, 125
    d.rectangle(p([(x, y - 18), (x + 70, y + 18)]), fill=ISI_E, outline=GARIS, width=2 * S)
    d.text(((x + 85) * S, y * S), 'Entitas', font=fk, fill=HITAM, anchor='lm')
    x += 230
    d.polygon(p([(x, y - 22), (x + 45, y), (x, y + 22), (x - 45, y)]), fill=ISI_D, outline=GARIS)
    d.text(((x + 60) * S, y * S), 'Relasi (kata kerja)', font=fk, fill=HITAM, anchor='lm')
    x += 300
    d.text((x * S, y * S), '1 = satu,  N / M = banyak.   1:N satu ke banyak,  M:N banyak ke banyak '
           '(menjadi tabel *_item pada tahap fisik)', font=fk, fill=HITAM, anchor='lm')

    fd, fc = huruf(16, True), huruf(20, True)
    # Garis dulu
    for label, (c, r), ja, ka, jb, kb in RELASI:
        for jl, kard in ((ja, ka), (jb, kb)):
            d.line(p(jl), fill=GARIS, width=int(2.2 * S), joint='curve')
            # Kardinalitas dekat entitas, di samping segmen pertama.
            (x1, y1), (x2, y2) = jl[0], jl[1]
            dx, dy = (x2 > x1) - (x2 < x1), (y2 > y1) - (y2 < y1)
            tx, ty = x1 + dx * 24, y1 + dy * 24
            tx, ty = (tx, ty - 15) if dy == 0 else (tx + 15, ty)
            d.text((tx * S, ty * S), kard, font=fc, fill=(180, 40, 40), anchor='mm')
    # Belah ketupat relasi
    for label, (c, r), *_ in RELASI:
        x, y = X(c), Y(r)
        d.polygon(p([(x, y - DH / 2), (x + DW / 2, y), (x, y + DH / 2), (x - DW / 2, y)]),
                  fill=ISI_D, outline=GARIS)
        d.line(p([(x, y - DH / 2), (x + DW / 2, y), (x, y + DH / 2), (x - DW / 2, y), (x, y - DH / 2)]),
               fill=GARIS, width=int(2.2 * S))
        d.multiline_text((x * S, y * S), label, font=fd, fill=HITAM, anchor='mm', align='center', spacing=2 * S)
    # Entitas
    fe = huruf(19, True)
    for nama in ENTITAS:
        x, y = e(nama)
        d.rectangle(p([(x - EW / 2, y - EH / 2), (x + EW / 2, y + EH / 2)]), fill=ISI_E, outline=GARIS,
                    width=int(2.6 * S))
        d.multiline_text((x * S, y * S), nama, font=fe, fill=HITAM, anchor='mm', align='center', spacing=3 * S)
    img.save(tujuan, dpi=(300, 300))
    print(tujuan, img.size)


def tulis_drawio(tujuan):
    """File .drawio dengan posisi sama seperti PNG; garis tersambung ke entitas & relasi."""
    from xml.sax.saxutils import escape

    def teks(s):
        return escape(s.replace('\n', '<br>'), {'"': '&quot;'})

    sel, nid = [], [1]

    def baru():
        nid[0] += 1
        return f'c{nid[0]}'

    def kotak(id_, value, x, y, w, h, gaya):
        sel.append(f'<mxCell id="{id_}" value="{teks(value)}" style="{gaya}" vertex="1" parent="1">'
                   f'<mxGeometry x="{x:.1f}" y="{y:.1f}" width="{w}" height="{h}" as="geometry"/></mxCell>')

    lebar = X(10) + EW / 2 + 70
    kotak(baru(), 'ERD Konseptual Sistem Informasi Toko Sinar Sehati', 0, 25, lebar, 50,
          'text;html=1;align=center;verticalAlign=middle;fontSize=26;fontStyle=1;strokeColor=none;fillColor=none;')
    gaya_e = ('rounded=0;whiteSpace=wrap;html=1;fillColor=#DEEBFA;strokeColor=#2D2D2D;strokeWidth=2;'
              'fontStyle=1;fontSize=15;')
    gaya_d = 'rhombus;whiteSpace=wrap;html=1;fillColor=#FFF3D6;strokeColor=#2D2D2D;strokeWidth=2;fontStyle=1;fontSize=12;'
    # Keterangan
    kotak(baru(), '', 260, 107, 70, 36, gaya_e)
    kotak(baru(), 'Entitas', 345, 107, 80, 36, 'text;html=1;align=left;verticalAlign=middle;fontSize=14;')
    kotak(baru(), '', 445, 103, 90, 44, gaya_d)
    kotak(baru(), 'Relasi (kata kerja)', 550, 107, 150, 36, 'text;html=1;align=left;verticalAlign=middle;fontSize=14;')
    kotak(baru(), '1 = satu, N / M = banyak. 1:N satu ke banyak, M:N banyak ke banyak (menjadi tabel *_item pada '
          'tahap fisik)', 790, 107, 760, 36, 'text;html=1;align=left;verticalAlign=middle;fontSize=14;')

    id_e = {}
    for nama in ENTITAS:
        x, y = e(nama)
        id_e[nama] = baru()
        kotak(id_e[nama], nama, x - EW / 2, y - EH / 2, EW, EH, gaya_e)

    def titik_relatif(pt, cx, cy, w, h):
        return round((pt[0] - (cx - w / 2)) / w, 4), round((pt[1] - (cy - h / 2)) / h, 4)

    for label, (c, r), ja, ka, jb, kb in RELASI:
        did = baru()
        kotak(did, label, X(c) - DW / 2, Y(r) - DH / 2, DW, DH, gaya_d)
        for jl, kard in ((ja, ka), (jb, kb)):
            # Entitas mana yang punya titik awal garis ini.
            awal = jl[0]
            nama = min(ENTITAS, key=lambda n: abs(e(n)[0] - awal[0]) + abs(e(n)[1] - awal[1]))
            ex, ey = titik_relatif(awal, *e(nama), EW, EH)
            tx, ty = titik_relatif(jl[-1], X(c), Y(r), DW, DH)
            titik = ''.join(f'<mxPoint x="{px:.1f}" y="{py:.1f}"/>' for px, py in jl[1:-1])
            eid = baru()
            sel.append(
                f'<mxCell id="{eid}" value="" style="endArrow=none;html=1;rounded=0;strokeWidth=2;strokeColor=#2D2D2D;'
                f'exitX={ex};exitY={ey};exitDx=0;exitDy=0;entryX={tx};entryY={ty};entryDx=0;entryDy=0;" edge="1" '
                f'parent="1" source="{id_e[nama]}" target="{did}"><mxGeometry relative="1" as="geometry">'
                f'<Array as="points">{titik}</Array></mxGeometry></mxCell>')
            # Kardinalitas dekat entitas, sama seperti di PNG.
            (x1, y1), (x2, y2) = jl[0], jl[1]
            dx, dy = (x2 > x1) - (x2 < x1), (y2 > y1) - (y2 < y1)
            kx, ky = x1 + dx * 24, y1 + dy * 24
            kx, ky = (kx, ky - 15) if dy == 0 else (kx + 15, ky)
            kotak(baru(), kard, kx - 12, ky - 12, 24, 24,
                  'text;html=1;align=center;verticalAlign=middle;fontSize=16;fontStyle=1;fontColor=#B42828;')

    isi = ('<?xml version="1.0" encoding="UTF-8"?>\n<mxfile host="app.diagrams.net" type="device">\n'
           '  <diagram id="erd-konseptual" name="ERD Konseptual">\n'
           '    <mxGraphModel grid="1" gridSize="10" guides="1" connect="1" arrows="1" page="0" math="0" shadow="0">\n'
           '      <root>\n        <mxCell id="0"/>\n        <mxCell id="1" parent="0"/>\n        '
           + '\n        '.join(sel) + '\n      </root>\n    </mxGraphModel>\n  </diagram>\n</mxfile>\n')
    Path(tujuan).write_text(isi, encoding='utf-8')
    print(tujuan)


if __name__ == '__main__':
    docs = Path(__file__).resolve().parent.parent / 'docs'
    gambar(docs / 'erd_konseptual.png')
    tulis_drawio(docs / 'erd_konseptual.drawio')
