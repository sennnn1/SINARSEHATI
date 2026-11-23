-- Akses halaman per pengguna (diatur Owner di halaman Pengguna).
-- Cukup dijalankan sekali di SQL Editor untuk database yang sudah ada;
-- isinya juga sudah termasuk di pengguna.sql / jalankan_semua.sql.
--
-- akses_menu berisi nama halaman yang boleh dibuka orang itu, mis.
-- {Home,Penjualan,Stok Barang}. NULL berarti memakai akses bawaan role-nya.
-- Hanya Owner yang boleh mengubahnya (policy "pengguna_ubah").
-- Catatan: ini mengatur halaman yang tampil di aplikasi. Hak baca/tulis data
-- di database tetap dijaga per role oleh RLS.

alter table public.pengguna add column if not exists akses_menu text[];

grant update (nama, role, aktif, akses_menu) on public.pengguna to authenticated;

select email, role, akses_menu from public.pengguna order by dibuat_pada;
