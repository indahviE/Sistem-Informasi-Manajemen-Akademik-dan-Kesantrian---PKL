import { BadRequestException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../prisma/prisma.service';
import { RequestUser } from '../common/decorators/current-user.decorator';
import {
  CreateJenisPelanggaranDto,
  CreateKesehatanDto,
  CreateKunjunganDto,
  CreatePelanggaranDto,
  CreatePerizinanDto,
  CreateTataTertibDto,
  QueryKesantrianDto,
  UpdateJenisPelanggaranDto,
  UpdateKesehatanDto,
  UpdatePelanggaranDto,
  UpdatePerizinanDto,
} from './dto/kesantrian.dto';
import { JenisNotifikasi, Prisma, Role } from '@prisma/client';
import { NotifikasiService } from '../notifikasi/notifikasi.service';
import { pageArgs } from '../common/pagination'; // sesuaikan path kalau beda
// ===========================================================================
// Aturan sanksi pelanggaran. Ubah angka di sini kalau aturan pondok berbeda.
// Sanksi dihitung dari TOTAL POIN semua pelanggaran santri. Tingkat tertinggi
// yang batasnya sudah terlewati itulah status santri saat ini.
// ===========================================================================
export const TINGKAT_SANKSI = [
  { min: 10, kode: 'SP1', label: 'SP 1', tindakan: 'Peringatan Tertulis (SP 1)' },
  { min: 20, kode: 'SP2', label: 'SP 2', tindakan: 'Peringatan Tertulis (SP 2) + Panggilan Orang Tua / Wali' },
  { min: 35, kode: 'SP3', label: 'SP 3', tindakan: 'Peringatan Tertulis (SP 3) + Skorsing Asrama' },
  { min: 50, kode: 'BERAT', label: 'Sanksi Berat', tindakan: 'Pembinaan Khusus / Rapat Pimpinan' },
] as const;

// Jenis bawaan untuk pondok yang belum punya daftar (dibuat otomatis sekali).
const JENIS_PELANGGARAN_BAWAAN = [
  { nama: 'Keluar Tanpa Izin', poin: 3 },
  { nama: 'Tidak Jamaah', poin: 2 },
  { nama: 'Tidak Disiplin', poin: 1 },
  { nama: 'Terlambat Masuk Jam Belajar', poin: 1 },
  { nama: 'Membawa Barang Terlarang / HP', poin: 5 },
];

@Injectable()
export class KesantrianService {
  constructor(
    private prisma: PrismaService,
    private notifikasi: NotifikasiService,
  ) {}

  private async assertSantri(tenantId: string, santriId: string) {
    const found = await this.prisma.santri.findFirst({ where: { id: santriId, tenantId }, include: { wali: true } });
    if (!found) throw new NotFoundException('Santri tidak ditemukan di pondok ini.');
    return found;
  }

    /**
   * Menyusun filter santriId.
   * - allowedSantriIds undefined  -> tidak dibatasi (admin/pimpinan/dst)
   * - allowedSantriIds ada        -> hanya boleh santri di daftar itu
   *   (dipakai untuk wali = anaknya, ustadz = santri binaan)
   */
  private scopeSantri(santriId?: string, allowedSantriIds?: string[]) {
    if (!allowedSantriIds) return santriId ? { santriId } : {};
    if (santriId) {
      if (!allowedSantriIds.includes(santriId)) {
        throw new ForbiddenException('Anda tidak berhak melihat data santri ini.');
      }
      return { santriId };
    }
    return { santriId: { in: allowedSantriIds } };
  }

  private async getAllowedSantriIdsForWali(tenantId: string, userId: string): Promise<string[]> {
  const walis = await this.prisma.waliSantri.findMany({
    where: { tenantId, userId },
    select: { santris: { select: { id: true } } },
  });
  return walis.flatMap((w) => w.santris.map((s) => s.id));
}

private async buildSantriScope(
  tenantId: string,
  user: RequestUser,
  querySantriId?: string,
): Promise<Prisma.StringFilter | string | undefined> {
  if (user.role === Role.WALI_SANTRI) {
    const allowedIds = await this.getAllowedSantriIdsForWali(tenantId, user.userId);
    return { in: allowedIds };
  }
  return querySantriId;
}

  private async notifyWali(
    tenantId: string,
    wali: { id: string } | null | undefined,
    jenis: JenisNotifikasi,
    pesan: string,
  ) {
    if (!wali) return;
    const waliUser = await this.prisma.waliSantri.findFirst({
      where: { id: wali.id },
      include: { user: true },
    });
    const userIds = waliUser?.user ? [waliUser.user.id] : [];
    for (const userId of userIds) {
      await this.prisma.notifikasi.create({ data: { tenantId, userId, jenis, pesan } });
    }
  }

  // ===== Pelanggaran =====
  async findAllPelanggaran(tenantId: string, query: QueryKesantrianDto, user: RequestUser) {
    const santriId = await this.buildSantriScope(tenantId, user, query.santriId);
    const where: Prisma.PelanggaranWhereInput = {
      tenantId,
      ...(santriId ? { santriId } : {}),
      ...(query.kelasId ? { santri: { kelasId: query.kelasId } } : {}),
    };
    const include = {
      santri: { select: { id: true, nama: true, nis: true, kelas: { select: { namaKelas: true } } } },
    };
    const orderBy: Prisma.PelanggaranOrderByWithRelationInput[] = [{ tanggal: 'desc' }, { id: 'desc' }];

    const pg = pageArgs(query.page, query.perPage);
    const items = await this.prisma.pelanggaran.findMany({
      where,
      include,
      orderBy,
      ...(pg ? { skip: pg.skip, take: pg.take } : {}),
    });
    if (!pg) return items;

    const total = await this.prisma.pelanggaran.count({ where });
    return { items, total, page: pg.page, perPage: pg.perPage };
  }

  /** Sanksi tertinggi yang batasnya sudah terlewati (null = belum ada sanksi). */
  private hitungSanksi(totalPoin: number) {
    let hasil: (typeof TINGKAT_SANKSI)[number] | null = null;
    for (const t of TINGKAT_SANKSI) if (totalPoin >= t.min) hasil = t;
    return hasil;
  }

  private tingkatBerikutnya(totalPoin: number) {
    return TINGKAT_SANKSI.find((t) => totalPoin < t.min) ?? null;
  }

  async createPelanggaran(tenantId: string, dto: CreatePelanggaranDto, user: RequestUser) {
    const santri = await this.assertSantri(tenantId, dto.santriId);

    // Total poin SEBELUM pelanggaran ini, untuk tahu apakah santri baru naik tingkat sanksi.
    // Boleh lebih dari satu pelanggaran dalam sehari: tidak ada batasan per tanggal.
    const agg = await this.prisma.pelanggaran.aggregate({
      where: { tenantId, santriId: dto.santriId },
      _sum: { poin: true },
    });
    const poinSebelum = agg._sum.poin ?? 0;
    const totalPoin = poinSebelum + dto.poin;
    const sanksiSebelum = this.hitungSanksi(poinSebelum);
    const sanksi = this.hitungSanksi(totalPoin);
    const sanksiBaru = sanksi && sanksi.kode !== sanksiSebelum?.kode ? sanksi : null;

    const tindakLanjut = sanksiBaru
      ? [dto.tindakLanjut, sanksiBaru.tindakan].filter(Boolean).join(' + ')
      : dto.tindakLanjut;

    const created = await this.prisma.pelanggaran.create({
      data: {
        tenantId,
        santriId: dto.santriId,
        jenisPelanggaran: dto.jenisPelanggaran,
        poin: dto.poin,
        tanggal: new Date(dto.tanggal),
        pelaporId: user.userId,
        tindakLanjut,
      },
    });

    const pesan = `${santri.nama} tercatat pelanggaran: ${dto.jenisPelanggaran} (${dto.poin} poin).`;
    await this.notifyWali(tenantId, santri.wali, JenisNotifikasi.PELANGGARAN, pesan);
    await this.notifikasi.kirimKeAdminTenant(tenantId, JenisNotifikasi.PELANGGARAN, pesan);
    await this.notifikasi.kirimKeMusyrifTenant(tenantId, JenisNotifikasi.PELANGGARAN, pesan);
    await this.notifikasi.kirimKeMudirTenant(tenantId, JenisNotifikasi.LAPORAN_KESANTRIAN, pesan);

    // Naik tingkat sanksi: beri tahu wali, admin, musyrif, dan mudir.
    if (sanksiBaru) {
      const pesanSanksi = `${santri.nama} mencapai ${sanksiBaru.label} (total ${totalPoin} poin). Tindak lanjut: ${sanksiBaru.tindakan}.`;
      await this.notifyWali(tenantId, santri.wali, JenisNotifikasi.PELANGGARAN, pesanSanksi);
      await this.notifikasi.kirimKeAdminTenant(tenantId, JenisNotifikasi.PELANGGARAN, pesanSanksi);
      await this.notifikasi.kirimKeMusyrifTenant(tenantId, JenisNotifikasi.PELANGGARAN, pesanSanksi);
      await this.notifikasi.kirimKeMudirTenant(tenantId, JenisNotifikasi.LAPORAN_KESANTRIAN, pesanSanksi);
    }

    return { ...created, totalPoin, sanksi, sanksiBaru };
  }

  // ----- Jenis pelanggaran -----
  async findAllJenisPelanggaran(tenantId: string) {
    const jumlah = await this.prisma.jenisPelanggaran.count({ where: { tenantId } });
    if (jumlah === 0) {
      await this.prisma.jenisPelanggaran.createMany({
        data: JENIS_PELANGGARAN_BAWAAN.map((j) => ({ tenantId, ...j })),
        skipDuplicates: true,
      });
    }
    return this.prisma.jenisPelanggaran.findMany({
      where: { tenantId, aktif: true },
      orderBy: [{ poin: 'asc' }, { nama: 'asc' }],
    });
  }

  async createJenisPelanggaran(tenantId: string, dto: CreateJenisPelanggaranDto) {
    const nama = dto.nama.trim();
    const ada = await this.prisma.jenisPelanggaran.findFirst({ where: { tenantId, nama } });
    if (ada) {
      if (ada.aktif) throw new BadRequestException('Jenis pelanggaran itu sudah ada.');
      // Pernah dihapus: aktifkan lagi dengan poin yang baru.
      return this.prisma.jenisPelanggaran.update({ where: { id: ada.id }, data: { aktif: true, poin: dto.poin } });
    }
    return this.prisma.jenisPelanggaran.create({ data: { tenantId, nama, poin: dto.poin } });
  }

  async updateJenisPelanggaran(tenantId: string, id: string, dto: UpdateJenisPelanggaranDto) {
    const found = await this.prisma.jenisPelanggaran.findFirst({ where: { id, tenantId } });
    if (!found) throw new NotFoundException('Jenis pelanggaran tidak ditemukan.');
    const nama = dto.nama?.trim();
    if (nama && nama !== found.nama) {
      const kembar = await this.prisma.jenisPelanggaran.findFirst({ where: { tenantId, nama, NOT: { id } } });
      if (kembar) throw new BadRequestException('Jenis pelanggaran dengan nama itu sudah ada.');
    }
    return this.prisma.jenisPelanggaran.update({
      where: { id },
      data: {
        ...(nama ? { nama } : {}),
        ...(dto.poin !== undefined ? { poin: dto.poin } : {}),
        ...(dto.aktif !== undefined ? { aktif: dto.aktif } : {}),
      },
    });
  }

  /** Hapus lunak: jenis disembunyikan dari pilihan, riwayat lama tetap utuh. */
  async deleteJenisPelanggaran(tenantId: string, id: string) {
    const found = await this.prisma.jenisPelanggaran.findFirst({ where: { id, tenantId } });
    if (!found) throw new NotFoundException('Jenis pelanggaran tidak ditemukan.');
    await this.prisma.jenisPelanggaran.update({ where: { id }, data: { aktif: false } });
    return { ok: true };
  }

  // ----- Riwayat pelanggaran per santri -----
  async riwayatPelanggaran(tenantId: string, santriId: string, user: RequestUser) {
    const santri = await this.assertSantri(tenantId, santriId);
    if (user.role === Role.WALI_SANTRI) {
      const allowed = await this.getAllowedSantriIdsForWali(tenantId, user.userId);
      if (!allowed.includes(santriId)) {
        throw new ForbiddenException('Anda tidak berhak melihat data santri ini.');
      }
    }

    const items = await this.prisma.pelanggaran.findMany({
      where: { tenantId, santriId },
      orderBy: [{ tanggal: 'desc' }, { id: 'desc' }],
    });
    const totalPoin = items.reduce((sum, p) => sum + p.poin, 0);
    const berikutnya = this.tingkatBerikutnya(totalPoin);

    const perJenis = new Map<string, { jenis: string; jumlah: number; poin: number }>();
    for (const p of items) {
      const cur = perJenis.get(p.jenisPelanggaran) ?? { jenis: p.jenisPelanggaran, jumlah: 0, poin: 0 };
      cur.jumlah += 1;
      cur.poin += p.poin;
      perJenis.set(p.jenisPelanggaran, cur);
    }

    return {
      santri: { id: santri.id, nama: santri.nama, nis: santri.nis },
      totalPoin,
      jumlah: items.length,
      sanksi: this.hitungSanksi(totalPoin),
      berikutnya: berikutnya ? { ...berikutnya, kurangPoin: berikutnya.min - totalPoin } : null,
      tingkat: TINGKAT_SANKSI,
      rincian: [...perJenis.values()].sort((a, b) => b.poin - a.poin),
      items,
    };
  }

  async updatePelanggaran(tenantId: string, id: string, dto: UpdatePelanggaranDto) {
    const found = await this.prisma.pelanggaran.findFirst({ where: { id, tenantId } });
    if (!found) throw new NotFoundException('Pelanggaran tidak ditemukan.');
    return this.prisma.pelanggaran.update({ where: { id }, data: dto });
  }

  // ===== Perizinan =====
    async findAllPerizinan(tenantId: string, query: QueryKesantrianDto, user: RequestUser) {
    const santriId = await this.buildSantriScope(tenantId, user, query.santriId);
    const where: Prisma.PerizinanWhereInput = {
      tenantId,
      ...(santriId ? { santriId } : {}),
    };
    const include = {
      santri: { select: { id: true, nama: true, nis: true, kelas: { select: { namaKelas: true } } } },
    };
    const orderBy: Prisma.PerizinanOrderByWithRelationInput[] = [{ tanggalKeluar: 'desc' }, { id: 'desc' }];

    const pg = pageArgs(query.page, query.perPage);
    const items = await this.prisma.perizinan.findMany({
      where,
      include,
      orderBy,
      ...(pg ? { skip: pg.skip, take: pg.take } : {}),
    });

    // disetujuiOleh hanya string userId (bukan relasi Prisma), jadi lookup nama secara manual
    // supaya UI tidak perlu tampilkan ID mentah.
    const userIds = [...new Set(items.map((p) => p.disetujuiOleh).filter((id): id is string => !!id))];
    const users = userIds.length
      ? await this.prisma.user.findMany({ where: { id: { in: userIds } }, select: { id: true, nama: true } })
      : [];
    const namaById = new Map(users.map((u) => [u.id, u.nama]));

    const hasil = items.map((p) => ({
      ...p,
      disetujuiOlehNama: p.disetujuiOleh ? namaById.get(p.disetujuiOleh) ?? null : null,
    }));
    if (!pg) return hasil;

    const total = await this.prisma.perizinan.count({ where });
    return { items: hasil, total, page: pg.page, perPage: pg.perPage };
  }

  async createPerizinan(tenantId: string, dto: CreatePerizinanDto, user: RequestUser) {
    const santri = await this.assertSantri(tenantId, dto.santriId);
    const created = await this.prisma.perizinan.create({
      data: {
        tenantId,
        santriId: dto.santriId,
        jenis: dto.jenis,
        tanggalKeluar: new Date(dto.tanggalKeluar),
        tanggalKembali: dto.tanggalKembali ? new Date(dto.tanggalKembali) : null,
        rencanaKembali: dto.rencanaKembali ? new Date(dto.rencanaKembali) : null,
        alasan: dto.alasan,
        catatan: dto.catatan,
      },
    });
    await this.notifyWali(
      tenantId,
      santri.wali,
      JenisNotifikasi.PERIZINAN,
      `${santri.nama} mengajukan izin ${dto.jenis === 'PULANG' ? 'pulang' : 'keluar'} dengan alasan: ${dto.alasan}.`,
    );
    await this.notifikasi.kirimKeAdminTenant(
      tenantId,
      JenisNotifikasi.PERIZINAN,
      `${santri.nama} mengajukan izin ${dto.jenis === 'PULANG' ? 'pulang' : 'keluar'} dengan alasan: ${dto.alasan}.`,
    );
    await this.notifikasi.kirimKeMusyrifTenant(
      tenantId,
      JenisNotifikasi.PERIZINAN,
      `${santri.nama} mengajukan izin ${dto.jenis === 'PULANG' ? 'pulang' : 'keluar'} dengan alasan: ${dto.alasan}.`,
    );
    await this.notifikasi.kirimKeMudirTenant(
      tenantId,
      JenisNotifikasi.LAPORAN_KESANTRIAN,
      `${santri.nama} mengajukan izin ${dto.jenis === 'PULANG' ? 'pulang' : 'keluar'} dengan alasan: ${dto.alasan}.`,
    );
    return created;
  }

  async updatePerizinan(tenantId: string, id: string, dto: UpdatePerizinanDto, user: RequestUser) {
    const found = await this.prisma.perizinan.findFirst({
      where: { id, tenantId },
      include: { santri: { include: { wali: true } } },
    });
    if (!found) throw new NotFoundException('Perizinan tidak ditemukan.');

    let tanggalKembali = dto.tanggalKembali ? new Date(dto.tanggalKembali) : found.tanggalKembali;
    let statusApproval = dto.statusApproval;

    // Saat pertama kali ditandai kembali: pakai jam server (bukan tanggal polos dari klien),
    // lalu bandingkan dengan rencanaKembali untuk menentukan TELAT.
    const barusajaKembali = !found.tanggalKembali && !!dto.tanggalKembali;
    if (barusajaKembali) {
      tanggalKembali = new Date();
      if (found.rencanaKembali && tanggalKembali > found.rencanaKembali) {
        statusApproval = 'TELAT' as typeof dto.statusApproval;
      }
    }

    // CATATAN: deteksi telat otomatis sebelumnya membandingkan tanggalKembali > tanggalKeluar,
    // yang SELALU true untuk kepulangan normal (kembali memang selalu setelah keluar).
    // Sampai kolom rencanaKembali/tenggat ditambahkan ke schema, status TELAT dipilih
    // manual oleh musyrif/admin (klien kirim statusApproval: 'TELAT' langsung).

    const updated = await this.prisma.perizinan.update({
      where: { id },
      data: {
        statusApproval,
        tanggalKembali,
        disetujuiOleh: dto.disetujuiOleh || user.userId,
        catatan: dto.catatan,
      },
    });

    await this.notifyWali(
      tenantId,
      found.santri.wali,
      JenisNotifikasi.PERIZINAN,
      `Status izin ${found.santri.nama} diperbarui menjadi ${updated.statusApproval}.`,
    );
    return updated;
  }

  // ===== Kesehatan =====
  async findAllKesehatan(tenantId: string, query: QueryKesantrianDto, user: RequestUser) {
    const santriId = await this.buildSantriScope(tenantId, user, query.santriId);
    const where: Prisma.KesehatanLogWhereInput = {
      tenantId,
      ...(santriId ? { santriId } : {}),
      ...(query.kelasId ? { santri: { kelasId: query.kelasId } } : {}),
    };
    const include = {
      santri: { select: { id: true, nama: true, nis: true, kelas: { select: { namaKelas: true } } } },
    };
    const orderBy: Prisma.KesehatanLogOrderByWithRelationInput[] = [{ tanggal: 'desc' }, { id: 'desc' }];

    const pg = pageArgs(query.page, query.perPage);
    const items = await this.prisma.kesehatanLog.findMany({
      where,
      include,
      orderBy,
      ...(pg ? { skip: pg.skip, take: pg.take } : {}),
    });
    if (!pg) return items;

    const total = await this.prisma.kesehatanLog.count({ where });
    return { items, total, page: pg.page, perPage: pg.perPage };
  }

  async createKesehatan(tenantId: string, dto: CreateKesehatanDto, user: RequestUser) {
    const santri = await this.assertSantri(tenantId, dto.santriId);
    const created = await this.prisma.kesehatanLog.create({
      data: {
        tenantId,
        santriId: dto.santriId,
        keluhan: dto.keluhan,
        diagnosa: dto.diagnosa,
        tindakan: dto.tindakan,
        obat: dto.obat,
        tempat: dto.tempat ?? 'UKS',
        tanggal: new Date(dto.tanggal),
        status: dto.status ?? 'RAWAT_JALAN',
        inputOleh: user.userId,
      },
    });
    await this.notifyWali(
      tenantId,
      santri.wali,
      JenisNotifikasi.KESEHATAN,
      `${santri.nama} sedang sakit: ${dto.keluhan}.`,
    );
    await this.notifikasi.kirimKeAdminTenant(
      tenantId,
      JenisNotifikasi.KESEHATAN,
      `${santri.nama} sedang sakit: ${dto.keluhan}.`,
    );
    await this.notifikasi.kirimKeMusyrifTenant(
      tenantId,
      JenisNotifikasi.KESEHATAN,
      `${santri.nama} sedang sakit: ${dto.keluhan}.`,
    );
    await this.notifikasi.kirimKeMudirTenant(
      tenantId,
      JenisNotifikasi.LAPORAN_KESANTRIAN,
      `${santri.nama} sedang sakit: ${dto.keluhan}.`,
    );
    return created;
  }

    async updateKesehatan(tenantId: string, id: string, dto: UpdateKesehatanDto) {
    // findFirst dengan tenantId supaya admin pondok lain tidak bisa mengubah catatan ini
    const row = await this.prisma.kesehatanLog.findFirst({ where: { id, tenantId } });
    if (!row) throw new NotFoundException('Catatan kesehatan tidak ditemukan');

    return this.prisma.kesehatanLog.update({
      where: { id },
      data: {
        ...(dto.status !== undefined && { status: dto.status }),
        ...(dto.diagnosa !== undefined && { diagnosa: dto.diagnosa }),
        ...(dto.tindakan !== undefined && { tindakan: dto.tindakan }),
        ...(dto.obat !== undefined && { obat: dto.obat }),
      },
      include: { santri: { select: { id: true, nama: true, nis: true } } },
    });
  }

  // ===== Kunjungan Wali =====
  async findAllKunjungan(tenantId: string, query: QueryKesantrianDto) {
    return this.prisma.kunjunganWali.findMany({
      where: {
        tenantId,
        ...(query.santriId ? { santriId: query.santriId } : {}),
      },
      include: {
        santri: { select: { id: true, nama: true, nis: true } },
        wali: { select: { id: true, nama: true, hubungan: true } },
      },
      orderBy: { tanggal: 'desc' },
    });
  }

  async createKunjungan(tenantId: string, dto: CreateKunjunganDto) {
    await this.assertSantri(tenantId, dto.santriId);
    return this.prisma.kunjunganWali.create({
      data: {
        tenantId,
        santriId: dto.santriId,
        namaWali: dto.namaWali?.trim() || null,
        tanggal: new Date(dto.tanggal),
        catatan: dto.catatan,
        status: 'BERLANGSUNG',
      },
    });
  }

  async selesaiKunjungan(tenantId: string, id: string) {
    const found = await this.prisma.kunjunganWali.findFirst({ where: { id, tenantId } });
    if (!found) throw new NotFoundException('Kunjungan tidak ditemukan.');
    if (found.status === 'SELESAI') return found;
    return this.prisma.kunjunganWali.update({
      where: { id },
      data: { status: 'SELESAI', selesaiAt: new Date() },
    });
  }

  // ===== Tata Tertib =====
  async findAllTataTertib(tenantId: string) {
    return this.prisma.tataTertib.findMany({
      where: { tenantId, aktif: true },
      orderBy: { createdAt: 'desc' },
    });
  }

  async createTataTertib(tenantId: string, dto: CreateTataTertibDto) {
    return this.prisma.tataTertib.create({
      data: { tenantId, judul: dto.judul, isi: dto.isi },
    });
  }

  // ===== Rekam Medis =====
  async getRekamMedis(tenantId: string, santriId: string, user: RequestUser) {
    await this.assertSantri(tenantId, santriId);
    if (user.role === Role.WALI_SANTRI) {
      const allowed = await this.getAllowedSantriIdsForWali(tenantId, user.userId);
      if (!allowed.includes(santriId)) {
        throw new ForbiddenException('Anda tidak berhak melihat data santri ini.');
      }
    }
    const rekam = await this.prisma.rekamMedis.findFirst({
      where: { santriId, tenantId },
    });
    if (!rekam) {
      return {
        santriId,
        golonganDarah: null,
        alergi: null,
        riwayatPenyakit: null,
        tinggiBadan: null,
        beratBadan: null,
        catatanKhusus: null,
        kosong: true,
      };
    }
    return rekam;
  }

  async upsertRekamMedis(tenantId: string, santriId: string, dto: any) {
    await this.assertSantri(tenantId, santriId);
    const data = {
      golonganDarah: dto.golonganDarah ?? null,
      alergi: dto.alergi ?? null,
      riwayatPenyakit: dto.riwayatPenyakit ?? null,
      tinggiBadan: dto.tinggiBadan != null ? Number(dto.tinggiBadan) : null,
      beratBadan: dto.beratBadan != null ? Number(dto.beratBadan) : null,
      catatanKhusus: dto.catatanKhusus ?? null,
    };
    return this.prisma.rekamMedis.upsert({
      where: { santriId },
      create: { tenantId, santriId, ...data },
      update: data,
    });
  }
}