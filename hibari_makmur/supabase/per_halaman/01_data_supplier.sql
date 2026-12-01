-- MENU DATA SUPPLIER
-- Dibuat otomatis oleh tool/pecah_sql_per_halaman.py dari file SQL di supabase/;
-- ubah file aslinya lalu jalankan ulang tool tersebut. Aman dijalankan ulang.
-- Database baru: jalankan file per_halaman berurutan mulai 00. Isi semua file
-- ini sama dengan jalankan_semua.sql + schema.sql.


-- ---------------------------------------------- dari supplier.sql
create table if not exists public.supplier (
  kode        varchar(10) primary key,           -- mis. SUP001 (dibuat otomatis oleh aplikasi)
  nama        varchar(100) not null,
  telepon     varchar(20) not null default '',
  alamat      text not null default '',
  daerah      varchar(50) not null default '',   -- kota / kabupaten, mis. Medan
  dibuat_pada timestamptz not null default now(),
  diubah_pada timestamptz not null default now()
);

-- Termin pembayaran bawaan (hari): 0 = Kontan, 30 / 60 = Kredit.
alter table public.supplier add column if not exists termin smallint not null default 0 check (termin >= 0);

create index if not exists supplier_nama_idx on public.supplier (nama);

drop trigger if exists supplier_diubah_pada on public.supplier;

create trigger supplier_diubah_pada before update on public.supplier
  for each row execute function public.set_diubah_pada();

alter table public.supplier enable row level security;

drop policy if exists "supplier_baca" on public.supplier;

create policy "supplier_baca" on public.supplier
  for select to authenticated using (public.peran_saya() is not null);

drop policy if exists "supplier_tambah" on public.supplier;

create policy "supplier_tambah" on public.supplier
  for insert to authenticated with check (public.peran_saya() in ('Owner', 'Admin'));

drop policy if exists "supplier_ubah" on public.supplier;

create policy "supplier_ubah" on public.supplier
  for update to authenticated
  using (public.peran_saya() in ('Owner', 'Admin'))
  with check (public.peran_saya() in ('Owner', 'Admin'));

drop policy if exists "supplier_hapus" on public.supplier;

create policy "supplier_hapus" on public.supplier
  for delete to authenticated using (public.peran_saya() in ('Owner', 'Admin'));

grant select, insert, update, delete on public.supplier to authenticated;

notify pgrst, 'reload schema';
