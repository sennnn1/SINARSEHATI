-- Data contoh kunjungan & pesanan sales, hanya untuk mencoba halaman
-- Pesanan Sales dan Kunjungan Sales di website sebelum aplikasi Android sales jadi.
-- Jalankan SETELAH sales.sql. Aman dijalankan ulang (kode yang sama dilewati).
-- Hapus kapan saja:  delete from public.kunjungan where kode like 'KJT%';
--                    delete from public.pesanan_penjualan where kode like 'PST%';
-- Kode 'KJT..' / 'PST..' tidak mengganggu nomor KJ00001 / PS00001 dari fungsi database.
--
-- Salesman contoh = salesman pertama di tabel salesman (dibuat otomatis dari akun
-- Sales); kalau belum ada, dibuat salesman SLST1. Outlet contoh didaftarkan ke Data
-- Pelanggan kalau belum ada.
--
-- Catatan: memproses pesanan mengurangi stok. Barang hasil impor Excel stoknya 0,
-- jadi tambah stoknya dulu (menu Pembelian atau tombol pensil di Stok Barang).

-- Outlet contoh (kode PLGT..) beserta titik lokasinya.
insert into public.pelanggan (kode, nama, daerah, lat, lng)
select v.kode, v.nama, v.daerah, v.lat, v.lng
from (values
  ('PLGT1', 'TOKO MAJU',   'Banda Aceh', 5.5483, 95.3238),
  ('PLGT2', 'TOKO BERKAH', 'Aceh Besar', 5.4800, 95.3500),
  ('PLGT3', 'UD SINAR',    'Banda Aceh', 5.5560, 95.3170)
) as v (kode, nama, daerah, lat, lng)
where not exists (select 1 from public.pelanggan p where lower(p.nama) = lower(v.nama))
on conflict (kode) do nothing;

insert into public.salesman (kode, nama, daerah)
select 'SLST1', 'Rina Lestari', 'Banda Aceh'
where not exists (select 1 from public.salesman);

with sales as (
  select kode from public.salesman order by kode limit 1
), outlet as (
  select (select kode from public.pelanggan where nama = 'TOKO MAJU' order by kode limit 1) as maju,
         (select kode from public.pelanggan where nama = 'TOKO BERKAH' order by kode limit 1) as berkah,
         (select kode from public.pelanggan where nama = 'UD SINAR' order by kode limit 1) as sinar
)
insert into public.kunjungan
  (kode, kode_salesman, kode_pelanggan, check_in, check_out, lat_in, lng_in, lat_out, lng_out, catatan)
select v.kode, (select kode from sales), v.plg, v.masuk, v.keluar, v.lat_in, v.lng_in, v.lat_out, v.lng_out, v.catatan
from outlet o, lateral (values
  ('KJT01', o.maju,
   now() - interval '3 days' + interval '9 hours', now() - interval '3 days' + interval '9 hours 42 minutes',
   5.5483, 95.3238, 5.5484, 95.3239, 'Stok batu grinda hampir habis, minta penawaran.'),
  ('KJT02', o.berkah,
   now() - interval '2 days' + interval '10 hours', now() - interval '2 days' + interval '10 hours 3 minutes',
   5.4800, 95.3500, 5.4800, 95.3500, ''),
  ('KJT03', o.sinar,
   now() - interval '1 day' + interval '13 hours', now() - interval '1 day' + interval '14 hours 15 minutes',
   5.5560, 95.3170, 5.5700, 95.3300, 'Check-out dari lokasi yang berbeda.'),
  ('KJT04', o.maju,
   now() - interval '25 minutes', null::timestamptz, 5.5483, 95.3238, null::double precision, null::double precision, '')
) as v (kode, plg, masuk, keluar, lat_in, lng_in, lat_out, lng_out, catatan)
on conflict (kode) do nothing;

insert into public.kunjungan_aktivitas (kode_kunjungan, waktu, keterangan)
select v.kode, k.check_in + v.menit * interval '1 minute', v.keterangan
from (values
  ('KJT01', 5,  'Cek stok di rak outlet'),
  ('KJT01', 15, 'Menawarkan batu grinda baru'),
  ('KJT01', 35, 'Mengambil pesanan PST01'),
  ('KJT02', 1,  'Bertemu pemilik outlet'),
  ('KJT03', 10, 'Menagih pembayaran'),
  ('KJT03', 50, 'Mengambil pesanan PST02'),
  ('KJT04', 2,  'Cek stok di rak outlet')
) as v (kode, menit, keterangan)
join public.kunjungan k on k.kode = v.kode
where not exists (select 1 from public.kunjungan_aktivitas a where a.kode_kunjungan = v.kode);

insert into public.pesanan_penjualan
  (kode, kode_salesman, kode_pelanggan, tanggal, status, catatan, diskon, kode_kunjungan)
select v.kode, k.kode_salesman, k.kode_pelanggan, v.tanggal, v.status, v.catatan, v.diskon, v.kunjungan
from (values
  ('PST01', 'KJT01', now() - interval '3 days' + interval '9 hours 35 minutes', 'Baru', 'Kirim besok pagi.', 0::numeric),
  ('PST02', 'KJT03', now() - interval '1 day' + interval '13 hours 50 minutes', 'Baru', '', 5000::numeric),
  ('PST03', 'KJT02', now() - interval '2 days', 'Dibatalkan', 'Dibatalkan: outlet belum jadi pesan.', 0::numeric)
) as v (kode, kunjungan, tanggal, status, catatan, diskon)
join public.kunjungan k on k.kode = v.kunjungan
on conflict (kode) do nothing;
-- PST03 tidak terkait kunjungan (hanya dipakai untuk mengambil outlet & sales).
update public.pesanan_penjualan set kode_kunjungan = null where kode = 'PST03';

insert into public.pesanan_penjualan_item
  (kode_pesanan, urutan, kode_barang, satuan, isi, qty, harga, diskon)
select v.* from (values
  ('PST01', 0, 'BRG0080', 'Dus', 400, 1, 9000000::numeric, 0::numeric),
  ('PST01', 1, 'BRG0091', 'Bh', 1, 12, 23500::numeric, 0::numeric),
  ('PST02', 0, 'BRG0092', 'Dus', 36, 1, 846000::numeric, 5::numeric),
  ('PST03', 0, 'BRG0091', 'Bh', 1, 6, 23500::numeric, 0::numeric)
) as v (kode_pesanan, urutan, kode_barang, satuan, isi, qty, harga, diskon)
where exists (select 1 from public.pesanan_penjualan p where p.kode = v.kode_pesanan)
  and exists (select 1 from public.barang b where b.kode = v.kode_barang)
  and not exists (select 1 from public.pesanan_penjualan_item i where i.kode_pesanan = v.kode_pesanan);
