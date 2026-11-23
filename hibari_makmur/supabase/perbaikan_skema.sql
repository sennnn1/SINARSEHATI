-- PERBAIKAN SKEMA (revisi dosen): tipe data, FOREIGN KEY, HPP rata-rata, garansi,
-- dan pemisahan tabel penjualan / pembelian serta retur penjualan / retur pembelian.
--
-- Untuk database Supabase yang SUDAH berjalan (sudah ada data). Database baru
-- tidak perlu file ini; cukup jalankan_semua.sql.
--
-- Cara pakai:
--   1. Salin SELURUH isi file ini -> SQL Editor Supabase -> Run.
--   2. Setelah itu jalankan ulang SELURUH isi jalankan_semua.sql (membuat ulang
--      fungsi simpan_transaksi, check-in, retur, hak akses, dll. sesuai tabel baru).
-- Aman dijalankan ulang. Semua langkah berada dalam satu transaksi: kalau ada
-- yang gagal, tidak ada yang berubah.
--
-- Isi perubahan:
--   * TEXT -> VARCHAR(n) untuk data yang panjangnya bisa diperkirakan (kode,
--     nama, telepon, email, satuan, status). TEXT tetap untuk isian bebas
--     (alamat, catatan, keterangan aktivitas).
--   * INTEGER -> SMALLINT untuk bilangan kecil (isi kotak/dus, urutan, halaman).
--   * Nama barang / pelanggan / supplier / sales tidak lagi disalin ke tabel
--     transaksi; diganti FOREIGN KEY dan namanya diambil lewat JOIN.
--   * barang.hpp_rata: harga pokok rata-rata tertimbang untuk laba kotor.
--   * barang.garansi_bulan + penjualan_item.garansi_sampai: masa garansi.
--   * transaksi + transaksi_item  -> penjualan, penjualan_item, pembelian, pembelian_item
--   * retur + retur_item          -> retur_penjualan, retur_penjualan_item,
--                                    retur_pembelian, retur_pembelian_item
--   * tabel salesman; kunjungan & pesanan merujuk kode_salesman
--   * pesanan_sales -> pesanan_penjualan; penjualan.kode_pesanan (pengiriman dari pesanan)
--   * pesanan_pembelian (+ item); pembelian.kode_pesanan_pembelian (penerimaan)
--   * jatuh_tempo di penjualan & pembelian (piutang / hutang)

begin;

-- ---------------------------------------------------------------- 0. Persiapan
-- Tabel pesanan_sales berganti nama menjadi pesanan_penjualan (beserta itemnya).
do $$ begin
  if to_regclass('public.pesanan_sales') is not null and to_regclass('public.pesanan_penjualan') is null then
    alter table public.pesanan_sales rename to pesanan_penjualan;
    alter table public.pesanan_sales_item rename to pesanan_penjualan_item;
  end if;
end $$;
drop policy if exists "kunjungan_baca" on public.kunjungan;
drop policy if exists "pesanan_baca" on public.pesanan_penjualan;
-- Policy yang memakai kolom yang akan diubah tipenya harus dilepas dulu;
-- dibuat lagi oleh jalankan_semua.sql (langkah 2).
drop policy if exists "aktivitas_baca" on public.kunjungan_aktivitas;
drop policy if exists "pesanan_item_baca" on public.pesanan_penjualan_item;

-- FOREIGN KEY lama dilepas dulu supaya tipe kolom kedua sisi bisa diubah.
alter table if exists public.transaksi_item drop constraint if exists transaksi_item_kode_transaksi_fkey;
alter table if exists public.retur          drop constraint if exists retur_kode_transaksi_fkey;
alter table if exists public.retur_item     drop constraint if exists retur_item_kode_retur_fkey;
alter table public.kunjungan_aktivitas drop constraint if exists kunjungan_aktivitas_kode_kunjungan_fkey;
alter table public.pesanan_penjualan       drop constraint if exists pesanan_sales_kode_kunjungan_fkey;
alter table public.pesanan_penjualan       drop constraint if exists pesanan_sales_kode_penjualan_fkey;
alter table public.pesanan_penjualan_item  drop constraint if exists pesanan_sales_item_kode_pesanan_fkey;
alter table public.kunjungan           drop constraint if exists kunjungan_sales_id_fkey;
alter table public.pesanan_penjualan       drop constraint if exists pesanan_sales_sales_id_fkey;

