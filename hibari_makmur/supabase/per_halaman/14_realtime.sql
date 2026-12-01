-- REALTIME: DATA DARI HP SALES LANGSUNG MUNCUL DI WEB (SEMUA MENU)
-- Dibuat otomatis oleh tool/pecah_sql_per_halaman.py dari file SQL di supabase/;
-- ubah file aslinya lalu jalankan ulang tool tersebut. Aman dijalankan ulang.
-- Database baru: jalankan file per_halaman berurutan mulai 00. Isi semua file
-- ini sama dengan jalankan_semua.sql + schema.sql.


-- ---------------------------------------------- dari realtime.sql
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

notify pgrst, 'reload schema';
