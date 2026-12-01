-- MENU PENGATURAN (PROFIL TOKO & FAKTUR)
-- Dibuat otomatis oleh tool/pecah_sql_per_halaman.py dari file SQL di supabase/;
-- ubah file aslinya lalu jalankan ulang tool tersebut. Aman dijalankan ulang.
-- Database baru: jalankan file per_halaman berurutan mulai 00. Isi semua file
-- ini sama dengan jalankan_semua.sql + schema.sql.


-- ---------------------------------------------- dari pengaturan.sql
-- Profil toko (nama, alamat, telepon, email untuk kop faktur) dan pengaturan
-- tampilan faktur. Satu baris saja (id = 1). Jalankan SETELAH transaksi.sql dan
-- pengguna.sql (memakai fungsi peran_saya()). Aman dijalankan ulang; isi yang
-- sudah diubah di aplikasi tidak ditimpa.
--
-- Hak akses: semua akun aktif boleh membaca (untuk mencetak faktur); hanya
-- Owner & Admin yang boleh mengubah.

create table if not exists public.pengaturan_toko (
  id          smallint primary key default 1 check (id = 1),
  nama        varchar(100) not null default 'Sinar Sehati',
  alamat      text not null default '',
  telepon     varchar(20) not null default '',
  email       varchar(150) not null default '',
  faktur      jsonb not null default '{}'::jsonb,  -- ukuran kertas, judul, rangkap, dll.
  diubah_pada timestamptz not null default now()
);

insert into public.pengaturan_toko (id, nama, alamat)
values (1, 'Sinar Sehati', 'Toko Perkakas & Kunci Pintu')
on conflict (id) do nothing;

create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

drop trigger if exists pengaturan_toko_diubah_pada on public.pengaturan_toko;

create trigger pengaturan_toko_diubah_pada before update on public.pengaturan_toko
  for each row execute function public.set_diubah_pada();

alter table public.pengaturan_toko enable row level security;

drop policy if exists "pengaturan_baca" on public.pengaturan_toko;

create policy "pengaturan_baca" on public.pengaturan_toko
  for select to authenticated using (public.peran_saya() is not null);

drop policy if exists "pengaturan_ubah" on public.pengaturan_toko;

create policy "pengaturan_ubah" on public.pengaturan_toko
  for update to authenticated
  using (public.peran_saya() in ('Owner', 'Admin'))
  with check (public.peran_saya() in ('Owner', 'Admin'));

-- Baris dibuat oleh file ini; aplikasi hanya membaca dan mengubahnya.
revoke insert, delete on public.pengaturan_toko from authenticated;

grant select on public.pengaturan_toko to authenticated;

grant update (nama, alamat, telepon, email, faktur) on public.pengaturan_toko to authenticated;

notify pgrst, 'reload schema';
