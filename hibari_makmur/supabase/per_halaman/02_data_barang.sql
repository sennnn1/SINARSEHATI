-- MENU DATA BARANG (BARANG, SATUAN, ISI KOTAK/DUS)
-- Dibuat otomatis oleh tool/pecah_sql_per_halaman.py dari file SQL di supabase/;
-- ubah file aslinya lalu jalankan ulang tool tersebut. Aman dijalankan ulang.
-- Database baru: jalankan file per_halaman berurutan mulai 00. Isi semua file
-- ini sama dengan jalankan_semua.sql + schema.sql.


-- ---------------------------------------------- dari schema.sql
-- Tabel barang. Tipe data:
--   VARCHAR(n)    teks yang panjangnya bisa diperkirakan (kode, nama, satuan, kategori)
--   TEXT          isian bebas yang panjangnya tidak tentu (catatan)
--   INTEGER       jumlah yang bisa besar (stok)
--   SMALLINT      bilangan bulat kecil, maks. 32.767 (isi kotak/dus, halaman, garansi)
--   NUMERIC(14,2) uang: tepat sampai 2 desimal, tanpa pembulatan seperti FLOAT
--   TIMESTAMPTZ   (TIMESTAMP WITH TIME ZONE) tanggal + jam + zona waktu
create table if not exists public.barang (
  kode          varchar(20) primary key,
  nama          varchar(150) not null,
  kategori      varchar(50) not null default 'Lainnya',
  satuan        varchar(20) not null default 'Pcs',   -- satuan dasar stok (Pcs, Bh, Lusin, ...)
  stok          integer not null default 0,           -- dalam satuan dasar
  min_stok      integer not null default 0,
  harga_beli    numeric(14, 2) not null default 0,    -- harga beli TERAKHIR per satuan dasar
  hpp_rata      numeric(14, 2) not null default 0,    -- harga pokok rata-rata tertimbang (moving average)
  harga_jual    numeric(14, 2) not null default 0,
  isi_kotak     smallint not null default 0,          -- isi 1 kotak dalam satuan dasar (0 = tidak ada)
  isi_dus       smallint not null default 0,          -- isi 1 dus dalam satuan dasar (0 = tidak ada)
  garansi_bulan smallint not null default 12 check (garansi_bulan >= 0),  -- masa garansi (0 = tanpa garansi)

  -- Kolom asli dari file Excel price list.
  grup          varchar(100),  -- kolom "Kategori" di Excel (grup produk)
  item          varchar(100),  -- kolom "Item / Size"
  isi_pack_1    smallint,      -- kolom "Pack 1"
  isi_pack_2    smallint,      -- kolom "Pack 2"
  catatan       text,
  halaman       smallint,      -- kolom "Hal"
  no_urut       smallint,      -- kolom "No"

  dibuat_pada   timestamptz not null default now(),
  diubah_pada   timestamptz not null default now()
);

create index if not exists barang_kategori_idx on public.barang (kategori);

create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

drop trigger if exists barang_diubah_pada on public.barang;

create trigger barang_diubah_pada before update on public.barang
  for each row execute function public.set_diubah_pada();

-- Keamanan: hanya pengguna yang sudah login di aplikasi yang boleh akses.
alter table public.barang enable row level security;

drop policy if exists "barang_baca" on public.barang;

drop policy if exists "barang_tulis" on public.barang;

create policy "barang_baca" on public.barang
  for select to authenticated using (true);

-- Policy tambah/ubah/hapus (hanya Owner & Admin) ada di pengguna.sql karena
-- butuh tabel pengguna; sebelum itu dijalankan, barang hanya bisa dibaca.


-- ---------------------------------------------- dari supplier.sql
-- Supplier utama tiap barang (tempat barang biasa dibeli). Diatur di Data Barang.
alter table public.barang add column if not exists kode_supplier varchar(10)
  references public.supplier (kode) on update cascade on delete set null;

create index if not exists barang_supplier_idx on public.barang (kode_supplier);


