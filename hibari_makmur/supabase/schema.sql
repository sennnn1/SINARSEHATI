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
