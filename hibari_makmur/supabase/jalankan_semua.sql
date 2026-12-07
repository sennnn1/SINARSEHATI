-- SEMUA SQL SUPABASE SINAR SEHATI, URUTAN SUDAH BENAR.
-- Dibuat otomatis oleh tool/gabung_sql.py; jangan diubah langsung, ubah file aslinya.
-- Cara pakai: salin SELURUH isi file ini -> SQL Editor Supabase -> Run.
-- Aman dijalankan ulang. Hasil yang tampil di akhir adalah daftar pengguna.
-- Belum termasuk: schema.sql + seed_barang.sql (sekali di awal) dan sales_contoh.sql (opsional).
-- Database lama (sebelum revisi tipe data & FOREIGN KEY): jalankan perbaikan_skema.sql DULU.


-- ============================================================================
-- 1. pelanggan.sql: Tabel pelanggan & hak akses
-- ============================================================================

-- ------------------------------------------------------------ peran_saya
-- Role pengguna yang login (Owner/Admin/Sales); null kalau akun belum aktif.
-- plpgsql supaya boleh dibuat sebelum tabel pengguna (pengguna.sql) ada.
create or replace function public.peran_saya()
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v text;
begin
  select role into v from public.pengguna where id = auth.uid() and aktif;
  return v;
end $$;

revoke all on function public.peran_saya() from public;
grant execute on function public.peran_saya() to authenticated;

create table if not exists public.pelanggan (
  kode        varchar(10) primary key,           -- mis. PLG001 (dibuat otomatis oleh aplikasi)
  nama        varchar(100) not null,
  telepon     varchar(20) not null default '',   -- teks: bisa diawali 0 atau +62, tidak dihitung
  alamat      text not null default '',          -- isian bebas, panjang tidak tentu
  daerah      varchar(50) not null default '',   -- kota / kabupaten, mis. Banda Aceh
  lat         double precision,                  -- titik lokasi outlet (garis lintang)
  lng         double precision,                  -- titik lokasi outlet (garis bujur)
  dibuat_pada timestamptz not null default now(),
  diubah_pada timestamptz not null default now()
);

-- Termin pembayaran bawaan (hari): 0 = Kontan, 30 / 60 = Kredit.
alter table public.pelanggan add column if not exists termin smallint not null default 0 check (termin >= 0);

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

create index if not exists pelanggan_daerah_idx on public.pelanggan (daerah);
-- Sales hanya bisa check-in dalam radius 100 m dari titik lat/lng outlet.

-- Fungsi set_diubah_pada sudah dibuat oleh schema.sql; dibuat ulang di sini
-- supaya file ini juga bisa dijalankan sendiri.
create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

drop trigger if exists pelanggan_diubah_pada on public.pelanggan;
create trigger pelanggan_diubah_pada before update on public.pelanggan
  for each row execute function public.set_diubah_pada();

-- Titik lokasi outlet: Sales (yang datang ke toko) boleh MENGISI titik untuk
-- pelanggan baru atau yang titiknya masih kosong, tetapi titik yang sudah ada
-- hanya boleh DIUBAH Owner atau Admin (sales tidak bisa memindahkan titik
-- outlet ke tempatnya sendiri).
create or replace function public.jaga_lokasi_pelanggan()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if tg_op = 'UPDATE'
     and (old.lat is not null or old.lng is not null)
     and (new.lat is distinct from old.lat or new.lng is distinct from old.lng)
     and coalesce(public.peran_saya(), '') not in ('Owner', 'Admin') then
    raise exception 'Titik lokasi % sudah terdaftar. Hanya Owner atau Admin yang boleh mengubahnya.', old.nama;
  end if;
  return new;
end $$;

drop trigger if exists pelanggan_jaga_lokasi on public.pelanggan;
create trigger pelanggan_jaga_lokasi before insert or update on public.pelanggan
  for each row execute function public.jaga_lokasi_pelanggan();

-- Keamanan: hanya pengguna yang sudah login di aplikasi yang boleh akses.
alter table public.pelanggan enable row level security;

-- Semua yang login boleh melihat, menambah (Sales menambah outlet dari lapangan),
-- dan mengubah pelanggan. Menghapus hanya Owner/Admin: policy-nya ada di
-- pengguna.sql karena butuh tabel pengguna.
drop policy if exists "pelanggan_baca" on public.pelanggan;
drop policy if exists "pelanggan_tulis" on public.pelanggan;
drop policy if exists "pelanggan_tambah" on public.pelanggan;
drop policy if exists "pelanggan_ubah" on public.pelanggan;
create policy "pelanggan_baca" on public.pelanggan
  for select to authenticated using (true);
create policy "pelanggan_tambah" on public.pelanggan
  for insert to authenticated with check (true);
create policy "pelanggan_ubah" on public.pelanggan
  for update to authenticated using (true) with check (true);

-- Pelanggan "UMUM" untuk pembeli eceran yang tidak dicatat namanya.
insert into public.pelanggan (kode, nama, alamat)
values ('PLG001', 'UMUM', '-')
on conflict (kode) do nothing;

-- ============================================================================
-- 2. supplier.sql: Tabel supplier, peran_saya()
-- ============================================================================

-- Data supplier (dipakai di Pembelian). Jalankan SETELAH pelanggan.sql dan
-- SEBELUM transaksi.sql (transaksi.kode_supplier merujuk tabel ini).
-- Aman dijalankan ulang.
--
-- Hak akses: semua akun aktif boleh membaca; hanya Owner & Admin yang boleh
-- menambah, mengubah, atau menghapus.

-- ------------------------------------------------------------ peran_saya
-- Role pengguna yang login (Owner/Admin/Sales); null kalau akun belum aktif.
-- plpgsql supaya boleh dibuat sebelum tabel pengguna (pengguna.sql) ada.
create or replace function public.peran_saya()
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v text;
begin
  select role into v from public.pengguna where id = auth.uid() and aktif;
  return v;
end $$;

revoke all on function public.peran_saya() from public;
grant execute on function public.peran_saya() to authenticated;

create table if not exists public.supplier (
  kode        varchar(10) primary key,           -- mis. SUP001 (dibuat otomatis oleh aplikasi)
  nama        varchar(100) not null,
  telepon     varchar(20) not null default '',
  alamat      text not null default '',
  daerah      varchar(50) not null default '',   -- kota / kabupaten, mis. Medan
  dibuat_pada timestamptz not null default now(),
  diubah_pada timestamptz not null default now()
);

-- Termin pembayaran bawaan (hari): 0 = Kontan, 30 / 60 = Kredit.
alter table public.supplier add column if not exists termin smallint not null default 0 check (termin >= 0);

create index if not exists supplier_nama_idx on public.supplier (nama);

-- Supplier utama tiap barang (tempat barang biasa dibeli). Diatur di Data Barang.
alter table public.barang add column if not exists kode_supplier varchar(10)
  references public.supplier (kode) on update cascade on delete set null;
create index if not exists barang_supplier_idx on public.barang (kode_supplier);

create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

drop trigger if exists supplier_diubah_pada on public.supplier;
create trigger supplier_diubah_pada before update on public.supplier
  for each row execute function public.set_diubah_pada();

alter table public.supplier enable row level security;

drop policy if exists "supplier_baca" on public.supplier;
create policy "supplier_baca" on public.supplier
  for select to authenticated using (public.peran_saya() is not null);

drop policy if exists "supplier_tambah" on public.supplier;
create policy "supplier_tambah" on public.supplier
  for insert to authenticated with check (public.peran_saya() in ('Owner', 'Admin'));

drop policy if exists "supplier_ubah" on public.supplier;
create policy "supplier_ubah" on public.supplier
  for update to authenticated
  using (public.peran_saya() in ('Owner', 'Admin'))
  with check (public.peran_saya() in ('Owner', 'Admin'));

drop policy if exists "supplier_hapus" on public.supplier;
create policy "supplier_hapus" on public.supplier
  for delete to authenticated using (public.peran_saya() in ('Owner', 'Admin'));

grant select, insert, update, delete on public.supplier to authenticated;

