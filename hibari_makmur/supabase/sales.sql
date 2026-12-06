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

create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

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

drop trigger if exists pengguna_buat_salesman on public.pengguna;
create trigger pengguna_buat_salesman
  after insert or update of role, aktif on public.pengguna
  for each row execute function public.buat_salesman_dari_pengguna();

-- Akun Sales aktif yang sudah ada.
do $$
declare
  p   record;
  v_n integer;
begin
  for p in
    select g.id, g.nama, g.email from public.pengguna g
    where g.role = 'Sales' and g.aktif
      and not exists (select 1 from public.salesman s where s.id_pengguna = g.id)
    order by g.dibuat_pada
  loop
    select coalesce(max(substring(kode from 4)::int), 0) + 1 into v_n
    from public.salesman where kode ~ '^SLS[0-9]+$';
    insert into public.salesman (kode, id_pengguna, nama)
    values ('SLS' || lpad(v_n::text, 3, '0'), p.id, left(coalesce(nullif(p.nama, ''), p.email), 100));
  end loop;
end $$;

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

-- -------------------------------------------------------- pesanan_penjualan
create table if not exists public.pesanan_penjualan (
  kode            varchar(10) primary key,               -- PS00001
  kode_salesman   varchar(10) not null,                  -- salesman yang mengambil pesanan
  kode_pelanggan  varchar(10) not null,                  -- outlet yang memesan
  tanggal         timestamptz not null default now(),
  status          varchar(10) not null default 'Baru',      -- Baru / Pending / Diproses / Dibatalkan (lihat constraint di bawah)
  catatan         text not null default '',
  diskon          numeric(14, 2) not null default 0 check (diskon >= 0),  -- potongan seluruh pesanan (rupiah)
  kode_kunjungan  varchar(10),
  diproses_oleh   uuid,                                  -- Owner/Admin yang memproses / membatalkan
  dibuat_pada     timestamptz not null default now(),
  diubah_pada     timestamptz not null default now(),
  constraint pesanan_penjualan_kode_salesman_fkey foreign key (kode_salesman)
    references public.salesman (kode) on update cascade on delete restrict,
  constraint pesanan_penjualan_kode_pelanggan_fkey foreign key (kode_pelanggan)
    references public.pelanggan (kode) on update cascade on delete restrict,
  constraint pesanan_penjualan_kode_kunjungan_fkey foreign key (kode_kunjungan)
    references public.kunjungan (kode) on update cascade on delete set null,
  constraint pesanan_penjualan_diproses_oleh_fkey foreign key (diproses_oleh)
    references public.pengguna (id) on delete set null
);

-- Pending: pesanan ditunda Admin (mis. stok kosong) beserta alasannya; nanti
-- tetap bisa diproses atau dibatalkan. Database lama: constraint status diganti.
alter table public.pesanan_penjualan add column if not exists alasan_pending varchar(200) not null default '';
-- Database yang dulu tabelnya bernama pesanan_sales masih membawa constraint
-- lama "pesanan_sales_status_check" (tanpa 'Pending'), jadi ikut dihapus.
alter table public.pesanan_penjualan drop constraint if exists pesanan_sales_status_check;

-- Sisa nama lama pesanan_sales_* (constraint, index, trigger) diganti ke nama
-- baru pesanan_penjualan_*; kalau versi barunya sudah ada, yang lama (dobel)
-- dihapus. Aturannya sama persis, data tidak berubah. Aman dijalankan ulang.
do $$
declare
  r record;