-- ---------------------------------------------------------------- 1. barang
alter table public.barang add column if not exists hpp_rata numeric(14, 2) not null default 0;
alter table public.barang add column if not exists garansi_bulan smallint not null default 12;
do $$ begin
  alter table public.barang add constraint barang_garansi_bulan_check check (garansi_bulan >= 0);
exception when duplicate_object then null; end $$;
-- HPP awal = harga beli yang sudah tercatat.
update public.barang set hpp_rata = harga_beli where hpp_rata = 0 and harga_beli > 0;

alter table public.barang
  alter column kode       type varchar(20),
  alter column nama       type varchar(150),
  alter column kategori   type varchar(50),
  alter column satuan     type varchar(20),
  alter column isi_kotak  type smallint,
  alter column isi_dus    type smallint,
  alter column grup       type varchar(100),
  alter column item       type varchar(100),
  alter column isi_pack_1 type smallint,
  alter column isi_pack_2 type smallint,
  alter column halaman    type smallint,
  alter column no_urut    type smallint;

-- --------------------------------------------------- 2. pelanggan & supplier
alter table public.pelanggan
  alter column kode    type varchar(10),
  alter column nama    type varchar(100),
  alter column telepon type varchar(20),
  alter column daerah  type varchar(50);
alter table public.supplier
  alter column kode    type varchar(10),
  alter column nama    type varchar(100),
  alter column telepon type varchar(20),
  alter column daerah  type varchar(50);

-- ------------------------------------------------- 3. pengguna & pengaturan
alter table public.pengguna
  alter column email type varchar(150),
  alter column nama  type varchar(100),
  alter column role  type varchar(10);
alter table public.pengaturan_toko
  alter column id      type smallint,
  alter column nama    type varchar(100),
  alter column telepon type varchar(20),
  alter column email   type varchar(150);

-- ----------------------------------------- 4. Siapkan data transaksi lama
-- Hanya kalau tabel lama (transaksi) masih ada: pastikan semua pelanggan,
-- supplier, dan barang yang dipakai di faktur terdaftar, supaya bisa dirujuk
-- FOREIGN KEY di tabel baru (langkah 10).
do $$
declare
  r   record;
  v_n integer;
begin
  if to_regclass('public.transaksi') is null then
    return;
  end if;

  alter table public.transaksi add column if not exists kode_pelanggan varchar(10);
  alter table public.transaksi add column if not exists kode_supplier varchar(10);

  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'transaksi' and column_name = 'pihak') then
    for r in
      select trim(pihak) as nama, max(daerah) as daerah from public.transaksi t
      where jenis = 'penjualan'
        and not exists (select 1 from public.pelanggan p where lower(p.nama) = lower(trim(t.pihak)))
      group by trim(pihak)
    loop
      select coalesce(max(substring(kode from 4)::int), 0) + 1 into v_n
      from public.pelanggan where kode ~ '^PLG[0-9]+$';
      insert into public.pelanggan (kode, nama, daerah)
      values ('PLG' || lpad(v_n::text, 3, '0'), left(r.nama, 100), left(coalesce(r.daerah, ''), 50));
    end loop;
    for r in
      select trim(pihak) as nama, max(daerah) as daerah from public.transaksi t
      where jenis = 'pembelian'
        and not exists (select 1 from public.supplier s where lower(s.nama) = lower(trim(t.pihak)))
      group by trim(pihak)
    loop
      select coalesce(max(substring(kode from 4)::int), 0) + 1 into v_n
      from public.supplier where kode ~ '^SUP[0-9]+$';
      insert into public.supplier (kode, nama, daerah)
      values ('SUP' || lpad(v_n::text, 3, '0'), left(r.nama, 100), left(coalesce(r.daerah, ''), 50));
    end loop;

    update public.transaksi t set kode_pelanggan = (
      select p.kode from public.pelanggan p where lower(p.nama) = lower(trim(t.pihak)) order by p.kode limit 1)
    where t.jenis = 'penjualan' and t.kode_pelanggan is null;
    update public.transaksi t set kode_supplier = (
      select s.kode from public.supplier s where lower(s.nama) = lower(trim(t.pihak)) order by s.kode limit 1)
    where t.jenis = 'pembelian' and t.kode_supplier is null;
  end if;

  -- Barang yang sudah dihapus dari data barang tetapi masih ada di faktur
  -- dikembalikan (stok 0) supaya FOREIGN KEY bisa dipasang.
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'transaksi_item' and column_name = 'nama_barang') then
    insert into public.barang (kode, nama, satuan)
    select distinct on (i.kode_barang) i.kode_barang, left(i.nama_barang, 150),
           coalesce(nullif(i.satuan_dasar, ''), i.satuan)
    from public.transaksi_item i
    where not exists (select 1 from public.barang b where b.kode = i.kode_barang)
    order by i.kode_barang, i.id desc;
  end if;

  -- Retur lama merujuk baris faktur lewat posisi (urutan); ubah ke id baris.
  if to_regclass('public.retur_item') is not null
     and exists (select 1 from information_schema.columns
                 where table_schema = 'public' and table_name = 'retur_item' and column_name = 'urutan') then
    alter table public.retur_item add column if not exists id_transaksi_item bigint;
    update public.retur_item ri set id_transaksi_item = (
      select ti.id from public.transaksi_item ti
      where ti.kode_transaksi = rt.kode_transaksi
      order by ti.urutan, ti.id offset ri.urutan limit 1)
    from public.retur rt where rt.kode = ri.kode_retur and ri.id_transaksi_item is null;
    if exists (select 1 from public.retur_item where id_transaksi_item is null) then
      raise exception 'Ada baris retur yang tidak ditemukan di faktur asalnya. Periksa tabel retur_item.';
    end if;
  end if;
