-- Kunjungan & pesanan sales (aplikasi Android sales -> website owner/admin).
--
-- Jalankan SETELAH transaksi.sql dan pengguna.sql (memakai fungsi peran_saya()
-- dan tabel pengguna). Aman dijalankan ulang.
--
--   kunjungan            : check-in / check-out sales di outlet (waktu + GPS)
--   kunjungan_aktivitas  : catatan aktivitas sales selama kunjungan
--   pesanan_sales        : pesanan outlet yang diambil sales (status Baru/Diproses/Dibatalkan)
--   pesanan_sales_item   : barang dalam pesanan (qty & harga per satuan, isi dus/kotak)
--
-- Hak akses: Owner & Admin melihat semua dan memproses pesanan; Sales hanya melihat
-- data miliknya sendiri. Data baru dibuat lewat fungsi di bawah (check_in_kunjungan,
-- check_out_kunjungan, tambah_aktivitas_kunjungan, simpan_pesanan_sales), bukan insert
-- langsung, supaya waktu, nomor, dan harga ditentukan server dan tidak bisa dipalsukan.

create table if not exists public.kunjungan (
  kode        text primary key,                       -- KJ00001
  sales_id    uuid default auth.uid() references auth.users (id) on delete set null,
  sales_nama  text not null,
  outlet      text not null,                          -- nama pelanggan yang dikunjungi
  daerah      text not null default '',
  check_in    timestamptz not null default now(),
  check_out   timestamptz,
  lat_in      double precision,
  lng_in      double precision,
  lat_out     double precision,
  lng_out     double precision,
  catatan     text not null default '',
  dibuat_pada timestamptz not null default now()
);

create index if not exists kunjungan_check_in_idx on public.kunjungan (check_in desc);
create index if not exists kunjungan_sales_idx on public.kunjungan (sales_id);

create table if not exists public.kunjungan_aktivitas (
  id              bigint generated always as identity primary key,
  kode_kunjungan  text not null references public.kunjungan (kode) on delete cascade on update cascade,
  waktu           timestamptz not null default now(),
  keterangan      text not null
);

create index if not exists kunjungan_aktivitas_kode_idx on public.kunjungan_aktivitas (kode_kunjungan);

create table if not exists public.pesanan_sales (
  kode            text primary key,                   -- PS00001
  sales_id        uuid default auth.uid() references auth.users (id) on delete set null,
  sales_nama      text not null,
  outlet          text not null,
  daerah          text not null default '',
  tanggal         timestamptz not null default now(),
  status          text not null default 'Baru' check (status in ('Baru', 'Diproses', 'Dibatalkan')),
  catatan         text not null default '',
  diskon          numeric(14, 2) not null default 0,  -- potongan seluruh pesanan (rupiah)
  kode_kunjungan  text references public.kunjungan (kode) on delete set null on update cascade,
  kode_penjualan  text,                               -- diisi saat diproses menjadi penjualan
  diproses_oleh   text,
  dibuat_pada     timestamptz not null default now(),
  diubah_pada     timestamptz not null default now()
);

create index if not exists pesanan_sales_status_idx on public.pesanan_sales (status, tanggal desc);
create index if not exists pesanan_sales_sales_idx on public.pesanan_sales (sales_id);

create table if not exists public.pesanan_sales_item (
  id            bigint generated always as identity primary key,
  kode_pesanan  text not null references public.pesanan_sales (kode) on delete cascade on update cascade,
  urutan        integer not null default 0,
  kode_barang   text not null,
  nama_barang   text not null,
  satuan        text not null,
  qty           integer not null check (qty > 0),
  harga         numeric(14, 2) not null,              -- per satuan transaksi (mis. per Dus)
  diskon        numeric(5, 2) not null default 0,     -- persen per barang
  isi           integer not null default 1,           -- isi satu satuan dalam satuan dasar
  satuan_dasar  text not null default ''
);

create index if not exists pesanan_sales_item_kode_idx on public.pesanan_sales_item (kode_pesanan);

create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

