-- Satu nilai per (santri, mapel, jenis, skill, tanggal, tahun ajaran).
-- Sebelumnya kunci unik tidak memuat tahun ajaran, sehingga input ulang setelah
-- ganti tahun menimpa nilai tahun lama.
DROP INDEX IF EXISTS "nilais_santriId_mapelId_jenis_skill_tanggal_key";
CREATE UNIQUE INDEX "nilais_santriId_mapelId_jenis_skill_tanggal_tahunAjaranId_key" ON "nilais"("santriId", "mapelId", "jenis", "skill", "tanggal", "tahunAjaranId");