end $$;

-- ----------------------------------------------------------- 5. mutasi_stok
-- Kartu stok barang yang sudah dihapus tidak punya induk lagi: dibuang.
delete from public.mutasi_stok m where not exists (select 1 from public.barang b where b.kode = m.kode_barang);
alter table public.mutasi_stok drop column if exists nama_barang;
update public.mutasi_stok set keterangan = left(keterangan, 255) where length(keterangan) > 255;
alter table public.mutasi_stok
  alter column kode_barang type varchar(20),
  alter column keterangan  type varchar(255);
do $$ begin
  alter table public.mutasi_stok add constraint mutasi_stok_kode_barang_fkey
    foreign key (kode_barang) references public.barang (kode) on update cascade on delete cascade;
exception when duplicate_object then null; end $$;

-- ------------------------------------------------- 6. kunjungan & aktivitas
alter table public.kunjungan add column if not exists kode_pelanggan varchar(10);

do $$
declare
  r   record;
  v_n integer;
begin
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'kunjungan' and column_name = 'outlet') then
    for r in
      select trim(outlet) as nama, max(daerah) as daerah from public.kunjungan k
      where not exists (select 1 from public.pelanggan p where lower(p.nama) = lower(trim(k.outlet)))
      group by trim(outlet)
    loop
      select coalesce(max(substring(kode from 4)::int), 0) + 1 into v_n
      from public.pelanggan where kode ~ '^PLG[0-9]+$';
      insert into public.pelanggan (kode, nama, daerah)
      values ('PLG' || lpad(v_n::text, 3, '0'), left(r.nama, 100), left(coalesce(r.daerah, ''), 50));
    end loop;
    update public.kunjungan k set kode_pelanggan = (
      select p.kode from public.pelanggan p where lower(p.nama) = lower(trim(k.outlet)) order by p.kode limit 1)
    where k.kode_pelanggan is null;
    alter table public.kunjungan drop column outlet;
    alter table public.kunjungan drop column daerah;
    alter table public.kunjungan drop column sales_nama;
  end if;
end $$;

alter table public.kunjungan
  alter column kode           type varchar(10),
  alter column kode_pelanggan type varchar(10),
  alter column kode_pelanggan set not null;
alter table public.kunjungan_aktivitas
  alter column kode_kunjungan type varchar(10);

do $$ begin
  alter table public.kunjungan add constraint kunjungan_kode_pelanggan_fkey
    foreign key (kode_pelanggan) references public.pelanggan (kode) on update cascade on delete restrict;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.kunjungan_aktivitas add constraint kunjungan_aktivitas_kode_kunjungan_fkey
    foreign key (kode_kunjungan) references public.kunjungan (kode) on delete cascade on update cascade;
exception when duplicate_object then null; end $$;
create index if not exists kunjungan_pelanggan_idx on public.kunjungan (kode_pelanggan);

-- -------------------------------------------------- 7. pesanan_penjualan
alter table public.pesanan_penjualan add column if not exists kode_pelanggan varchar(10);

