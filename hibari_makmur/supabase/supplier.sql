-- Data supplier (dipakai di Pembelian). Jalankan SETELAH pelanggan.sql dan
-- SEBELUM transaksi.sql (transaksi.kode_supplier merujuk tabel ini).
-- Aman dijalankan ulang.
--
-- Hak akses: semua akun aktif boleh membaca; hanya Owner & Admin yang boleh
-- menambah, mengubah, atau menghapus.

-- ------------------------------------------------------------ peran_saya
-- Role pengguna yang login (Owner/Admin/Sales); null kalau akun belum aktif.
-- plpgsql supaya boleh dibuat sebelum tabel pengguna (pengguna.sql) ada.
create or replace function public.peran_saya()
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v text;
begin
  select role into v from public.pengguna where id = auth.uid() and aktif;
  return v;
end $$;

revoke all on function public.peran_saya() from public;
grant execute on function public.peran_saya() to authenticated;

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

-- Supplier utama tiap barang (tempat barang biasa dibeli). Diatur di Data Barang.
alter table public.barang add column if not exists kode_supplier varchar(10)
  references public.supplier (kode) on update cascade on delete set null;
create index if not exists barang_supplier_idx on public.barang (kode_supplier);

create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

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