drop trigger if exists pesanan_sales_diubah_pada on public.pesanan_sales;
create trigger pesanan_sales_diubah_pada before update on public.pesanan_sales
  for each row execute function public.set_diubah_pada();

-- -------------------------------------------------------------- Keamanan
alter table public.kunjungan enable row level security;
alter table public.kunjungan_aktivitas enable row level security;
alter table public.pesanan_sales enable row level security;
alter table public.pesanan_sales_item enable row level security;

-- Kunjungan: Owner/Admin melihat semua, Sales hanya miliknya. Tidak ada policy
-- insert/update untuk kunjungan dan pesanan baru (lewat fungsi saja); hanya
-- Owner yang boleh menghapus.
drop policy if exists "kunjungan_baca" on public.kunjungan;
create policy "kunjungan_baca" on public.kunjungan
  for select to authenticated
  using (public.peran_saya() in ('Owner', 'Admin') or sales_id = auth.uid());

drop policy if exists "kunjungan_tambah" on public.kunjungan;
drop policy if exists "kunjungan_ubah" on public.kunjungan;

drop policy if exists "kunjungan_hapus" on public.kunjungan;
create policy "kunjungan_hapus" on public.kunjungan
  for delete to authenticated using (public.peran_saya() = 'Owner');

-- Aktivitas mengikuti hak akses kunjungannya (subquery ikut terkena RLS kunjungan).
drop policy if exists "aktivitas_baca" on public.kunjungan_aktivitas;
create policy "aktivitas_baca" on public.kunjungan_aktivitas
  for select to authenticated
  using (exists (select 1 from public.kunjungan k where k.kode = kode_kunjungan));

drop policy if exists "aktivitas_tambah" on public.kunjungan_aktivitas;

-- Pesanan: Owner/Admin mengubah status (memproses / membatalkan).
drop policy if exists "pesanan_baca" on public.pesanan_sales;
create policy "pesanan_baca" on public.pesanan_sales
  for select to authenticated
  using (public.peran_saya() in ('Owner', 'Admin') or sales_id = auth.uid());

drop policy if exists "pesanan_tambah" on public.pesanan_sales;

drop policy if exists "pesanan_ubah" on public.pesanan_sales;
create policy "pesanan_ubah" on public.pesanan_sales
  for update to authenticated
  using (public.peran_saya() in ('Owner', 'Admin'))
  with check (public.peran_saya() in ('Owner', 'Admin'));

drop policy if exists "pesanan_hapus" on public.pesanan_sales;
create policy "pesanan_hapus" on public.pesanan_sales
  for delete to authenticated using (public.peran_saya() = 'Owner');

drop policy if exists "pesanan_item_baca" on public.pesanan_sales_item;
create policy "pesanan_item_baca" on public.pesanan_sales_item
  for select to authenticated
  using (exists (select 1 from public.pesanan_sales p where p.kode = kode_pesanan));

drop policy if exists "pesanan_item_tambah" on public.pesanan_sales_item;

grant select, update, delete on public.kunjungan, public.kunjungan_aktivitas,
  public.pesanan_sales, public.pesanan_sales_item to authenticated;