do $$
declare
  r   record;
  v_n integer;
begin
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'pesanan_penjualan' and column_name = 'outlet') then
    for r in
      select trim(outlet) as nama, max(daerah) as daerah from public.pesanan_penjualan s
      where not exists (select 1 from public.pelanggan p where lower(p.nama) = lower(trim(s.outlet)))
      group by trim(outlet)
    loop
      select coalesce(max(substring(kode from 4)::int), 0) + 1 into v_n
      from public.pelanggan where kode ~ '^PLG[0-9]+$';
      insert into public.pelanggan (kode, nama, daerah)
      values ('PLG' || lpad(v_n::text, 3, '0'), left(r.nama, 100), left(coalesce(r.daerah, ''), 50));
    end loop;
    update public.pesanan_penjualan s set kode_pelanggan = (
      select p.kode from public.pelanggan p where lower(p.nama) = lower(trim(s.outlet)) order by p.kode limit 1)
    where s.kode_pelanggan is null;
    alter table public.pesanan_penjualan drop column outlet;
    alter table public.pesanan_penjualan drop column daerah;
    alter table public.pesanan_penjualan drop column sales_nama;
  end if;

  -- diproses_oleh dulu berisi NAMA pengguna; sekarang id pengguna (uuid).
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'pesanan_penjualan'
               and column_name = 'diproses_oleh' and data_type = 'text') then
    alter table public.pesanan_penjualan add column diproses_oleh_id uuid;
    update public.pesanan_penjualan s set diproses_oleh_id = (
      select p.id from public.pengguna p where lower(p.nama) = lower(trim(s.diproses_oleh)) limit 1)
    where s.diproses_oleh is not null;
    alter table public.pesanan_penjualan drop column diproses_oleh;
    alter table public.pesanan_penjualan rename column diproses_oleh_id to diproses_oleh;
  end if;
end $$;

alter table public.pesanan_penjualan
  alter column kode           type varchar(10),
  alter column kode_pelanggan type varchar(10),
  alter column kode_pelanggan set not null,
  alter column status         type varchar(10),
  alter column kode_kunjungan type varchar(10);

do $$ begin
  alter table public.pesanan_penjualan add constraint pesanan_sales_kode_pelanggan_fkey
    foreign key (kode_pelanggan) references public.pelanggan (kode) on update cascade on delete restrict;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.pesanan_penjualan add constraint pesanan_sales_kode_kunjungan_fkey
    foreign key (kode_kunjungan) references public.kunjungan (kode) on update cascade on delete set null;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.pesanan_penjualan add constraint pesanan_sales_diproses_oleh_fkey
    foreign key (diproses_oleh) references public.pengguna (id) on delete set null;
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.pesanan_penjualan add constraint pesanan_sales_diskon_check check (diskon >= 0);
exception when duplicate_object then null; end $$;

-- --------------------------------------------- 8. pesanan_penjualan_item
do $$ begin
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'pesanan_penjualan_item' and column_name = 'nama_barang') then
    insert into public.barang (kode, nama, satuan)
    select distinct on (i.kode_barang) i.kode_barang, left(i.nama_barang, 150),
           coalesce(nullif(i.satuan_dasar, ''), i.satuan)
    from public.pesanan_penjualan_item i
    where not exists (select 1 from public.barang b where b.kode = i.kode_barang)
    order by i.kode_barang, i.id desc;
    alter table public.pesanan_penjualan_item drop column nama_barang;
    alter table public.pesanan_penjualan_item drop column satuan_dasar;
  end if;
end $$;

alter table public.pesanan_penjualan_item
  alter column kode_pesanan type varchar(10),
  alter column urutan       type smallint,
  alter column kode_barang  type varchar(20),
  alter column satuan       type varchar(20),
  alter column isi          type smallint;

do $$ begin
  alter table public.pesanan_penjualan_item add constraint pesanan_sales_item_kode_pesanan_fkey
    foreign key (kode_pesanan) references public.pesanan_penjualan (kode) on delete cascade on update cascade;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.pesanan_penjualan_item add constraint pesanan_sales_item_kode_barang_fkey
    foreign key (kode_barang) references public.barang (kode) on update cascade on delete restrict;
exception when duplicate_object then null; end $$;

do $$ begin
  alter table public.pesanan_penjualan_item add constraint pesanan_sales_item_isi_check check (isi > 0);
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.pesanan_penjualan_item add constraint pesanan_sales_item_diskon_check
    check (diskon between 0 and 100);
