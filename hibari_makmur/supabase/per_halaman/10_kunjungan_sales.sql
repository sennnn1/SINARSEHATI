-- MENU KUNJUNGAN SALES (CHECK-IN/OUT GPS, FOTO SELFIE)
-- Dibuat otomatis oleh tool/pecah_sql_per_halaman.py dari file SQL di supabase/;
-- ubah file aslinya lalu jalankan ulang tool tersebut. Aman dijalankan ulang.
-- Database baru: jalankan file per_halaman berurutan mulai 00. Isi semua file
-- ini sama dengan jalankan_semua.sql + schema.sql.


-- ---------------------------------------------- dari sales.sql
-- Salesman, kunjungan, dan pesanan penjualan (aplikasi Android salesman -> website owner/admin).
--
-- Jalankan SETELAH transaksi.sql dan pengguna.sql (memakai fungsi peran_saya(),
-- tabel pengguna, dan tabel penjualan). Aman dijalankan ulang.
--
--   salesman                : data salesman; login memakai akun di tabel pengguna (id_pengguna)
--   kunjungan               : check-in / check-out salesman di outlet (waktu + GPS)
--   kunjungan_aktivitas     : catatan aktivitas salesman selama kunjungan (1 kunjungan, banyak aktivitas)
--   pesanan_penjualan       : pesanan pelanggan yang diambil salesman (status Baru/Pending/Diproses/Dibatalkan)
--   pesanan_penjualan_item  : barang dalam pesanan (qty & harga per satuan, isi dus/kotak)
--
-- Alur penjualan grosir: salesman mencatat pesanan penjualan -> Owner/Admin
-- memprosesnya menjadi pengiriman (tabel penjualan, kolom kode_pesanan).
--
-- Hak akses: Owner & Admin melihat semua dan memproses pesanan; salesman hanya melihat
-- data miliknya sendiri. Data baru dibuat lewat fungsi di bawah (check_in_kunjungan,
-- check_out_kunjungan, tambah_aktivitas_kunjungan, simpan_pesanan_penjualan), bukan
-- insert langsung, supaya waktu, nomor, dan harga ditentukan server dan tidak bisa dipalsukan.
--
-- Normalisasi: nama salesman dan nama / daerah outlet TIDAK disalin ke tabel ini.
-- Cukup kode_salesman dan kode_pelanggan (FOREIGN KEY); nama diambil lewat JOIN.

-- ----------------------------------------------------------------- salesman
create table if not exists public.salesman (
  kode        varchar(10) primary key,                -- SLS001
  id_pengguna uuid unique references public.pengguna (id) on delete set null,  -- akun login aplikasi Android
  nama        varchar(100) not null,
  telepon     varchar(20) not null default '',
  alamat      text not null default '',
  daerah      varchar(50) not null default '',        -- wilayah kunjungan
  aktif       boolean not null default true,
  dibuat_pada timestamptz not null default now(),
  diubah_pada timestamptz not null default now()
);

-- ---------------------------------------------------------------- kunjungan
create table if not exists public.kunjungan (
  kode           varchar(10) primary key,                -- KJ00001
  kode_salesman  varchar(10) not null,                   -- salesman yang berkunjung
  kode_pelanggan varchar(10) not null,                   -- outlet yang dikunjungi
  check_in       timestamptz not null default now(),
  check_out      timestamptz,                            -- null selama kunjungan berjalan
  lat_in         double precision,
  lng_in         double precision,
  lat_out        double precision,
  lng_out        double precision,
  catatan        text not null default '',
  dibuat_pada    timestamptz not null default now(),
  constraint kunjungan_kode_salesman_fkey foreign key (kode_salesman)
    references public.salesman (kode) on update cascade on delete restrict,
  constraint kunjungan_kode_pelanggan_fkey foreign key (kode_pelanggan)
    references public.pelanggan (kode) on update cascade on delete restrict
);

-- Foto toko & selfie sales saat check-in (lokasi file di Supabase Storage,
-- bucket privat foto-kunjungan, folder = id akun sales). Wajib untuk check-in
-- baru; kunjungan lama boleh kosong.
alter table public.kunjungan add column if not exists foto_toko text;