begin
  for r in select * from (values
    ('pesanan_penjualan',      'pesanan_sales_pkey',                  'pesanan_penjualan_pkey'),
    ('pesanan_penjualan',      'pesanan_sales_diproses_oleh_fkey',    'pesanan_penjualan_diproses_oleh_fkey'),
    ('pesanan_penjualan',      'pesanan_sales_diskon_check',          'pesanan_penjualan_diskon_check'),
    ('pesanan_penjualan',      'pesanan_sales_kode_kunjungan_fkey',   'pesanan_penjualan_kode_kunjungan_fkey'),
    ('pesanan_penjualan',      'pesanan_sales_kode_pelanggan_fkey',   'pesanan_penjualan_kode_pelanggan_fkey'),
    ('pesanan_penjualan_item', 'pesanan_sales_item_pkey',             'pesanan_penjualan_item_pkey'),
    ('pesanan_penjualan_item', 'pesanan_sales_item_diskon_check',     'pesanan_penjualan_item_diskon_check'),
    ('pesanan_penjualan_item', 'pesanan_sales_item_isi_check',        'pesanan_penjualan_item_isi_check'),
    ('pesanan_penjualan_item', 'pesanan_sales_item_qty_check',        'pesanan_penjualan_item_qty_check'),
    ('pesanan_penjualan_item', 'pesanan_sales_item_kode_barang_fkey', 'pesanan_penjualan_item_kode_barang_fkey'),
    ('pesanan_penjualan_item', 'pesanan_sales_item_kode_pesanan_fkey','pesanan_penjualan_item_kode_pesanan_fkey')
  ) v(tabel, lama, baru) loop
    if exists (select 1 from pg_constraint
               where conrelid = to_regclass('public.' || r.tabel) and conname = r.lama) then
      if exists (select 1 from pg_constraint
                 where conrelid = to_regclass('public.' || r.tabel) and conname = r.baru) then
        execute format('alter table public.%I drop constraint %I', r.tabel, r.lama);
      else
        execute format('alter table public.%I rename constraint %I to %I', r.tabel, r.lama, r.baru);
      end if;
    end if;
  end loop;

  if to_regclass('public.pesanan_sales_status_idx') is not null then
    if to_regclass('public.pesanan_penjualan_status_idx') is not null then
      drop index public.pesanan_sales_status_idx;
    else
      alter index public.pesanan_sales_status_idx rename to pesanan_penjualan_status_idx;
    end if;
  end if;
  if to_regclass('public.pesanan_sales_item_kode_idx') is not null then
    if to_regclass('public.pesanan_penjualan_item_kode_idx') is not null then
      drop index public.pesanan_sales_item_kode_idx;
    else
      alter index public.pesanan_sales_item_kode_idx rename to pesanan_penjualan_item_kode_idx;
    end if;
  end if;
end $$;
-- Trigger lama dobel dengan pesanan_penjualan_diubah_pada (dibuat di bawah).
drop trigger if exists pesanan_sales_diubah_pada on public.pesanan_penjualan;
alter table public.pesanan_penjualan drop constraint if exists pesanan_penjualan_status_check;
alter table public.pesanan_penjualan add constraint pesanan_penjualan_status_check
  check (status in ('Baru', 'Pending', 'Diproses', 'Dibatalkan'));

create index if not exists pesanan_penjualan_status_idx on public.pesanan_penjualan (status, tanggal desc);
create index if not exists pesanan_penjualan_salesman_idx on public.pesanan_penjualan (kode_salesman);

create table if not exists public.pesanan_penjualan_item (
  id            bigint generated always as identity primary key,
  kode_pesanan  varchar(10) not null references public.pesanan_penjualan (kode) on delete cascade on update cascade,
  urutan        smallint not null default 0,
  kode_barang   varchar(20) not null references public.barang (kode) on update cascade on delete restrict,
  satuan        varchar(20) not null,                   -- satuan yang dipilih saat memesan (Pcs/Kotak/Dus)
  isi           smallint not null default 1 check (isi > 0),  -- isi 1 satuan itu dalam satuan dasar barang
  qty           integer not null check (qty > 0),
  harga         numeric(14, 2) not null,                -- per satuan pesanan (mis. per Dus)
  diskon        numeric(5, 2) not null default 0 check (diskon between 0 and 100)  -- persen per barang
);

create index if not exists pesanan_penjualan_item_kode_idx on public.pesanan_penjualan_item (kode_pesanan);

-- Penjualan (pengiriman) mencatat nomor pesanan asalnya. Dipasang di sini karena
-- tabel pesanan_penjualan baru ada setelah transaksi.sql.
do $$ begin
  alter table public.penjualan add constraint penjualan_kode_pesanan_fkey
    foreign key (kode_pesanan) references public.pesanan_penjualan (kode) on update cascade on delete restrict;
exception when duplicate_object then null; end $$;

drop trigger if exists pesanan_penjualan_diubah_pada on public.pesanan_penjualan;
create trigger pesanan_penjualan_diubah_pada before update on public.pesanan_penjualan
  for each row execute function public.set_diubah_pada();

-- -------------------------------------------------------------- Keamanan
alter table public.salesman enable row level security;
alter table public.kunjungan enable row level security;
alter table public.kunjungan_aktivitas enable row level security;
alter table public.pesanan_penjualan enable row level security;
alter table public.pesanan_penjualan_item enable row level security;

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

-- Pesanan: Owner/Admin mengubah status (memproses / membatalkan).
drop policy if exists "pesanan_baca" on public.pesanan_penjualan;
create policy "pesanan_baca" on public.pesanan_penjualan
  for select to authenticated
  using (public.peran_saya() in ('Owner', 'Admin') or kode_salesman = public.salesman_saya());