exception when duplicate_object then null; end $$;

-- ------------------------------ 9. Tabel baru: penjualan, pembelian, retur
-- (sama dengan transaksi.sql & retur.sql; dibuat di sini supaya data lama bisa dipindah)
create table if not exists public.penjualan (
  kode           varchar(10) primary key,
  tanggal        date not null,
  kode_pelanggan varchar(10) not null references public.pelanggan (kode) on update cascade on delete restrict,
  status         varchar(10) not null default 'Lunas' check (status in ('Lunas', 'Piutang')),
  catatan        text not null default '',
  daerah         varchar(50) not null default '',
  diskon         numeric(14, 2) not null default 0 check (diskon >= 0),
  dibuat_oleh    uuid default auth.uid() references auth.users (id) on delete set null,
  dibuat_pada    timestamptz not null default now(),
  diubah_pada    timestamptz not null default now()
);
create table if not exists public.penjualan_item (
  id             bigint generated always as identity primary key,
  kode_penjualan varchar(10) not null references public.penjualan (kode) on delete cascade on update cascade,
  urutan         smallint not null default 0,
  kode_barang    varchar(20) not null references public.barang (kode) on update cascade on delete restrict,
  satuan         varchar(20) not null,
  isi            smallint not null default 1 check (isi > 0),
  qty            integer not null check (qty > 0),
  harga          numeric(14, 2) not null,
  diskon         numeric(5, 2) not null default 0 check (diskon between 0 and 100),
  harga_pokok    numeric(14, 2) not null default 0,
  garansi_sampai date
);
create table if not exists public.pembelian (
  kode           varchar(10) primary key,
  tanggal        date not null,
  kode_supplier  varchar(10) not null references public.supplier (kode) on update cascade on delete restrict,
  status         varchar(10) not null default 'Lunas' check (status in ('Lunas', 'Hutang')),
  catatan        text not null default '',
  daerah         varchar(50) not null default '',
  diskon         numeric(14, 2) not null default 0 check (diskon >= 0),
  dibuat_oleh    uuid default auth.uid() references auth.users (id) on delete set null,
  dibuat_pada    timestamptz not null default now(),
  diubah_pada    timestamptz not null default now()
);
create table if not exists public.pembelian_item (
  id             bigint generated always as identity primary key,
  kode_pembelian varchar(10) not null references public.pembelian (kode) on delete cascade on update cascade,
  urutan         smallint not null default 0,
  kode_barang    varchar(20) not null references public.barang (kode) on update cascade on delete restrict,
  satuan         varchar(20) not null,
  isi            smallint not null default 1 check (isi > 0),
  qty            integer not null check (qty > 0),
  harga          numeric(14, 2) not null,
  diskon         numeric(5, 2) not null default 0 check (diskon between 0 and 100)
);
create table if not exists public.retur_penjualan (
  kode           varchar(10) primary key,
  kode_penjualan varchar(10) not null references public.penjualan (kode) on delete restrict on update cascade,
  tanggal        date not null,
  ke_stok        boolean not null default true,
  catatan        text not null default '',
  dibuat_oleh    uuid default auth.uid() references auth.users (id) on delete set null,
  dibuat_pada    timestamptz not null default now()
);
create table if not exists public.retur_penjualan_item (
  id                bigint generated always as identity primary key,
  kode_retur        varchar(10) not null references public.retur_penjualan (kode) on delete cascade on update cascade,
  id_penjualan_item bigint not null references public.penjualan_item (id) on delete restrict,
  qty               integer not null check (qty > 0),
  harga             numeric(14, 2) not null
);
create table if not exists public.retur_pembelian (
  kode           varchar(10) primary key,
  kode_pembelian varchar(10) not null references public.pembelian (kode) on delete restrict on update cascade,
  tanggal        date not null,
  catatan        text not null default '',
  dibuat_oleh    uuid default auth.uid() references auth.users (id) on delete set null,
  dibuat_pada    timestamptz not null default now()
);
create table if not exists public.retur_pembelian_item (
  id                bigint generated always as identity primary key,
  kode_retur        varchar(10) not null references public.retur_pembelian (kode) on delete cascade on update cascade,
  id_pembelian_item bigint not null references public.pembelian_item (id) on delete restrict,
  qty               integer not null check (qty > 0),
  harga             numeric(14, 2) not null
);