revoke insert on public.kunjungan, public.kunjungan_aktivitas,
  public.pesanan_sales, public.pesanan_sales_item from authenticated;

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
-- Sales (atau Owner, untuk uji coba) check-in di outlet. Waktu dari server.
-- Syarat sah: lokasi GPS wajib, dan sales harus berada dalam radius 100 m dari
-- titik outlet yang didaftarkan Owner/Admin di Data Pelanggan.
-- p_kode_pelanggan kosong = outlet baru: didaftarkan ke Data Pelanggan dengan
-- titik lokasi = lokasi sales saat ini.
-- Satu orang hanya boleh punya satu kunjungan yang belum check-out.
-- Mengembalikan nomor kunjungan (KJ00001). Nomor 'KJT..' (data contoh) tidak
-- ikut dihitung.
drop function if exists public.check_in_kunjungan(text, text, double precision, double precision, text);
create or replace function public.check_in_kunjungan(
  p_outlet         text,
  p_daerah         text default '',
  p_lat            double precision default null,
  p_lng            double precision default null,
  p_catatan        text default '',
  p_kode_pelanggan text default null
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_nama   text;
  v_peran  text;
  v_aktif  text;
  v_n      integer;
  v_kode   text;
  v_jarak  double precision;
  v_outlet text;
  v_daerah text;
  p        public.pelanggan;
begin
  select nama, role into v_nama, v_peran from public.pengguna where id = auth.uid() and aktif;
  if v_peran is null then
    raise exception 'Akun Anda belum aktif.';
  end if;
  if v_peran = 'Admin' then
    raise exception 'Check-in kunjungan hanya untuk Sales.';
  end if;
  if p_lat is null or p_lng is null then
    raise exception 'Lokasi GPS wajib untuk check-in. Izinkan akses lokasi lalu coba lagi.';
  end if;

  select kode into v_aktif from public.kunjungan where sales_id = auth.uid() and check_out is null limit 1;
  if v_aktif is not null then
    raise exception 'Anda masih punya kunjungan yang belum check-out (%).', v_aktif;
  end if;

  if p_kode_pelanggan is not null then
    select * into p from public.pelanggan where kode = p_kode_pelanggan;
    if not found then
      raise exception 'Outlet % tidak ditemukan.', p_kode_pelanggan;
    end if;
    if p.lat is null or p.lng is null then
      raise exception 'Outlet % belum punya titik lokasi. Minta Owner/Admin mengisinya di Data Pelanggan.', p.nama;
    end if;
    v_jarak := public.jarak_meter(p_lat, p_lng, p.lat, p.lng);
    if v_jarak > 100 then
      raise exception 'Anda berada % m dari %. Check-in hanya bisa dalam radius 100 m dari outlet.',
        round(v_jarak), p.nama;
    end if;
    v_outlet := p.nama;
    v_daerah := p.daerah;
  else
    -- Outlet baru dari lapangan: daftarkan dengan titik lokasi sales saat ini.
    if coalesce(trim(p_outlet), '') = '' then
      raise exception 'Pilih outlet terlebih dahulu.';
    end if;
    if exists (select 1 from public.pelanggan where lower(nama) = lower(trim(p_outlet))) then
      raise exception 'Outlet % sudah terdaftar. Pilih dari daftar pelanggan.', trim(p_outlet);
    end if;
    perform pg_advisory_xact_lock(hashtext('nomor_pelanggan'));
    select coalesce(max(substring(kode from 4)::int), 0) + 1 into v_n
    from public.pelanggan where kode ~ '^PLG[0-9]+$';
    perform set_config('sinar.lokasi_dari_checkin', '1', true);
    insert into public.pelanggan (kode, nama, daerah, lat, lng)
    values ('PLG' || lpad(v_n::text, 3, '0'), trim(p_outlet), coalesce(p_daerah, ''), p_lat, p_lng);
    perform set_config('sinar.lokasi_dari_checkin', '', true);
    v_outlet := trim(p_outlet);
    v_daerah := coalesce(p_daerah, '');
  end if;

  perform pg_advisory_xact_lock(hashtext('nomor_kunjungan'));
  select coalesce(max(substring(kode from 3)::int), 0) + 1 into v_n
  from public.kunjungan where kode ~ '^KJ[0-9]+$';
  v_kode := 'KJ' || lpad(v_n::text, 5, '0');

  insert into public.kunjungan (kode, sales_id, sales_nama, outlet, daerah, check_in, lat_in, lng_in, catatan)
  values (v_kode, auth.uid(), v_nama, v_outlet, v_daerah, now(), p_lat, p_lng,
          coalesce(trim(p_catatan), ''));
  return v_kode;
end $$;

-- ----------------------------------------------------- check_out_kunjungan
-- Check-out baru bisa minimal 30 menit setelah check-in (syarat kunjungan sah).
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
begin
  if public.peran_saya() is null then
    raise exception 'Akun Anda belum aktif.';
  end if;
  select check_in into v_masuk from public.kunjungan
  where kode = p_kode and sales_id = auth.uid() and check_out is null;
  if v_masuk is not null and now() - v_masuk < interval '30 minutes' then
    raise exception 'Check-out baru bisa 30 menit setelah check-in (sisa % menit).',
      ceil(extract(epoch from (v_masuk + interval '30 minutes' - now())) / 60);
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
  where kode = p_kode and sales_id = auth.uid() and check_out is null;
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
  where k.kode = p_kode and k.sales_id = auth.uid() and k.check_out is null;
  if not found then
    raise exception 'Kunjungan % tidak ditemukan atau sudah check-out.', p_kode;
  end if;
end $$;

-- ---------------------------------------------------- simpan_pesanan_sales
-- p_items: [{"kode_barang": "...", "satuan": "Dus", "qty": 1, "harga": 846000, "diskon": 5}, ...]
-- (harga per satuan transaksi; diskon = persen per barang). Untuk Sales harga
-- selalu dihitung dari harga jual di data barang x isi satuan (tidak bisa diubah),
-- seperti simpan_transaksi. Isi satuan dihitung ulang dari data barang.
-- Mengembalikan nomor pesanan (PS00001). Nomor 'PST..' (contoh) tidak dihitung.
create or replace function public.simpan_pesanan_sales(
  p_outlet         text,
  p_daerah         text,
  p_catatan        text,
  p_kode_kunjungan text,
  p_items          jsonb,
  p_diskon         numeric default 0
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_nama   text;
  v_peran  text;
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
  select nama, role into v_nama, v_peran from public.pengguna where id = auth.uid() and aktif;
  if v_peran is null then
    raise exception 'Akun Anda belum aktif.';
  end if;
  if coalesce(trim(p_outlet), '') = '' then
    raise exception 'Pilih outlet terlebih dahulu.';
  end if;
  if p_items is null or jsonb_array_length(p_items) = 0 then
    raise exception 'Tambahkan minimal satu barang.';
  end if;
  if coalesce(p_diskon, 0) < 0 then
    raise exception 'Diskon tidak boleh negatif.';
  end if;
  if p_kode_kunjungan is not null and not exists (
    select 1 from public.kunjungan where kode = p_kode_kunjungan and sales_id = auth.uid()
  ) then
    raise exception 'Kunjungan % tidak ditemukan.', p_kode_kunjungan;
  end if;

  perform pg_advisory_xact_lock(hashtext('nomor_pesanan_sales'));
  select coalesce(max(substring(kode from 3)::int), 0) + 1 into v_n
  from public.pesanan_sales where kode ~ '^PS[0-9]+$';
  v_kode := 'PS' || lpad(v_n::text, 5, '0');

  insert into public.pesanan_sales
    (kode, sales_id, sales_nama, outlet, daerah, tanggal, status, catatan, diskon, kode_kunjungan)
  values
    (v_kode, auth.uid(), v_nama, trim(p_outlet), coalesce(p_daerah, ''), now(), 'Baru',
     coalesce(trim(p_catatan), ''), coalesce(p_diskon, 0), p_kode_kunjungan);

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

    insert into public.pesanan_sales_item
      (kode_pesanan, urutan, kode_barang, nama_barang, satuan, qty, harga, diskon, isi, satuan_dasar)
    values
      (v_kode, i, b.kode, b.nama, v_satuan, v_qty, v_harga, v_diskon, v_isi, b.satuan);
  end loop;

  return v_kode;
end $$;

revoke all on function public.check_in_kunjungan(text, text, double precision, double precision, text, text) from public;
revoke all on function public.check_out_kunjungan(text, double precision, double precision, text) from public;
revoke all on function public.tambah_aktivitas_kunjungan(text, text) from public;
revoke all on function public.simpan_pesanan_sales(text, text, text, text, jsonb, numeric) from public;
grant execute on function public.check_in_kunjungan(text, text, double precision, double precision, text, text) to authenticated;
grant execute on function public.check_out_kunjungan(text, double precision, double precision, text) to authenticated;
grant execute on function public.tambah_aktivitas_kunjungan(text, text) to authenticated;
grant execute on function public.simpan_pesanan_sales(text, text, text, text, jsonb, numeric) to authenticated;
