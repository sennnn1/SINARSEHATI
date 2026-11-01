create table if not exists public.transaksi (
  kode        text primary key,                       -- PJ00001 / PB00001
  jenis       text not null check (jenis in ('penjualan', 'pembelian')),
  tanggal     date not null,
  pihak       text not null,                          -- nama pelanggan / supplier
  status      text not null default 'Lunas' check (status in ('Lunas', 'Piutang', 'Hutang')),
  catatan     text not null default '',
  daerah      text not null default '',               -- mis. Banda Aceh, Medan
  dibuat_oleh uuid default auth.uid() references auth.users (id) on delete set null,
  dibuat_pada timestamptz not null default now(),
  diubah_pada timestamptz not null default now()
);

-- Untuk tabel yang dibuat sebelum kolom daerah / diskon ada.
alter table public.transaksi add column if not exists daerah text not null default '';
-- Potongan seluruh faktur dalam rupiah (di luar diskon per barang).
alter table public.transaksi add column if not exists diskon numeric(14, 2) not null default 0;

create index if not exists transaksi_jenis_tanggal_idx on public.transaksi (jenis, tanggal);

create table if not exists public.transaksi_item (
  id             bigint generated always as identity primary key,
  kode_transaksi text not null references public.transaksi (kode) on delete cascade on update cascade,
  urutan         integer not null default 0,
  kode_barang    text not null,
  nama_barang    text not null,
  satuan         text not null,
  qty            integer not null check (qty > 0),
  harga          numeric(14, 2) not null,
  harga_pokok    numeric(14, 2) not null default 0   -- harga beli saat dijual (untuk laba kotor)
);

-- Diskon per barang dalam persen (0-100).
alter table public.transaksi_item add column if not exists diskon numeric(5, 2) not null default 0;
-- Satuan transaksi bisa Kotak/Dus: qty & harga dalam satuan itu, isi = jumlah
-- satuan dasar per satuan (mis. 1 Dus = 50 Pcs), satuan_dasar = satuan stok.
alter table public.transaksi_item add column if not exists isi integer not null default 1;
alter table public.transaksi_item add column if not exists satuan_dasar text not null default '';

create index if not exists transaksi_item_kode_idx on public.transaksi_item (kode_transaksi);

-- Kartu stok: setiap perubahan stok dari transaksi atau penyesuaian manual.
create table if not exists public.mutasi_stok (
  id          bigint generated always as identity primary key,
  tanggal     timestamptz not null default now(),
  kode_barang text not null,
  nama_barang text not null,
  perubahan   integer not null,
  stok_akhir  integer not null,
  keterangan  text not null default '',
  dibuat_oleh uuid default auth.uid() references auth.users (id) on delete set null
);

create index if not exists mutasi_stok_barang_idx on public.mutasi_stok (kode_barang);

create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

drop trigger if exists transaksi_diubah_pada on public.transaksi;
create trigger transaksi_diubah_pada before update on public.transaksi
  for each row execute function public.set_diubah_pada();

-- -------------------------------------------------------------- Keamanan
alter table public.transaksi enable row level security;
alter table public.transaksi_item enable row level security;
alter table public.mutasi_stok enable row level security;

-- Policy lama yang membolehkan semua akun mengubah apa saja (diganti di akhir file).
drop policy if exists "transaksi_akses" on public.transaksi;
drop policy if exists "transaksi_item_akses" on public.transaksi_item;
drop policy if exists "mutasi_stok_akses" on public.mutasi_stok;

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