-- ------------------------------------------- 10. Pindahkan data lama ke tabel baru
do $$
begin
  if to_regclass('public.transaksi') is null then
    return;
  end if;

  insert into public.penjualan (kode, tanggal, kode_pelanggan, status, catatan, daerah, diskon,
                                dibuat_oleh, dibuat_pada, diubah_pada)
  select kode, tanggal, kode_pelanggan, case when status = 'Lunas' then 'Lunas' else 'Piutang' end,
         coalesce(catatan, ''), left(coalesce(daerah, ''), 50), coalesce(diskon, 0),
         dibuat_oleh, dibuat_pada, diubah_pada
  from public.transaksi where jenis = 'penjualan'
  on conflict (kode) do nothing;

  insert into public.pembelian (kode, tanggal, kode_supplier, status, catatan, daerah, diskon,
                                dibuat_oleh, dibuat_pada, diubah_pada)
  select kode, tanggal, kode_supplier, case when status = 'Lunas' then 'Lunas' else 'Hutang' end,
         coalesce(catatan, ''), left(coalesce(daerah, ''), 50), coalesce(diskon, 0),
         dibuat_oleh, dibuat_pada, diubah_pada
  from public.transaksi where jenis = 'pembelian'
  on conflict (kode) do nothing;

  -- id baris dipertahankan supaya retur tetap merujuk ke baris yang sama.
  -- Garansi penjualan lama: tanggal faktur + masa garansi barang (sesuai BAB 1: 12 bulan).
  insert into public.penjualan_item
    (id, kode_penjualan, urutan, kode_barang, satuan, isi, qty, harga, diskon, harga_pokok, garansi_sampai)
  overriding system value
  select i.id, i.kode_transaksi, i.urutan, i.kode_barang, i.satuan, i.isi, i.qty, i.harga, i.diskon, i.harga_pokok,
         case when b.garansi_bulan > 0 then (t.tanggal + make_interval(months => b.garansi_bulan))::date end
  from public.transaksi_item i
  join public.transaksi t on t.kode = i.kode_transaksi
  join public.barang b on b.kode = i.kode_barang
  where t.jenis = 'penjualan'
  on conflict (id) do nothing;

  insert into public.pembelian_item
    (id, kode_pembelian, urutan, kode_barang, satuan, isi, qty, harga, diskon)
  overriding system value
  select i.id, i.kode_transaksi, i.urutan, i.kode_barang, i.satuan, i.isi, i.qty, i.harga, i.diskon
  from public.transaksi_item i
  join public.transaksi t on t.kode = i.kode_transaksi
  where t.jenis = 'pembelian'
  on conflict (id) do nothing;

  if to_regclass('public.retur') is not null then
    insert into public.retur_penjualan (kode, kode_penjualan, tanggal, ke_stok, catatan, dibuat_oleh, dibuat_pada)
    select r.kode, r.kode_transaksi, r.tanggal, r.ke_stok, coalesce(r.catatan, ''), r.dibuat_oleh, r.dibuat_pada
    from public.retur r join public.transaksi t on t.kode = r.kode_transaksi
    where t.jenis = 'penjualan'
    on conflict (kode) do nothing;
    insert into public.retur_pembelian (kode, kode_pembelian, tanggal, catatan, dibuat_oleh, dibuat_pada)
    select r.kode, r.kode_transaksi, r.tanggal, coalesce(r.catatan, ''), r.dibuat_oleh, r.dibuat_pada
    from public.retur r join public.transaksi t on t.kode = r.kode_transaksi
    where t.jenis = 'pembelian'
    on conflict (kode) do nothing;

    insert into public.retur_penjualan_item (kode_retur, id_penjualan_item, qty, harga)
    select ri.kode_retur, ri.id_transaksi_item, ri.qty, ri.harga
    from public.retur_item ri join public.retur_penjualan r on r.kode = ri.kode_retur;
    insert into public.retur_pembelian_item (kode_retur, id_pembelian_item, qty, harga)
    select ri.kode_retur, ri.id_transaksi_item, ri.qty, ri.harga
    from public.retur_item ri join public.retur_pembelian r on r.kode = ri.kode_retur;

    drop table public.retur_item;
    drop table public.retur;
  end if;

  drop table public.transaksi_item;
  drop table public.transaksi;

  -- Nomor id berikutnya dilanjutkan dari id terbesar yang dipindahkan.
  perform setval(pg_get_serial_sequence('public.penjualan_item', 'id'),
                 greatest((select max(id) from public.penjualan_item), 1));
  perform setval(pg_get_serial_sequence('public.pembelian_item', 'id'),
                 greatest((select max(id) from public.pembelian_item), 1));
