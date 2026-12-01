-- MENU PESANAN PEMBELIAN
-- Dibuat otomatis oleh tool/pecah_sql_per_halaman.py dari file SQL di supabase/;
-- ubah file aslinya lalu jalankan ulang tool tersebut. Aman dijalankan ulang.
-- Database baru: jalankan file per_halaman berurutan mulai 00. Isi semua file
-- ini sama dengan jalankan_semua.sql + schema.sql.


-- ---------------------------------------------- dari transaksi.sql
-- ------------------------------------------------------- pesanan_pembelian
-- Alur pembelian: (1) pesanan pembelian ke supplier, stok belum berubah;
-- (2) penerimaan barang = tabel pembelian dengan kode_pesanan_pembelian, stok bertambah.
create table if not exists public.pesanan_pembelian (
  kode           varchar(10) primary key,                -- PP00001
  tanggal        date not null,
  kode_supplier  varchar(10) not null references public.supplier (kode) on update cascade on delete restrict,
  status         varchar(10) not null default 'Dipesan' check (status in ('Dipesan', 'Diterima', 'Dibatalkan')),
  catatan        text not null default '',
  dibuat_oleh    uuid default auth.uid() references auth.users (id) on delete set null,
  dibuat_pada    timestamptz not null default now(),
  diubah_pada    timestamptz not null default now()
);

create index if not exists pesanan_pembelian_status_idx on public.pesanan_pembelian (status, tanggal desc);

create table if not exists public.pesanan_pembelian_item (
  id                     bigint generated always as identity primary key,
  kode_pesanan_pembelian varchar(10) not null references public.pesanan_pembelian (kode)
                           on delete cascade on update cascade,
  urutan                 smallint not null default 0,
  kode_barang            varchar(20) not null references public.barang (kode) on update cascade on delete restrict,
  satuan                 varchar(20) not null,           -- satuan yang dipesan (Pcs/Kotak/Dus)
  isi                    smallint not null default 1 check (isi > 0),
  qty                    integer not null check (qty > 0),
  harga                  numeric(14, 2) not null default 0  -- perkiraan harga beli per satuan pesanan
);

create index if not exists pesanan_pembelian_item_kode_idx on public.pesanan_pembelian_item (kode_pesanan_pembelian);

-- Diskon di pesanan pembelian: persen per barang (boleh bertingkat, disimpan
-- sebagai persen efektif) dan potongan seluruh pesanan dalam rupiah.
alter table public.pesanan_pembelian
  add column if not exists diskon numeric(14, 2) not null default 0 check (diskon >= 0);

alter table public.pesanan_pembelian_item
  add column if not exists diskon numeric(5, 2) not null default 0 check (diskon between 0 and 100);

drop trigger if exists pesanan_pembelian_diubah_pada on public.pesanan_pembelian;

create trigger pesanan_pembelian_diubah_pada before update on public.pesanan_pembelian
  for each row execute function public.set_diubah_pada();

alter table public.pesanan_pembelian enable row level security;

alter table public.pesanan_pembelian_item enable row level security;

-- ------------------------------------------------- simpan_pesanan_pembelian
-- Pesanan barang ke supplier (stok belum berubah). Hanya Owner & Admin.
-- p_items: [{"kode_barang": "...", "satuan": "Dus", "qty": 2, "harga": 900000}, ...]
--          (harga = perkiraan harga beli per satuan pesanan, boleh 0).
-- Mengembalikan nomor pesanan (PP00001).
drop function if exists public.simpan_pesanan_pembelian(date, text, text, jsonb, text);