-- Isi 1 kotak / 1 dus dalam satuan dasar barang (diisi dari price list lewat
-- satuan_barang.sql, bisa diubah di menu Data Barang).
alter table public.barang add column if not exists isi_kotak integer not null default 0;
alter table public.barang add column if not exists isi_dus integer not null default 0;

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
-- p_items: [{"kode_barang": "...", "nama_barang": "...", "satuan": "Dus", "qty": 1, "harga": 1000,
--            "diskon": 5}, ...]   (diskon = persen per barang; qty & harga per satuan)
-- Isi satuan dihitung ulang di sini dari data barang (tidak percaya kiriman aplikasi).
-- p_diskon: potongan seluruh faktur dalam rupiah.
-- Mengembalikan nomor faktur yang dibuat.
-- security definer: Sales boleh menjual (stok berkurang) walaupun tidak boleh
-- mengubah tabel barang secara langsung (lihat pengguna.sql).
-- Versi lama dihapus supaya tidak ada dua fungsi bernama sama.
drop function if exists public.simpan_transaksi(text, date, text, text, text, jsonb);
drop function if exists public.simpan_transaksi(text, date, text, text, text, jsonb, text);
create or replace function public.simpan_transaksi(
  p_jenis   text,
  p_tanggal date,
  p_pihak   text,
  p_status  text,
  p_catatan text,
  p_items   jsonb,
  p_daerah  text default '',
  p_diskon  numeric default 0
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_prefix text := case p_jenis when 'penjualan' then 'PJ' when 'pembelian' then 'PB' end;
  v_kode   text;
  v_n      integer;
  v_it     jsonb;
  v_qty    integer;
  v_isi    integer;
  v_dasar  integer;
  v_satuan text;
  v_butuh  integer;
  v_harga  numeric;
  v_diskon numeric;
  v_bersih numeric;
  v_pokok  numeric;
  v_peran  text := public.peran_saya();
  v_stok   integer;
  r        record;
  b        public.barang;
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
  if v_peran = 'Sales' and p_jenis <> 'penjualan' then
    raise exception 'Sales tidak boleh mencatat pembelian.';
  end if;
  if coalesce(p_diskon, 0) < 0 then
    raise exception 'Diskon tidak boleh negatif.';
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
    if p_jenis = 'penjualan' and b.stok < v_butuh then
      raise exception 'Stok % tidak cukup (tersedia % %)', b.nama, b.stok, b.satuan;
    end if;
  end loop;

  -- Nomor faktur berikutnya; dikunci agar dua kasir tidak dapat nomor sama.
  perform pg_advisory_xact_lock(hashtext('nomor_' || p_jenis));
  select coalesce(max(substring(kode from 3)::int), 0) + 1 into v_n
  from public.transaksi
  where jenis = p_jenis and kode ~ ('^' || v_prefix || '[0-9]+$');
  v_kode := v_prefix || lpad(v_n::text, 5, '0');

  insert into public.transaksi (kode, jenis, tanggal, pihak, status, catatan, daerah, diskon)
  values (v_kode, p_jenis, p_tanggal, p_pihak, p_status, coalesce(p_catatan, ''), coalesce(p_daerah, ''),
          coalesce(p_diskon, 0));

  for i in 0 .. jsonb_array_length(p_items) - 1 loop
    v_it    := p_items -> i;
    v_qty   := (v_it->>'qty')::int;
    v_harga := (v_it->>'harga')::numeric;
    v_diskon := coalesce((v_it->>'diskon')::numeric, 0);
    if v_diskon < 0 or v_diskon > 100 then
      raise exception 'Diskon barang harus 0 sampai 100 persen.';
    end if;
    select * into b from public.barang where kode = v_it->>'kode_barang';
    v_isi    := public.isi_satuan(v_it->>'satuan', b.satuan, b.isi_kotak, b.isi_dus);
    v_satuan := case when v_isi = 1 then b.satuan else v_it->>'satuan' end;
    v_dasar  := v_qty * v_isi;
    -- Sales tidak boleh mengubah harga: selalu pakai harga jual dari data barang
    -- (per Kotak/Dus = harga jual × isi).
    if v_peran = 'Sales' then
      v_harga := b.harga_jual * v_isi;
    end if;
    v_bersih := v_harga * (1 - v_diskon / 100);
    v_pokok := case when p_jenis = 'penjualan' then b.harga_beli * v_isi else v_bersih end;

    insert into public.transaksi_item
      (kode_transaksi, urutan, kode_barang, nama_barang, satuan, qty, harga, diskon, harga_pokok,
       isi, satuan_dasar)
    values
      (v_kode, i, b.kode, coalesce(v_it->>'nama_barang', b.nama), v_satuan,
       v_qty, v_harga, v_diskon, v_pokok, v_isi, b.satuan);

    if p_jenis = 'penjualan' then
      update public.barang set stok = greatest(0, stok - v_dasar)
      where kode = b.kode returning stok into v_stok;
    else
      -- Pembelian menambah stok dan memperbarui harga beli terakhir per satuan
      -- dasar (harga setelah diskon ÷ isi, mis. harga per Dus ÷ 50).
      update public.barang set stok = stok + v_dasar, harga_beli = v_bersih / v_isi
      where kode = b.kode returning stok into v_stok;
    end if;

    insert into public.mutasi_stok (tanggal, kode_barang, nama_barang, perubahan, stok_akhir, keterangan)
    values (p_tanggal, b.kode, b.nama,
            case when p_jenis = 'penjualan' then -v_dasar else v_dasar end, v_stok,
            case when p_jenis = 'penjualan' then 'Penjualan ' else 'Pembelian ' end || v_kode
            || case when v_isi > 1 then ' (' || v_qty || ' ' || v_satuan || ')' else '' end);
  end loop;

  return v_kode;
end $$;

-- -------------------------------------------------------- hapus_transaksi
-- Menghapus transaksi dan mengembalikan stok seperti semula.
create or replace function public.hapus_transaksi(p_kode text)
returns void
language plpgsql
security definer
set search_path = public
as $$
declare
  t      public.transaksi;
  it     public.transaksi_item;
  v_ubah integer;
  v_stok integer;
begin
  if public.peran_saya() is null then
    raise exception 'Akun Anda belum aktif.';
  end if;
  select * into t from public.transaksi where kode = p_kode for update;
  if not found then
    raise exception 'Transaksi % tidak ditemukan', p_kode;
  end if;

  for it in select * from public.transaksi_item where kode_transaksi = p_kode order by urutan loop
    v_ubah := case when t.jenis = 'penjualan' then it.qty * it.isi else -it.qty * it.isi end;
    update public.barang set stok = greatest(0, stok + v_ubah)
    where kode = it.kode_barang returning stok into v_stok;
    if found then
      insert into public.mutasi_stok (kode_barang, nama_barang, perubahan, stok_akhir, keterangan)
      values (it.kode_barang, it.nama_barang, v_ubah, v_stok, 'Batal ' || p_kode);
    end if;
  end loop;

  delete from public.transaksi where kode = p_kode;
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
  insert into public.mutasi_stok (kode_barang, nama_barang, perubahan, stok_akhir, keterangan)
  values (b.kode, b.nama, v_baru - b.stok, v_baru, coalesce(p_keterangan, ''));
end $$;

-- ------------------------------------------------------- Hak akses tabel
-- Transaksi, item, dan kartu stok hanya dibuat / dihapus lewat fungsi di atas
-- (simpan_transaksi, hapus_transaksi, sesuaikan_stok) supaya stok, nomor
-- faktur, dan harga selalu konsisten. Lewat API langsung, akun aktif hanya
-- boleh membaca dan mengubah status pembayaran (Lunas / Piutang / Hutang).
drop policy if exists "transaksi_baca" on public.transaksi;
create policy "transaksi_baca" on public.transaksi
  for select to authenticated using (public.peran_saya() is not null);

drop policy if exists "transaksi_ubah_status" on public.transaksi;
create policy "transaksi_ubah_status" on public.transaksi
  for update to authenticated
  using (public.peran_saya() is not null)
  with check (public.peran_saya() is not null);

drop policy if exists "transaksi_item_baca" on public.transaksi_item;
create policy "transaksi_item_baca" on public.transaksi_item
  for select to authenticated using (public.peran_saya() is not null);

drop policy if exists "mutasi_stok_baca" on public.mutasi_stok;
create policy "mutasi_stok_baca" on public.mutasi_stok
  for select to authenticated using (public.peran_saya() is not null);

revoke insert, update, delete on public.transaksi, public.transaksi_item, public.mutasi_stok from authenticated;
grant select on public.transaksi, public.transaksi_item, public.mutasi_stok to authenticated;
grant update (status) on public.transaksi to authenticated;
