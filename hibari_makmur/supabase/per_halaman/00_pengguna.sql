-- MENU PENGGUNA (AKUN, ROLE OWNER/ADMIN/SALES, AKSES HALAMAN) + FUNGSI DASAR
-- Dibuat otomatis oleh tool/pecah_sql_per_halaman.py dari file SQL di supabase/;
-- ubah file aslinya lalu jalankan ulang tool tersebut. Aman dijalankan ulang.
-- Database baru: jalankan file per_halaman berurutan mulai 00. Isi semua file
-- ini sama dengan jalankan_semua.sql + schema.sql.


-- ---------------------------------------------- dari pelanggan.sql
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

-- Sales hanya bisa check-in dalam radius 100 m dari titik lat/lng outlet.

-- Fungsi set_diubah_pada sudah dibuat oleh schema.sql; dibuat ulang di sini
-- supaya file ini juga bisa dijalankan sendiri.
create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;


-- ---------------------------------------------- dari supplier.sql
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

create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;


-- ---------------------------------------------- dari transaksi.sql
create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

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


-- ---------------------------------------------- dari pengguna.sql
-- ------------------------------------------------------------------ Tabel
create table if not exists public.pengguna (
  id          uuid primary key references auth.users (id) on delete cascade,
  email       varchar(150) not null default '',   -- salinan email login, karena auth.users tidak bisa dibaca aplikasi
  nama        varchar(100) not null default '',
  role        varchar(10) not null default 'Sales' check (role in ('Owner', 'Admin', 'Sales')),
  aktif       boolean not null default false,
  akses_menu  text[],                              -- halaman yang diatur Owner khusus orang ini; NULL = bawaan role
  dibuat_pada timestamptz not null default now(),
  diubah_pada timestamptz not null default now()
);

-- Database lama yang tabelnya sudah ada sebelum kolom akses_menu.
alter table public.pengguna add column if not exists akses_menu text[];

create index if not exists pengguna_role_idx on public.pengguna (role);

create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

drop trigger if exists pengguna_diubah_pada on public.pengguna;

create trigger pengguna_diubah_pada before update on public.pengguna
  for each row execute function public.set_diubah_pada();

-- ------------------------------------------- Isi untuk akun yang sudah ada
insert into public.pengguna (id, email, nama, role, aktif, dibuat_pada)
select u.id,
       left(coalesce(u.email, ''), 150),
       left(coalesce(nullif(trim(u.raw_user_meta_data ->> 'nama'), ''), split_part(coalesce(u.email, ''), '@', 1)), 100),
       case u.raw_user_meta_data ->> 'role'
         when 'Owner'  then 'Owner'
         when 'Admin'  then 'Admin'
         when 'Gudang' then 'Admin'
         else 'Sales'
       end,
       true,
       u.created_at
from auth.users u
on conflict (id) do nothing;

-- ------------------------------------------- Akun baru → baris pengguna
-- Role dari user metadata SENGAJA diabaikan: siapa pun bisa mengisi metadata
-- saat mendaftar lewat API, jadi akun baru selalu Sales dan menunggu persetujuan.
create or replace function public.buat_profil_pengguna()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.pengguna (id, email, nama, role, aktif)
  values (
    new.id,
    left(coalesce(new.email, ''), 150),
    left(coalesce(nullif(trim(new.raw_user_meta_data ->> 'nama'), ''), split_part(coalesce(new.email, ''), '@', 1)), 100),
    'Sales',
    false
  )
  on conflict (id) do nothing;
  return new;
end $$;

drop trigger if exists on_auth_user_created_pengguna on auth.users;

create trigger on_auth_user_created_pengguna
  after insert on auth.users
  for each row execute function public.buat_profil_pengguna();

-- ------------------------------------------------------------ Keamanan
create or replace function public.is_owner()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.pengguna
    where id = auth.uid() and role = 'Owner' and aktif
  )
$$;

revoke all on function public.is_owner() from public;

grant execute on function public.is_owner() to authenticated;

alter table public.pengguna enable row level security;

-- Tiap orang boleh membaca barisnya sendiri; Owner & Admin boleh membaca semuanya
-- (Admin perlu nama sales di halaman Kunjungan & Pesanan Sales, karena nama
-- salesman tidak lagi disalin ke tabel kunjungan / pesanan_penjualan).
drop policy if exists "pengguna_baca" on public.pengguna;

create policy "pengguna_baca" on public.pengguna
  for select to authenticated
  using (id = auth.uid() or public.peran_saya() in ('Owner', 'Admin'));

-- Hanya Owner yang boleh mengubah. Tidak ada policy insert/delete: baris dibuat
-- oleh trigger di atas dan terhapus otomatis bersama akunnya.
drop policy if exists "pengguna_ubah" on public.pengguna;

create policy "pengguna_ubah" on public.pengguna
  for update to authenticated
  using (public.is_owner())
  with check (public.is_owner());

-- Hanya kolom ini yang boleh diubah lewat aplikasi (bukan id / email).
revoke all on public.pengguna from anon;

revoke update on public.pengguna from authenticated;

