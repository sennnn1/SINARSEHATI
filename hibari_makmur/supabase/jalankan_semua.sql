-- SEMUA SQL SUPABASE SINAR SEHATI, URUTAN SUDAH BENAR.
-- Dibuat otomatis oleh tool/gabung_sql.py; jangan diubah langsung, ubah file aslinya.
-- Cara pakai: salin SELURUH isi file ini -> SQL Editor Supabase -> Run.
-- Aman dijalankan ulang. Hasil yang tampil di akhir adalah daftar pengguna.
-- Belum termasuk: schema.sql + seed_barang.sql (sekali di awal) dan sales_contoh.sql (opsional).


-- ============================================================================
-- 1. pelanggan.sql: Tabel pelanggan & hak akses
-- ============================================================================

create table if not exists public.pelanggan (
  kode        text primary key,           -- mis. PLG001 (dibuat otomatis oleh aplikasi)
  nama        text not null,
  telepon     text not null default '',
  alamat      text not null default '',
  daerah      text not null default '',     -- kota / kabupaten, mis. Banda Aceh
  dibuat_pada timestamptz not null default now(),
  diubah_pada timestamptz not null default now()
);

-- Untuk tabel yang dibuat sebelum kolom daerah ada.
alter table public.pelanggan add column if not exists daerah text not null default '';
create index if not exists pelanggan_daerah_idx on public.pelanggan (daerah);

-- Titik lokasi outlet. Sales hanya bisa check-in dalam radius 100 m dari titik ini.
alter table public.pelanggan add column if not exists lat double precision;
alter table public.pelanggan add column if not exists lng double precision;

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

-- Titik lokasi outlet hanya boleh diisi / diubah Owner atau Admin (sales tidak
-- bisa memindahkan titik outlet ke tempatnya sendiri). Pengecualian: outlet baru
-- yang didaftarkan sales saat check-in memakai lokasi sales saat itu
-- (lewat fungsi check_in_kunjungan di sales.sql).
create or replace function public.jaga_lokasi_pelanggan()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  if (tg_op = 'INSERT' and (new.lat is not null or new.lng is not null))
     or (tg_op = 'UPDATE' and (new.lat is distinct from old.lat or new.lng is distinct from old.lng)) then
    if coalesce(current_setting('sinar.lokasi_dari_checkin', true), '') <> '1'
       and coalesce(public.peran_saya(), '') not in ('Owner', 'Admin') then
      raise exception 'Hanya Owner atau Admin yang boleh mengatur titik lokasi outlet.';
    end if;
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
-- 2. transaksi.sql: Transaksi, item, kartu stok, fungsi simpan/hapus transaksi, peran_saya()
-- ============================================================================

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

-- ============================================================================
-- 3. pengguna.sql: Pengguna (role & status akun), hak akses barang & hapus pelanggan
-- ============================================================================

-- ------------------------------------------------------------------ Tabel
create table if not exists public.pengguna (
  id          uuid primary key references auth.users (id) on delete cascade,
  email       text not null default '',
  nama        text not null default '',
  role        text not null default 'Sales' check (role in ('Owner', 'Admin', 'Sales')),
  aktif       boolean not null default false,
  dibuat_pada timestamptz not null default now(),
  diubah_pada timestamptz not null default now()
);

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
       coalesce(u.email, ''),
       coalesce(nullif(trim(u.raw_user_meta_data ->> 'nama'), ''), split_part(coalesce(u.email, ''), '@', 1)),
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
    coalesce(new.email, ''),
    coalesce(nullif(trim(new.raw_user_meta_data ->> 'nama'), ''), split_part(coalesce(new.email, ''), '@', 1)),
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

-- Tiap orang boleh membaca barisnya sendiri; Owner boleh membaca semuanya.
drop policy if exists "pengguna_baca" on public.pengguna;
create policy "pengguna_baca" on public.pengguna
  for select to authenticated
  using (id = auth.uid() or public.is_owner());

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
grant update (nama, role, aktif) on public.pengguna to authenticated;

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
-- 4. satuan_barang_ringkas.sql: Satuan Bh/Lusin/Pasang dan isi Kotak/Dus dari price list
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

alter table public.barang add column if not exists isi_kotak integer not null default 0;
alter table public.barang add column if not exists isi_dus integer not null default 0;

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
-- 5. supplier.sql: Tabel supplier
-- ============================================================================

