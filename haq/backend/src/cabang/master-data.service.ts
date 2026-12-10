import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { Role } from '@prisma/client';
import { PrismaService } from '../prisma/prisma.service';
import { RequestUser } from '../common/decorators/current-user.decorator';
import { bisaDiaktifkan } from '../common/tahun-ajaran.util';
import {
  CreateKelasDto,
  CreateMapelDto,
  CreateTahunAjaranDto,
  CreateUstadzDto,
  UpdateKelasDto,
  UpdateMapelDto,
  UpdateUstadzDto,
  CreateMengajarDto
} from './dto/master.dto';

@Injectable()
export class MasterDataService {
  constructor(private prisma: PrismaService) {}

  // ===== Ustadz / Pembina =====
  async findAllUstadz(tenantId: string, jenis?: string) {
    const list = await this.prisma.ustadz.findMany({
      where: { tenantId, ...(jenis ? { jenis: jenis as any } : {}) },
      include: { kelasDiampu: { select: { id: true, namaKelas: true } } },
      orderBy: { nama: 'asc' },
    });

    // Ustadz.userId tidak punya relasi Prisma, jadi akun diambil terpisah (1 query).
    const userIds = list.map((u) => u.userId).filter((x): x is string => !!x);
    const users = userIds.length
      ? await this.prisma.user.findMany({
          where: { id: { in: userIds }, tenantId },
          select: { id: true, email: true, status: true },
        })
      : [];
    const byId = new Map(users.map((u) => [u.id, u]));

    return list.map((u) => ({ ...u, akun: u.userId ? byId.get(u.userId) ?? null : null }));
  }

  createUstadz(tenantId: string, dto: CreateUstadzDto) {
    return this.prisma.ustadz.create({ data: { tenantId, ...dto } });
  }

  async updateUstadz(tenantId: string, id: string, dto: UpdateUstadzDto) {
    const found = await this.prisma.ustadz.findFirst({ where: { id, tenantId } });
    if (!found) throw new NotFoundException('Ustadz tidak ditemukan.');
    return this.prisma.ustadz.update({ where: { id }, data: dto });
  }

  async removeUstadz(tenantId: string, id: string) {
    const found = await this.prisma.ustadz.findFirst({ where: { id, tenantId } });
    if (!found) throw new NotFoundException('Ustadz tidak ditemukan.');
    await this.prisma.ustadz.delete({ where: { id } });
    return { message: 'Ustadz dihapus.' };
  }

  // ===== Kelas / Halaqah =====
  /**
   * Daftar kelas. Kalau `diampu` true dan yang login USTADZ, hanya kelas yang
   * ia menjadi wali kelasnya. Role lain / tanpa `diampu` = semua kelas (seperti semula).
   */
  async findAllKelas(tenantId: string, user?: RequestUser, diampu = false) {
    const where: any = { tenantId };

        if (diampu && user?.role === Role.USTADZ) {
      const ustadz = await this.prisma.ustadz.findFirst({
        where: { userId: user.userId, tenantId },
      });
      if (!ustadz) {
        where.id = '__none__';
      } else {
        const mengajar = await this.prisma.ustadzMengajar.findMany({
          where: { tenantId, ustadzId: ustadz.id },
          select: { kelasId: true },
        });
        where.OR = [
          { waliKelasId: ustadz.id },
          { id: { in: mengajar.map((m) => m.kelasId) } },
        ];
      }
    }

    return this.prisma.kelas.findMany({
      where,
      include: {
        waliKelas: { select: { id: true, nama: true } },
        tahunAjaran: { select: { id: true, nama: true } },
        _count: { select: { santris: true } },
      },
      orderBy: { tingkat: 'asc' },
    });
  }

  /** Pastikan ustadz yang dipilih sebagai wali kelas milik tenant yang sama. */
  private async cekWaliKelas(tenantId: string, waliKelasId?: string | null) {
    if (!waliKelasId) return;
    const ustadz = await this.prisma.ustadz.findFirst({ where: { id: waliKelasId, tenantId } });
    if (!ustadz) throw new NotFoundException('Ustadz untuk wali kelas tidak ditemukan.');
  }

