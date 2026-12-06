-- MENU PESANAN SALES
-- Dibuat otomatis oleh tool/pecah_sql_per_halaman.py dari file SQL di supabase/;
-- ubah file aslinya lalu jalankan ulang tool tersebut. Aman dijalankan ulang.
-- Database baru: jalankan file per_halaman berurutan mulai 00. Isi semua file
-- ini sama dengan jalankan_semua.sql + schema.sql.


-- ---------------------------------------------- dari sales.sql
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

alter table public.pesanan_penjualan enable row level security;

alter table public.pesanan_penjualan_item enable row level security;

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

grant select, update, delete on public.kunjungan, public.kunjungan_aktivitas,
  public.pesanan_penjualan, public.pesanan_penjualan_item to authenticated;

revoke insert on public.kunjungan, public.kunjungan_aktivitas,
  public.pesanan_penjualan, public.pesanan_penjualan_item from authenticated;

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

revoke all on function public.simpan_pesanan_penjualan(text, text, text, jsonb, numeric, text, integer) from public;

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

notify pgrst, 'reload schema';