-- ============================================================================
-- 3. transaksi.sql: Transaksi, item, kartu stok, fungsi simpan/hapus transaksi
-- ============================================================================

-- Transaksi PENJUALAN dan PEMBELIAN (tabel terpisah), rincian barangnya, dan kartu stok.
-- Jalankan SETELAH schema.sql (barang), pelanggan.sql, dan supplier.sql.
--
--   penjualan        : faktur penjualan (PJ00001) ke pelanggan
--   penjualan_item   : barang yang dijual
--   pembelian        : faktur pembelian (PB00001) dari supplier
--   pembelian_item   : barang yang dibeli
--   mutasi_stok      : kartu stok
--
-- Normalisasi: nama barang, nama pelanggan/supplier, dan satuan dasar TIDAK
-- disalin ke sini; cukup kodenya (FOREIGN KEY), namanya diambil lewat JOIN.
-- Yang tetap disimpan per baris adalah nilai yang berlaku SAAT transaksi dan
-- tidak boleh ikut berubah kalau data barang diubah kemudian:
--   satuan, isi     satuan yang dipilih saat itu (mis. Dus isi 50)
--   harga, diskon   harga yang disepakati di faktur
--   harga_pokok     HPP rata-rata saat dijual (dasar laba kotor)        [penjualan]
--   garansi_sampai  tanggal akhir garansi barang yang dijual            [penjualan]

-- ---------------------------------------------------------------- penjualan
-- Penjualan eceran dicatat langsung (kode_pesanan kosong). Penjualan grosir melalui
-- salesman adalah PENGIRIMAN dari pesanan_penjualan (kode_pesanan terisi; FOREIGN KEY
-- dipasang di sales.sql karena tabel pesanan_penjualan dibuat di sana).
create table if not exists public.penjualan (
  kode           varchar(10) primary key,                -- PJ00001
  tanggal        date not null,
  kode_pesanan   varchar(10) unique,                     -- pesanan penjualan asal (grosir); null = eceran
  kode_pelanggan varchar(10) not null references public.pelanggan (kode) on update cascade on delete restrict,
  status         varchar(10) not null default 'Lunas' check (status in ('Lunas', 'Piutang')),
  jatuh_tempo    date,                                   -- batas pelunasan piutang
  catatan        text not null default '',
  daerah         varchar(50) not null default '',        -- daerah tujuan faktur (pelanggan UMUM bisa dari mana saja)
  diskon         numeric(14, 2) not null default 0 check (diskon >= 0),  -- potongan seluruh faktur (rupiah)
  dibuat_oleh    uuid default auth.uid() references auth.users (id) on delete set null,
  dibuat_pada    timestamptz not null default now(),
  diubah_pada    timestamptz not null default now(),
  constraint penjualan_jatuh_tempo_cek check (status = 'Lunas' or jatuh_tempo is not null),
  constraint penjualan_jatuh_tempo_tanggal_cek check (jatuh_tempo is null or jatuh_tempo >= tanggal)
);

-- Waktu faktur pertama kali dicetak; faktur yang sudah dicetak hanya boleh
-- dihapus oleh Owner (lihat hapus_transaksi).
alter table public.penjualan add column if not exists dicetak_pada timestamptz;

create index if not exists penjualan_tanggal_idx on public.penjualan (tanggal);
create index if not exists penjualan_pelanggan_idx on public.penjualan (kode_pelanggan);

create table if not exists public.penjualan_item (
  id             bigint generated always as identity primary key,
  kode_penjualan varchar(10) not null references public.penjualan (kode) on delete cascade on update cascade,
  urutan         smallint not null default 0,            -- posisi baris di faktur (0 = pertama)
  kode_barang    varchar(20) not null references public.barang (kode) on update cascade on delete restrict,
  satuan         varchar(20) not null,                   -- satuan yang dipilih saat transaksi (Pcs/Kotak/Dus)
  isi            smallint not null default 1 check (isi > 0),  -- isi 1 satuan itu dalam satuan dasar barang
  qty            integer not null check (qty > 0),
  harga          numeric(14, 2) not null,                -- harga jual per satuan transaksi
  diskon         numeric(5, 2) not null default 0 check (diskon between 0 and 100),  -- persen per barang
  harga_pokok    numeric(14, 2) not null default 0,      -- HPP rata-rata x isi saat dijual (laba kotor)
  garansi_sampai date                                    -- akhir garansi; null = tanpa garansi
);

create index if not exists penjualan_item_kode_idx on public.penjualan_item (kode_penjualan);
create index if not exists penjualan_item_barang_idx on public.penjualan_item (kode_barang);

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

-- ---------------------------------------------------------------- pembelian
-- Pembelian = PENERIMAAN barang dari supplier, biasanya atas pesanan pembelian.
create table if not exists public.pembelian (
  kode                   varchar(10) primary key,        -- PB00001
  tanggal                date not null,
  kode_pesanan_pembelian varchar(10) references public.pesanan_pembelian (kode)
                           on update cascade on delete restrict,  -- pesanan yang diterima; null = tanpa pesanan
  kode_supplier          varchar(10) not null references public.supplier (kode) on update cascade on delete restrict,
  status                 varchar(10) not null default 'Lunas' check (status in ('Lunas', 'Hutang')),
  jatuh_tempo            date,                           -- batas pelunasan hutang
  catatan                text not null default '',
  daerah                 varchar(50) not null default '',  -- daerah asal barang
  diskon                 numeric(14, 2) not null default 0 check (diskon >= 0),  -- potongan seluruh faktur (rupiah)
  dibuat_oleh            uuid default auth.uid() references auth.users (id) on delete set null,
  dibuat_pada            timestamptz not null default now(),
  diubah_pada            timestamptz not null default now(),
  constraint pembelian_jatuh_tempo_cek check (status = 'Lunas' or jatuh_tempo is not null),
  constraint pembelian_jatuh_tempo_tanggal_cek check (jatuh_tempo is null or jatuh_tempo >= tanggal)
);

create index if not exists pembelian_pesanan_idx on public.pembelian (kode_pesanan_pembelian);

alter table public.pembelian add column if not exists dicetak_pada timestamptz;

create index if not exists pembelian_tanggal_idx on public.pembelian (tanggal);
create index if not exists pembelian_supplier_idx on public.pembelian (kode_supplier);

create table if not exists public.pembelian_item (
  id             bigint generated always as identity primary key,
  kode_pembelian varchar(10) not null references public.pembelian (kode) on delete cascade on update cascade,
  urutan         smallint not null default 0,            -- posisi baris di faktur (0 = pertama)
  kode_barang    varchar(20) not null references public.barang (kode) on update cascade on delete restrict,
  satuan         varchar(20) not null,                   -- satuan yang dipilih saat transaksi (Pcs/Kotak/Dus)
  isi            smallint not null default 1 check (isi > 0),  -- isi 1 satuan itu dalam satuan dasar barang
  qty            integer not null check (qty > 0),
  harga          numeric(14, 2) not null,                -- harga beli per satuan transaksi
  diskon         numeric(5, 2) not null default 0 check (diskon between 0 and 100)  -- persen per barang
);

create index if not exists pembelian_item_kode_idx on public.pembelian_item (kode_pembelian);
create index if not exists pembelian_item_barang_idx on public.pembelian_item (kode_barang);

-- --------------------------------------------------------------- mutasi_stok
-- Kartu stok: setiap perubahan stok dari transaksi atau penyesuaian manual.
create table if not exists public.mutasi_stok (
  id          bigint generated always as identity primary key,
  tanggal     timestamptz not null default now(),
  kode_barang varchar(20) not null references public.barang (kode) on update cascade on delete cascade,
  perubahan   integer not null,                          -- positif = masuk, negatif = keluar
  stok_akhir  integer not null,
  keterangan  varchar(255) not null default '',
  dibuat_oleh uuid default auth.uid() references auth.users (id) on delete set null
);

create index if not exists mutasi_stok_barang_idx on public.mutasi_stok (kode_barang);

create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