  /** Tahun ajaran kelas: pilihan user (harus milik tenant) atau yang aktif. */
  private async resolveTahunAjaranId(tenantId: string, supplied?: string | null) {
    if (supplied) {
      const ta = await this.prisma.tahunAjaran.findFirst({
        where: { id: supplied, tenantId },
        select: { id: true },
      });
      if (!ta) throw new NotFoundException('Tahun ajaran tidak ditemukan.');
      return ta.id;
    }
    const aktif = await this.prisma.tahunAjaran.findFirst({
      where: { tenantId, aktif: true },
      select: { id: true },
      orderBy: { nama: 'desc' },
    });
    return aktif?.id ?? null;
  }

  async createKelas(tenantId: string, dto: CreateKelasDto) {
    await this.cekWaliKelas(tenantId, dto.waliKelasId);
    const tahunAjaranId = await this.resolveTahunAjaranId(tenantId, dto.tahunAjaranId);

    return this.prisma.kelas.create({
      data: { tenantId, ...dto, tahunAjaranId },
    });
  }

  async updateKelas(tenantId: string, id: string, dto: UpdateKelasDto) {
    const found = await this.prisma.kelas.findFirst({ where: { id, tenantId } });
    if (!found) throw new NotFoundException('Kelas tidak ditemukan.');
    await this.cekWaliKelas(tenantId, dto.waliKelasId);
    if (dto.tahunAjaranId) {
      dto.tahunAjaranId = await this.resolveTahunAjaranId(tenantId, dto.tahunAjaranId);
    }
    return this.prisma.kelas.update({ where: { id }, data: dto });
  }

  async removeKelas(tenantId: string, id: string) {
    const found = await this.prisma.kelas.findFirst({ where: { id, tenantId } });
    if (!found) throw new NotFoundException('Kelas tidak ditemukan.');
    await this.prisma.kelas.delete({ where: { id } });
    return { message: 'Kelas dihapus.' };
  }

  // ===== Mata Pelajaran =====
  findAllMapel(tenantId: string) {
    return this.prisma.mataPelajaran.findMany({
      where: { tenantId },
      orderBy: { namaMapel: 'asc' },
    });
  }

  createMapel(tenantId: string, dto: CreateMapelDto) {
    return this.prisma.mataPelajaran.create({ data: { tenantId, ...dto } });
  }

  async updateMapel(tenantId: string, id: string, dto: UpdateMapelDto) {
    const found = await this.prisma.mataPelajaran.findFirst({ where: { id, tenantId } });
    if (!found) throw new NotFoundException('Mapel tidak ditemukan.');
    return this.prisma.mataPelajaran.update({ where: { id }, data: dto });
  }

  async removeMapel(tenantId: string, id: string) {
    const found = await this.prisma.mataPelajaran.findFirst({ where: { id, tenantId } });
    if (!found) throw new NotFoundException('Mapel tidak ditemukan.');
    await this.prisma.mataPelajaran.delete({ where: { id } });
    return { message: 'Mapel dihapus.' };
  }

  // ===== Tahun Ajaran =====
  async findAllTahunAjaran(tenantId: string) {
    const list = await this.prisma.tahunAjaran.findMany({
      where: { tenantId },
      orderBy: { nama: 'desc' },
    });
    // `bisaDiaktifkan` dipakai UI untuk menonaktifkan tombol tahun depan.
    return list.map((ta) => ({
      ...ta,
      bisaDiaktifkan: bisaDiaktifkan(ta.nama),
    }));
  }