-- Data supplier (dipakai di Pembelian). Jalankan SETELAH transaksi.sql dan
-- pengguna.sql (memakai fungsi peran_saya()). Aman dijalankan ulang.
--
-- Hak akses: semua akun aktif boleh membaca; hanya Owner & Admin yang boleh
-- menambah, mengubah, atau menghapus.

create table if not exists public.supplier (
  kode        text primary key,           -- mis. SUP001 (dibuat otomatis oleh aplikasi)
  nama        text not null,
  telepon     text not null default '',
  alamat      text not null default '',
  daerah      text not null default '',     -- kota / kabupaten, mis. Medan
  dibuat_pada timestamptz not null default now(),
  diubah_pada timestamptz not null default now()
);

create index if not exists supplier_nama_idx on public.supplier (nama);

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
  id          integer primary key default 1 check (id = 1),
  nama        text not null default 'Sinar Sehati',
  alamat      text not null default '',
  telepon     text not null default '',
  email       text not null default '',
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

-- Kunjungan & pesanan sales (aplikasi Android sales -> website owner/admin).
--
-- Jalankan SETELAH transaksi.sql dan pengguna.sql (memakai fungsi peran_saya()
-- dan tabel pengguna). Aman dijalankan ulang.
--
--   kunjungan            : check-in / check-out sales di outlet (waktu + GPS)
--   kunjungan_aktivitas  : catatan aktivitas sales selama kunjungan
--   pesanan_sales        : pesanan outlet yang diambil sales (status Baru/Diproses/Dibatalkan)
--   pesanan_sales_item   : barang dalam pesanan (qty & harga per satuan, isi dus/kotak)
--
-- Hak akses: Owner & Admin melihat semua dan memproses pesanan; Sales hanya melihat
-- data miliknya sendiri. Data baru dibuat lewat fungsi di bawah (check_in_kunjungan,
-- check_out_kunjungan, tambah_aktivitas_kunjungan, simpan_pesanan_sales), bukan insert
-- langsung, supaya waktu, nomor, dan harga ditentukan server dan tidak bisa dipalsukan.

create table if not exists public.kunjungan (
  kode        text primary key,                       -- KJ00001
  sales_id    uuid default auth.uid() references auth.users (id) on delete set null,
  sales_nama  text not null,
  outlet      text not null,                          -- nama pelanggan yang dikunjungi
  daerah      text not null default '',
  check_in    timestamptz not null default now(),
  check_out   timestamptz,
  lat_in      double precision,
  lng_in      double precision,
  lat_out     double precision,
  lng_out     double precision,
  catatan     text not null default '',
  dibuat_pada timestamptz not null default now()
);

create index if not exists kunjungan_check_in_idx on public.kunjungan (check_in desc);
create index if not exists kunjungan_sales_idx on public.kunjungan (sales_id);

create table if not exists public.kunjungan_aktivitas (
  id              bigint generated always as identity primary key,
  kode_kunjungan  text not null references public.kunjungan (kode) on delete cascade on update cascade,
  waktu           timestamptz not null default now(),
  keterangan      text not null
);

create index if not exists kunjungan_aktivitas_kode_idx on public.kunjungan_aktivitas (kode_kunjungan);

create table if not exists public.pesanan_sales (
  kode            text primary key,                   -- PS00001
  sales_id        uuid default auth.uid() references auth.users (id) on delete set null,
  sales_nama      text not null,
  outlet          text not null,
  daerah          text not null default '',
  tanggal         timestamptz not null default now(),
  status          text not null default 'Baru' check (status in ('Baru', 'Diproses', 'Dibatalkan')),
  catatan         text not null default '',
  diskon          numeric(14, 2) not null default 0,  -- potongan seluruh pesanan (rupiah)
  kode_kunjungan  text references public.kunjungan (kode) on delete set null on update cascade,
  kode_penjualan  text,                               -- diisi saat diproses menjadi penjualan
  diproses_oleh   text,
  dibuat_pada     timestamptz not null default now(),
  diubah_pada     timestamptz not null default now()
);

create index if not exists pesanan_sales_status_idx on public.pesanan_sales (status, tanggal desc);
create index if not exists pesanan_sales_sales_idx on public.pesanan_sales (sales_id);

