-- UPDATE DATABASE ONLINE SINAR SEHATI — 5 Desember 2026
-- Fitur Pending di Pesanan Sales: Admin bisa menunda pesanan (mis. stok
-- kosong) beserta alasannya, lalu memproses / membatalkannya belakangan.
-- Aman dijalankan ulang.
alter table public.pesanan_penjualan add column if not exists alasan_pending varchar(200) not null default '';
alter table public.pesanan_penjualan drop constraint if exists pesanan_penjualan_status_check;
alter table public.pesanan_penjualan add constraint pesanan_penjualan_status_check
  check (status in ('Baru', 'Pending', 'Diproses', 'Dibatalkan'));

-- Pending per barang: barang terpilih dipisah ke pesanan Pending baru.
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

-- Supaya aplikasi langsung mengenali kolom baru tanpa menunggu.
notify pgrst, 'reload schema';
