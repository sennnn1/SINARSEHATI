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

create table if not exists public.pelanggan (
  kode        varchar(10) primary key,           -- mis. PLG001 (dibuat otomatis oleh aplikasi)
  nama        varchar(100) not null,
  telepon     varchar(20) not null default '',   -- teks: bisa diawali 0 atau +62, tidak dihitung
  alamat      text not null default '',          -- isian bebas, panjang tidak tentu
  daerah      varchar(50) not null default '',   -- kota / kabupaten, mis. Banda Aceh
  lat         double precision,                  -- titik lokasi outlet (garis lintang)
  lng         double precision,                  -- titik lokasi outlet (garis bujur)
  dibuat_pada timestamptz not null default now(),
  diubah_pada timestamptz not null default now()
);

-- Termin pembayaran bawaan (hari): 0 = Kontan, 30 / 60 = Kredit.
alter table public.pelanggan add column if not exists termin smallint not null default 0 check (termin >= 0);

-- Foto toko pelanggan (lokasi file di Storage, bucket privat foto-pelanggan,
-- folder = id akun pengunggah). Wajib saat Sales mendaftarkan pelanggan baru
-- dari aplikasi Android; Owner/Admin bisa menambah / mengganti di Data Pelanggan.
alter table public.pelanggan add column if not exists foto_toko text;

insert into storage.buckets (id, name, public)
values ('foto-pelanggan', 'foto-pelanggan', false)
on conflict (id) do nothing;

-- Akun mana pun yang login boleh mengunggah ke foldernya sendiri; semua akun
-- aktif boleh melihat foto toko.
drop policy if exists "foto_pelanggan_unggah" on storage.objects;
create policy "foto_pelanggan_unggah" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'foto-pelanggan' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "foto_pelanggan_ganti" on storage.objects;
create policy "foto_pelanggan_ganti" on storage.objects
  for update to authenticated
  using (bucket_id = 'foto-pelanggan' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists "foto_pelanggan_baca" on storage.objects;
create policy "foto_pelanggan_baca" on storage.objects
  for select to authenticated
  using (bucket_id = 'foto-pelanggan' and auth.uid() is not null);

create index if not exists pelanggan_daerah_idx on public.pelanggan (daerah);
-- Sales hanya bisa check-in dalam radius 100 m dari titik lat/lng outlet.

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

-- Titik lokasi outlet: Sales (yang datang ke toko) boleh MENGISI titik untuk
-- pelanggan baru atau yang titiknya masih kosong, tetapi titik yang sudah ada
-- hanya boleh DIUBAH Owner atau Admin (sales tidak bisa memindahkan titik
-- outlet ke tempatnya sendiri).
create or replace function public.jaga_lokasi_pelanggan()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'UPDATE'
     and (old.lat is not null or old.lng is not null)
     and (new.lat is distinct from old.lat or new.lng is distinct from old.lng)
     and coalesce(public.peran_saya(), '') not in ('Owner', 'Admin') then
    raise exception 'Titik lokasi % sudah terdaftar. Hanya Owner atau Admin yang boleh mengubahnya.', old.nama;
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
