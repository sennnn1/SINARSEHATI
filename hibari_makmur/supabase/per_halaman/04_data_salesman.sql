-- MENU DATA SALESMAN
-- Dibuat otomatis oleh tool/pecah_sql_per_halaman.py dari file SQL di supabase/;
-- ubah file aslinya lalu jalankan ulang tool tersebut. Aman dijalankan ulang.
-- Database baru: jalankan file per_halaman berurutan mulai 00. Isi semua file
-- ini sama dengan jalankan_semua.sql + schema.sql.


-- ---------------------------------------------- dari sales.sql
drop trigger if exists salesman_diubah_pada on public.salesman;

create trigger salesman_diubah_pada before update on public.salesman
  for each row execute function public.set_diubah_pada();

-- Kode salesman milik akun yang login (null kalau bukan salesman aktif).
create or replace function public.salesman_saya()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select kode from public.salesman where id_pengguna = auth.uid() and aktif limit 1
$$;

revoke all on function public.salesman_saya() from public;

grant execute on function public.salesman_saya() to authenticated;

-- Akun Sales yang sudah disetujui (aktif) otomatis punya data salesman (dilengkapi
-- di menu Data Salesman). Kalau role-nya diganti dari Sales, salesman dinonaktifkan.
create or replace function public.buat_salesman_dari_pengguna()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_n integer;
begin
  if new.role = 'Sales' and new.aktif then
    if exists (select 1 from public.salesman where id_pengguna = new.id) then
      update public.salesman set aktif = true where id_pengguna = new.id and not aktif;
    else
      perform pg_advisory_xact_lock(hashtext('nomor_salesman'));
      select coalesce(max(substring(kode from 4)::int), 0) + 1 into v_n
      from public.salesman where kode ~ '^SLS[0-9]+$';
      insert into public.salesman (kode, id_pengguna, nama)
      values ('SLS' || lpad(v_n::text, 3, '0'), new.id, left(coalesce(nullif(new.nama, ''), new.email), 100));
    end if;
  elsif tg_op = 'UPDATE' and old.role = 'Sales' and new.role <> 'Sales' then
    update public.salesman set aktif = false where id_pengguna = new.id;
  end if;
  return new;
end $$;

create trigger pengguna_buat_salesman
  after insert or update of role, aktif on public.pengguna
  for each row execute function public.buat_salesman_dari_pengguna();

-- -------------------------------------------------------------- Keamanan
alter table public.salesman enable row level security;

-- Salesman: semua akun aktif boleh membaca (nama salesman di kunjungan & pesanan);
-- Owner & Admin mengelola datanya.
drop policy if exists "salesman_baca" on public.salesman;

create policy "salesman_baca" on public.salesman
  for select to authenticated using (public.peran_saya() is not null);

drop policy if exists "salesman_tambah" on public.salesman;

create policy "salesman_tambah" on public.salesman
  for insert to authenticated with check (public.peran_saya() in ('Owner', 'Admin'));

drop policy if exists "salesman_ubah" on public.salesman;

create policy "salesman_ubah" on public.salesman
  for update to authenticated
  using (public.peran_saya() in ('Owner', 'Admin'))
  with check (public.peran_saya() in ('Owner', 'Admin'));

drop policy if exists "salesman_hapus" on public.salesman;

create policy "salesman_hapus" on public.salesman
  for delete to authenticated using (public.peran_saya() = 'Owner');

grant select, insert, update, delete on public.salesman to authenticated;

-- Nama salesman selalu mengikuti nama akun di menu Pengguna (mis. akun
-- "TES" yang diganti menjadi "ROLAN").
create or replace function public.samakan_nama_salesman()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  if new.nama is distinct from old.nama then
    update public.salesman set nama = new.nama where id_pengguna = new.id;
  end if;
  return new;
end $$;

create trigger pengguna_samakan_nama_salesman
  after update of nama on public.pengguna
  for each row execute function public.samakan_nama_salesman();

notify pgrst, 'reload schema';