drop policy if exists "pesanan_ubah" on public.pesanan_penjualan;
create policy "pesanan_ubah" on public.pesanan_penjualan
  for update to authenticated
  using (public.peran_saya() in ('Owner', 'Admin'))
  with check (public.peran_saya() in ('Owner', 'Admin'));

drop policy if exists "pesanan_hapus" on public.pesanan_penjualan;
create policy "pesanan_hapus" on public.pesanan_penjualan
  for delete to authenticated using (public.peran_saya() = 'Owner');

drop policy if exists "pesanan_item_baca" on public.pesanan_penjualan_item;
create policy "pesanan_item_baca" on public.pesanan_penjualan_item
  for select to authenticated
  using (exists (select 1 from public.pesanan_penjualan p where p.kode = kode_pesanan));

grant select, insert, update, delete on public.salesman to authenticated;
grant select, update, delete on public.kunjungan, public.kunjungan_aktivitas,
  public.pesanan_penjualan, public.pesanan_penjualan_item to authenticated;
revoke insert on public.kunjungan, public.kunjungan_aktivitas,
  public.pesanan_penjualan, public.pesanan_penjualan_item from authenticated;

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

-- ----------------------------------------------- simpan_pesanan_penjualan
-- p_items: [{"kode_barang": "...", "satuan": "Dus", "qty": 1, "harga": 846000, "diskon": 5}, ...]
-- (harga per satuan transaksi; diskon = persen per barang). Untuk salesman harga
-- selalu dihitung dari harga jual di data barang x isi satuan (tidak bisa diubah),
-- seperti simpan_transaksi. Isi satuan dihitung ulang dari data barang.
-- p_kode_pelanggan: kode outlet; kalau kosong dicari dari nama di p_outlet.
-- Pesanan dicatat atas nama salesman yang login.
-- Mengembalikan nomor pesanan (PS00001). Nomor 'PST..' (contoh) tidak dihitung.
drop function if exists public.simpan_pesanan_sales(text, text, text, text, jsonb, numeric);
drop function if exists public.simpan_pesanan_sales(text, text, text, text, jsonb, numeric, text);
-- Pembayaran yang dipilih sales untuk pesanan (hari): 0 = Kontan, 30/60 = Kredit.
alter table public.pesanan_penjualan
  add column if not exists termin smallint not null default 0 check (termin >= 0);