grant select on public.pengguna to authenticated;

grant update (nama, role, aktif, akses_menu) on public.pengguna to authenticated;

-- ----------------------------------------------- Jaga Owner terakhir
-- Supaya tidak ada yang mengunci dirinya sendiri: harus selalu ada minimal
-- satu Owner aktif.
create or replace function public.jaga_owner_terakhir()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if old.role = 'Owner' and old.aktif
     and (tg_op = 'DELETE' or new.role <> 'Owner' or not new.aktif) then
    if not exists (
      select 1 from public.pengguna where role = 'Owner' and aktif and id <> old.id
    ) then
      raise exception 'Minimal harus ada satu Owner yang aktif.';
    end if;
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end $$;

drop trigger if exists pengguna_jaga_owner on public.pengguna;

create trigger pengguna_jaga_owner
  before update or delete on public.pengguna
  for each row execute function public.jaga_owner_terakhir();

-- ----------------------------------------------- Owner membuat akun baru
-- Pendaftaran sendiri dari halaman login sudah ditiadakan: semua akun (Owner,
-- Admin, Sales) dibuat Owner lewat menu Pengguna > Tambah Pengguna. Akun langsung
-- aktif dan bisa login dengan password yang diisi Owner (tanpa verifikasi email).
-- p_email boleh email lengkap atau ID (mis. SLS01 -> sls01@sinarsehati.id,
-- sama seperti di halaman login). Akun Sales otomatis masuk Data Salesman.
create extension if not exists pgcrypto with schema extensions;

create or replace function public.buat_akun_pengguna(
  p_email      text,
  p_password   text,
  p_nama       text,
  p_role       text,
  p_akses_menu text[] default null
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id    uuid := gen_random_uuid();
  v_email text := lower(trim(coalesce(p_email, '')));
  v_nama  text := left(trim(coalesce(p_nama, '')), 100);
begin
  if not public.is_owner() then
    raise exception 'Hanya Owner yang boleh membuat akun.';
  end if;
  if v_email = '' then
    raise exception 'Email atau ID wajib diisi.';
  end if;
  if position('@' in v_email) = 0 then
    v_email := v_email || '@sinarsehati.id';
  end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'Format email tidak valid.';
  end if;
  if length(coalesce(p_password, '')) < 6 then
    raise exception 'Password minimal 6 karakter.';
  end if;
  if v_nama = '' then
    raise exception 'Nama wajib diisi.';
  end if;
  if p_role not in ('Owner', 'Admin', 'Sales') then
    raise exception 'Role tidak dikenal: %', p_role;
  end if;
  if exists (select 1 from auth.users where lower(email) = v_email) then
    raise exception 'Email % sudah dipakai akun lain.', v_email;
  end if;

  insert into auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change)
  values (
    '00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated', v_email,
    extensions.crypt(p_password, extensions.gen_salt('bf')), now(),
    '{"provider": "email", "providers": ["email"]}'::jsonb, jsonb_build_object('nama', v_nama),
    now(), now(), '', '', '', '');

  insert into auth.identities (
    id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (
    gen_random_uuid(), v_id, v_id::text,
    jsonb_build_object('sub', v_id::text, 'email', v_email, 'email_verified', true),
    'email', now(), now(), now());

  -- Baris pengguna sudah dibuat trigger buat_profil_pengguna (Sales, belum aktif).
  update public.pengguna
  set nama = v_nama, role = p_role, aktif = true,
      akses_menu = case when p_role = 'Owner' then null else p_akses_menu end
  where id = v_id;

  return v_id;
end $$;

revoke all on function public.buat_akun_pengguna(text, text, text, text, text[]) from public, anon;

grant execute on function public.buat_akun_pengguna(text, text, text, text, text[]) to authenticated;

-- ------------------------------------- Owner mengganti password pengguna
-- Pengganti "Lupa password" (sudah ditiadakan): Owner mengisi password baru
-- untuk akun siapa saja lewat menu Pengguna > Ubah, lalu memberitahukannya.
create or replace function public.ganti_password_pengguna(p_id uuid, p_password text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_owner() then
    raise exception 'Hanya Owner yang boleh mengganti password.';
  end if;
  if length(coalesce(p_password, '')) < 6 then
    raise exception 'Password minimal 6 karakter.';
  end if;
  update auth.users
  set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf')),
      updated_at = now()
  where id = p_id;
  if not found then
    raise exception 'Akun tidak ditemukan.';
  end if;
end $$;

revoke all on function public.ganti_password_pengguna(uuid, text) from public, anon;

grant execute on function public.ganti_password_pengguna(uuid, text) to authenticated;

-- ------------------------------------------------------------ Cek hasil
-- Hasil terakhir ini tampil di SQL Editor: pastikan ada minimal satu Owner.
select email, role, aktif, dibuat_pada
from public.pengguna
order by dibuat_pada;


-- ---------------------------------------------- dari sales.sql
create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

drop trigger if exists pengguna_buat_salesman on public.pengguna;

drop trigger if exists pengguna_samakan_nama_salesman on public.pengguna;

notify pgrst, 'reload schema';
