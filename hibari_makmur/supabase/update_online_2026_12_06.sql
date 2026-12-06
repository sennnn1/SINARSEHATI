-- UPDATE DATABASE ONLINE SINAR SEHATI — 6 Desember 2026
-- Perbaikan error saat Proses pesanan sales:
--   new row for relation "pesanan_penjualan" violates check constraint "pesanan_sales_status_check"
-- Tabel dulu bernama pesanan_sales; constraint status lamanya masih tertinggal
-- dan tidak mengenal status baru. Dihapus, constraint yang benar dipasang ulang.
-- Sekalian sisa nama lama pesanan_sales_* lain diganti / yang dobel dihapus.
-- Aman dijalankan ulang.
alter table public.pesanan_penjualan drop constraint if exists pesanan_sales_status_check;
alter table public.pesanan_penjualan drop constraint if exists pesanan_penjualan_status_check;
alter table public.pesanan_penjualan add constraint pesanan_penjualan_status_check
  check (status in ('Baru', 'Pending', 'Diproses', 'Dibatalkan'));

-- Sisa nama lama pesanan_sales_* (constraint, index, trigger) diganti ke nama
-- baru pesanan_penjualan_*; kalau versi barunya sudah ada, yang lama (dobel)
-- dihapus. Aturannya sama persis, data tidak berubah. Aman dijalankan ulang.
do $$
declare
  r record;
begin
  for r in select * from (values
    ('pesanan_penjualan',      'pesanan_sales_pkey',                  'pesanan_penjualan_pkey'),
    ('pesanan_penjualan',      'pesanan_sales_diproses_oleh_fkey',    'pesanan_penjualan_diproses_oleh_fkey'),
    ('pesanan_penjualan',      'pesanan_sales_diskon_check',          'pesanan_penjualan_diskon_check'),
    ('pesanan_penjualan',      'pesanan_sales_kode_kunjungan_fkey',   'pesanan_penjualan_kode_kunjungan_fkey'),
    ('pesanan_penjualan',      'pesanan_sales_kode_pelanggan_fkey',   'pesanan_penjualan_kode_pelanggan_fkey'),
    ('pesanan_penjualan_item', 'pesanan_sales_item_pkey',             'pesanan_penjualan_item_pkey'),
    ('pesanan_penjualan_item', 'pesanan_sales_item_diskon_check',     'pesanan_penjualan_item_diskon_check'),
    ('pesanan_penjualan_item', 'pesanan_sales_item_isi_check',        'pesanan_penjualan_item_isi_check'),
    ('pesanan_penjualan_item', 'pesanan_sales_item_qty_check',        'pesanan_penjualan_item_qty_check'),
    ('pesanan_penjualan_item', 'pesanan_sales_item_kode_barang_fkey', 'pesanan_penjualan_item_kode_barang_fkey'),
    ('pesanan_penjualan_item', 'pesanan_sales_item_kode_pesanan_fkey','pesanan_penjualan_item_kode_pesanan_fkey')
  ) v(tabel, lama, baru) loop
    if exists (select 1 from pg_constraint
               where conrelid = to_regclass('public.' || r.tabel) and conname = r.lama) then
      if exists (select 1 from pg_constraint
                 where conrelid = to_regclass('public.' || r.tabel) and conname = r.baru) then
        execute format('alter table public.%I drop constraint %I', r.tabel, r.lama);
      else
        execute format('alter table public.%I rename constraint %I to %I', r.tabel, r.lama, r.baru);
      end if;
    end if;
  end loop;

  if to_regclass('public.pesanan_sales_status_idx') is not null then
    if to_regclass('public.pesanan_penjualan_status_idx') is not null then
      drop index public.pesanan_sales_status_idx;
    else
      alter index public.pesanan_sales_status_idx rename to pesanan_penjualan_status_idx;
    end if;
  end if;
  if to_regclass('public.pesanan_sales_item_kode_idx') is not null then
    if to_regclass('public.pesanan_penjualan_item_kode_idx') is not null then
      drop index public.pesanan_sales_item_kode_idx;
    else
      alter index public.pesanan_sales_item_kode_idx rename to pesanan_penjualan_item_kode_idx;
    end if;
  end if;
end $$;
-- Trigger lama dobel dengan pesanan_penjualan_diubah_pada; trigger baru
-- dipasang ulang supaya pasti ada.
drop trigger if exists pesanan_sales_diubah_pada on public.pesanan_penjualan;
drop trigger if exists pesanan_penjualan_diubah_pada on public.pesanan_penjualan;
create trigger pesanan_penjualan_diubah_pada before update on public.pesanan_penjualan
  for each row execute function public.set_diubah_pada();

-- Cek: hasilnya harus 0 baris (tidak ada lagi nama pesanan_sales_*).
select 'constraint' as jenis, conname::text as nama from pg_constraint
where conrelid in ('public.pesanan_penjualan'::regclass, 'public.pesanan_penjualan_item'::regclass)
  and conname like 'pesanan\_sales%'
union all
select 'index', relname::text from pg_class where relkind = 'i' and relname like 'pesanan\_sales%'
union all
select 'trigger', tgname::text from pg_trigger where tgname like 'pesanan\_sales%';