create table if not exists public.pesanan_sales_item (
  id            bigint generated always as identity primary key,
  kode_pesanan  text not null references public.pesanan_sales (kode) on delete cascade on update cascade,
  urutan        integer not null default 0,
  kode_barang   text not null,
  nama_barang   text not null,
  satuan        text not null,
  qty           integer not null check (qty > 0),
  harga         numeric(14, 2) not null,              -- per satuan transaksi (mis. per Dus)
  diskon        numeric(5, 2) not null default 0,     -- persen per barang
  isi           integer not null default 1,           -- isi satu satuan dalam satuan dasar
  satuan_dasar  text not null default ''
);

create index if not exists pesanan_sales_item_kode_idx on public.pesanan_sales_item (kode_pesanan);

create or replace function public.set_diubah_pada()
returns trigger language plpgsql as $$
begin
  new.diubah_pada = now();
  return new;
end $$;

drop trigger if exists pesanan_sales_diubah_pada on public.pesanan_sales;
create trigger pesanan_sales_diubah_pada before update on public.pesanan_sales
  for each row execute function public.set_diubah_pada();

-- -------------------------------------------------------------- Keamanan
alter table public.kunjungan enable row level security;
alter table public.kunjungan_aktivitas enable row level security;
alter table public.pesanan_sales enable row level security;
alter table public.pesanan_sales_item enable row level security;

-- Kunjungan: Owner/Admin melihat semua, Sales hanya miliknya. Tidak ada policy
-- insert/update untuk kunjungan dan pesanan baru (lewat fungsi saja); hanya
-- Owner yang boleh menghapus.
drop policy if exists "kunjungan_baca" on public.kunjungan;
create policy "kunjungan_baca" on public.kunjungan
  for select to authenticated
  using (public.peran_saya() in ('Owner', 'Admin') or sales_id = auth.uid());

drop policy if exists "kunjungan_tambah" on public.kunjungan;
drop policy if exists "kunjungan_ubah" on public.kunjungan;

drop policy if exists "kunjungan_hapus" on public.kunjungan;
create policy "kunjungan_hapus" on public.kunjungan
  for delete to authenticated using (public.peran_saya() = 'Owner');

-- Aktivitas mengikuti hak akses kunjungannya (subquery ikut terkena RLS kunjungan).
drop policy if exists "aktivitas_baca" on public.kunjungan_aktivitas;
create policy "aktivitas_baca" on public.kunjungan_aktivitas
  for select to authenticated
  using (exists (select 1 from public.kunjungan k where k.kode = kode_kunjungan));

drop policy if exists "aktivitas_tambah" on public.kunjungan_aktivitas;

-- Pesanan: Owner/Admin mengubah status (memproses / membatalkan).
drop policy if exists "pesanan_baca" on public.pesanan_sales;
create policy "pesanan_baca" on public.pesanan_sales
  for select to authenticated
  using (public.peran_saya() in ('Owner', 'Admin') or sales_id = auth.uid());

drop policy if exists "pesanan_tambah" on public.pesanan_sales;

drop policy if exists "pesanan_ubah" on public.pesanan_sales;
create policy "pesanan_ubah" on public.pesanan_sales
  for update to authenticated
  using (public.peran_saya() in ('Owner', 'Admin'))
  with check (public.peran_saya() in ('Owner', 'Admin'));

drop policy if exists "pesanan_hapus" on public.pesanan_sales;
create policy "pesanan_hapus" on public.pesanan_sales
  for delete to authenticated using (public.peran_saya() = 'Owner');

drop policy if exists "pesanan_item_baca" on public.pesanan_sales_item;
create policy "pesanan_item_baca" on public.pesanan_sales_item
  for select to authenticated
  using (exists (select 1 from public.pesanan_sales p where p.kode = kode_pesanan));

drop policy if exists "pesanan_item_tambah" on public.pesanan_sales_item;

grant select, update, delete on public.kunjungan, public.kunjungan_aktivitas,
  public.pesanan_sales, public.pesanan_sales_item to authenticated;
