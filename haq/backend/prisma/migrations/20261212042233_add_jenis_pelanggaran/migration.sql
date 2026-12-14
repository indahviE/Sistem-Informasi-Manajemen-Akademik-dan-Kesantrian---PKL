-- CreateTable
CREATE TABLE "jenis_pelanggarans" (
    "id" TEXT NOT NULL,
    "tenantId" TEXT NOT NULL,
    "nama" TEXT NOT NULL,
    "poin" INTEGER NOT NULL,
    "aktif" BOOLEAN NOT NULL DEFAULT true,
    "createdAt" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "jenis_pelanggarans_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX "jenis_pelanggarans_tenantId_idx" ON "jenis_pelanggarans"("tenantId");

-- CreateIndex
CREATE UNIQUE INDEX "jenis_pelanggarans_tenantId_nama_key" ON "jenis_pelanggarans"("tenantId", "nama");