drop trigger if exists penjualan_diubah_pada on public.penjualan;
create trigger penjualan_diubah_pada before update on public.penjualan
  for each row execute function public.set_diubah_pada();
drop trigger if exists pesanan_pembelian_diubah_pada on public.pesanan_pembelian;
create trigger pesanan_pembelian_diubah_pada before update on public.pesanan_pembelian
  for each row execute function public.set_diubah_pada();
drop trigger if exists pembelian_diubah_pada on public.pembelian;
create trigger pembelian_diubah_pada before update on public.pembelian
  for each row execute function public.set_diubah_pada();

-- -------------------------------------------------------------- Keamanan
alter table public.penjualan enable row level security;
alter table public.penjualan_item enable row level security;
alter table public.pesanan_pembelian enable row level security;
alter table public.pesanan_pembelian_item enable row level security;
alter table public.pembelian enable row level security;
alter table public.pembelian_item enable row level security;
alter table public.mutasi_stok enable row level security;

-- ------------------------------------------------------------ peran_saya
-- Role pengguna yang login (Owner/Admin/Sales); null kalau akun belum aktif.
-- plpgsql supaya boleh dibuat sebelum tabel pengguna (pengguna.sql) ada.
create or replace function public.peran_saya()
returns text
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v text;
begin
  select role into v from public.pengguna where id = auth.uid() and aktif;
  return v;
end $$;

revoke all on function public.peran_saya() from public;
grant execute on function public.peran_saya() to authenticated;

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