revoke insert on public.kunjungan, public.kunjungan_aktivitas,
  public.pesanan_sales, public.pesanan_sales_item from authenticated;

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
-- Sales (atau Owner, untuk uji coba) check-in di outlet. Waktu dari server.
-- Syarat sah: lokasi GPS wajib, dan sales harus berada dalam radius 100 m dari
-- titik outlet yang didaftarkan Owner/Admin di Data Pelanggan.
-- p_kode_pelanggan kosong = outlet baru: didaftarkan ke Data Pelanggan dengan
-- titik lokasi = lokasi sales saat ini.
-- Satu orang hanya boleh punya satu kunjungan yang belum check-out.
-- Mengembalikan nomor kunjungan (KJ00001). Nomor 'KJT..' (data contoh) tidak
-- ikut dihitung.
drop function if exists public.check_in_kunjungan(text, text, double precision, double precision, text);
create or replace function public.check_in_kunjungan(
  p_outlet         text,
  p_daerah         text default '',
  p_lat            double precision default null,
  p_lng            double precision default null,
  p_catatan        text default '',
  p_kode_pelanggan text default null
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_nama   text;
  v_peran  text;
  v_aktif  text;
  v_n      integer;
  v_kode   text;
  v_jarak  double precision;
  v_outlet text;
  v_daerah text;
  p        public.pelanggan;
begin
  select nama, role into v_nama, v_peran from public.pengguna where id = auth.uid() and aktif;
  if v_peran is null then
    raise exception 'Akun Anda belum aktif.';
  end if;
  if v_peran = 'Admin' then
    raise exception 'Check-in kunjungan hanya untuk Sales.';
  end if;
  if p_lat is null or p_lng is null then
    raise exception 'Lokasi GPS wajib untuk check-in. Izinkan akses lokasi lalu coba lagi.';
  end if;

  select kode into v_aktif from public.kunjungan where sales_id = auth.uid() and check_out is null limit 1;
  if v_aktif is not null then
    raise exception 'Anda masih punya kunjungan yang belum check-out (%).', v_aktif;
  end if;

  if p_kode_pelanggan is not null then
    select * into p from public.pelanggan where kode = p_kode_pelanggan;
    if not found then
      raise exception 'Outlet % tidak ditemukan.', p_kode_pelanggan;
    end if;
    if p.lat is null or p.lng is null then
      raise exception 'Outlet % belum punya titik lokasi. Minta Owner/Admin mengisinya di Data Pelanggan.', p.nama;
    end if;
    v_jarak := public.jarak_meter(p_lat, p_lng, p.lat, p.lng);
    if v_jarak > 100 then
      raise exception 'Anda berada % m dari %. Check-in hanya bisa dalam radius 100 m dari outlet.',
        round(v_jarak), p.nama;
    end if;
    v_outlet := p.nama;
    v_daerah := p.daerah;
  else
    -- Outlet baru dari lapangan: daftarkan dengan titik lokasi sales saat ini.
    if coalesce(trim(p_outlet), '') = '' then
      raise exception 'Pilih outlet terlebih dahulu.';
    end if;
    if exists (select 1 from public.pelanggan where lower(nama) = lower(trim(p_outlet))) then
      raise exception 'Outlet % sudah terdaftar. Pilih dari daftar pelanggan.', trim(p_outlet);
    end if;
    perform pg_advisory_xact_lock(hashtext('nomor_pelanggan'));
    select coalesce(max(substring(kode from 4)::int), 0) + 1 into v_n
    from public.pelanggan where kode ~ '^PLG[0-9]+$';
    perform set_config('sinar.lokasi_dari_checkin', '1', true);
    insert into public.pelanggan (kode, nama, daerah, lat, lng)
    values ('PLG' || lpad(v_n::text, 3, '0'), trim(p_outlet), coalesce(p_daerah, ''), p_lat, p_lng);
    perform set_config('sinar.lokasi_dari_checkin', '', true);
    v_outlet := trim(p_outlet);
    v_daerah := coalesce(p_daerah, '');
  end if;

  perform pg_advisory_xact_lock(hashtext('nomor_kunjungan'));
  select coalesce(max(substring(kode from 3)::int), 0) + 1 into v_n
  from public.kunjungan where kode ~ '^KJ[0-9]+$';
  v_kode := 'KJ' || lpad(v_n::text, 5, '0');

  insert into public.kunjungan (kode, sales_id, sales_nama, outlet, daerah, check_in, lat_in, lng_in, catatan)
  values (v_kode, auth.uid(), v_nama, v_outlet, v_daerah, now(), p_lat, p_lng,
          coalesce(trim(p_catatan), ''));
  return v_kode;
end $$;

-- ----------------------------------------------------- check_out_kunjungan
-- Check-out baru bisa minimal 30 menit setelah check-in (syarat kunjungan sah).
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
begin
  if public.peran_saya() is null then
    raise exception 'Akun Anda belum aktif.';
  end if;
  select check_in into v_masuk from public.kunjungan
  where kode = p_kode and sales_id = auth.uid() and check_out is null;
  if v_masuk is not null and now() - v_masuk < interval '30 minutes' then
    raise exception 'Check-out baru bisa 30 menit setelah check-in (sisa % menit).',
      ceil(extract(epoch from (v_masuk + interval '30 minutes' - now())) / 60);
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
  where kode = p_kode and sales_id = auth.uid() and check_out is null;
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
  where k.kode = p_kode and k.sales_id = auth.uid() and k.check_out is null;
  if not found then
    raise exception 'Kunjungan % tidak ditemukan atau sudah check-out.', p_kode;
  end if;
end $$;

-- ---------------------------------------------------- simpan_pesanan_sales
-- p_items: [{"kode_barang": "...", "satuan": "Dus", "qty": 1, "harga": 846000, "diskon": 5}, ...]
-- (harga per satuan transaksi; diskon = persen per barang). Untuk Sales harga
-- selalu dihitung dari harga jual di data barang x isi satuan (tidak bisa diubah),
-- seperti simpan_transaksi. Isi satuan dihitung ulang dari data barang.
-- Mengembalikan nomor pesanan (PS00001). Nomor 'PST..' (contoh) tidak dihitung.
create or replace function public.simpan_pesanan_sales(
  p_outlet         text,
  p_daerah         text,
  p_catatan        text,
  p_kode_kunjungan text,
  p_items          jsonb,
  p_diskon         numeric default 0
) returns text
language plpgsql
security definer
set search_path = public
as $$
declare
  v_nama   text;
  v_peran  text;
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
  select nama, role into v_nama, v_peran from public.pengguna where id = auth.uid() and aktif;
  if v_peran is null then
    raise exception 'Akun Anda belum aktif.';
  end if;
  if coalesce(trim(p_outlet), '') = '' then
    raise exception 'Pilih outlet terlebih dahulu.';
  end if;
  if p_items is null or jsonb_array_length(p_items) = 0 then
    raise exception 'Tambahkan minimal satu barang.';
  end if;
  if coalesce(p_diskon, 0) < 0 then
    raise exception 'Diskon tidak boleh negatif.';
  end if;
  if p_kode_kunjungan is not null and not exists (
    select 1 from public.kunjungan where kode = p_kode_kunjungan and sales_id = auth.uid()
  ) then
    raise exception 'Kunjungan % tidak ditemukan.', p_kode_kunjungan;
  end if;

  perform pg_advisory_xact_lock(hashtext('nomor_pesanan_sales'));
  select coalesce(max(substring(kode from 3)::int), 0) + 1 into v_n
  from public.pesanan_sales where kode ~ '^PS[0-9]+$';
  v_kode := 'PS' || lpad(v_n::text, 5, '0');

  insert into public.pesanan_sales
    (kode, sales_id, sales_nama, outlet, daerah, tanggal, status, catatan, diskon, kode_kunjungan)
  values
    (v_kode, auth.uid(), v_nama, trim(p_outlet), coalesce(p_daerah, ''), now(), 'Baru',
     coalesce(trim(p_catatan), ''), coalesce(p_diskon, 0), p_kode_kunjungan);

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

    insert into public.pesanan_sales_item
      (kode_pesanan, urutan, kode_barang, nama_barang, satuan, qty, harga, diskon, isi, satuan_dasar)
    values
      (v_kode, i, b.kode, b.nama, v_satuan, v_qty, v_harga, v_diskon, v_isi, b.satuan);
  end loop;

  return v_kode;
end $$;

revoke all on function public.check_in_kunjungan(text, text, double precision, double precision, text, text) from public;
revoke all on function public.check_out_kunjungan(text, double precision, double precision, text) from public;
revoke all on function public.tambah_aktivitas_kunjungan(text, text) from public;
revoke all on function public.simpan_pesanan_sales(text, text, text, text, jsonb, numeric) from public;
grant execute on function public.check_in_kunjungan(text, text, double precision, double precision, text, text) to authenticated;
grant execute on function public.check_out_kunjungan(text, double precision, double precision, text) to authenticated;
grant execute on function public.tambah_aktivitas_kunjungan(text, text) to authenticated;
grant execute on function public.simpan_pesanan_sales(text, text, text, text, jsonb, numeric) to authenticated;

-- ============================================================================
-- Cek hasil: pastikan ada minimal satu Owner yang aktif.
-- ============================================================================
select email, role, aktif from public.pengguna order by dibuat_pada;
