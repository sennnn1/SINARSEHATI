-- UPDATE DATABASE ONLINE SINAR SEHATI — revisi dari tim (21 November 2026)
-- BELUM DIJALANKAN. Jalankan di SQL Editor Supabase SEBELUM web baru diunggah.
-- Aman dijalankan ulang. Isi:
--   1. Faktur tercatat "sudah dicetak"; hapus faktur tercetak hanya oleh Owner.
--   2. Termin pembayaran pelanggan/supplier (Kontan, Kredit 30/60 hari).
--   3. Diskon di pesanan pembelian (persen per barang + potongan rupiah).
--   4. Owner/Admin bisa "Bantu Check-out" kunjungan sales tanpa batas radius.
--   5. Foto toko & selfie wajib saat check-in (bucket Storage foto-kunjungan).
--      PENTING: aplikasi Android sales harus dipasang versi baru setelah ini,
--      karena check-in versi lama (tanpa foto) akan ditolak.
-- Fungsi hapus_transaksi, simpan_pesanan_pembelian, dan bantu_check_out_kunjungan
-- diambil utuh dari supabase/transaksi.sql dan supabase/sales.sql.

-- ============================================== 1. Faktur sudah dicetak
alter table public.penjualan add column if not exists dicetak_pada timestamptz;
alter table public.pembelian add column if not exists dicetak_pada timestamptz;
grant update (status, dicetak_pada) on public.penjualan, public.pembelian to authenticated;

-- ============================================== 2. Termin pembayaran
alter table public.pelanggan add column if not exists termin smallint not null default 0 check (termin >= 0);
alter table public.supplier add column if not exists termin smallint not null default 0 check (termin >= 0);

-- ============================================== 3. Diskon pesanan pembelian
alter table public.pesanan_pembelian
  add column if not exists diskon numeric(14, 2) not null default 0 check (diskon >= 0);
alter table public.pesanan_pembelian_item
  add column if not exists diskon numeric(5, 2) not null default 0 check (diskon between 0 and 100);

-- ---------------------------------------------- simpan_pesanan_pembelian (baru)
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
revoke all on function public.simpan_pesanan_pembelian(date, text, text, jsonb, text, numeric) from public;
grant execute on function public.simpan_pesanan_pembelian(date, text, text, jsonb, text, numeric) to authenticated;

-- ---------------------------------------------- hapus_transaksi (cek faktur tercetak)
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

-- ============================================== 4. Bantu check-out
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

-- ============================================== 5. Foto check-in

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
  -- Foto toko & selfie wajib, dan harus berada di folder milik akun ini.
  if coalesce(p_foto_toko, '') not like auth.uid()::text || '/%' then
    raise exception 'Foto toko wajib untuk check-in.';
  end if;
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
revoke all on function public.check_in_kunjungan(text, text, double precision, double precision, text, text, text, text) from public;
grant execute on function public.check_in_kunjungan(text, text, double precision, double precision, text, text, text, text) to authenticated;

notify pgrst, 'reload schema';