-- ---------------------------------------------- dari transaksi.sql
-- ------------------------------------------------------------ isi_satuan
-- Isi satu satuan transaksi dalam satuan dasar barang (Kotak/Dus memakai
-- isi_kotak/isi_dus; selain itu 1). Harus sama dengan Barang.satuanTersedia di aplikasi.
create or replace function public.isi_satuan(p_satuan text, p_dasar text, p_kotak integer, p_dus integer)
returns integer
language sql
immutable
as $$
  select case
    when p_satuan = 'Kotak' and p_dasar <> 'Kotak' and coalesce(p_kotak, 0) > 1 then p_kotak
    when p_satuan = 'Dus' and p_dasar <> 'Dus' and coalesce(p_dus, 0) > 1 then p_dus
    else 1
  end
$$;


-- ---------------------------------------------- dari pengguna.sql
-- -------------------------------------------- Hak akses tabel barang per role
-- Dijalankan di sini karena butuh tabel pengguna. Semua yang login boleh
-- melihat barang & stok; hanya Owner/Admin yang boleh menambah, mengubah
-- (stok, harga), atau menghapus. Transaksi penjualan oleh Sales tetap bisa
-- mengurangi stok lewat fungsi simpan_transaksi (security definer).
drop policy if exists "barang_tulis" on public.barang;

drop policy if exists "barang_tambah" on public.barang;

drop policy if exists "barang_ubah" on public.barang;

drop policy if exists "barang_hapus" on public.barang;

create policy "barang_tambah" on public.barang
  for insert to authenticated with check (public.peran_saya() in ('Owner', 'Admin'));

create policy "barang_ubah" on public.barang
  for update to authenticated
  using (public.peran_saya() in ('Owner', 'Admin'))
  with check (public.peran_saya() in ('Owner', 'Admin'));

create policy "barang_hapus" on public.barang
  for delete to authenticated using (public.peran_saya() in ('Owner', 'Admin'));


-- ---------------------------------------------- dari satuan_barang_ringkas.sql
-- Versi ringkas satuan_barang.sql: hasil sama, tetapi dihitung langsung dari
-- kolom price list yang sudah ada di tabel barang (grup, item, isi_pack_1,
-- isi_pack_2), jadi tidak perlu daftar 1.597 barang.
--   * Satuan dasar: "JUAL PER LUSIN" / "PER LSN" / "/LSN" -> Lusin,
--     "HRG/PSG" / "PER PSG" -> Pasang, selain itu Bh.
--   * Isi Kotak / Dus = Pack 1 / Pack 2 (dalam buah); untuk barang per lusin
--     dibagi 12 kalau habis dibagi. Isi 1 atau kosong = tidak ada.
-- Hanya barang dari price list yang satuannya belum pernah diubah (masih 'Pcs'
-- dan belum punya isi). Aman dijalankan ulang.

alter table public.barang add column if not exists isi_kotak smallint not null default 0;

alter table public.barang add column if not exists isi_dus smallint not null default 0;

with tebak as (
  select kode, isi_pack_1, isi_pack_2,
    case
      when coalesce(grup, '') || ' ' || coalesce(item, '') ~* 'PER\s*(LUSIN|LSN)|/\s*LSN\M' then 'Lusin'
      when coalesce(grup, '') || ' ' || coalesce(item, '') ~* '(HRG|HARGA)\s*/\s*PSG|PER\s*(PSG|PASANG)' then 'Pasang'
      else 'Bh'
    end as satuan
  from public.barang
  where satuan = 'Pcs' and isi_kotak = 0 and isi_dus = 0
    and (grup is not null or item is not null)
), isi as (
  select kode, satuan,
    case when satuan = 'Lusin' and isi_pack_1 % 12 = 0 then isi_pack_1 / 12 else coalesce(isi_pack_1, 0) end as kotak,
    case when satuan = 'Lusin' and isi_pack_2 % 12 = 0 then isi_pack_2 / 12 else coalesce(isi_pack_2, 0) end as dus
  from tebak
)
update public.barang b
set satuan    = i.satuan,
    isi_kotak = case when i.kotak > 1 and not (i.dus > 1 and i.kotak >= i.dus) then i.kotak else 0 end,
    isi_dus   = case when i.dus > 1 then i.dus else 0 end
from isi i
where b.kode = i.kode;

notify pgrst, 'reload schema';
