-- UPDATE DATABASE ONLINE SINAR SEHATI — revisi tim 24 November 2026
-- Jalankan di SQL Editor Supabase SEBELUM web baru diunggah. Aman dijalankan ulang.
--   1. Foto toko disimpan di Data Pelanggan (kolom pelanggan.foto_toko, bucket foto-pelanggan).
--   2. Check-in cukup foto selfie (foto toko tidak lagi wajib saat check-in).
--   3. Menu Penagihan: tabel penagihan + fungsi catat_penagihan / periksa_penagihan.

-- ============================================== 1. Foto toko pelanggan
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

-- ============================================== 2. Check-in cukup selfie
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
revoke all on function public.check_in_kunjungan(text, text, double precision, double precision, text, text, text, text) from public;
grant execute on function public.check_in_kunjungan(text, text, double precision, double precision, text, text, text, text) to authenticated;

-- ============================================== 3. Penagihan
-- PENAGIHAN PIUTANG OLEH SALES
-- Sales mencatat uang tagihan dari pelanggan untuk faktur penjualan yang
-- masih Piutang (boleh dicicil). Tagihan berstatus Menunggu sampai Owner/Admin
-- menerima setorannya (Disetujui) atau menolaknya. Kalau jumlah yang disetujui
-- sudah menutup nilai faktur, penjualan otomatis menjadi Lunas.
-- Butuh: transaksi.sql, retur.sql, sales.sql (salesman_saya), supplier.sql (peran_saya).

create table if not exists public.penagihan (
  kode           varchar(10) primary key,                -- TG00001
  kode_penjualan varchar(10) not null references public.penjualan (kode) on update cascade on delete cascade,
  kode_salesman  varchar(10) references public.salesman (kode) on update cascade on delete set null,  -- null = dicatat Admin
  tanggal        timestamptz not null default now(),
  jumlah         numeric(14, 2) not null check (jumlah > 0),
  metode         varchar(20) not null default 'Tunai' check (metode in ('Tunai', 'Transfer', 'Giro')),
  catatan        text not null default '',
  status         varchar(10) not null default 'Menunggu' check (status in ('Menunggu', 'Disetujui', 'Ditolak')),
  diperiksa_oleh uuid references auth.users (id) on delete set null,
  diperiksa_pada timestamptz,
  dibuat_oleh    uuid default auth.uid() references auth.users (id) on delete set null
);

create index if not exists penagihan_penjualan_idx on public.penagihan (kode_penjualan);
create index if not exists penagihan_salesman_idx on public.penagihan (kode_salesman);

-- Nilai piutang satu faktur penjualan: subtotal barang - diskon faktur - retur.
create or replace function public.nilai_piutang(p_kode text)
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select greatest(0,
           greatest(0, coalesce((select sum(i.qty * i.harga * (1 - i.diskon / 100))
                                 from public.penjualan_item i where i.kode_penjualan = p_kode), 0)
                       - coalesce((select diskon from public.penjualan where kode = p_kode), 0))
           - coalesce((select sum(ri.qty * ri.harga)
                       from public.retur_penjualan r
                       join public.retur_penjualan_item ri on ri.kode_retur = r.kode
                       where r.kode_penjualan = p_kode), 0))
$$;

-- Sisa yang masih bisa ditagih: nilai piutang - tagihan yang belum ditolak.
create or replace function public.sisa_tagihan(p_kode text)
returns numeric
language sql
stable
security definer
set search_path = public
as $$
  select public.nilai_piutang(p_kode)
         - coalesce((select sum(jumlah) from public.penagihan
                     where kode_penjualan = p_kode and status <> 'Ditolak'), 0)
$$;

