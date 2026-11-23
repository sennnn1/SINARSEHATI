-- UPDATE DATABASE ONLINE SINAR SEHATI (20 November 2026)
-- Cara pakai: salin SELURUH isi file ini -> Supabase -> SQL Editor -> Run.
-- Aman dijalankan ulang. Isi:
--   1. Kolom akses_menu: halaman yang diatur Owner untuk tiap pengguna.
--   2. Check-out kunjungan sales boleh setelah 10 menit (sebelumnya 30 menit).

-- ===================================================== 1. Akses halaman
alter table public.pengguna add column if not exists akses_menu text[];
grant update (nama, role, aktif, akses_menu) on public.pengguna to authenticated;

-- ===================================================== 2. Check-out 10 menit
-- Check-out baru bisa minimal 10 menit setelah check-in (syarat kunjungan sah).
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
  v_sales text := public.salesman_saya();
begin
  if public.peran_saya() is null then
    raise exception 'Akun Anda belum aktif.';
  end if;
  select check_in into v_masuk from public.kunjungan
  where kode = p_kode and kode_salesman = v_sales and check_out is null;
  if v_masuk is not null and now() - v_masuk < interval '10 minutes' then
    raise exception 'Check-out baru bisa 10 menit setelah check-in (sisa % menit).',
      ceil(extract(epoch from (v_masuk + interval '10 minutes' - now())) / 60);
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
  where kode = p_kode and kode_salesman = v_sales and check_out is null;
  if not found then
    raise exception 'Kunjungan % tidak ditemukan atau sudah check-out.', p_kode;
  end if;
end $$;

revoke all on function public.check_out_kunjungan(text, double precision, double precision, text) from public;
grant execute on function public.check_out_kunjungan(text, double precision, double precision, text) to authenticated;

-- Cek hasil: kolom akses_menu harus tampil.
select email, role, aktif, akses_menu from public.pengguna order by dibuat_pada;