alter table public.kunjungan add column if not exists foto_selfie text;

insert into storage.buckets (id, name, public)
values ('foto-kunjungan', 'foto-kunjungan', false)
on conflict (id) do nothing;

-- Sales hanya boleh mengunggah ke foldernya sendiri; Owner/Admin boleh melihat
-- semua foto, sales hanya fotonya sendiri.
drop policy if exists "foto_kunjungan_unggah" on storage.objects;

create policy "foto_kunjungan_unggah" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'foto-kunjungan' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "foto_kunjungan_ganti" on storage.objects;

create policy "foto_kunjungan_ganti" on storage.objects
  for update to authenticated
  using (bucket_id = 'foto-kunjungan' and (storage.foldername(name))[1] = auth.uid()::text);

drop policy if exists "foto_kunjungan_baca" on storage.objects;

create policy "foto_kunjungan_baca" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'foto-kunjungan'
    and ((storage.foldername(name))[1] = auth.uid()::text or public.peran_saya() in ('Owner', 'Admin'))
  );

create index if not exists kunjungan_check_in_idx on public.kunjungan (check_in desc);

create index if not exists kunjungan_salesman_idx on public.kunjungan (kode_salesman);

create index if not exists kunjungan_pelanggan_idx on public.kunjungan (kode_pelanggan);

create table if not exists public.kunjungan_aktivitas (
  id              bigint generated always as identity primary key,
  kode_kunjungan  varchar(10) not null references public.kunjungan (kode) on delete cascade on update cascade,
  waktu           timestamptz not null default now(),
  keterangan      text not null
);

create index if not exists kunjungan_aktivitas_kode_idx on public.kunjungan_aktivitas (kode_kunjungan);

alter table public.kunjungan enable row level security;

alter table public.kunjungan_aktivitas enable row level security;

-- Kunjungan: Owner/Admin melihat semua, salesman hanya miliknya. Tidak ada policy
-- insert/update (lewat fungsi saja); hanya Owner yang boleh menghapus.
drop policy if exists "kunjungan_baca" on public.kunjungan;

create policy "kunjungan_baca" on public.kunjungan
  for select to authenticated
  using (public.peran_saya() in ('Owner', 'Admin') or kode_salesman = public.salesman_saya());

drop policy if exists "kunjungan_hapus" on public.kunjungan;

create policy "kunjungan_hapus" on public.kunjungan
  for delete to authenticated using (public.peran_saya() = 'Owner');

-- Aktivitas mengikuti hak akses kunjungannya (subquery ikut terkena RLS kunjungan).
drop policy if exists "aktivitas_baca" on public.kunjungan_aktivitas;

create policy "aktivitas_baca" on public.kunjungan_aktivitas
  for select to authenticated
  using (exists (select 1 from public.kunjungan k where k.kode = kode_kunjungan));

-- ------------------------------------------------------------ jarak_meter
-- Jarak dua titik GPS dalam meter (rumus haversine).
create or replace function public.jarak_meter(
  lat1 double precision, lng1 double precision, lat2 double precision, lng2 double precision
) returns double precision
language sql
immutable
as $$
  select 2 * 6371000 * asin(sqrt(
    power(sin(radians(lat2 - lat1) / 2), 2)
    + cos(radians(lat1)) * cos(radians(lat2)) * power(sin(radians(lng2 - lng1) / 2), 2)
  ))
$$;

-- ------------------------------------------------------ check_in_kunjungan
-- Salesman check-in di outlet. Waktu dari server.
-- Syarat sah: akun terdaftar sebagai salesman aktif, lokasi GPS wajib, dan berada
-- dalam radius 100 m dari titik outlet yang didaftarkan di Data Pelanggan.
-- p_kode_pelanggan kosong = outlet baru: didaftarkan ke Data Pelanggan dengan
-- titik lokasi = lokasi salesman saat ini.
-- Satu salesman hanya boleh punya satu kunjungan yang belum check-out.
-- Mengembalikan nomor kunjungan (KJ00001). Nomor 'KJT..' (data contoh) tidak dihitung.
drop function if exists public.check_in_kunjungan(text, text, double precision, double precision, text);

