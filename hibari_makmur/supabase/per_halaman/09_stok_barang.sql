-- MENU STOK BARANG (KARTU STOK / MUTASI, PENYESUAIAN STOK)
-- Dibuat otomatis oleh tool/pecah_sql_per_halaman.py dari file SQL di supabase/;
-- ubah file aslinya lalu jalankan ulang tool tersebut. Aman dijalankan ulang.
-- Database baru: jalankan file per_halaman berurutan mulai 00. Isi semua file
-- ini sama dengan jalankan_semua.sql + schema.sql.


-- ---------------------------------------------- dari transaksi.sql
-- --------------------------------------------------------------- mutasi_stok
-- Kartu stok: setiap perubahan stok dari transaksi atau penyesuaian manual.
create table if not exists public.mutasi_stok (
  id          bigint generated always as identity primary key,
  tanggal     timestamptz not null default now(),
  kode_barang varchar(20) not null references public.barang (kode) on update cascade on delete cascade,
  perubahan   integer not null,                          -- positif = masuk, negatif = keluar
  stok_akhir  integer not null,
  keterangan  varchar(255) not null default '',
  dibuat_oleh uuid default auth.uid() references auth.users (id) on delete set null
);

create index if not exists mutasi_stok_barang_idx on public.mutasi_stok (kode_barang);

alter table public.mutasi_stok enable row level security;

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
  insert into public.mutasi_stok (kode_barang, perubahan, stok_akhir, keterangan)
  values (b.kode, v_baru - b.stok, v_baru, left(coalesce(p_keterangan, ''), 255));
end $$;

drop policy if exists "mutasi_stok_baca" on public.mutasi_stok;

create policy "mutasi_stok_baca" on public.mutasi_stok
  for select to authenticated using (public.peran_saya() is not null);

revoke insert, update, delete on public.penjualan, public.penjualan_item, public.pembelian,
  public.pembelian_item, public.pesanan_pembelian, public.pesanan_pembelian_item, public.mutasi_stok
  from authenticated;

grant select on public.penjualan, public.penjualan_item, public.pembelian, public.pembelian_item,
  public.pesanan_pembelian, public.pesanan_pembelian_item, public.mutasi_stok to authenticated;

notify pgrst, 'reload schema';