drop function if exists public.simpan_pesanan_penjualan(text, text, text, jsonb, numeric, text);
create or replace function public.simpan_pesanan_penjualan(
  p_outlet         text,
  p_catatan        text,
  p_kode_kunjungan text,
  p_items          jsonb,
  p_diskon         numeric default 0,
  p_kode_pelanggan text default null,
  p_termin         integer default null
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_peran  text := public.peran_saya();
  v_sales  text := public.salesman_saya();
  v_plg    text := nullif(trim(coalesce(p_kode_pelanggan, '')), '');
  v_n      integer;
  v_kode   text;
  v_it     jsonb;
  v_qty    integer;
  v_harga  numeric;
  v_diskon numeric;
  v_isi    integer;
  v_satuan text;
  b        public.barang;
begin
  if v_peran is null then
    raise exception 'Akun Anda belum aktif.';
  end if;
  if v_sales is null then
    raise exception 'Akun Anda belum terdaftar sebagai salesman aktif.';
  end if;
  if v_plg is null then
    select kode into v_plg from public.pelanggan
    where lower(nama) = lower(trim(coalesce(p_outlet, ''))) order by kode limit 1;
  elsif not exists (select 1 from public.pelanggan where kode = v_plg) then
    v_plg := null;
  end if;
  if v_plg is null then
    raise exception 'Pilih outlet yang terdaftar di Data Pelanggan.';
  end if;
  if p_items is null or jsonb_array_length(p_items) = 0 then
    raise exception 'Tambahkan minimal satu barang.';
  end if;
  if coalesce(p_diskon, 0) < 0 then
    raise exception 'Diskon tidak boleh negatif.';
  end if;
  if p_kode_kunjungan is not null and not exists (
    select 1 from public.kunjungan where kode = p_kode_kunjungan and kode_salesman = v_sales
  ) then
    raise exception 'Kunjungan % tidak ditemukan.', p_kode_kunjungan;
  end if;

  perform pg_advisory_xact_lock(hashtext('nomor_pesanan_penjualan'));
  select coalesce(max(substring(kode from 3)::int), 0) + 1 into v_n
  from public.pesanan_penjualan where kode ~ '^PS[0-9]+$';
  v_kode := 'PS' || lpad(v_n::text, 5, '0');

  -- Tanpa pilihan dari aplikasi (versi lama): ikut termin bawaan pelanggan.
  insert into public.pesanan_penjualan
    (kode, kode_salesman, kode_pelanggan, tanggal, status, catatan, diskon, kode_kunjungan, termin)
  values
    (v_kode, v_sales, v_plg, now(), 'Baru', coalesce(trim(p_catatan), ''), coalesce(p_diskon, 0), p_kode_kunjungan,
     greatest(coalesce(p_termin, (select termin from public.pelanggan where kode = v_plg), 0), 0));

  for i in 0 .. jsonb_array_length(p_items) - 1 loop
    v_it     := p_items -> i;
    v_qty    := (v_it->>'qty')::int;
    v_diskon := coalesce((v_it->>'diskon')::numeric, 0);
    if v_qty is null or v_qty <= 0 then
      raise exception 'Jumlah barang harus lebih dari 0.';
    end if;
    if v_diskon < 0 or v_diskon > 100 then
      raise exception 'Diskon barang harus 0 sampai 100 persen.';
    end if;
    select * into b from public.barang where kode = v_it->>'kode_barang';
    if not found then
      raise exception 'Barang % tidak ditemukan', v_it->>'kode_barang';
    end if;
    v_isi    := public.isi_satuan(v_it->>'satuan', b.satuan, b.isi_kotak, b.isi_dus);
    v_satuan := case when v_isi = 1 then b.satuan else v_it->>'satuan' end;
    v_harga  := case when v_peran = 'Sales' then b.harga_jual * v_isi else (v_it->>'harga')::numeric end;
    if v_harga is null or v_harga <= 0 then
      raise exception 'Harga % belum diisi.', b.nama;
    end if;

    insert into public.pesanan_penjualan_item
      (kode_pesanan, urutan, kode_barang, satuan, isi, qty, harga, diskon)
    values
      (v_kode, i, b.kode, v_satuan, v_isi, v_qty, v_harga, v_diskon);
  end loop;

  return v_kode;
end $$;

revoke all on function public.check_in_kunjungan(text, text, double precision, double precision, text, text, text, text) from public;
revoke all on function public.check_out_kunjungan(text, double precision, double precision, text) from public;
revoke all on function public.tambah_aktivitas_kunjungan(text, text) from public;
revoke all on function public.simpan_pesanan_penjualan(text, text, text, jsonb, numeric, text, integer) from public;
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
grant execute on function public.simpan_pesanan_penjualan(text, text, text, jsonb, numeric, text, integer) to authenticated;

-- ------------------------------------------------- pisah_pesanan_pending
-- Admin memilih sebagian barang pesanan untuk dipending (mis. stok kosong).
-- Barang terpilih (p_posisi = urutan ke-0,1,.. seperti tampil di aplikasi)
-- dipindah ke pesanan baru berstatus Pending dengan kode_pesanan_asal = pesanan
-- lama; sisanya tetap di pesanan lama untuk diproses jadi penjualan.
-- Mengembalikan nomor pesanan pending yang baru.
alter table public.pesanan_penjualan add column if not exists kode_pesanan_asal varchar(10);
do $$ begin
  alter table public.pesanan_penjualan add constraint pesanan_penjualan_kode_pesanan_asal_fkey
    foreign key (kode_pesanan_asal) references public.pesanan_penjualan (kode) on update cascade on delete set null;
exception when duplicate_object then null; end $$;

create or replace function public.pisah_pesanan_pending(
  p_kode   text,
  p_posisi integer[],
  p_alasan text default ''
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  ps      public.pesanan_penjualan;
  v_total integer;
  v_pilih integer;
  v_n     integer;
  v_kode  text;
begin
  if public.peran_saya() not in ('Owner', 'Admin') then
    raise exception 'Hanya Owner/Admin yang boleh memending pesanan.';
  end if;
  select * into ps from public.pesanan_penjualan where kode = p_kode for update;
  if not found or ps.status not in ('Baru', 'Pending') then
    raise exception 'Pesanan % sudah diproses atau dibatalkan pengguna lain. Muat ulang halaman.', p_kode;
  end if;
  select count(*) into v_total from public.pesanan_penjualan_item where kode_pesanan = p_kode;
  select count(distinct x) into v_pilih from unnest(coalesce(p_posisi, '{}')) x where x >= 0 and x < v_total;
  if v_pilih = 0 then
    raise exception 'Pilih barang yang mau dipending.';
  end if;
  if v_pilih >= v_total then
    raise exception 'Semua barang dipilih: pending seluruh pesanan saja.';
  end if;

  perform pg_advisory_xact_lock(hashtext('nomor_pesanan_penjualan'));
  select coalesce(max(substring(kode from 3)::int), 0) + 1 into v_n
  from public.pesanan_penjualan where kode ~ '^PS[0-9]+$';
  v_kode := 'PS' || lpad(v_n::text, 5, '0');

  insert into public.pesanan_penjualan
    (kode, kode_salesman, kode_pelanggan, tanggal, status, catatan, diskon, kode_kunjungan, termin,
     alasan_pending, diproses_oleh, kode_pesanan_asal)
  values
    (v_kode, ps.kode_salesman, ps.kode_pelanggan, ps.tanggal, 'Pending',
     'Sisa pesanan ' || ps.kode || case when ps.catatan = '' then '' else '. ' || ps.catatan end,
     0, ps.kode_kunjungan, ps.termin, left(coalesce(trim(p_alasan), ''), 200), auth.uid(), ps.kode);

  update public.pesanan_penjualan_item i
  set kode_pesanan = v_kode
  from (
    select id, row_number() over (order by urutan, id) - 1 as pos
    from public.pesanan_penjualan_item where kode_pesanan = p_kode
  ) u
  where i.id = u.id and u.pos = any(p_posisi);

  return v_kode;
end $$;

revoke all on function public.pisah_pesanan_pending(text, integer[], text) from public;
grant execute on function public.pisah_pesanan_pending(text, integer[], text) to authenticated;

-- ------------------------------------------------- proses_pesanan_penjualan
-- Tombol Proses di Pesanan Sales dalam SATU panggilan (lebih cepat dari tiga
-- panggilan terpisah) dan SATU transaksi database: barang terpilih dipisah ke
-- pesanan Pending (opsional), pesanan dikunci jadi Diproses, lalu faktur
-- penjualan dibuat lewat simpan_transaksi. Kalau satu langkah gagal (mis. stok
-- kurang), semuanya batal dan pesanan kembali seperti semula.
-- p_items = barang yang diproses (selain yang dipending), format simpan_transaksi.
-- Mengembalikan {"penjualan": "PJ...", "pending": "PS..." atau null}.
create or replace function public.proses_pesanan_penjualan(
  p_kode         text,
  p_tanggal      date,
  p_pihak        text,
  p_status       text,
  p_catatan      text,
  p_items        jsonb,
  p_daerah       text default '',
  p_diskon       numeric default 0,
  p_kode_pihak   text default null,
  p_jatuh_tempo  date default null,
  p_posisi       integer[] default '{}',
  p_alasan       text default ''
) returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_status    text;
  v_pending   text;
  v_penjualan text;
begin
  if public.peran_saya() not in ('Owner', 'Admin') then
    raise exception 'Hanya Owner/Admin yang boleh memproses pesanan.';
  end if;
  select status into v_status from public.pesanan_penjualan where kode = p_kode for update;
  if not found or v_status not in ('Baru', 'Pending') then
    raise exception 'Pesanan % sudah diproses atau dibatalkan pengguna lain. Muat ulang halaman.', p_kode;
  end if;

  if coalesce(array_length(p_posisi, 1), 0) > 0 then
    v_pending := public.pisah_pesanan_pending(p_kode, p_posisi, p_alasan);
  end if;

  update public.pesanan_penjualan
  set status = 'Diproses', diproses_oleh = auth.uid()
  where kode = p_kode;

  v_penjualan := public.simpan_transaksi(
    p_jenis        => 'penjualan',
    p_tanggal      => p_tanggal,
    p_pihak        => p_pihak,
    p_status       => p_status,
    p_catatan      => p_catatan,
    p_items        => p_items,
    p_daerah       => p_daerah,
    p_diskon       => p_diskon,
    p_kode_pihak   => p_kode_pihak,
    p_jatuh_tempo  => p_jatuh_tempo,
    p_kode_pesanan => p_kode);

  return jsonb_build_object('penjualan', v_penjualan, 'pending', v_pending);
end $$;

revoke all on function public.proses_pesanan_penjualan(text, date, text, text, text, jsonb, text, numeric, text, date, integer[], text) from public;
grant execute on function public.proses_pesanan_penjualan(text, date, text, text, text, jsonb, text, numeric, text, date, integer[], text) to authenticated;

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
drop trigger if exists pengguna_samakan_nama_salesman on public.pengguna;
create trigger pengguna_samakan_nama_salesman
  after update of nama on public.pengguna
  for each row execute function public.samakan_nama_salesman();
