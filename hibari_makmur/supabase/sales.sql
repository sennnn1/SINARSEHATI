-- Kunjungan & pesanan sales (aplikasi Android sales -> website owner/admin).
--
-- Jalankan SETELAH transaksi.sql dan pengguna.sql (memakai fungsi peran_saya()
-- dan tabel pengguna). Aman dijalankan ulang.
--
--   kunjungan            : check-in / check-out sales di outlet (waktu + GPS)
--   kunjungan_aktivitas  : catatan aktivitas sales selama kunjungan
--   pesanan_sales        : pesanan outlet yang diambil sales (status Baru/Diproses/Dibatalkan)
--   pesanan_sales_item   : barang dalam pesanan (qty & harga per satuan, isi dus/kotak)
--
-- Hak akses: Owner & Admin melihat semua dan memproses pesanan; Sales hanya melihat
-- dan menambah data miliknya sendiri.

create table if not exists public.kunjungan (
  kode        text primary key,                       -- KJ00001
  sales_id    uuid default auth.uid() references auth.users (id) on delete set null,
  sales_nama  text not null,
  outlet      text not null,                          -- nama pelanggan yang dikunjungi
  daerah      text not null default '',
  check_in    timestamptz not null default now(),
  check_out   timestamptz,
  lat_in      double precision,
  lng_in      double precision,
  lat_out     double precision,
  lng_out     double precision,
  catatan     text not null default '',
  dibuat_pada timestamptz not null default now()
);

create index if not exists kunjungan_check_in_idx on public.kunjungan (check_in desc);
create index if not exists kunjungan_sales_idx on public.kunjungan (sales_id);

create table if not exists public.kunjungan_aktivitas (
  id              bigint generated always as identity primary key,
  kode_kunjungan  text not null references public.kunjungan (kode) on delete cascade on update cascade,
  waktu           timestamptz not null default now(),
  keterangan      text not null
);

create index if not exists kunjungan_aktivitas_kode_idx on public.kunjungan_aktivitas (kode_kunjungan);

create table if not exists public.pesanan_sales (
  kode            text primary key,                   -- PS00001
  sales_id        uuid default auth.uid() references auth.users (id) on delete set null,
  sales_nama      text not null,
  outlet          text not null,
  daerah          text not null default '',
  tanggal         timestamptz not null default now(),
  status          text not null default 'Baru' check (status in ('Baru', 'Diproses', 'Dibatalkan')),
  catatan         text not null default '',
  diskon          numeric(14, 2) not null default 0,  -- potongan seluruh pesanan (rupiah)
  kode_kunjungan  text references public.kunjungan (kode) on delete set null on update cascade,
  kode_penjualan  text,                               -- diisi saat diproses menjadi penjualan
  diproses_oleh   text,
  dibuat_pada     timestamptz not null default now(),
  diubah_pada     timestamptz not null default now()
);

create index if not exists pesanan_sales_status_idx on public.pesanan_sales (status, tanggal desc);
create index if not exists pesanan_sales_sales_idx on public.pesanan_sales (sales_id);

create table if not exists public.pesanan_sales_item (
  id            bigint generated always as identity primary key,
  kode_pesanan  text not null references public.pesanan_sales (kode) on delete cascade on update cascade,
  urutan        integer not null default 0,
  kode_barang   text not null,
  nama_barang   text not null,
  satuan        text not null,
  qty           integer not null check (qty > 0),
  harga         numeric(14, 2) not null,              -- per satuan transaksi (mis. per Dus)
  diskon        numeric(5, 2) not null default 0,     -- persen per barang
  isi           integer not null default 1,           -- isi satu satuan dalam satuan dasar
  satuan_dasar  text not null default ''
);

create index if not exists pesanan_sales_item_kode_idx on public.pesanan_sales_item (kode_pesanan);

create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

drop trigger if exists pesanan_sales_diubah_pada on public.pesanan_sales;
create trigger pesanan_sales_diubah_pada before update on public.pesanan_sales
  for each row execute function public.set_diubah_pada();