-- ------------------------------------------------------- simpan_transaksi
-- Menyimpan PENJUALAN (p_jenis = 'penjualan') ke tabel penjualan/penjualan_item,
-- atau PEMBELIAN (p_jenis = 'pembelian') ke tabel pembelian/pembelian_item.
-- p_items: [{"kode_barang": "...", "satuan": "Dus", "qty": 1, "harga": 1000,
--            "diskon": 5}, ...]   (diskon = persen per barang; qty & harga per satuan)
-- Isi satuan dihitung ulang di sini dari data barang (tidak percaya kiriman aplikasi).
-- p_kode_pihak: kode pelanggan (penjualan) / supplier (pembelian). Kalau kosong,
--   dicari dari nama di p_pihak.
-- p_diskon: potongan seluruh faktur dalam rupiah.
--
-- Harga pokok (HPP) memakai metode rata-rata tertimbang (moving average):
--   * Pembelian:  hpp_rata baru = (stok lama x hpp_rata lama + qty masuk x harga beli)
--                                 / (stok lama + qty masuk)
--   * Penjualan:  harga_pokok baris = hpp_rata saat itu x isi satuan,
--                 laba kotor = penjualan bersih - harga_pokok x qty.
-- Garansi: garansi_sampai = tanggal penjualan + garansi_bulan barang.
--
-- Mengembalikan nomor faktur yang dibuat.
-- security definer: Sales boleh menjual (stok berkurang) walaupun tidak boleh
-- mengubah tabel barang secara langsung (lihat pengguna.sql).
-- Versi lama dihapus supaya tidak ada dua fungsi bernama sama.
drop function if exists public.simpan_transaksi(text, date, text, text, text, jsonb);
drop function if exists public.simpan_transaksi(text, date, text, text, text, jsonb, text);
drop function if exists public.simpan_transaksi(text, date, text, text, text, jsonb, text, numeric);
drop function if exists public.simpan_transaksi(text, date, text, text, text, jsonb, text, numeric, text);
-- p_jatuh_tempo: batas pelunasan kalau status Piutang/Hutang (kosong = tanggal + 30 hari).
-- p_kode_pesanan: untuk penjualan = nomor pesanan penjualan (grosir melalui salesman)
--   yang dikirim; untuk pembelian = nomor pesanan pembelian yang barangnya diterima.
--   Pesanan pembelian otomatis berstatus 'Diterima', pesanan penjualan 'Diproses'.
create or replace function public.simpan_transaksi(
  p_jenis        text,
  p_tanggal      date,
  p_pihak        text,
  p_status       text,
  p_catatan      text,
  p_items        jsonb,
  p_daerah       text default '',
  p_diskon       numeric default 0,
  p_kode_pihak   text default null,
  p_jatuh_tempo  date default null,
  p_kode_pesanan text default null
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_jual    boolean := p_jenis = 'penjualan';
  v_prefix  text := case p_jenis when 'penjualan' then 'PJ' when 'pembelian' then 'PB' end;
  v_kode    text;
  v_pihak   text := nullif(trim(coalesce(p_kode_pihak, '')), '');
  v_n       integer;
  v_it      jsonb;
  v_qty     integer;
  v_isi     integer;
  v_dasar   integer;
  v_satuan  text;
  v_butuh   integer;
  v_harga   numeric;
  v_diskon  numeric;
  v_bersih  numeric;
  v_beli    numeric;
  v_pokok   numeric;
  v_garansi date;
  v_pesanan text := nullif(trim(coalesce(p_kode_pesanan, '')), '');
  v_tempo   date;
  v_peran   text := public.peran_saya();
  v_stok    integer;
  r         record;
  b         public.barang;
begin
  if v_prefix is null then
    raise exception 'Jenis transaksi tidak dikenal: %', p_jenis;
  end if;
  if p_items is null or jsonb_array_length(p_items) = 0 then
    raise exception 'Tambahkan minimal satu barang.';
  end if;
  if v_peran is null then
    raise exception 'Akun Anda belum aktif.';
  end if;
  if v_peran = 'Sales' and not v_jual then
    raise exception 'Sales tidak boleh mencatat pembelian.';
  end if;
  if coalesce(p_diskon, 0) < 0 then
    raise exception 'Diskon tidak boleh negatif.';
  end if;
  -- Jatuh tempo hanya untuk yang belum lunas.
  if p_status = 'Lunas' then
    v_tempo := null;
  else
    v_tempo := coalesce(p_jatuh_tempo, p_tanggal + 30);
    if v_tempo < p_tanggal then
      raise exception 'Jatuh tempo tidak boleh sebelum tanggal transaksi.';
    end if;
  end if;

  -- Pelanggan / supplier harus terdaftar (FOREIGN KEY).
  if v_jual then
    if v_pihak is null then
      select kode into v_pihak from public.pelanggan
      where lower(nama) = lower(trim(coalesce(p_pihak, ''))) order by kode limit 1;
    elsif not exists (select 1 from public.pelanggan where kode = v_pihak) then
      v_pihak := null;
    end if;
    if v_pihak is null then
      raise exception 'Pelanggan % belum terdaftar. Tambahkan dulu di Data Pelanggan.', coalesce(p_pihak, '');
    end if;
  else
    if v_pihak is null then
      select kode into v_pihak from public.supplier
      where lower(nama) = lower(trim(coalesce(p_pihak, ''))) order by kode limit 1;
    elsif not exists (select 1 from public.supplier where kode = v_pihak) then
      v_pihak := null;
    end if;
    if v_pihak is null then
      raise exception 'Supplier % belum terdaftar. Tambahkan dulu di Data Supplier.', coalesce(p_pihak, '');
    end if;
  end if;

  -- Pesanan asal: harus ada, masih terbuka, dan pihaknya sama dengan faktur ini.
  if v_pesanan is not null then
    if v_jual then
      perform 1 from public.pesanan_penjualan
      where kode = v_pesanan and status in ('Baru', 'Diproses') and kode_pelanggan = v_pihak for update;
      if not found then
        raise exception 'Pesanan % tidak ditemukan, sudah dibatalkan, atau pelanggannya berbeda.', v_pesanan;
      end if;
      if exists (select 1 from public.penjualan where kode_pesanan = v_pesanan) then
        raise exception 'Pesanan % sudah dikirim.', v_pesanan;
      end if;
      update public.pesanan_penjualan set status = 'Diproses' where kode = v_pesanan;
    else
      perform 1 from public.pesanan_pembelian
      where kode = v_pesanan and status = 'Dipesan' and kode_supplier = v_pihak for update;
      if not found then
        raise exception 'Pesanan pembelian % tidak ditemukan, sudah diterima/dibatalkan, atau suppliernya berbeda.',
          v_pesanan;
      end if;
      update public.pesanan_pembelian set status = 'Diterima' where kode = v_pesanan;
    end if;
  end if;

  -- Cek semua barang ada dan (untuk penjualan) stok cukup, sekaligus mengunci
  -- baris barangnya supaya tidak dijual bersamaan oleh kasir lain.
  for r in
    select distinct x->>'kode_barang' as kode
    from jsonb_array_elements(p_items) x
  loop
    select * into b from public.barang where kode = r.kode for update;
    if not found then
      raise exception 'Barang % tidak ditemukan', r.kode;
    end if;
    -- Kebutuhan dalam satuan dasar (mis. 2 Dus isi 50 = 100 Pcs).
    select coalesce(sum((x->>'qty')::int * public.isi_satuan(x->>'satuan', b.satuan, b.isi_kotak, b.isi_dus)), 0)
      into v_butuh
    from jsonb_array_elements(p_items) x
    where x->>'kode_barang' = r.kode;
    if v_jual and b.stok < v_butuh then
      raise exception 'Stok % tidak cukup (tersedia % %)', b.nama, b.stok, b.satuan;
    end if;
  end loop;

  -- Nomor faktur berikutnya; dikunci agar dua kasir tidak dapat nomor sama.
  perform pg_advisory_xact_lock(hashtext('nomor_' || p_jenis));
  if v_jual then
    select coalesce(max(substring(kode from 3)::int), 0) + 1 into v_n
    from public.penjualan where kode ~ '^PJ[0-9]+$';
  else
    select coalesce(max(substring(kode from 3)::int), 0) + 1 into v_n
    from public.pembelian where kode ~ '^PB[0-9]+$';
  end if;
  v_kode := v_prefix || lpad(v_n::text, 5, '0');

  if v_jual then
    insert into public.penjualan
      (kode, tanggal, kode_pesanan, kode_pelanggan, status, jatuh_tempo, catatan, daerah, diskon)
    values (v_kode, p_tanggal, v_pesanan, v_pihak, p_status, v_tempo, coalesce(p_catatan, ''),
            left(coalesce(p_daerah, ''), 50), coalesce(p_diskon, 0));
  else
    insert into public.pembelian
      (kode, tanggal, kode_pesanan_pembelian, kode_supplier, status, jatuh_tempo, catatan, daerah, diskon)
    values (v_kode, p_tanggal, v_pesanan, v_pihak, p_status, v_tempo, coalesce(p_catatan, ''),
            left(coalesce(p_daerah, ''), 50), coalesce(p_diskon, 0));
  end if;

  for i in 0 .. jsonb_array_length(p_items) - 1 loop
    v_it     := p_items -> i;
    v_qty    := (v_it->>'qty')::int;
    v_harga  := (v_it->>'harga')::numeric;
    v_diskon := coalesce((v_it->>'diskon')::numeric, 0);
    if v_diskon < 0 or v_diskon > 100 then
      raise exception 'Diskon barang harus 0 sampai 100 persen.';
    end if;
    select * into b from public.barang where kode = v_it->>'kode_barang';
    v_isi    := public.isi_satuan(v_it->>'satuan', b.satuan, b.isi_kotak, b.isi_dus);
    v_satuan := case when v_isi = 1 then b.satuan else v_it->>'satuan' end;
    v_dasar  := v_qty * v_isi;
    -- Sales tidak boleh mengubah harga: selalu pakai harga jual dari data barang
    -- (per Kotak/Dus = harga jual x isi).
    if v_peran = 'Sales' then
      v_harga := b.harga_jual * v_isi;
    end if;
    v_bersih := v_harga * (1 - v_diskon / 100);

    if v_jual then
      -- HPP rata-rata saat ini (barang lama yang belum punya HPP memakai harga beli).
      v_pokok   := (case when b.hpp_rata > 0 then b.hpp_rata else b.harga_beli end) * v_isi;
      v_garansi := case when b.garansi_bulan > 0
                        then (p_tanggal + make_interval(months => b.garansi_bulan))::date end;
      insert into public.penjualan_item
        (kode_penjualan, urutan, kode_barang, satuan, isi, qty, harga, diskon, harga_pokok, garansi_sampai)
      values
        (v_kode, i, b.kode, v_satuan, v_isi, v_qty, v_harga, v_diskon, v_pokok, v_garansi);
      update public.barang set stok = greatest(0, stok - v_dasar)
      where kode = b.kode returning stok into v_stok;
    else
      insert into public.pembelian_item
        (kode_pembelian, urutan, kode_barang, satuan, isi, qty, harga, diskon)
      values
        (v_kode, i, b.kode, v_satuan, v_isi, v_qty, v_harga, v_diskon);
      -- Pembelian menambah stok, mencatat harga beli terakhir per satuan dasar
      -- (harga setelah diskon / isi, mis. harga per Dus / 50), dan menghitung
      -- ulang HPP rata-rata tertimbang (barang lama tanpa HPP memakai harga beli terakhirnya).
      v_beli := v_bersih / v_isi;
      update public.barang
      set hpp_rata = case
            when stok > 0 and (hpp_rata > 0 or harga_beli > 0)
              then round((stok * (case when hpp_rata > 0 then hpp_rata else harga_beli end)
                          + v_dasar * v_beli) / (stok + v_dasar), 2)
            else round(v_beli, 2)
          end,
          stok = stok + v_dasar,
          harga_beli = round(v_beli, 2)
      where kode = b.kode returning stok into v_stok;
    end if;

    insert into public.mutasi_stok (tanggal, kode_barang, perubahan, stok_akhir, keterangan)
    values (p_tanggal, b.kode, case when v_jual then -v_dasar else v_dasar end, v_stok,
            case when v_jual then 'Penjualan ' else 'Pembelian ' end || v_kode
            || case when v_isi > 1 then ' (' || v_qty || ' ' || v_satuan || ')' else '' end);
  end loop;

  return v_kode;
end $$;

-- -------------------------------------------------------- hapus_transaksi
-- Menghapus penjualan / pembelian dan mengembalikan stok seperti semula.
-- Faktur yang sudah punya retur tidak bisa dihapus (FOREIGN KEY retur ON DELETE RESTRICT).
-- Catatan: HPP rata-rata tidak dihitung mundur saat pembelian dibatalkan.
create or replace function public.hapus_transaksi(p_kode text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_jual    boolean;
  v_pesanan text;
  it        record;
  v_ubah    integer;
  v_stok    integer;
begin
  if public.peran_saya() is null then
    raise exception 'Akun Anda belum aktif.';
  end if;
  if exists (select 1 from public.penjualan where kode = p_kode) then
    v_jual := true;
    perform 1 from public.penjualan where kode = p_kode for update;
    if public.peran_saya() <> 'Owner'
       and exists (select 1 from public.penjualan where kode = p_kode and dicetak_pada is not null) then
      raise exception 'Faktur % sudah dicetak. Penghapusan harus disetujui Owner.', p_kode;
    end if;
    if exists (select 1 from public.retur_penjualan where kode_penjualan = p_kode) then
      raise exception 'Faktur % sudah punya retur. Hapus returnya dulu.', p_kode;
    end if;
  elsif exists (select 1 from public.pembelian where kode = p_kode) then
    v_jual := false;
    perform 1 from public.pembelian where kode = p_kode for update;
    if public.peran_saya() <> 'Owner'
       and exists (select 1 from public.pembelian where kode = p_kode and dicetak_pada is not null) then
      raise exception 'Faktur % sudah dicetak. Penghapusan harus disetujui Owner.', p_kode;
    end if;
    if exists (select 1 from public.retur_pembelian where kode_pembelian = p_kode) then
      raise exception 'Faktur % sudah punya retur. Hapus returnya dulu.', p_kode;
    end if;
  else
    raise exception 'Transaksi % tidak ditemukan', p_kode;
  end if;

  for it in
    select kode_barang, qty, isi from public.penjualan_item where v_jual and kode_penjualan = p_kode
    union all
    select kode_barang, qty, isi from public.pembelian_item where not v_jual and kode_pembelian = p_kode
  loop
    v_ubah := case when v_jual then it.qty * it.isi else -it.qty * it.isi end;
    update public.barang set stok = greatest(0, stok + v_ubah)
    where kode = it.kode_barang returning stok into v_stok;
    if found then
      insert into public.mutasi_stok (kode_barang, perubahan, stok_akhir, keterangan)
      values (it.kode_barang, v_ubah, v_stok, 'Batal ' || p_kode);
    end if;
  end loop;

  -- Pesanan asalnya dibuka lagi supaya bisa diproses / diterima ulang.
  if v_jual then
    select kode_pesanan into v_pesanan from public.penjualan where kode = p_kode;
    delete from public.penjualan where kode = p_kode;
    update public.pesanan_penjualan set status = 'Baru', diproses_oleh = null where kode = v_pesanan;
  else
    select kode_pesanan_pembelian into v_pesanan from public.pembelian where kode = p_kode;
    delete from public.pembelian where kode = p_kode;
    update public.pesanan_pembelian set status = 'Dipesan' where kode = v_pesanan;
  end if;
end $$;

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

-- --------------------------------------------------------- sesuaikan_stok
-- Penyesuaian stok manual (stock opname) beserta catatan di kartu stok.
-- Hanya Owner & Admin; Sales hanya boleh melihat stok.
create or replace function public.sesuaikan_stok(p_kode text, p_stok integer, p_keterangan text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  b public.barang;
  v_baru integer := greatest(0, p_stok);
begin
  if coalesce(public.peran_saya(), '') not in ('Owner', 'Admin') then
    raise exception 'Hanya Owner atau Admin yang boleh mengubah stok.';
  end if;
  select * into b from public.barang where kode = p_kode for update;
  if not found then
    raise exception 'Barang % tidak ditemukan', p_kode;
  end if;
  update public.barang set stok = v_baru where kode = p_kode;
  insert into public.mutasi_stok (kode_barang, perubahan, stok_akhir, keterangan)
  values (b.kode, v_baru - b.stok, v_baru, left(coalesce(p_keterangan, ''), 255));
end $$;

-- ------------------------------------------------------- Hak akses tabel
-- Transaksi, item, dan kartu stok hanya dibuat / dihapus lewat fungsi di atas
-- (simpan_transaksi, hapus_transaksi, sesuaikan_stok) supaya stok, nomor
-- faktur, dan harga selalu konsisten. Lewat API langsung, akun aktif hanya
-- boleh membaca dan mengubah status pembayaran (Lunas / Piutang / Hutang).
drop policy if exists "penjualan_baca" on public.penjualan;
create policy "penjualan_baca" on public.penjualan
  for select to authenticated using (public.peran_saya() is not null);
drop policy if exists "penjualan_ubah_status" on public.penjualan;
create policy "penjualan_ubah_status" on public.penjualan
  for update to authenticated
  using (public.peran_saya() is not null)
  with check (public.peran_saya() is not null);
drop policy if exists "penjualan_item_baca" on public.penjualan_item;
create policy "penjualan_item_baca" on public.penjualan_item
  for select to authenticated using (public.peran_saya() is not null);

drop policy if exists "pembelian_baca" on public.pembelian;
create policy "pembelian_baca" on public.pembelian
  for select to authenticated using (public.peran_saya() is not null);
drop policy if exists "pembelian_ubah_status" on public.pembelian;
create policy "pembelian_ubah_status" on public.pembelian
  for update to authenticated
  using (public.peran_saya() is not null)
  with check (public.peran_saya() is not null);
drop policy if exists "pembelian_item_baca" on public.pembelian_item;
create policy "pembelian_item_baca" on public.pembelian_item
  for select to authenticated using (public.peran_saya() is not null);

-- Pesanan pembelian: dibaca Owner & Admin; dibuat / dibatalkan lewat fungsi.
drop policy if exists "pesanan_pembelian_baca" on public.pesanan_pembelian;
create policy "pesanan_pembelian_baca" on public.pesanan_pembelian
  for select to authenticated using (public.peran_saya() in ('Owner', 'Admin'));
drop policy if exists "pesanan_pembelian_item_baca" on public.pesanan_pembelian_item;
create policy "pesanan_pembelian_item_baca" on public.pesanan_pembelian_item
  for select to authenticated using (public.peran_saya() in ('Owner', 'Admin'));

drop policy if exists "mutasi_stok_baca" on public.mutasi_stok;
create policy "mutasi_stok_baca" on public.mutasi_stok
  for select to authenticated using (public.peran_saya() is not null);

revoke insert, update, delete on public.penjualan, public.penjualan_item, public.pembelian,
  public.pembelian_item, public.pesanan_pembelian, public.pesanan_pembelian_item, public.mutasi_stok
  from authenticated;
grant select on public.penjualan, public.penjualan_item, public.pembelian, public.pembelian_item,
  public.pesanan_pembelian, public.pesanan_pembelian_item, public.mutasi_stok to authenticated;
revoke all on function public.simpan_pesanan_pembelian(date, text, text, jsonb, text, numeric) from public;
grant execute on function public.simpan_pesanan_pembelian(date, text, text, jsonb, text, numeric) to authenticated;
revoke all on function public.batalkan_pesanan_pembelian(text) from public;
grant execute on function public.batalkan_pesanan_pembelian(text) to authenticated;
grant update (status, dicetak_pada) on public.penjualan, public.pembelian to authenticated;

-- ============================================================================
-- 4. pengguna.sql: Pengguna (role & status akun), hak akses barang & hapus pelanggan
-- ============================================================================

-- ------------------------------------------------------------------ Tabel
create table if not exists public.pengguna (
  id          uuid primary key references auth.users (id) on delete cascade,
  email       varchar(150) not null default '',   -- salinan email login, karena auth.users tidak bisa dibaca aplikasi
  nama        varchar(100) not null default '',
  role        varchar(10) not null default 'Sales' check (role in ('Owner', 'Admin', 'Sales')),
  aktif       boolean not null default false,
  akses_menu  text[],                              -- halaman yang diatur Owner khusus orang ini; NULL = bawaan role
  dibuat_pada timestamptz not null default now(),
  diubah_pada timestamptz not null default now()
);

-- Database lama yang tabelnya sudah ada sebelum kolom akses_menu.
alter table public.pengguna add column if not exists akses_menu text[];

create index if not exists pengguna_role_idx on public.pengguna (role);

create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

drop trigger if exists pengguna_diubah_pada on public.pengguna;
create trigger pengguna_diubah_pada before update on public.pengguna
  for each row execute function public.set_diubah_pada();

-- ------------------------------------------- Isi untuk akun yang sudah ada
insert into public.pengguna (id, email, nama, role, aktif, dibuat_pada)
select u.id,
       left(coalesce(u.email, ''), 150),
       left(coalesce(nullif(trim(u.raw_user_meta_data ->> 'nama'), ''), split_part(coalesce(u.email, ''), '@', 1)), 100),
       case u.raw_user_meta_data ->> 'role'
         when 'Owner'  then 'Owner'
         when 'Admin'  then 'Admin'
         when 'Gudang' then 'Admin'
         else 'Sales'
       end,
       true,
       u.created_at
from auth.users u
on conflict (id) do nothing;

-- ------------------------------------------- Akun baru → baris pengguna
-- Role dari user metadata SENGAJA diabaikan: siapa pun bisa mengisi metadata
-- saat mendaftar lewat API, jadi akun baru selalu Sales dan menunggu persetujuan.
create or replace function public.buat_profil_pengguna()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.pengguna (id, email, nama, role, aktif)
  values (
    new.id,
    left(coalesce(new.email, ''), 150),
    left(coalesce(nullif(trim(new.raw_user_meta_data ->> 'nama'), ''), split_part(coalesce(new.email, ''), '@', 1)), 100),
    'Sales',
    false
  )
  on conflict (id) do nothing;
  return new;
end $$;

drop trigger if exists on_auth_user_created_pengguna on auth.users;
create trigger on_auth_user_created_pengguna
  after insert on auth.users
  for each row execute function public.buat_profil_pengguna();

-- ------------------------------------------------------------ Keamanan
create or replace function public.is_owner()
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.pengguna
    where id = auth.uid() and role = 'Owner' and aktif
  )
$$;

revoke all on function public.is_owner() from public;
grant execute on function public.is_owner() to authenticated;

alter table public.pengguna enable row level security;

-- Tiap orang boleh membaca barisnya sendiri; Owner & Admin boleh membaca semuanya
-- (Admin perlu nama sales di halaman Kunjungan & Pesanan Sales, karena nama
-- salesman tidak lagi disalin ke tabel kunjungan / pesanan_penjualan).
drop policy if exists "pengguna_baca" on public.pengguna;
create policy "pengguna_baca" on public.pengguna
  for select to authenticated
  using (id = auth.uid() or public.peran_saya() in ('Owner', 'Admin'));

-- Hanya Owner yang boleh mengubah. Tidak ada policy insert/delete: baris dibuat
-- oleh trigger di atas dan terhapus otomatis bersama akunnya.
drop policy if exists "pengguna_ubah" on public.pengguna;
create policy "pengguna_ubah" on public.pengguna
  for update to authenticated
  using (public.is_owner())
  with check (public.is_owner());

-- Hanya kolom ini yang boleh diubah lewat aplikasi (bukan id / email).
revoke all on public.pengguna from anon;
revoke update on public.pengguna from authenticated;
grant select on public.pengguna to authenticated;
grant update (nama, role, aktif, akses_menu) on public.pengguna to authenticated;

-- ----------------------------------------------- Jaga Owner terakhir
-- Supaya tidak ada yang mengunci dirinya sendiri: harus selalu ada minimal
-- satu Owner aktif.
create or replace function public.jaga_owner_terakhir()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if old.role = 'Owner' and old.aktif
     and (tg_op = 'DELETE' or new.role <> 'Owner' or not new.aktif) then
    if not exists (
      select 1 from public.pengguna where role = 'Owner' and aktif and id <> old.id
    ) then
      raise exception 'Minimal harus ada satu Owner yang aktif.';
    end if;
  end if;
  if tg_op = 'DELETE' then
    return old;
  end if;
  return new;
end $$;

drop trigger if exists pengguna_jaga_owner on public.pengguna;
create trigger pengguna_jaga_owner
  before update or delete on public.pengguna
  for each row execute function public.jaga_owner_terakhir();

-- ----------------------------------------------- Owner membuat akun baru
-- Pendaftaran sendiri dari halaman login sudah ditiadakan: semua akun (Owner,
-- Admin, Sales) dibuat Owner lewat menu Pengguna > Tambah Pengguna. Akun langsung
-- aktif dan bisa login dengan password yang diisi Owner (tanpa verifikasi email).
-- p_email boleh email lengkap atau ID (mis. SLS01 -> sls01@sinarsehati.id,
-- sama seperti di halaman login). Akun Sales otomatis masuk Data Salesman.
create extension if not exists pgcrypto with schema extensions;

create or replace function public.buat_akun_pengguna(
  p_email      text,
  p_password   text,
  p_nama       text,
  p_role       text,
  p_akses_menu text[] default null
) returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_id    uuid := gen_random_uuid();
  v_email text := lower(trim(coalesce(p_email, '')));
  v_nama  text := left(trim(coalesce(p_nama, '')), 100);
begin
  if not public.is_owner() then
    raise exception 'Hanya Owner yang boleh membuat akun.';
  end if;
  if v_email = '' then
    raise exception 'Email atau ID wajib diisi.';
  end if;
  if position('@' in v_email) = 0 then
    v_email := v_email || '@sinarsehati.id';
  end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'Format email tidak valid.';
  end if;
  if length(coalesce(p_password, '')) < 6 then
    raise exception 'Password minimal 6 karakter.';
  end if;
  if v_nama = '' then
    raise exception 'Nama wajib diisi.';
  end if;
  if p_role not in ('Owner', 'Admin', 'Sales') then
    raise exception 'Role tidak dikenal: %', p_role;
  end if;
  if exists (select 1 from auth.users where lower(email) = v_email) then
    raise exception 'Email % sudah dipakai akun lain.', v_email;
  end if;

  insert into auth.users (
    instance_id, id, aud, role, email, encrypted_password, email_confirmed_at,
    raw_app_meta_data, raw_user_meta_data, created_at, updated_at,
    confirmation_token, recovery_token, email_change_token_new, email_change)
  values (
    '00000000-0000-0000-0000-000000000000', v_id, 'authenticated', 'authenticated', v_email,
    extensions.crypt(p_password, extensions.gen_salt('bf')), now(),
    '{"provider": "email", "providers": ["email"]}'::jsonb, jsonb_build_object('nama', v_nama),
    now(), now(), '', '', '', '');

  insert into auth.identities (
    id, user_id, provider_id, identity_data, provider, last_sign_in_at, created_at, updated_at)
  values (
    gen_random_uuid(), v_id, v_id::text,
    jsonb_build_object('sub', v_id::text, 'email', v_email, 'email_verified', true),
    'email', now(), now(), now());

  -- Baris pengguna sudah dibuat trigger buat_profil_pengguna (Sales, belum aktif).
  update public.pengguna
  set nama = v_nama, role = p_role, aktif = true,
      akses_menu = case when p_role = 'Owner' then null else p_akses_menu end
  where id = v_id;

  return v_id;
end $$;

revoke all on function public.buat_akun_pengguna(text, text, text, text, text[]) from public, anon;
grant execute on function public.buat_akun_pengguna(text, text, text, text, text[]) to authenticated;

-- ------------------------------------- Owner mengganti password pengguna
-- Pengganti "Lupa password" (sudah ditiadakan): Owner mengisi password baru
-- untuk akun siapa saja lewat menu Pengguna > Ubah, lalu memberitahukannya.
create or replace function public.ganti_password_pengguna(p_id uuid, p_password text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if not public.is_owner() then
    raise exception 'Hanya Owner yang boleh mengganti password.';
  end if;
  if length(coalesce(p_password, '')) < 6 then
    raise exception 'Password minimal 6 karakter.';
  end if;
  update auth.users
  set encrypted_password = extensions.crypt(p_password, extensions.gen_salt('bf')),
      updated_at = now()
  where id = p_id;
  if not found then
    raise exception 'Akun tidak ditemukan.';
  end if;
end $$;

revoke all on function public.ganti_password_pengguna(uuid, text) from public, anon;
grant execute on function public.ganti_password_pengguna(uuid, text) to authenticated;

-- ------------------------------------------------------------ Cek hasil
-- Hasil terakhir ini tampil di SQL Editor: pastikan ada minimal satu Owner.
select email, role, aktif, dibuat_pada
from public.pengguna
order by dibuat_pada;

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

-- ------------------------------------------- Hak akses hapus tabel pelanggan
drop policy if exists "pelanggan_hapus" on public.pelanggan;
create policy "pelanggan_hapus" on public.pelanggan
  for delete to authenticated using (public.peran_saya() in ('Owner', 'Admin'));

-- ============================================================================
-- 5. satuan_barang_ringkas.sql: Satuan Bh/Lusin/Pasang dan isi Kotak/Dus dari price list
-- ============================================================================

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

-- ============================================================================
-- 6. pengaturan.sql: Profil toko & pengaturan faktur
-- ============================================================================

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

-- ============================================================================
-- 7. sales.sql: Kunjungan & pesanan sales, fungsi check-in/out dan simpan pesanan
-- ============================================================================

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

-- ============================================================================
-- 8. retur.sql: Retur penjualan & pembelian, fungsi simpan/hapus retur
-- ============================================================================

-- Retur PENJUALAN (barang dikembalikan pelanggan) dan retur PEMBELIAN (barang
-- dikembalikan ke supplier), masing-masing di tabel sendiri. Jalankan SETELAH
-- transaksi.sql dan pengguna.sql (memakai tabel penjualan/pembelian dan fungsi
-- peran_saya()). Aman dijalankan ulang.
--
--   retur_penjualan       : header retur penjualan (RJ00001), merujuk satu faktur penjualan
--   retur_penjualan_item  : baris faktur penjualan yang diretur (qty & nilai per satuan)
--   retur_pembelian       : header retur pembelian (RB00001), merujuk satu faktur pembelian
--   retur_pembelian_item  : baris faktur pembelian yang diretur
--
-- Nilai retur mengurangi total faktur asal (dan piutang/hutang serta laba kotornya).
-- Retur penjualan: barang bisa masuk stok lagi (ke_stok = true) atau tidak (rusak).
-- Retur pembelian: stok selalu berkurang.
-- Barang yang diretur cukup dirujuk ke baris faktur asal (FOREIGN KEY ke
-- penjualan_item / pembelian_item); kode, nama, satuan, isi, dan HPP barang
-- diambil dari baris itu lewat JOIN.
--
-- Hak akses: hanya Owner & Admin. Retur dibuat / dihapus lewat fungsi
-- simpan_retur dan hapus_retur supaya stok, nomor retur, dan nilai selalu konsisten.

create table if not exists public.retur_penjualan (
  kode           varchar(10) primary key,              -- RJ00001
  kode_penjualan varchar(10) not null references public.penjualan (kode) on delete restrict on update cascade,
  tanggal        date not null,
  ke_stok        boolean not null default true,        -- barang masuk stok lagi?
  catatan        text not null default '',             -- alasan retur
  dibuat_oleh    uuid default auth.uid() references auth.users (id) on delete set null,
  dibuat_pada    timestamptz not null default now()
);

create index if not exists retur_penjualan_faktur_idx on public.retur_penjualan (kode_penjualan);

create table if not exists public.retur_penjualan_item (
  id                bigint generated always as identity primary key,
  kode_retur        varchar(10) not null references public.retur_penjualan (kode) on delete cascade on update cascade,
  id_penjualan_item bigint not null references public.penjualan_item (id) on delete restrict,
  qty               integer not null check (qty > 0),  -- dalam satuan faktur (mis. Dus)
  harga             numeric(14, 2) not null            -- nilai per satuan setelah diskon barang & diskon faktur
);

create index if not exists retur_penjualan_item_kode_idx on public.retur_penjualan_item (kode_retur);
create index if not exists retur_penjualan_item_baris_idx on public.retur_penjualan_item (id_penjualan_item);

create table if not exists public.retur_pembelian (
  kode           varchar(10) primary key,              -- RB00001
  kode_pembelian varchar(10) not null references public.pembelian (kode) on delete restrict on update cascade,
  tanggal        date not null,
  catatan        text not null default '',             -- alasan retur
  dibuat_oleh    uuid default auth.uid() references auth.users (id) on delete set null,
  dibuat_pada    timestamptz not null default now()
);

create index if not exists retur_pembelian_faktur_idx on public.retur_pembelian (kode_pembelian);

create table if not exists public.retur_pembelian_item (
  id                bigint generated always as identity primary key,
  kode_retur        varchar(10) not null references public.retur_pembelian (kode) on delete cascade on update cascade,
  id_pembelian_item bigint not null references public.pembelian_item (id) on delete restrict,
  qty               integer not null check (qty > 0),  -- dalam satuan faktur (mis. Dus)
  harga             numeric(14, 2) not null            -- nilai per satuan setelah diskon barang & diskon faktur
);

create index if not exists retur_pembelian_item_kode_idx on public.retur_pembelian_item (kode_retur);
create index if not exists retur_pembelian_item_baris_idx on public.retur_pembelian_item (id_pembelian_item);

-- ----------------------------------------------------------- simpan_retur
-- p_kode_transaksi: nomor faktur penjualan (PJ..) atau pembelian (PB..).
-- p_items: [{"urutan": 0, "qty": 2}, ...]  (urutan = baris barang di faktur asal,
--          qty dalam satuan faktur). Nilai per satuan dihitung di sini dari faktur:
--          harga setelah diskon barang, lalu dikurangi bagian diskon faktur.
-- p_ke_stok hanya untuk retur penjualan (retur pembelian selalu mengurangi stok).
-- Mengembalikan nomor retur yang dibuat (RJ.. / RB..).
create or replace function public.simpan_retur(
  p_kode_transaksi text,
  p_tanggal        date,
  p_items          jsonb,
  p_ke_stok        boolean default true,
  p_catatan        text default ''
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_jual    boolean;
  v_tanggal date;
  v_diskon  numeric;
  v_kode    text;
  v_n       integer;
  v_it      jsonb;
  v_qty     integer;
  v_baris   integer;
  v_sudah   integer;
  v_sub     numeric;
  v_faktor  numeric;
  v_nilai   numeric;
  v_dasar   integer;
  v_stok    integer;
  v_ke_stok boolean;
  v_nama    text;
  ti        record;
  b         public.barang;
begin
  if coalesce(public.peran_saya(), '') not in ('Owner', 'Admin') then
    raise exception 'Hanya Owner atau Admin yang boleh mencatat retur.';
  end if;
  if p_items is null or jsonb_array_length(p_items) = 0 then
    raise exception 'Pilih minimal satu barang yang diretur.';
  end if;
  select tanggal, diskon into v_tanggal, v_diskon from public.penjualan where kode = p_kode_transaksi for update;
  if found then
    v_jual := true;
    select coalesce(sum(qty * harga * (1 - diskon / 100)), 0) into v_sub
    from public.penjualan_item where kode_penjualan = p_kode_transaksi;
  else
    select tanggal, diskon into v_tanggal, v_diskon from public.pembelian where kode = p_kode_transaksi for update;
    if not found then
      raise exception 'Faktur % tidak ditemukan', p_kode_transaksi;
    end if;
    v_jual := false;
    select coalesce(sum(qty * harga * (1 - diskon / 100)), 0) into v_sub
    from public.pembelian_item where kode_pembelian = p_kode_transaksi;
  end if;
  if p_tanggal < v_tanggal then
    raise exception 'Tanggal retur tidak boleh sebelum tanggal faktur (%).', to_char(v_tanggal, 'DD/MM/YYYY');
  end if;
  v_ke_stok := case when v_jual then coalesce(p_ke_stok, true) else true end;
  -- Bagian diskon faktur yang ditanggung tiap rupiah subtotal barang.
  v_faktor := case when v_sub > 0 then greatest(0, v_sub - v_diskon) / v_sub else 0 end;

  perform pg_advisory_xact_lock(hashtext(case when v_jual then 'nomor_retur_penjualan' else 'nomor_retur_pembelian' end));
  if v_jual then
    select coalesce(max(substring(kode from 3)::int), 0) + 1 into v_n
    from public.retur_penjualan where kode ~ '^RJ[0-9]+$';
    v_kode := 'RJ' || lpad(v_n::text, 5, '0');
    insert into public.retur_penjualan (kode, kode_penjualan, tanggal, ke_stok, catatan)
    values (v_kode, p_kode_transaksi, p_tanggal, v_ke_stok, coalesce(p_catatan, ''));
  else
    select coalesce(max(substring(kode from 3)::int), 0) + 1 into v_n
    from public.retur_pembelian where kode ~ '^RB[0-9]+$';
    v_kode := 'RB' || lpad(v_n::text, 5, '0');
    insert into public.retur_pembelian (kode, kode_pembelian, tanggal, catatan)
    values (v_kode, p_kode_transaksi, p_tanggal, coalesce(p_catatan, ''));
  end if;

  for i in 0 .. jsonb_array_length(p_items) - 1 loop
    v_it  := p_items -> i;
    v_qty := (v_it->>'qty')::int;
    if v_qty is null or v_qty <= 0 then
      raise exception 'Jumlah retur harus lebih dari 0.';
    end if;
    -- urutan = posisi baris di faktur (urut kolom urutan, lalu id), sama seperti di aplikasi.
    v_baris := (v_it->>'urutan')::int;
    if v_baris is null or v_baris < 0 then
      raise exception 'Barang retur tidak ada di faktur %.', p_kode_transaksi;
    end if;
    if v_jual then
      select id, kode_barang, satuan, isi, qty, harga, diskon into ti from public.penjualan_item
      where kode_penjualan = p_kode_transaksi order by urutan, id offset v_baris limit 1;
    else
      select id, kode_barang, satuan, isi, qty, harga, diskon into ti from public.pembelian_item
      where kode_pembelian = p_kode_transaksi order by urutan, id offset v_baris limit 1;
    end if;
    if not found then
      raise exception 'Barang retur tidak ada di faktur %.', p_kode_transaksi;
    end if;
    -- Tidak boleh melebihi qty di faktur dikurangi yang sudah diretur sebelumnya.
    if v_jual then
      select coalesce(sum(qty), 0) into v_sudah from public.retur_penjualan_item where id_penjualan_item = ti.id;
    else
      select coalesce(sum(qty), 0) into v_sudah from public.retur_pembelian_item where id_pembelian_item = ti.id;
    end if;
    if v_sudah + v_qty > ti.qty then
      select nama into v_nama from public.barang where kode = ti.kode_barang;
      raise exception 'Retur % melebihi jumlah di faktur (sisa % %).', v_nama, ti.qty - v_sudah, ti.satuan;
    end if;

    v_nilai := round(ti.harga * (1 - ti.diskon / 100) * v_faktor, 2);
    v_dasar := v_qty * ti.isi;

    if v_jual then
      insert into public.retur_penjualan_item (kode_retur, id_penjualan_item, qty, harga)
      values (v_kode, ti.id, v_qty, v_nilai);
      if v_ke_stok then
        update public.barang set stok = stok + v_dasar where kode = ti.kode_barang returning stok into v_stok;
        if found then
          insert into public.mutasi_stok (tanggal, kode_barang, perubahan, stok_akhir, keterangan)
          values (p_tanggal, ti.kode_barang, v_dasar, v_stok, 'Retur ' || v_kode || ' (' || p_kode_transaksi || ')');
        end if;
      end if;
    else
      insert into public.retur_pembelian_item (kode_retur, id_pembelian_item, qty, harga)
      values (v_kode, ti.id, v_qty, v_nilai);
      select * into b from public.barang where kode = ti.kode_barang for update;
      if found then
        if b.stok < v_dasar then
          raise exception 'Stok % tidak cukup untuk diretur (tersedia % %).', b.nama, b.stok, b.satuan;
        end if;
        update public.barang set stok = stok - v_dasar where kode = b.kode returning stok into v_stok;
        insert into public.mutasi_stok (tanggal, kode_barang, perubahan, stok_akhir, keterangan)
        values (p_tanggal, b.kode, -v_dasar, v_stok, 'Retur ' || v_kode || ' (' || p_kode_transaksi || ')');
      end if;
    end if;
  end loop;

  return v_kode;
end $$;

-- ------------------------------------------------------------ hapus_retur
-- Menghapus retur (RJ.. atau RB..) dan mengembalikan stok seperti sebelum retur.
create or replace function public.hapus_retur(p_kode text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  v_jual    boolean;
  v_ke_stok boolean;
  it        record;
  v_ubah    integer;
  v_stok    integer;
begin
  if coalesce(public.peran_saya(), '') not in ('Owner', 'Admin') then
    raise exception 'Hanya Owner atau Admin yang boleh menghapus retur.';
  end if;
  select ke_stok into v_ke_stok from public.retur_penjualan where kode = p_kode for update;
  if found then
    v_jual := true;
  else
    perform 1 from public.retur_pembelian where kode = p_kode for update;
    if not found then
      raise exception 'Retur % tidak ditemukan', p_kode;
    end if;
    v_jual := false;
    v_ke_stok := true;
  end if;

  if v_ke_stok then
    for it in
      select ri.qty, ti.isi, ti.kode_barang
      from public.retur_penjualan_item ri join public.penjualan_item ti on ti.id = ri.id_penjualan_item
      where v_jual and ri.kode_retur = p_kode
      union all
      select ri.qty, ti.isi, ti.kode_barang
      from public.retur_pembelian_item ri join public.pembelian_item ti on ti.id = ri.id_pembelian_item
      where not v_jual and ri.kode_retur = p_kode
    loop
      -- Batal retur penjualan: barang keluar lagi; batal retur pembelian: barang masuk lagi.
      v_ubah := case when v_jual then -it.qty * it.isi else it.qty * it.isi end;
      update public.barang set stok = greatest(0, stok + v_ubah)
      where kode = it.kode_barang returning stok into v_stok;
      if found then
        insert into public.mutasi_stok (kode_barang, perubahan, stok_akhir, keterangan)
        values (it.kode_barang, v_ubah, v_stok, 'Batal ' || p_kode);
      end if;
    end loop;
  end if;

  if v_jual then
    delete from public.retur_penjualan where kode = p_kode;
  else
    delete from public.retur_pembelian where kode = p_kode;
  end if;
end $$;

-- ------------------------------------------------------- Hak akses tabel
alter table public.retur_penjualan enable row level security;
alter table public.retur_penjualan_item enable row level security;
alter table public.retur_pembelian enable row level security;
alter table public.retur_pembelian_item enable row level security;

drop policy if exists "retur_penjualan_baca" on public.retur_penjualan;
create policy "retur_penjualan_baca" on public.retur_penjualan
  for select to authenticated using (public.peran_saya() is not null);
drop policy if exists "retur_penjualan_item_baca" on public.retur_penjualan_item;
create policy "retur_penjualan_item_baca" on public.retur_penjualan_item
  for select to authenticated using (public.peran_saya() is not null);
drop policy if exists "retur_pembelian_baca" on public.retur_pembelian;
create policy "retur_pembelian_baca" on public.retur_pembelian
  for select to authenticated using (public.peran_saya() is not null);
drop policy if exists "retur_pembelian_item_baca" on public.retur_pembelian_item;
create policy "retur_pembelian_item_baca" on public.retur_pembelian_item
  for select to authenticated using (public.peran_saya() is not null);

revoke insert, update, delete on public.retur_penjualan, public.retur_penjualan_item,
  public.retur_pembelian, public.retur_pembelian_item from authenticated;
grant select on public.retur_penjualan, public.retur_penjualan_item,
  public.retur_pembelian, public.retur_pembelian_item to authenticated;

revoke all on function public.simpan_retur(text, date, jsonb, boolean, text) from public;
grant execute on function public.simpan_retur(text, date, jsonb, boolean, text) to authenticated;
revoke all on function public.hapus_retur(text) from public;
grant execute on function public.hapus_retur(text) to authenticated;

-- Supaya API Supabase langsung mengenali tabel & fungsi retur.
notify pgrst, 'reload schema';

-- ============================================================================
-- 9. penagihan.sql: Penagihan piutang oleh sales & persetujuan Admin
-- ============================================================================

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

-- ============================================================================
-- 10. realtime.sql: Supabase Realtime untuk tabel yang dipantau web
-- ============================================================================

-- Menyalakan Supabase Realtime untuk tabel yang dipantau web (lib/data/realtime.dart):
-- pesanan, kunjungan, penagihan, transaksi, barang, dan pelanggan langsung muncul
-- di web tanpa refresh. Hak baca tetap mengikuti RLS masing-masing tabel.
-- Aman dijalankan ulang.
do $$
declare
  t text;
begin
  foreach t in array array[
    'pesanan_penjualan', 'pesanan_penjualan_item', 'kunjungan', 'kunjungan_aktivitas',
    'penagihan', 'salesman', 'penjualan', 'pembelian', 'pesanan_pembelian', 'barang', 'pelanggan'
  ] loop
    if not exists (
      select 1 from pg_publication_tables
      where pubname = 'supabase_realtime' and schemaname = 'public' and tablename = t
    ) then
      execute format('alter publication supabase_realtime add table public.%I', t);
    end if;
  end loop;
end $$;

-- ============================================================================
-- Cek hasil: pastikan ada minimal satu Owner yang aktif.
-- ============================================================================
-- Supaya API Supabase langsung mengenali kolom & fungsi baru.
notify pgrst, 'reload schema';

select email, role, aktif from public.pengguna order by dibuat_pada;
