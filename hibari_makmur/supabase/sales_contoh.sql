-- Data contoh kunjungan & pesanan sales, hanya untuk mencoba halaman
-- Pesanan Sales dan Kunjungan Sales di website sebelum aplikasi Android sales jadi.
-- Jalankan SETELAH sales.sql. Aman dijalankan ulang (kode yang sama dilewati).
-- Hapus kapan saja:  delete from public.kunjungan where kode like 'KJT%';
--                    delete from public.pesanan_sales where kode like 'PST%';
-- Kode 'KJT..' / 'PST..' tidak mengganggu nomor KJ00001 / PS00001 dari fungsi database.
--
-- Catatan: memproses pesanan mengurangi stok. Barang hasil impor Excel stoknya 0,
-- jadi tambah stoknya dulu (menu Pembelian atau tombol pensil di Stok Barang).

-- Membersihkan data contoh versi lama (kode KJ9.. / PS9..) kalau sempat dijalankan.
delete from public.kunjungan where kode like 'KJ9%';
delete from public.pesanan_sales where kode like 'PS9%';

insert into public.kunjungan
  (kode, sales_id, sales_nama, outlet, daerah, check_in, check_out, lat_in, lng_in, lat_out, lng_out, catatan)
values
  ('KJT01', null, 'Rina Lestari', 'TOKO MAJU', 'Banda Aceh',
   now() - interval '3 days' + interval '9 hours', now() - interval '3 days' + interval '9 hours 42 minutes',
   5.5483, 95.3238, 5.5484, 95.3239, 'Stok batu grinda hampir habis, minta penawaran.'),
  ('KJT02', null, 'Rina Lestari', 'TOKO BERKAH', 'Aceh Besar',
   now() - interval '2 days' + interval '10 hours', now() - interval '2 days' + interval '10 hours 3 minutes',
   5.4800, 95.3500, 5.4800, 95.3500, ''),
  ('KJT03', null, 'Rina Lestari', 'UD SINAR', 'Banda Aceh',
   now() - interval '1 day' + interval '13 hours', now() - interval '1 day' + interval '14 hours 15 minutes',
   5.5560, 95.3170, 5.5700, 95.3300, 'Check-out dari lokasi yang berbeda.'),
  ('KJT04', null, 'Rina Lestari', 'TOKO MAJU', 'Banda Aceh',
   now() - interval '25 minutes', null, 5.5483, 95.3238, null, null, '')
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

insert into public.pesanan_sales
  (kode, sales_id, sales_nama, outlet, daerah, tanggal, status, catatan, diskon, kode_kunjungan)
values
  ('PST01', null, 'Rina Lestari', 'TOKO MAJU', 'Banda Aceh',
   now() - interval '3 days' + interval '9 hours 35 minutes', 'Baru', 'Kirim besok pagi.', 0, 'KJT01'),
  ('PST02', null, 'Rina Lestari', 'UD SINAR', 'Banda Aceh',
   now() - interval '1 day' + interval '13 hours 50 minutes', 'Baru', '', 5000, 'KJT03'),
  ('PST03', null, 'Rina Lestari', 'TOKO BERKAH', 'Aceh Besar',
   now() - interval '2 days', 'Dibatalkan', 'Dibatalkan: outlet belum jadi pesan.', 0, null)
on conflict (kode) do nothing;

insert into public.pesanan_sales_item
  (kode_pesanan, urutan, kode_barang, nama_barang, satuan, qty, harga, diskon, isi, satuan_dasar)
select v.* from (values
  ('PST01', 0, 'BRG0080', 'BATU GRINDA MASSAKI - 4" X 1MM ( SUPER FAST CUT )', 'Dus', 1, 9000000::numeric, 0::numeric, 400, 'Bh'),
  ('PST01', 1, 'BRG0091', 'BATU GOSOK MASSAKI - 6" HITAM ( SILICA )', 'Bh', 12, 23500::numeric, 0::numeric, 1, 'Bh'),
  ('PST02', 0, 'BRG0092', 'BATU GOSOK MASSAKI - 8" HITAM ( SILICA )', 'Dus', 1, 846000::numeric, 5::numeric, 36, 'Bh'),
  ('PST03', 0, 'BRG0091', 'BATU GOSOK MASSAKI - 6" HITAM ( SILICA )', 'Bh', 6, 23500::numeric, 0::numeric, 1, 'Bh')
) as v (kode_pesanan, urutan, kode_barang, nama_barang, satuan, qty, harga, diskon, isi, satuan_dasar)
where not exists (select 1 from public.pesanan_sales_item i where i.kode_pesanan = v.kode_pesanan);
