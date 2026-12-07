-- UPDATE DATABASE ONLINE SINAR SEHATI — 7 Desember 2026
-- Pendaftaran sendiri & Lupa password ditutup; akun dibuat Owner dari menu
-- Pengguna > Tambah Pengguna, password diganti Owner dari Pengguna > Ubah.
-- Jalankan di SQL Editor, LALU matikan pendaftaran di dashboard Supabase:
--   Authentication > Sign In / Providers > "Allow new users to sign up" = OFF
--   (supaya orang lain tidak bisa mendaftar lewat API; fungsi di bawah tetap jalan).
-- Aman dijalankan ulang.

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

notify pgrst, 'reload schema';

select proname, pg_get_function_identity_arguments(oid) from pg_proc where proname in ('buat_akun_pengguna', 'ganti_password_pengguna');
