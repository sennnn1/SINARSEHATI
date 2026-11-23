-- Versi ringkas satuan_barang.sql: hasil sama, tetapi dihitung langsung dari
-- kolom price list yang sudah ada di tabel barang (grup, item, isi_pack_1,
-- isi_pack_2), jadi tidak perlu daftar 1.597 barang.
--   * Satuan dasar: "JUAL PER LUSIN" / "PER LSN" / "/LSN" -> Lusin,
--     "HRG/PSG" / "PER PSG" -> Pasang, selain itu Bh.
--   * Isi Kotak / Dus = Pack 1 / Pack 2 (dalam buah); untuk barang per lusin
--     dibagi 12 kalau habis dibagi. Isi 1 atau kosong = tidak ada.
-- Hanya barang dari price list yang satuannya belum pernah diubah (masih 'Pcs'
-- dan belum punya isi). Aman dijalankan ulang.

alter table public.barang add column if not exists isi_kotak smallint not null default 0;
alter table public.barang add column if not exists isi_dus smallint not null default 0;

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