end $$;

-- ------------------------------------------------------------ 11. salesman
create table if not exists public.salesman (
  kode        varchar(10) primary key,
  id_pengguna uuid unique references public.pengguna (id) on delete set null,
  nama        varchar(100) not null,
  telepon     varchar(20) not null default '',
  alamat      text not null default '',
  daerah      varchar(50) not null default '',
  aktif       boolean not null default true,
  dibuat_pada timestamptz not null default now(),
  diubah_pada timestamptz not null default now()
);

do $$
declare
  p   record;
  v_n integer;
begin
  -- Setiap akun Sales menjadi salesman.
  for p in
    select g.id, g.nama, g.email, g.aktif from public.pengguna g
    where g.role = 'Sales' and not exists (select 1 from public.salesman s where s.id_pengguna = g.id)
    order by g.dibuat_pada
  loop
    select coalesce(max(substring(kode from 4)::int), 0) + 1 into v_n
    from public.salesman where kode ~ '^SLS[0-9]+$';
    insert into public.salesman (kode, id_pengguna, nama, aktif)
    values ('SLS' || lpad(v_n::text, 3, '0'), p.id, left(coalesce(nullif(p.nama, ''), p.email), 100), p.aktif);
  end loop;

  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'kunjungan' and column_name = 'sales_id') then
    -- Akun lain yang pernah mencatat kunjungan / pesanan (mis. Owner saat uji coba): salesman nonaktif.
    for p in
      select g.id, g.nama, g.email from public.pengguna g
      where not exists (select 1 from public.salesman s where s.id_pengguna = g.id)
        and (g.id in (select sales_id from public.kunjungan)
             or g.id in (select sales_id from public.pesanan_penjualan))
      order by g.dibuat_pada
    loop
      select coalesce(max(substring(kode from 4)::int), 0) + 1 into v_n
      from public.salesman where kode ~ '^SLS[0-9]+$';
      insert into public.salesman (kode, id_pengguna, nama, aktif)
      values ('SLS' || lpad(v_n::text, 3, '0'), p.id, left(coalesce(nullif(p.nama, ''), p.email), 100), false);
    end loop;

    alter table public.kunjungan add column if not exists kode_salesman varchar(10);
    alter table public.pesanan_penjualan add column if not exists kode_salesman varchar(10);
    update public.kunjungan k set kode_salesman = s.kode
    from public.salesman s where s.id_pengguna = k.sales_id and k.kode_salesman is null;
    update public.pesanan_penjualan ps set kode_salesman = s.kode
    from public.salesman s where s.id_pengguna = ps.sales_id and ps.kode_salesman is null;

    -- Data dari akun yang sudah dihapus dicatat atas salesman pengganti.
    if exists (select 1 from public.kunjungan where kode_salesman is null)
       or exists (select 1 from public.pesanan_penjualan where kode_salesman is null) then
      insert into public.salesman (kode, nama, aktif) values ('SLS000', 'Salesman (akun dihapus)', false)
      on conflict (kode) do nothing;
      update public.kunjungan set kode_salesman = 'SLS000' where kode_salesman is null;
      update public.pesanan_penjualan set kode_salesman = 'SLS000' where kode_salesman is null;
    end if;

    alter table public.kunjungan drop column sales_id;
    alter table public.pesanan_penjualan drop column sales_id;
  end if;
end $$;

alter table public.kunjungan alter column kode_salesman set not null;
alter table public.pesanan_penjualan alter column kode_salesman set not null;
do $$ begin
  alter table public.kunjungan add constraint kunjungan_kode_salesman_fkey
    foreign key (kode_salesman) references public.salesman (kode) on update cascade on delete restrict;
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.pesanan_penjualan add constraint pesanan_penjualan_kode_salesman_fkey
    foreign key (kode_salesman) references public.salesman (kode) on update cascade on delete restrict;
exception when duplicate_object then null; end $$;
create index if not exists kunjungan_salesman_idx on public.kunjungan (kode_salesman);
create index if not exists pesanan_penjualan_salesman_idx on public.pesanan_penjualan (kode_salesman);

