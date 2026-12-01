-- MENU RETUR (RETUR PENJUALAN & PEMBELIAN)
-- Dibuat otomatis oleh tool/pecah_sql_per_halaman.py dari file SQL di supabase/;
-- ubah file aslinya lalu jalankan ulang tool tersebut. Aman dijalankan ulang.
-- Database baru: jalankan file per_halaman berurutan mulai 00. Isi semua file
-- ini sama dengan jalankan_semua.sql + schema.sql.


-- ---------------------------------------------- dari retur.sql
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

notify pgrst, 'reload schema';
