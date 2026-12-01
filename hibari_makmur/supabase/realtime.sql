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
