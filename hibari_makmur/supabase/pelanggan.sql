create table if not exists public.pelanggan (
  kode        text primary key,           -- mis. PLG001 (dibuat otomatis oleh aplikasi)
  nama        text not null,
  telepon     text not null default '',
  alamat      text not null default '',
  daerah      text not null default '',     -- kota / kabupaten, mis. Banda Aceh
  dibuat_pada timestamptz not null default now(),
  diubah_pada timestamptz not null default now()
);

-- Untuk tabel yang dibuat sebelum kolom daerah ada.
alter table public.pelanggan add column if not exists daerah text not null default '';
create index if not exists pelanggan_daerah_idx on public.pelanggan (daerah);

-- Titik lokasi outlet. Sales hanya bisa check-in dalam radius 100 m dari titik ini.
alter table public.pelanggan add column if not exists lat double precision;
alter table public.pelanggan add column if not exists lng double precision;

-- Fungsi set_diubah_pada sudah dibuat oleh schema.sql; dibuat ulang di sini
-- supaya file ini juga bisa dijalankan sendiri.
create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

drop trigger if exists pelanggan_diubah_pada on public.pelanggan;
create trigger pelanggan_diubah_pada before update on public.pelanggan
  for each row execute function public.set_diubah_pada();

-- Titik lokasi outlet hanya boleh diisi / diubah Owner atau Admin (sales tidak
-- bisa memindahkan titik outlet ke tempatnya sendiri). Pengecualian: outlet baru
-- yang didaftarkan sales saat check-in memakai lokasi sales saat itu
-- (lewat fungsi check_in_kunjungan di sales.sql).
create or replace function public.jaga_lokasi_pelanggan()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if (tg_op = 'INSERT' and (new.lat is not null or new.lng is not null))
     or (tg_op = 'UPDATE' and (new.lat is distinct from old.lat or new.lng is distinct from old.lng)) then
    if coalesce(current_setting('sinar.lokasi_dari_checkin', true), '') <> '1'
       and coalesce(public.peran_saya(), '') not in ('Owner', 'Admin') then
      raise exception 'Hanya Owner atau Admin yang boleh mengatur titik lokasi outlet.';
    end if;
  end if;
  return new;
end $$;

drop trigger if exists pelanggan_jaga_lokasi on public.pelanggan;
create trigger pelanggan_jaga_lokasi before insert or update on public.pelanggan
  for each row execute function public.jaga_lokasi_pelanggan();

-- Keamanan: hanya pengguna yang sudah login di aplikasi yang boleh akses.
alter table public.pelanggan enable row level security;

-- Semua yang login boleh melihat, menambah (Sales menambah outlet dari lapangan),
-- dan mengubah pelanggan. Menghapus hanya Owner/Admin: policy-nya ada di
-- pengguna.sql karena butuh tabel pengguna.
drop policy if exists "pelanggan_baca" on public.pelanggan;
drop policy if exists "pelanggan_tulis" on public.pelanggan;
drop policy if exists "pelanggan_tambah" on public.pelanggan;
drop policy if exists "pelanggan_ubah" on public.pelanggan;
create policy "pelanggan_baca" on public.pelanggan
  for select to authenticated using (true);
create policy "pelanggan_tambah" on public.pelanggan
  for insert to authenticated with check (true);
create policy "pelanggan_ubah" on public.pelanggan
  for update to authenticated using (true) with check (true);

-- Pelanggan "UMUM" untuk pembeli eceran yang tidak dicatat namanya.
insert into public.pelanggan (kode, nama, alamat)
values ('PLG001', 'UMUM', '-')
on conflict (kode) do nothing;
