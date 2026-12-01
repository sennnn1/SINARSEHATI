-- MENU PENAGIHAN (PIUTANG YANG DITAGIH SALES)
-- Dibuat otomatis oleh tool/pecah_sql_per_halaman.py dari file SQL di supabase/;
-- ubah file aslinya lalu jalankan ulang tool tersebut. Aman dijalankan ulang.
-- Database baru: jalankan file per_halaman berurutan mulai 00. Isi semua file
-- ini sama dengan jalankan_semua.sql + schema.sql.


-- ---------------------------------------------- dari penagihan.sql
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
