-- MENU PEMBELIAN (PENERIMAAN BARANG DARI SUPPLIER)
-- Dibuat otomatis oleh tool/pecah_sql_per_halaman.py dari file SQL di supabase/;
-- ubah file aslinya lalu jalankan ulang tool tersebut. Aman dijalankan ulang.
-- Database baru: jalankan file per_halaman berurutan mulai 00. Isi semua file
-- ini sama dengan jalankan_semua.sql + schema.sql.


-- ---------------------------------------------- dari transaksi.sql
-- ---------------------------------------------------------------- pembelian
-- Pembelian = PENERIMAAN barang dari supplier, biasanya atas pesanan pembelian.
create table if not exists public.pembelian (
  kode                   varchar(10) primary key,        -- PB00001
  tanggal                date not null,
  kode_pesanan_pembelian varchar(10) references public.pesanan_pembelian (kode)
                           on update cascade on delete restrict,  -- pesanan yang diterima; null = tanpa pesanan
  kode_supplier          varchar(10) not null references public.supplier (kode) on update cascade on delete restrict,
  status                 varchar(10) not null default 'Lunas' check (status in ('Lunas', 'Hutang')),
  jatuh_tempo            date,                           -- batas pelunasan hutang
  catatan                text not null default '',
  daerah                 varchar(50) not null default '',  -- daerah asal barang
  diskon                 numeric(14, 2) not null default 0 check (diskon >= 0),  -- potongan seluruh faktur (rupiah)
  dibuat_oleh            uuid default auth.uid() references auth.users (id) on delete set null,
  dibuat_pada            timestamptz not null default now(),
  diubah_pada            timestamptz not null default now(),
  constraint pembelian_jatuh_tempo_cek check (status = 'Lunas' or jatuh_tempo is not null),
  constraint pembelian_jatuh_tempo_tanggal_cek check (jatuh_tempo is null or jatuh_tempo >= tanggal)
);

create index if not exists pembelian_pesanan_idx on public.pembelian (kode_pesanan_pembelian);

alter table public.pembelian add column if not exists dicetak_pada timestamptz;

create index if not exists pembelian_tanggal_idx on public.pembelian (tanggal);

create index if not exists pembelian_supplier_idx on public.pembelian (kode_supplier);

create table if not exists public.pembelian_item (
  id             bigint generated always as identity primary key,
  kode_pembelian varchar(10) not null references public.pembelian (kode) on delete cascade on update cascade,
  urutan         smallint not null default 0,            -- posisi baris di faktur (0 = pertama)
  kode_barang    varchar(20) not null references public.barang (kode) on update cascade on delete restrict,
  satuan         varchar(20) not null,                   -- satuan yang dipilih saat transaksi (Pcs/Kotak/Dus)
  isi            smallint not null default 1 check (isi > 0),  -- isi 1 satuan itu dalam satuan dasar barang
  qty            integer not null check (qty > 0),
  harga          numeric(14, 2) not null,                -- harga beli per satuan transaksi
  diskon         numeric(5, 2) not null default 0 check (diskon between 0 and 100)  -- persen per barang
);

create index if not exists pembelian_item_kode_idx on public.pembelian_item (kode_pembelian);

create index if not exists pembelian_item_barang_idx on public.pembelian_item (kode_barang);

drop trigger if exists pembelian_diubah_pada on public.pembelian;

create trigger pembelian_diubah_pada before update on public.pembelian
  for each row execute function public.set_diubah_pada();

alter table public.pembelian enable row level security;

alter table public.pembelian_item enable row level security;

drop policy if exists "pembelian_baca" on public.pembelian;

create policy "pembelian_baca" on public.pembelian
  for select to authenticated using (public.peran_saya() is not null);

drop policy if exists "pembelian_ubah_status" on public.pembelian;

create policy "pembelian_ubah_status" on public.pembelian
  for update to authenticated
  using (public.peran_saya() is not null)
  with check (public.peran_saya() is not null);

drop policy if exists "pembelian_item_baca" on public.pembelian_item;

create policy "pembelian_item_baca" on public.pembelian_item
  for select to authenticated using (public.peran_saya() is not null);

notify pgrst, 'reload schema';
