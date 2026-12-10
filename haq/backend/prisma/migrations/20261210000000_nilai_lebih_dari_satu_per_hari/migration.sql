-- Nilai harian boleh lebih dari satu pada hari yang sama.
-- Kolom "urutan" menjadi pembeda (nilai ke-1, ke-2, dst.). Data lama otomatis berurutan 1.
ALTER TABLE "nilais" ADD COLUMN "urutan" INTEGER NOT NULL DEFAULT 1;
DROP INDEX IF EXISTS "nilais_santriId_mapelId_jenis_skill_tanggal_tahunAjaranId_key";
CREATE UNIQUE INDEX "nilais_unik_sesi" ON "nilais"("santriId", "mapelId", "jenis", "skill", "tanggal", "tahunAjaranId", "urutan");