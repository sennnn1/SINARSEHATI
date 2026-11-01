-- Data supplier (dipakai di Pembelian). Jalankan SETELAH transaksi.sql dan
-- pengguna.sql (memakai fungsi peran_saya()). Aman dijalankan ulang.
--
-- Hak akses: semua akun aktif boleh membaca; hanya Owner & Admin yang boleh
-- menambah, mengubah, atau menghapus.

create table if not exists public.supplier (
  kode        text primary key,           -- mis. SUP001 (dibuat otomatis oleh aplikasi)
  nama        text not null,
  telepon     text not null default '',
  alamat      text not null default '',
  daerah      text not null default '',     -- kota / kabupaten, mis. Medan
  dibuat_pada timestamptz not null default now(),
  diubah_pada timestamptz not null default now()
);

create index if not exists supplier_nama_idx on public.supplier (nama);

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