create or replace function public.simpan_pesanan_pembelian(
  p_tanggal       date,
  p_supplier      text,
  p_catatan       text,
  p_items         jsonb,
  p_kode_supplier text default null,
  p_diskon        numeric default 0
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_sup  text := nullif(trim(coalesce(p_kode_supplier, '')), '');
  v_n    integer;
  v_kode text;
  v_it   jsonb;
  v_qty  integer;
  v_isi  integer;
  b      public.barang;
begin
  if coalesce(public.peran_saya(), '') not in ('Owner', 'Admin') then
    raise exception 'Hanya Owner atau Admin yang boleh membuat pesanan pembelian.';
  end if;
  if v_sup is null then
    select kode into v_sup from public.supplier
    where lower(nama) = lower(trim(coalesce(p_supplier, ''))) order by kode limit 1;
  elsif not exists (select 1 from public.supplier where kode = v_sup) then
    v_sup := null;
  end if;
  if v_sup is null then
    raise exception 'Supplier % belum terdaftar. Tambahkan dulu di Data Supplier.', coalesce(p_supplier, '');
  end if;
  if p_items is null or jsonb_array_length(p_items) = 0 then
    raise exception 'Tambahkan minimal satu barang.';
  end if;

  perform pg_advisory_xact_lock(hashtext('nomor_pesanan_pembelian'));
  select coalesce(max(substring(kode from 3)::int), 0) + 1 into v_n
  from public.pesanan_pembelian where kode ~ '^PP[0-9]+$';
  v_kode := 'PP' || lpad(v_n::text, 5, '0');

  insert into public.pesanan_pembelian (kode, tanggal, kode_supplier, status, catatan, diskon)
  values (v_kode, p_tanggal, v_sup, 'Dipesan', coalesce(trim(p_catatan), ''), greatest(coalesce(p_diskon, 0), 0));

  for i in 0 .. jsonb_array_length(p_items) - 1 loop
    v_it  := p_items -> i;
    v_qty := (v_it->>'qty')::int;
    if v_qty is null or v_qty <= 0 then
      raise exception 'Jumlah barang harus lebih dari 0.';
    end if;
    select * into b from public.barang where kode = v_it->>'kode_barang';
    if not found then
      raise exception 'Barang % tidak ditemukan', v_it->>'kode_barang';
    end if;
    v_isi := public.isi_satuan(v_it->>'satuan', b.satuan, b.isi_kotak, b.isi_dus);
    insert into public.pesanan_pembelian_item
      (kode_pesanan_pembelian, urutan, kode_barang, satuan, isi, qty, harga, diskon)
    values (v_kode, i, b.kode, case when v_isi = 1 then b.satuan else v_it->>'satuan' end, v_isi, v_qty,
            greatest(coalesce((v_it->>'harga')::numeric, 0), 0),
            least(greatest(coalesce((v_it->>'diskon')::numeric, 0), 0), 100));
  end loop;

  return v_kode;
end $$;

-- ---------------------------------------------- batalkan_pesanan_pembelian
create or replace function public.batalkan_pesanan_pembelian(p_kode text)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if coalesce(public.peran_saya(), '') not in ('Owner', 'Admin') then
    raise exception 'Hanya Owner atau Admin yang boleh membatalkan pesanan pembelian.';
  end if;
  update public.pesanan_pembelian set status = 'Dibatalkan' where kode = p_kode and status = 'Dipesan';
  if not found then
    raise exception 'Pesanan % tidak ditemukan atau sudah diterima / dibatalkan.', p_kode;
  end if;
end $$;

-- Pesanan pembelian: dibaca Owner & Admin; dibuat / dibatalkan lewat fungsi.
drop policy if exists "pesanan_pembelian_baca" on public.pesanan_pembelian;

create policy "pesanan_pembelian_baca" on public.pesanan_pembelian
  for select to authenticated using (public.peran_saya() in ('Owner', 'Admin'));

drop policy if exists "pesanan_pembelian_item_baca" on public.pesanan_pembelian_item;

create policy "pesanan_pembelian_item_baca" on public.pesanan_pembelian_item
  for select to authenticated using (public.peran_saya() in ('Owner', 'Admin'));

revoke all on function public.simpan_pesanan_pembelian(date, text, text, jsonb, text, numeric) from public;

grant execute on function public.simpan_pesanan_pembelian(date, text, text, jsonb, text, numeric) to authenticated;

revoke all on function public.batalkan_pesanan_pembelian(text) from public;

grant execute on function public.batalkan_pesanan_pembelian(text) to authenticated;

notify pgrst, 'reload schema';