-- Faktur menjadi Lunas kalau tagihan yang disetujui sudah menutup nilainya.
create or replace function public._cek_lunas_penagihan(p_kode text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if coalesce((select sum(jumlah) from public.penagihan
               where kode_penjualan = p_kode and status = 'Disetujui'), 0)
     >= public.nilai_piutang(p_kode) - 0.5 then
    update public.penjualan set status = 'Lunas', diubah_pada = now()
    where kode = p_kode and status = 'Piutang';
  end if;
end $$;
revoke all on function public._cek_lunas_penagihan(text) from public;

-- Mencatat tagihan. Sales: status Menunggu (perlu disetujui). Owner/Admin
-- yang mencatat sendiri langsung Disetujui. Mengembalikan nomor tagihan.
create or replace function public.catat_penagihan(
  p_kode_penjualan text,
  p_jumlah         numeric,
  p_metode         text default 'Tunai',
  p_catatan        text default ''
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_peran text := public.peran_saya();
  v_sales text := public.salesman_saya();
  v_sisa  numeric;
  v_n     integer;
  v_kode  text;
  v_admin boolean;
begin
  if v_peran is null then
    raise exception 'Akun Anda belum aktif.';
  end if;
  v_admin := v_peran in ('Owner', 'Admin');
  if not v_admin and v_sales is null then
    raise exception 'Akun Anda belum terdaftar sebagai salesman aktif.';
  end if;
  perform 1 from public.penjualan where kode = p_kode_penjualan for update;
  if not found then
    raise exception 'Faktur % tidak ditemukan.', p_kode_penjualan;
  end if;
  if not exists (select 1 from public.penjualan where kode = p_kode_penjualan and status = 'Piutang') then
    raise exception 'Faktur % sudah lunas.', p_kode_penjualan;
  end if;
  if coalesce(p_jumlah, 0) <= 0 then
    raise exception 'Jumlah tagihan harus lebih dari 0.';
  end if;
  v_sisa := public.sisa_tagihan(p_kode_penjualan);
  if p_jumlah > v_sisa + 0.5 then
    raise exception 'Jumlah melebihi sisa tagihan faktur % (sisa Rp %).', p_kode_penjualan, round(v_sisa);
  end if;

  perform pg_advisory_xact_lock(hashtext('nomor_penagihan'));
  select coalesce(max(substring(kode from 3)::int), 0) + 1 into v_n
  from public.penagihan where kode ~ '^TG[0-9]+$';
  v_kode := 'TG' || lpad(v_n::text, 5, '0');

  insert into public.penagihan
    (kode, kode_penjualan, kode_salesman, jumlah, metode, catatan, status, diperiksa_oleh, diperiksa_pada)
  values (v_kode, p_kode_penjualan, v_sales, round(p_jumlah, 2),
          coalesce(nullif(p_metode, ''), 'Tunai'), coalesce(trim(p_catatan), ''),
          case when v_admin then 'Disetujui' else 'Menunggu' end,
          case when v_admin then auth.uid() end,
          case when v_admin then now() end);
  if v_admin then
    perform public._cek_lunas_penagihan(p_kode_penjualan);
  end if;
  return v_kode;
end $$;
revoke all on function public.catat_penagihan(text, numeric, text, text) from public;
grant execute on function public.catat_penagihan(text, numeric, text, text) to authenticated;

-- Owner/Admin menerima (p_setuju true) atau menolak tagihan yang Menunggu.
create or replace function public.periksa_penagihan(p_kode text, p_setuju boolean)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_penjualan text;
begin
  if coalesce(public.peran_saya(), '') not in ('Owner', 'Admin') then
    raise exception 'Hanya Owner atau Admin yang boleh memeriksa tagihan.';
  end if;
  update public.penagihan
  set status = case when p_setuju then 'Disetujui' else 'Ditolak' end,
      diperiksa_oleh = auth.uid(),
      diperiksa_pada = now()
  where kode = p_kode and status = 'Menunggu'
  returning kode_penjualan into v_penjualan;
  if v_penjualan is null then
    raise exception 'Tagihan % tidak ditemukan atau sudah diperiksa.', p_kode;
  end if;
  if p_setuju then
    perform public._cek_lunas_penagihan(v_penjualan);
  end if;
end $$;
revoke all on function public.periksa_penagihan(text, boolean) from public;
grant execute on function public.periksa_penagihan(text, boolean) to authenticated;

-- Hak akses: Owner/Admin melihat semua tagihan, Sales hanya tagihannya
-- sendiri. Menambah & mengubah hanya lewat fungsi di atas.
alter table public.penagihan enable row level security;
drop policy if exists "penagihan_baca" on public.penagihan;
create policy "penagihan_baca" on public.penagihan
  for select to authenticated
  using (public.peran_saya() in ('Owner', 'Admin') or kode_salesman = public.salesman_saya());
revoke insert, update, delete on public.penagihan from authenticated, anon;
grant select on public.penagihan to authenticated;

notify pgrst, 'reload schema';