-- -------------------------------------------------------------- Keamanan
alter table public.kunjungan enable row level security;
alter table public.kunjungan_aktivitas enable row level security;
alter table public.pesanan_sales enable row level security;
alter table public.pesanan_sales_item enable row level security;

-- Kunjungan: Owner/Admin melihat semua, Sales hanya miliknya. Sales mengisi
-- check-in dan check-out miliknya sendiri; hanya Owner yang boleh menghapus.
drop policy if exists "kunjungan_baca" on public.kunjungan;
create policy "kunjungan_baca" on public.kunjungan
  for select to authenticated
  using (public.peran_saya() in ('Owner', 'Admin') or sales_id = auth.uid());

drop policy if exists "kunjungan_tambah" on public.kunjungan;
create policy "kunjungan_tambah" on public.kunjungan
  for insert to authenticated
  with check (public.peran_saya() is not null and sales_id = auth.uid());

drop policy if exists "kunjungan_ubah" on public.kunjungan;
create policy "kunjungan_ubah" on public.kunjungan
  for update to authenticated
  using (sales_id = auth.uid()) with check (sales_id = auth.uid());

drop policy if exists "kunjungan_hapus" on public.kunjungan;
create policy "kunjungan_hapus" on public.kunjungan
  for delete to authenticated using (public.peran_saya() = 'Owner');

-- Aktivitas mengikuti hak akses kunjungannya (subquery ikut terkena RLS kunjungan).
drop policy if exists "aktivitas_baca" on public.kunjungan_aktivitas;
create policy "aktivitas_baca" on public.kunjungan_aktivitas
  for select to authenticated
  using (exists (select 1 from public.kunjungan k where k.kode = kode_kunjungan));

drop policy if exists "aktivitas_tambah" on public.kunjungan_aktivitas;
create policy "aktivitas_tambah" on public.kunjungan_aktivitas
  for insert to authenticated
  with check (exists (select 1 from public.kunjungan k where k.kode = kode_kunjungan and k.sales_id = auth.uid()));

-- Pesanan: Sales menambah pesanannya sendiri (status Baru); Owner/Admin
-- mengubah status (memproses / membatalkan); hanya Owner yang boleh menghapus.
drop policy if exists "pesanan_baca" on public.pesanan_sales;
create policy "pesanan_baca" on public.pesanan_sales
  for select to authenticated
  using (public.peran_saya() in ('Owner', 'Admin') or sales_id = auth.uid());

drop policy if exists "pesanan_tambah" on public.pesanan_sales;
create policy "pesanan_tambah" on public.pesanan_sales
  for insert to authenticated
  with check (public.peran_saya() is not null and sales_id = auth.uid() and status = 'Baru');

drop policy if exists "pesanan_ubah" on public.pesanan_sales;
create policy "pesanan_ubah" on public.pesanan_sales
  for update to authenticated
  using (public.peran_saya() in ('Owner', 'Admin'))
  with check (public.peran_saya() in ('Owner', 'Admin'));

drop policy if exists "pesanan_hapus" on public.pesanan_sales;
create policy "pesanan_hapus" on public.pesanan_sales
  for delete to authenticated using (public.peran_saya() = 'Owner');

drop policy if exists "pesanan_item_baca" on public.pesanan_sales_item;
create policy "pesanan_item_baca" on public.pesanan_sales_item
  for select to authenticated
  using (exists (select 1 from public.pesanan_sales p where p.kode = kode_pesanan));

drop policy if exists "pesanan_item_tambah" on public.pesanan_sales_item;
create policy "pesanan_item_tambah" on public.pesanan_sales_item
  for insert to authenticated
  with check (exists (
    select 1 from public.pesanan_sales p
    where p.kode = kode_pesanan and p.sales_id = auth.uid() and p.status = 'Baru'
  ));

grant select, insert, update, delete on public.kunjungan, public.kunjungan_aktivitas,
  public.pesanan_sales, public.pesanan_sales_item to authenticated;
grant usage, select on all sequences in schema public to authenticated;