drop function if exists public.check_in_kunjungan(text, text, double precision, double precision, text, text);

create or replace function public.check_in_kunjungan(
  p_outlet         text,
  p_daerah         text default '',
  p_lat            double precision default null,
  p_lng            double precision default null,
  p_catatan        text default '',
  p_kode_pelanggan text default null,
  p_foto_toko      text default null,
  p_foto_selfie    text default null
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_sales     text := public.salesman_saya();
  v_aktif     text;
  v_n         integer;
  v_kode      text;
  v_jarak     double precision;
  v_pelanggan text;
  p           public.pelanggan;
begin
  if public.peran_saya() is null then
    raise exception 'Akun Anda belum aktif.';
  end if;
  if v_sales is null then
    raise exception 'Akun Anda belum terdaftar sebagai salesman aktif.';
  end if;
  if p_lat is null or p_lng is null then
    raise exception 'Lokasi GPS wajib untuk check-in. Izinkan akses lokasi lalu coba lagi.';
  end if;
  -- Selfie wajib dan harus berada di folder milik akun ini. Foto toko tidak
  -- lagi diambil saat check-in (ada di Data Pelanggan); parameternya tetap
  -- ada supaya aplikasi lama masih bisa memanggil fungsi ini.
  if coalesce(p_foto_selfie, '') not like auth.uid()::text || '/%' then
    raise exception 'Foto selfie wajib untuk check-in.';
  end if;

  select kode into v_aktif from public.kunjungan where kode_salesman = v_sales and check_out is null limit 1;
  if v_aktif is not null then
    raise exception 'Anda masih punya kunjungan yang belum check-out (%).', v_aktif;
  end if;

  if p_kode_pelanggan is not null then
    select * into p from public.pelanggan where kode = p_kode_pelanggan;
    if not found then
      raise exception 'Outlet % tidak ditemukan.', p_kode_pelanggan;
    end if;
    if p.lat is null or p.lng is null then
      raise exception 'Outlet % belum punya titik lokasi. Daftarkan titiknya dulu saat berada di outlet.', p.nama;
    end if;
    v_jarak := public.jarak_meter(p_lat, p_lng, p.lat, p.lng);
    if v_jarak > 100 then
      raise exception 'Anda berada % m dari %. Check-in hanya bisa dalam radius 100 m dari outlet.',
        round(v_jarak), p.nama;
    end if;
    v_pelanggan := p.kode;
  else
    -- Outlet baru dari lapangan: daftarkan dengan titik lokasi salesman saat ini.
    if coalesce(trim(p_outlet), '') = '' then
      raise exception 'Pilih outlet terlebih dahulu.';
    end if;
    if exists (select 1 from public.pelanggan where lower(nama) = lower(trim(p_outlet))) then
      raise exception 'Outlet % sudah terdaftar. Pilih dari daftar pelanggan.', trim(p_outlet);
    end if;
    perform pg_advisory_xact_lock(hashtext('nomor_pelanggan'));
    select coalesce(max(substring(kode from 4)::int), 0) + 1 into v_n
    from public.pelanggan where kode ~ '^PLG[0-9]+$';
    v_pelanggan := 'PLG' || lpad(v_n::text, 3, '0');
    insert into public.pelanggan (kode, nama, daerah, lat, lng)
    values (v_pelanggan, left(trim(p_outlet), 100), left(coalesce(p_daerah, ''), 50), p_lat, p_lng);
  end if;

  perform pg_advisory_xact_lock(hashtext('nomor_kunjungan'));
  select coalesce(max(substring(kode from 3)::int), 0) + 1 into v_n
  from public.kunjungan where kode ~ '^KJ[0-9]+$';
  v_kode := 'KJ' || lpad(v_n::text, 5, '0');

  insert into public.kunjungan
    (kode, kode_salesman, kode_pelanggan, check_in, lat_in, lng_in, catatan, foto_toko, foto_selfie)
  values (v_kode, v_sales, v_pelanggan, now(), p_lat, p_lng, coalesce(trim(p_catatan), ''),
          p_foto_toko, p_foto_selfie);
  return v_kode;
end $$;

-- ----------------------------------------------------- check_out_kunjungan
-- Check-out baru bisa minimal 10 menit setelah check-in (syarat kunjungan sah).
create or replace function public.check_out_kunjungan(
  p_kode    text,
  p_lat     double precision default null,
  p_lng     double precision default null,
  p_catatan text default ''
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_masuk timestamptz;
  v_sales text := public.salesman_saya();
begin
  if public.peran_saya() is null then
    raise exception 'Akun Anda belum aktif.';
  end if;
  select check_in into v_masuk from public.kunjungan
  where kode = p_kode and kode_salesman = v_sales and check_out is null;
  if v_masuk is not null and now() - v_masuk < interval '10 minutes' then
    raise exception 'Check-out baru bisa 10 menit setelah check-in (sisa % menit).',
      ceil(extract(epoch from (v_masuk + interval '10 minutes' - now())) / 60);
  end if;
  update public.kunjungan
  set check_out = now(),
      lat_out = p_lat,
      lng_out = p_lng,
      catatan = case
        when trim(coalesce(p_catatan, '')) = '' then catatan
        when catatan = '' then trim(p_catatan)
        else catatan || E'\n' || trim(p_catatan)
      end
  where kode = p_kode and kode_salesman = v_sales and check_out is null;
  if not found then
    raise exception 'Kunjungan % tidak ditemukan atau sudah check-out.', p_kode;
  end if;
end $$;

-- ------------------------------------------------- tambah_aktivitas_kunjungan
create or replace function public.tambah_aktivitas_kunjungan(p_kode text, p_keterangan text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if public.peran_saya() is null then
    raise exception 'Akun Anda belum aktif.';
  end if;
  if coalesce(trim(p_keterangan), '') = '' then
    raise exception 'Tulis aktivitasnya terlebih dahulu.';
  end if;
  insert into public.kunjungan_aktivitas (kode_kunjungan, waktu, keterangan)
  select k.kode, now(), trim(p_keterangan)
  from public.kunjungan k
  where k.kode = p_kode and k.kode_salesman = public.salesman_saya() and k.check_out is null;
  if not found then
    raise exception 'Kunjungan % tidak ditemukan atau sudah check-out.', p_kode;
  end if;
end $$;

revoke all on function public.check_in_kunjungan(text, text, double precision, double precision, text, text, text, text) from public;

revoke all on function public.check_out_kunjungan(text, double precision, double precision, text) from public;

revoke all on function public.tambah_aktivitas_kunjungan(text, text) from public;

grant execute on function public.check_in_kunjungan(text, text, double precision, double precision, text, text, text, text) to authenticated;

grant execute on function public.check_out_kunjungan(text, double precision, double precision, text) to authenticated;

-- Owner/Admin membantu check-out kunjungan yang masih berjalan, tanpa syarat
-- jarak ke outlet (mis. sales lupa check-out dan sudah jauh). Lokasi keluar
-- dikosongkan dan kunjungan diberi catatan siapa yang membantu.
create or replace function public.bantu_check_out_kunjungan(
  p_kode   text,
  p_alasan text default ''
) returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_nama text;
  v_teks text;
begin
  if coalesce(public.peran_saya(), '') not in ('Owner', 'Admin') then
    raise exception 'Hanya Owner atau Admin yang boleh membantu check-out.';
  end if;
  select nama into v_nama from public.pengguna where id = auth.uid();
  v_teks := 'Dibantu check-out oleh ' || coalesce(nullif(v_nama, ''), 'Admin')
            || case when trim(coalesce(p_alasan, '')) = '' then '' else ': ' || trim(p_alasan) end;
  update public.kunjungan
  set check_out = now(),
      catatan = case when catatan = '' then v_teks else catatan || E'\n' || v_teks end
  where kode = p_kode and check_out is null;
  if not found then
    raise exception 'Kunjungan % tidak ditemukan atau sudah check-out.', p_kode;
  end if;
end $$;

revoke all on function public.bantu_check_out_kunjungan(text, text) from public;

grant execute on function public.bantu_check_out_kunjungan(text, text) to authenticated;

grant execute on function public.tambah_aktivitas_kunjungan(text, text) to authenticated;

notify pgrst, 'reload schema';
