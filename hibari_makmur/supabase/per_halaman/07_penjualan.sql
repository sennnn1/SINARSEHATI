-- MENU PENJUALAN (FAKTUR; FUNGSI SIMPAN/HAPUS TRANSAKSI DIPAKAI PEMBELIAN JUGA)
-- Dibuat otomatis oleh tool/pecah_sql_per_halaman.py dari file SQL di supabase/;
-- ubah file aslinya lalu jalankan ulang tool tersebut. Aman dijalankan ulang.
-- Database baru: jalankan file per_halaman berurutan mulai 00. Isi semua file
-- ini sama dengan jalankan_semua.sql + schema.sql.


-- ---------------------------------------------- dari transaksi.sql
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

drop trigger if exists penjualan_diubah_pada on public.penjualan;

create trigger penjualan_diubah_pada before update on public.penjualan
  for each row execute function public.set_diubah_pada();

-- -------------------------------------------------------------- Keamanan
alter table public.penjualan enable row level security;

alter table public.penjualan_item enable row level security;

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

grant update (status, dicetak_pada) on public.penjualan, public.pembelian to authenticated;

notify pgrst, 'reload schema';