-- ---------------------- 12. Nomor pesanan di penjualan (pengiriman dari pesanan)
alter table public.penjualan add column if not exists kode_pesanan varchar(10);
do $$ begin
  if exists (select 1 from information_schema.columns
             where table_schema = 'public' and table_name = 'pesanan_penjualan' and column_name = 'kode_penjualan') then
    update public.penjualan pj set kode_pesanan = ps.kode
    from public.pesanan_penjualan ps where ps.kode_penjualan = pj.kode and pj.kode_pesanan is null;
    alter table public.pesanan_penjualan drop column kode_penjualan;
  end if;
end $$;
do $$ begin
  alter table public.penjualan add constraint penjualan_kode_pesanan_key unique (kode_pesanan);
exception when duplicate_object or duplicate_table then null; end $$;
do $$ begin
  alter table public.penjualan add constraint penjualan_kode_pesanan_fkey
    foreign key (kode_pesanan) references public.pesanan_penjualan (kode) on update cascade on delete restrict;
exception when duplicate_object then null; end $$;

-- ------------------------------------------------------- 13. Jatuh tempo
alter table public.penjualan add column if not exists jatuh_tempo date;
alter table public.pembelian add column if not exists jatuh_tempo date;
-- Piutang / hutang lama: jatuh tempo 30 hari setelah tanggal faktur.
update public.penjualan set jatuh_tempo = tanggal + 30 where status <> 'Lunas' and jatuh_tempo is null;
update public.pembelian set jatuh_tempo = tanggal + 30 where status <> 'Lunas' and jatuh_tempo is null;
do $$ begin
  alter table public.penjualan add constraint penjualan_jatuh_tempo_cek check (status = 'Lunas' or jatuh_tempo is not null);
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.penjualan add constraint penjualan_jatuh_tempo_tanggal_cek
    check (jatuh_tempo is null or jatuh_tempo >= tanggal);
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.pembelian add constraint pembelian_jatuh_tempo_cek check (status = 'Lunas' or jatuh_tempo is not null);
exception when duplicate_object then null; end $$;
do $$ begin
  alter table public.pembelian add constraint pembelian_jatuh_tempo_tanggal_cek
    check (jatuh_tempo is null or jatuh_tempo >= tanggal);
exception when duplicate_object then null; end $$;

-- ------------------------------------------------- 14. Pesanan pembelian
create table if not exists public.pesanan_pembelian (
  kode           varchar(10) primary key,
  tanggal        date not null,
  kode_supplier  varchar(10) not null references public.supplier (kode) on update cascade on delete restrict,
  status         varchar(10) not null default 'Dipesan' check (status in ('Dipesan', 'Diterima', 'Dibatalkan')),
  catatan        text not null default '',
  dibuat_oleh    uuid default auth.uid() references auth.users (id) on delete set null,
  dibuat_pada    timestamptz not null default now(),
  diubah_pada    timestamptz not null default now()
);
create table if not exists public.pesanan_pembelian_item (
  id                     bigint generated always as identity primary key,
  kode_pesanan_pembelian varchar(10) not null references public.pesanan_pembelian (kode)
                           on delete cascade on update cascade,
  urutan                 smallint not null default 0,
  kode_barang            varchar(20) not null references public.barang (kode) on update cascade on delete restrict,
  satuan                 varchar(20) not null,
  isi                    smallint not null default 1 check (isi > 0),
  qty                    integer not null check (qty > 0),
  harga                  numeric(14, 2) not null default 0
);
alter table public.pembelian add column if not exists kode_pesanan_pembelian varchar(10);
do $$ begin
  alter table public.pembelian add constraint pembelian_kode_pesanan_pembelian_fkey
    foreign key (kode_pesanan_pembelian) references public.pesanan_pembelian (kode)
    on update cascade on delete restrict;
exception when duplicate_object then null; end $$;

-- Fungsi lama yang memakai kolom yang sudah dihapus; dibuat ulang oleh jalankan_semua.sql.
drop function if exists public.simpan_transaksi(text, date, text, text, text, jsonb, text, numeric);
drop function if exists public.simpan_pesanan_sales(text, text, text, text, jsonb, numeric);
drop function if exists public.simpan_pesanan_sales(text, text, text, text, jsonb, numeric, text);
drop function if exists public.simpan_transaksi(text, date, text, text, text, jsonb, text, numeric, text);

commit;

-- Langkah berikutnya: jalankan ulang SELURUH isi jalankan_semua.sql.
