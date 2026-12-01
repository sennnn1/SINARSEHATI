-- UPDATE DATABASE ONLINE SINAR SEHATI — 27 November 2026
-- Pesanan sales menyimpan pilihan pembayaran (Kontan / Kredit 30 / 60 hari);
-- Admin memakainya sebagai pilihan awal saat memproses pesanan. Aman diulang.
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
notify pgrst, 'reload schema';