  async findTahunAjaranAktif(tenantId: string) {
  const ta = await this.prisma.tahunAjaran.findFirst({
    where: { tenantId, aktif: true },
    select: { id: true, nama: true },
    orderBy: { nama: 'desc' },
  });
  return ta ?? { id: null, nama: null };
}

async createTahunAjaran(tenantId: string, dto: CreateTahunAjaranDto) {
  // Tahun ajaran yang belum waktunya boleh dibuat, tetapi dipaksa tidak aktif.
  const aktif = (dto.aktif ?? true) && bisaDiaktifkan(dto.nama);

  if (!aktif) {
    return this.prisma.tahunAjaran.create({
      data: { tenantId, ...dto, aktif: false },
    });
  }

  // Kalau yang baru aktif, matikan yang lain supaya tetap hanya satu.
  const [, baru] = await this.prisma.$transaction([
    this.prisma.tahunAjaran.updateMany({ where: { tenantId }, data: { aktif: false } }),
    this.prisma.tahunAjaran.create({ data: { tenantId, ...dto, aktif: true } }),
  ]);
  return baru;
}
  async setTahunAjaranAktif(tenantId: string, id: string) {
    // Pastikan tahun ajaran dengan id ini memang milik tenant yang login —
    // tanpa cek ini, admin tenant lain bisa mengaktifkan tahun ajaran
    // milik tenant lain (celah kritis isolasi data, lihat PRD bagian 8).
    const milikTenant = await this.prisma.tahunAjaran.findFirst({
      where: { id, tenantId },
    });
    if (!milikTenant) throw new NotFoundException('Tahun ajaran tidak ditemukan.');

    // Tahun depan belum waktunya diaktifkan (boleh dibuat, tidak boleh aktif).
    if (!bisaDiaktifkan(milikTenant.nama)) {
      throw new BadRequestException(
        `Tahun ajaran "${milikTenant.nama}" belum waktunya diaktifkan.`,
      );
    }

    await this.prisma.$transaction([
      this.prisma.tahunAjaran.updateMany({
        where: { tenantId },
        data: { aktif: false },
      }),
      this.prisma.tahunAjaran.update({
        where: { id },
        data: { aktif: true },
      }),
    ]);
    return { message: 'Tahun ajaran aktif diperbarui.' };
  }

    // ===== Penugasan mengajar (Ustadz - Kelas - Mapel) =====
  async findMengajar(tenantId: string, ustadzId: string) {
    const ustadz = await this.prisma.ustadz.findFirst({
      where: { id: ustadzId, tenantId },
      select: { id: true },
    });
    if (!ustadz) throw new NotFoundException('Ustadz tidak ditemukan.');

    return this.prisma.ustadzMengajar.findMany({
      where: { tenantId, ustadzId },
      include: {
        kelas: { select: { id: true, namaKelas: true } },
        mapel: { select: { id: true, namaMapel: true } },
      },
      orderBy: { createdAt: 'asc' },
    });
  }

    /** Penugasan mengajar milik ustadz yang sedang login. */
  async findMengajarSaya(tenantId: string, user: RequestUser) {
    const ustadz = await this.prisma.ustadz.findFirst({
      where: { tenantId, userId: user.userId },
      select: { id: true },
    });
    if (!ustadz) return [];
    return this.prisma.ustadzMengajar.findMany({
      where: { tenantId, ustadzId: ustadz.id },
      select: { kelasId: true, mapelId: true },
    });
  }

  async addMengajar(tenantId: string, ustadzId: string, dto: CreateMengajarDto) {
    const [ustadz, kelas, mapel] = await Promise.all([
      this.prisma.ustadz.findFirst({ where: { id: ustadzId, tenantId }, select: { id: true } }),
      this.prisma.kelas.findFirst({ where: { id: dto.kelasId, tenantId }, select: { id: true } }),
      this.prisma.mataPelajaran.findFirst({ where: { id: dto.mapelId, tenantId }, select: { id: true } }),
    ]);
    if (!ustadz) throw new NotFoundException('Ustadz tidak ditemukan.');
    if (!kelas) throw new NotFoundException('Kelas tidak ditemukan di pondok ini.');
    if (!mapel) throw new NotFoundException('Mata pelajaran tidak ditemukan di pondok ini.');

    // upsert: menambah penugasan yang sama dua kali tidak error, hasilnya tetap satu baris
    return this.prisma.ustadzMengajar.upsert({
      where: {
        ustadzId_kelasId_mapelId: { ustadzId, kelasId: dto.kelasId, mapelId: dto.mapelId },
      },
      create: { tenantId, ustadzId, kelasId: dto.kelasId, mapelId: dto.mapelId },
      update: {},
      include: {
        kelas: { select: { id: true, namaKelas: true } },
        mapel: { select: { id: true, namaMapel: true } },
      },
    });
  }

  async removeMengajar(tenantId: string, id: string) {
    const row = await this.prisma.ustadzMengajar.findFirst({
      where: { id, tenantId },
      select: { id: true },
    });
    if (!row) throw new NotFoundException('Penugasan tidak ditemukan.');
    await this.prisma.ustadzMengajar.delete({ where: { id } });
    return { message: 'Penugasan dihapus.' };
  }
}