-- CEK KESEHATAN DATABASE SINAR SEHATI (hanya membaca, tidak mengubah apa pun)
-- Mencari sisa nama lama setelah tabel diganti nama, dan fungsi yang menunjuk
-- tabel/kolom yang sudah tidak ada. Hasil kosong = aman.
with
-- 1. Constraint yang namanya tidak diawali nama tabelnya (sisa rename tabel).
c as (
  select 'constraint nama lama' as jenis, t.relname::text as tabel, con.conname::text as nama,
         pg_get_constraintdef(con.oid) as detail
  from pg_constraint con join pg_class t on t.oid = con.conrelid
  join pg_namespace n on n.oid = t.relnamespace
  where n.nspname = 'public' and con.conname not like t.relname || '\_%'
),
-- 2. Index yang namanya tidak diawali nama tabelnya.
i as (
  select 'index nama lama', t.relname::text, ic.relname::text, pg_get_indexdef(ic.oid)
  from pg_index x join pg_class ic on ic.oid = x.indexrelid
  join pg_class t on t.oid = x.indrelid join pg_namespace n on n.oid = t.relnamespace
  where n.nspname = 'public' and ic.relname not like t.relname || '\_%'
),
-- 3. Fungsi public yang menyebut public.<nama> padahal tabel/fungsi itu tidak ada.
f as (
  select 'fungsi pakai objek hilang', p.proname::text, m[1], 'public.' || m[1] || ' tidak ditemukan'
  from pg_proc p join pg_namespace n on n.oid = p.pronamespace,
       lateral regexp_matches(p.prosrc, 'public\.([a-z_][a-z0-9_]*)', 'g') m
  where n.nspname = 'public'
    and to_regclass('public.' || m[1]) is null
    and not exists (select 1 from pg_proc p2 join pg_namespace n2 on n2.oid = p2.pronamespace
                    where n2.nspname = 'public' and p2.proname = m[1])
),
-- 4. Trigger yang memanggil fungsi yang tidak ada / nama lama.
tr as (
  select 'trigger', c.relname::text, tg.tgname::text, pg_get_triggerdef(tg.oid)
  from pg_trigger tg join pg_class c on c.oid = tg.tgrelid join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public' and not tg.tgisinternal and tg.tgname ~ '(pesanan_sales|transaksi_)'
),
-- 5. Policy RLS yang menyebut tabel lama.
po as (
  select 'policy RLS', tablename::text, policyname::text, coalesce(qual, '') || ' ' || coalesce(with_check, '')
  from pg_policies where schemaname = 'public'
    and (coalesce(qual, '') || coalesce(with_check, '')) ~ 'pesanan_sales'
),
-- 6. Tabel yang dipakai aplikasi tapi belum ada.
tb as (
  select 'tabel hilang', x, x, 'tabel public.' || x || ' tidak ada'
  from unnest(array['barang','kunjungan','kunjungan_aktivitas','mutasi_stok','pelanggan',
    'pembelian','pembelian_item','penagihan','pengaturan_toko','pengguna','penjualan',
    'penjualan_item','pesanan_pembelian','pesanan_pembelian_item','pesanan_penjualan',
    'pesanan_penjualan_item','retur_pembelian','retur_pembelian_item','retur_penjualan',
    'retur_penjualan_item','salesman','supplier']) x
  where to_regclass('public.' || x) is null
),
-- 7. Fungsi (RPC) yang dipanggil aplikasi tapi belum ada.
fn as (
  select 'fungsi RPC hilang', x, x, 'fungsi public.' || x || ' tidak ada'
  from unnest(array['bantu_check_out_kunjungan','batalkan_pesanan_pembelian','catat_penagihan',
    'check_in_kunjungan','hapus_retur','hapus_transaksi','periksa_penagihan','pisah_pesanan_pending',
    'sesuaikan_stok','simpan_pesanan_pembelian','simpan_pesanan_penjualan','simpan_retur',
    'simpan_transaksi','tambah_aktivitas_kunjungan','peran_saya']) x
  where not exists (select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
                    where n.nspname = 'public' and p.proname = x)
)
select * from c union all select * from i union all select * from f
union all select * from tr union all select * from po union all select * from tb
union all select * from fn
order by 1, 2, 3;
