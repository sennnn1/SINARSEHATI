-- Data contoh kunjungan & pesanan sales, hanya untuk mencoba halaman
-- Pesanan Sales dan Kunjungan Sales di website sebelum aplikasi Android sales jadi.
-- Jalankan SETELAH sales.sql. Aman dijalankan ulang (kode yang sama dilewati).
-- Hapus kapan saja:  delete from public.kunjungan where kode like 'KJ9%';
--                    delete from public.pesanan_sales where kode like 'PS9%';
--
-- Catatan: memproses pesanan mengurangi stok. Barang hasil impor Excel stoknya 0,
-- jadi tambah stoknya dulu (menu Pembelian atau tombol pensil di Stok Barang).

insert into public.kunjungan
  (kode, sales_id, sales_nama, outlet, daerah, check_in, check_out, lat_in, lng_in, lat_out, lng_out, catatan)
values
  ('KJ90001', null, 'Rina Lestari', 'TOKO MAJU', 'Banda Aceh',
   now() - interval '3 days' + interval '9 hours', now() - interval '3 days' + interval '9 hours 42 minutes',
   5.5483, 95.3238, 5.5484, 95.3239, 'Stok batu grinda hampir habis, minta penawaran.'),
  ('KJ90002', null, 'Rina Lestari', 'TOKO BERKAH', 'Aceh Besar',
   now() - interval '2 days' + interval '10 hours', now() - interval '2 days' + interval '10 hours 3 minutes',
   5.4800, 95.3500, 5.4800, 95.3500, ''),
  ('KJ90003', null, 'Rina Lestari', 'UD SINAR', 'Banda Aceh',
   now() - interval '1 day' + interval '13 hours', now() - interval '1 day' + interval '14 hours 15 minutes',
   5.5560, 95.3170, 5.5700, 95.3300, 'Check-out dari lokasi yang berbeda.'),
  ('KJ90004', null, 'Rina Lestari', 'TOKO MAJU', 'Banda Aceh',
   now() - interval '25 minutes', null, 5.5483, 95.3238, null, null, '')
on conflict (kode) do nothing;

insert into public.kunjungan_aktivitas (kode_kunjungan, waktu, keterangan)
select v.kode, k.check_in + v.menit * interval '1 minute', v.keterangan
from (values
  ('KJ90001', 5,  'Cek stok di rak outlet'),
  ('KJ90001', 15, 'Menawarkan batu grinda baru'),
  ('KJ90001', 35, 'Mengambil pesanan PS90001'),
  ('KJ90002', 1,  'Bertemu pemilik outlet'),
  ('KJ90003', 10, 'Menagih pembayaran'),
  ('KJ90003', 50, 'Mengambil pesanan PS90002'),
  ('KJ90004', 2,  'Cek stok di rak outlet')
) as v (kode, menit, keterangan)
join public.kunjungan k on k.kode = v.kode
where not exists (select 1 from public.kunjungan_aktivitas a where a.kode_kunjungan = v.kode);

insert into public.pesanan_sales
  (kode, sales_id, sales_nama, outlet, daerah, tanggal, status, catatan, diskon, kode_kunjungan)
values
  ('PS90001', null, 'Rina Lestari', 'TOKO MAJU', 'Banda Aceh',
   now() - interval '3 days' + interval '9 hours 35 minutes', 'Baru', 'Kirim besok pagi.', 0, 'KJ90001'),
  ('PS90002', null, 'Rina Lestari', 'UD SINAR', 'Banda Aceh',
   now() - interval '1 day' + interval '13 hours 50 minutes', 'Baru', '', 5000, 'KJ90003'),
  ('PS90003', null, 'Rina Lestari', 'TOKO BERKAH', 'Aceh Besar',
   now() - interval '2 days', 'Dibatalkan', 'Dibatalkan: outlet belum jadi pesan.', 0, null)
on conflict (kode) do nothing;

insert into public.pesanan_sales_item
  (kode_pesanan, urutan, kode_barang, nama_barang, satuan, qty, harga, diskon, isi, satuan_dasar)
select v.* from (values
  ('PS90001', 0, 'BRG0080', 'BATU GRINDA MASSAKI - 4" X 1MM ( SUPER FAST CUT )', 'Dus', 1, 9000000::numeric, 0::numeric, 400, 'Bh'),
  ('PS90001', 1, 'BRG0091', 'BATU GOSOK MASSAKI - 6" HITAM ( SILICA )', 'Bh', 12, 23500::numeric, 0::numeric, 1, 'Bh'),
  ('PS90002', 0, 'BRG0092', 'BATU GOSOK MASSAKI - 8" HITAM ( SILICA )', 'Dus', 1, 846000::numeric, 5::numeric, 36, 'Bh'),
  ('PS90003', 0, 'BRG0091', 'BATU GOSOK MASSAKI - 6" HITAM ( SILICA )', 'Bh', 6, 23500::numeric, 0::numeric, 1, 'Bh')
) as v (kode_pesanan, urutan, kode_barang, nama_barang, satuan, qty, harga, diskon, isi, satuan_dasar)
where not exists (select 1 from public.pesanan_sales_item i where i.kode_pesanan = v.kode_pesanan);
