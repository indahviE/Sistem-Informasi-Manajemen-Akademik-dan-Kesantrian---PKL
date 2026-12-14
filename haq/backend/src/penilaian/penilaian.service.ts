import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { SimpanRemedialDto } from './dto/simpan-remedial.dto';
import { PrismaService } from '../prisma/prisma.service';
import { RequestUser } from '../common/decorators/current-user.decorator';
import {
  BukaKunciDto,
  CreateKelulusanDto,
  CreateRemedialDto,
  CreateUjianDto,
  GenerateRaporDto,
  InputNilaiUjianDto,
  UpdateKelulusanDto,
  UpdateRemedialDto,
  UpdateUjianDto,
} from './dto/penilaian.dto';
import {
  AbsensiStatus,
  AuditKategori,
  AuditTingkat,
  JenisNilai,
  NilaiUjian,
  PredikatKelulusan,
  Prisma,
  Role,
  SantriStatus,
  StatusKehadiranUjian,
  StatusRapor,
  StatusRemedial,
  Ujian,
} from '@prisma/client';

type Actor = { id: string | null; nama: string | null; role: string | null };

// Jenis ujian yang dibatasi penugasan + dicek duplikat
const JENIS_TERPUSAT = ['UTS', 'UAS'];

// Bobot nilai akhir rapor per mapel (jumlah harus 1). Sesuaikan dengan aturan pondok.
const BOBOT_HARIAN = 0.5;
const BOBOT_UJIAN = 0.5;

// Jenis di tabel Nilai yang dihitung sebagai nilai non-ujian pada rapor.
// Kalau ULANGAN di sini sama dengan ujian di layar Ujian, hapus agar tidak dobel.
const JENIS_NILAI_RAPOR: JenisNilai[] = [
  JenisNilai.HARIAN,
  JenisNilai.ULANGAN,
  JenisNilai.TAHFIDZ,
  JenisNilai.BAHASA_ARAB,
];

// Label periode ("2026/2027 - Ganjil") menjadi rentang tanggal.
// Ganjil = Juli-Desember tahun pertama, Genap = Januari-Juni tahun kedua.
// Format tidak dikenal = null (tidak menyaring).
function rentangPeriode(periode: string): { gte: Date; lt: Date } | null {
  const m = periode.match(/(\d{4})\s*\/\s*(\d{4})\s*-\s*(Ganjil|Genap)/i);
  if (!m) return null;
  const awal = Number(m[1]);
  const akhir = Number(m[2]);
  if (m[3].toLowerCase() === 'ganjil') {
    return { gte: new Date(Date.UTC(awal, 6, 1)), lt: new Date(Date.UTC(akhir, 0, 1)) };
  }
  return { gte: new Date(Date.UTC(akhir, 0, 1)), lt: new Date(Date.UTC(akhir, 6, 1)) };
}

// Kebalikan rentangPeriode: tanggal menjadi label periode ("2026/2027 - Ganjil").
function periodeDariTanggal(d: Date): string {
  const y = d.getUTCFullYear();
  return d.getUTCMonth() >= 6 ? `${y}/${y + 1} - Ganjil` : `${y - 1}/${y} - Genap`;
}


/**
 * Baca string tanggal dari klien sebagai waktu WIB bila tidak ada penanda zona.
 * Aplikasi mobile lama mengirim jam lokal tanpa "Z" (mis. 2026-11-30T15:30:00.000),
 * sedangkan server berjalan di UTC sehingga jam bergeser 7 jam.
 * String yang sudah memuat "Z" atau offset (+07:00) dipakai apa adanya.
 */
function parseWaktuWib(v: string): Date {
  const s = v.trim();
  if (/(Z|[+-]\d{2}:?\d{2})$/i.test(s)) return new Date(s);
  if (/^\d{4}-\d{2}-\d{2}$/.test(s)) return new Date(`${s}T00:00:00+07:00`);
  return new Date(`${s.replace(/\.\d+$/, '')}+07:00`);
}

// Hari ini menurut WIB, dalam format YYYY-MM-DD.
function hariIniWib(): string {
  return new Date(Date.now() + 7 * 60 * 60 * 1000).toISOString().slice(0, 10);
}

// Tanggal (WIB) dari string klien, dalam format YYYY-MM-DD.
function tanggalWib(v: string): string {
  return new Date(parseWaktuWib(v).getTime() + 7 * 60 * 60 * 1000).toISOString().slice(0, 10);
}

@Injectable()
export class PenilaianService {
  constructor(private prisma: PrismaService) {}

  // ===== HELPER =====
  private async assertSantri(tenantId: string, santriId: string) {
    const found = await this.prisma.santri.findFirst({ where: { id: santriId, tenantId } });
    if (!found) throw new NotFoundException('Santri tidak ditemukan di pondok ini.');
    return found;
  }

  // Dibuat toleran terhadap bentuk RequestUser (id / userId / sub). Rapikan setelah bentuk aslinya dipastikan.
  private actor(user?: RequestUser): Actor {
    const u = (user ?? {}) as any;
    return {
      id: u.id ?? u.userId ?? u.sub ?? null,
      nama: u.nama ?? u.name ?? null,
      role: u.role ?? null,
    };
  }

  private async penugasanUstadz(tenantId: string, actor: Actor) {
    if (!actor.id) return [];
    const ustadz = await this.prisma.ustadz.findFirst({
      where: { tenantId, userId: actor.id },
      select: { id: true },
    });
    if (!ustadz) return [];
    return this.prisma.ustadzMengajar.findMany({
      where: { tenantId, ustadzId: ustadz.id },
      select: { mapelId: true, kelasId: true },
    });
  }

  private async punyaPenugasan(
    tenantId: string,
    actor: Actor,
    mapelId?: string | null,
    kelasId?: string | null,
  ): Promise<boolean> {
    if (!mapelId || !kelasId) return false;
    const tugas = await this.penugasanUstadz(tenantId, actor);
    return tugas.some((t) => t.mapelId === mapelId && t.kelasId === kelasId);
  }

  private async assertTidakDuplikat(
    tenantId: string,
    jenis: string,
    mapelId: string,
    kelasId: string,
    kecualiId?: string,
  ) {
    const ada = await this.prisma.ujian.findFirst({
      where: { tenantId, jenis, mapelId, kelasId, ...(kecualiId ? { NOT: { id: kecualiId } } : {}) },
      include: {
        mapel: { select: { namaMapel: true } },
        kelas: { select: { namaKelas: true } },
      },
    });
    if (ada) {
      throw new ConflictException(
        `${jenis} ${ada.mapel?.namaMapel ?? ''} ${ada.kelas?.namaKelas ?? ''} sudah ada.`.replace(/\s+/g, ' '),
      );
    }
  }

  private async getUjianRingkas(tenantId: string, id: string): Promise<Ujian> {
    const ujian = await this.prisma.ujian.findFirst({ where: { id, tenantId } });
    if (!ujian) throw new NotFoundException('Ujian tidak ditemukan.');
    return ujian;
  }

  // KKM mengikuti mata pelajaran. Cadangan: KKM lama di ujian (untuk ujian tanpa mapel).
  private async getKkm(tenantId: string, ujian: Ujian): Promise<number> {
    if (ujian.mapelId) {
      const mapel = await this.prisma.mataPelajaran.findFirst({
        where: { id: ujian.mapelId, tenantId },
        select: { kkm: true },
      });
      if (mapel) return mapel.kkm;
    }
    return ujian.kkm ?? 75;
  }

  // Aturan pembimbing: nilai akhir = rata-rata (ujian + remedial), maksimal KKM.
  // Tuntas jika rata-rata >= KKM, selain itu belum tuntas.
  private hitungRemedial(awal: number, remedial: number, kkm: number) {
    const rata = (awal + remedial) / 2;
    return {
      nilaiAkhir: Math.min(rata, kkm),
      status: rata >= kkm ? StatusRemedial.TUNTAS : StatusRemedial.BELUM_TUNTAS,
    };
  }

  // Hak kelola ustadz mengikuti penugasan (mapel + kelas). Admin/Pimpinan bebas.
  // Ujian lama tanpa mapel/kelas: hanya pembuatnya.
  // SESUDAH
  private async assertBolehKelola(tenantId: string, ujian: Ujian, actor: Actor) {
    if (actor.role !== Role.USTADZ) return;
    if (ujian.mapelId && ujian.kelasId) {
      if (await this.punyaPenugasan(tenantId, actor, ujian.mapelId, ujian.kelasId)) return;
      throw new ForbiddenException('Anda tidak mengajar mapel ini di kelas tersebut.');
    }
    // Ujian "Semua kelas": boleh bila ia mengajar mapel itu di kelas mana pun
    if (ujian.mapelId && !ujian.kelasId) {
      const tugas = await this.penugasanUstadz(tenantId, actor);
      if (tugas.some((t) => t.mapelId === ujian.mapelId)) return;
      throw new ForbiddenException('Anda tidak mengajar mapel ini.');
    }
    if (ujian.dibuatOleh !== actor.id) {
      throw new ForbiddenException('Ujian ini dibuat oleh pengguna lain. Anda tidak bisa mengubah nilainya.');
    }
  }

  // Ujian "Semua kelas": ustadz hanya boleh menyentuh santri di kelas yang ia ajar untuk mapel itu.
  // Ujian per kelas sudah dijaga assertBolehKelola, jadi dilewati di sini.
  private async assertSantriDipegang(
    tenantId: string,
    ujian: Ujian,
    actor: Actor,
    santriIds: string[],
  ) {
    if (actor.role !== Role.USTADZ) return;
    if (!ujian.mapelId || ujian.kelasId) return;
    const tugas = await this.penugasanUstadz(tenantId, actor);
    const kelasIds = [...new Set(tugas.filter((t) => t.mapelId === ujian.mapelId).map((t) => t.kelasId))];
    const ids = [...new Set(santriIds)];
    const sah = await this.prisma.santri.count({
      where: { tenantId, id: { in: ids }, kelasId: { in: kelasIds } },
    });
    if (sah !== ids.length) {
      throw new ForbiddenException('Ada santri yang bukan di kelas yang Anda ajar untuk mapel ini.');
    }
  }

  // Kelas yang boleh dilihat ustadz pada ujian "Semua kelas".
  // null = tanpa batas (admin/pimpinan, atau ujian yang sudah per kelas).
  private async kelasDipegang(tenantId: string, ujian: Ujian, actor: Actor): Promise<string[] | null> {
    if (actor.role !== Role.USTADZ) return null;
    if (!ujian.mapelId || ujian.kelasId) return null;
    const tugas = await this.penugasanUstadz(tenantId, actor);
    return [...new Set(tugas.filter((t) => t.mapelId === ujian.mapelId).map((t) => t.kelasId))];
  }

  // Kunci / buka kunci ujian "Semua kelas" mencakup santri kelas lain, jadi hanya Admin/Pimpinan.
  private assertBolehKunci(ujian: Ujian, actor: Actor) {
    if (actor.role === Role.USTADZ && ujian.mapelId && !ujian.kelasId) {
      throw new ForbiddenException('Ujian untuk semua kelas hanya bisa dikunci oleh Admin.');
    }
  }

  private assertTerbuka(ujian: Ujian) {    if (ujian.dikunciPada) {
      throw new ConflictException(
        'Nilai ujian ini sudah dikunci. Buka kunci terlebih dahulu (alasan wajib diisi) jika perlu perbaikan.',
      );
    }
  }

  // Nilai susulan masuk = santri yang sebelumnya sakit/izin/alpa (nilai masih kosong),
  // sekarang diisi nilainya dengan status HADIR.
  private adalahSusulanMasuk(lama: NilaiUjian | null, item: InputNilaiUjianDto): boolean {
    if (!lama) return false;
    const statusBaru = item.status ?? StatusKehadiranUjian.HADIR;
    return (
      lama.status !== StatusKehadiranUjian.HADIR &&
      lama.nilai === null &&
      statusBaru === StatusKehadiranUjian.HADIR &&
      item.nilai !== undefined &&
      item.nilai !== null
    );
  }

  // Saat ujian terkunci, input nilai hanya boleh berupa nilai susulan.
  // Mengubah nilai lain tetap harus lewat buka kunci (alasan wajib diisi).
  private async assertBolehInput(tenantId: string, ujian: Ujian, items: InputNilaiUjianDto[]) {
    if (!ujian.dikunciPada) return;
    const lamaList = await this.prisma.nilaiUjian.findMany({
      where: { ujianId: ujian.id, tenantId, santriId: { in: items.map((i) => i.santriId) } },
    });
    const lamaMap = new Map(lamaList.map((n) => [n.santriId, n]));
    const ditolak = items.filter((i) => !this.adalahSusulanMasuk(lamaMap.get(i.santriId) ?? null, i));
    if (ditolak.length > 0) {
      throw new ConflictException(
        'Nilai ujian ini sudah dikunci. Saat terkunci hanya nilai susulan (santri yang sebelumnya sakit/izin/alpa) yang boleh diisi. Untuk mengubah nilai lain, buka kunci terlebih dahulu (alasan wajib diisi).',
      );
    }
  }

  // Saat ujian terkunci, remedial hanya boleh dibuat/diisi untuk santri hasil susulan,
  // yaitu nilainya masuk SETELAH ujian dikunci (satu-satunya input yang diizinkan saat terkunci).
  private assertRemedialBolehSaatTerkunci(ujian: Ujian, nilaiUtama: NilaiUjian | null) {
    if (!ujian.dikunciPada) return;
    if (nilaiUtama && nilaiUtama.updatedAt > ujian.dikunciPada) return;
    this.assertTerbuka(ujian);
  }

  private async assertUjianTerbukaById(tenantId: string, ujianId?: string | null) {
    if (!ujianId) return;
    const ujian = await this.prisma.ujian.findFirst({ where: { id: ujianId, tenantId } });
    if (ujian) this.assertTerbuka(ujian);
  }

// Hak kelola remedial. Dengan ujian: ikut aturan ujian. Tanpa ujian (data lama/yatim):
// ustadz hanya boleh bila ia mengajar mapel remedial itu di kelas si santri.
private async assertBolehKelolaRemedial(
  tenantId: string,
  rem: { ujianId: string | null; mapelId: string | null; santriId: string },
  actor: Actor,
) {
  if (actor.role !== Role.USTADZ) return;
  if (rem.ujianId) {
    const ujian = await this.prisma.ujian.findFirst({ where: { id: rem.ujianId, tenantId } });
    if (!ujian) throw new NotFoundException('Ujian remedial tidak ditemukan.');
    await this.assertBolehKelola(tenantId, ujian, actor);
    await this.assertSantriDipegang(tenantId, ujian, actor, [rem.santriId]);
    return;
  }
  const santri = await this.prisma.santri.findFirst({
    where: { id: rem.santriId, tenantId },
    select: { kelasId: true },
  });
  if (!(await this.punyaPenugasan(tenantId, actor, rem.mapelId, santri?.kelasId))) {
    throw new ForbiddenException('Anda tidak mengajar mapel ini di kelas santri tersebut.');
  }
}

    // Kelas yang dijadikan wali kelas oleh ustadz ini.
  private async kelasWaliSaya(tenantId: string, actor: Actor): Promise<string[]> {
    const ustadz = await this.prisma.ustadz.findFirst({
      where: { tenantId, userId: actor.id ?? '__none__' },
      select: { id: true },
    });
    if (!ustadz) return [];
    const kelas = await this.prisma.kelas.findMany({
      where: { tenantId, waliKelasId: ustadz.id },
      select: { id: true },
    });
    return kelas.map((k) => k.id);
  }

  // Ustadz hanya boleh menyentuh rapor santri di kelas yang ia jadi wali kelasnya.
  private async assertWaliKelasSantri(
    tenantId: string,
    santri: { kelasId: string | null },
    actor: Actor,
  ) {
    if (actor.role !== Role.USTADZ) return;
    const kelasIds = await this.kelasWaliSaya(tenantId, actor);
    if (!santri.kelasId || !kelasIds.includes(santri.kelasId)) {
      throw new ForbiddenException('Anda bukan wali kelas santri ini.');
    }
  }

    // Id WaliSantri milik user ini (untuk membatasi wali ke anaknya).
  private async waliIdsSaya(tenantId: string, actor: Actor): Promise<string[]> {
    if (!actor.id) return [];
    const wali = await this.prisma.waliSantri.findMany({
      where: { tenantId, userId: actor.id },
      select: { id: true },
    });
    return wali.map((w) => w.id);
  }

  private audit(
    tenantId: string,
    actor: Actor,
    action: string,
    ujianId: string,
    judul: string,
    deskripsi: string,
    data?: Record<string, unknown>,
    tingkat: AuditTingkat = AuditTingkat.INFO,
  ): Prisma.AuditLogUncheckedCreateInput {
    return {
      tenantId,
      userId: actor.id,
      userNama: actor.nama,
      userRole: actor.role,
      action,
      entity: 'Ujian',
      entityId: ujianId,
      kategori: AuditKategori.DATA,
      tingkat,
      judul,
      deskripsi,
      data: data as Prisma.InputJsonValue | undefined,
    };
  }

  private normalisasiNilai(item: InputNilaiUjianDto): { status: StatusKehadiranUjian; nilai: number | null } {
    const status = item.status ?? StatusKehadiranUjian.HADIR;
    if (status === StatusKehadiranUjian.HADIR) {
    if (item.nilai === undefined || item.nilai === null) {
      throw new BadRequestException('Nilai wajib diisi untuk santri yang hadir.');
    }
    if (Number.isNaN(item.nilai) || item.nilai < 0 || item.nilai > 100) {
      throw new BadRequestException('Nilai harus antara 0 sampai 100.');
    }
    return { status, nilai: item.nilai };
  }
    // SAKIT / IZIN / ALPA: tidak ada nilai (jalur ujian susulan, bukan "di bawah KKM")
    return { status, nilai: null };
  }

    private assertTanggalUjianValid(tanggal?: string | null) {
    if (!tanggal) return;
    if (Number.isNaN(parseWaktuWib(tanggal).getTime())) {
      throw new BadRequestException('Format tanggal ujian tidak valid.');
    }
    if (tanggalWib(tanggal) < hariIniWib()) {
      throw new BadRequestException('Tanggal ujian tidak boleh sebelum hari ini.');
    }
  }

  // ===== UJIAN =====
  async findAllUjian(
    tenantId: string,
    kelasId?: string,
    user?: RequestUser,
    hanyaSaya = false,
  ) {
    const actor = this.actor(user);

    let batasan: Prisma.UjianWhereInput = {};
    if (actor.role === Role.USTADZ) {
      // Ustadz: hanya ujian sesuai penugasannya (+ ujian lama buatannya sendiri)
      const tugas = await this.penugasanUstadz(tenantId, actor);
      batasan = {
        OR: [
          ...tugas.map((t) => ({ mapelId: t.mapelId, kelasId: t.kelasId })),
          // Ujian "Semua kelas" untuk mapel yang ia ajar (di kelas mana pun)
          ...[...new Set(tugas.map((t) => t.mapelId))].map((mapelId) => ({
            mapelId,
            kelasId: null,
          })),
          { dibuatOleh: actor.id },
        ],
      };
    } else if (hanyaSaya && actor.id) {
      batasan = { OR: [{ dibuatOleh: actor.id }, { dibuatOleh: null }] };
    }

    const list = await this.prisma.ujian.findMany({
      where: {
        tenantId,
        ...(kelasId ? { kelasId } : {}),
        ...batasan,
      },
      include: {
        mapel: { select: { id: true, namaMapel: true, kkm: true } },
        kelas: { select: { id: true, namaKelas: true } },
        _count: { select: { nilais: true } },
      },
      orderBy: { createdAt: 'desc' },
    });

    // Ustadz pada ujian "Semua kelas": peserta dan progres hanya dihitung dari kelas yang ia ajar.
    // Penugasan diambil sekali di luar loop.
    const tugas = actor.role === Role.USTADZ ? await this.penugasanUstadz(tenantId, actor) : [];
    const kelasUntuk = (u: Ujian): string[] | null => {
      if (actor.role !== Role.USTADZ || !u.mapelId || u.kelasId) return null;
      return [...new Set(tugas.filter((t) => t.mapelId === u.mapelId).map((t) => t.kelasId))];
    };
    const batasPerUjian = new Map(list.map((u) => [u.id, kelasUntuk(u)]));

    // jumlah santri aktif per kelas (kelas ujian per kelas + kelas yang dipegang ustadz)
    const kelasIds = [
      ...new Set([
        ...list.map((u) => u.kelasId).filter(Boolean),
        ...[...batasPerUjian.values()].flatMap((k) => k ?? []),
      ]),
    ] as string[];
    const grup = kelasIds.length
      ? await this.prisma.santri.groupBy({
          by: ['kelasId'],
          where: { tenantId, status: SantriStatus.AKTIF, kelasId: { in: kelasIds } },
          _count: { _all: true },
        })
      : [];
    const perKelas = new Map(grup.map((g) => [g.kelasId, g._count._all]));

    // ujian "Semua kelas" untuk admin/pimpinan = seluruh santri aktif di pondok
    const butuhSemua = list.some((u) => !u.kelasId && !batasPerUjian.get(u.id));
    const totalSemua = butuhSemua
      ? await this.prisma.santri.count({ where: { tenantId, status: SantriStatus.AKTIF } })
      : 0;

    // "Sudah dinilai" = hadir dan nilainya terisi (sakit/izin/alpa menunggu susulan, belum terhitung).
    const hanyaBernilai: Prisma.NilaiUjianWhereInput = {
      status: StatusKehadiranUjian.HADIR,
      nilai: { not: null },
    };
    const dinilaiPerUjian = new Map<string, number>();

    // Ujian tanpa batas kelas: cukup satu groupBy
    const idBebas = list.filter((u) => !batasPerUjian.get(u.id)).map((u) => u.id);
    if (idBebas.length) {
      const grupNilai = await this.prisma.nilaiUjian.groupBy({
        by: ['ujianId'],
        where: { tenantId, ujianId: { in: idBebas }, ...hanyaBernilai },
        _count: { _all: true },
      });
      for (const g of grupNilai) dinilaiPerUjian.set(g.ujianId, g._count._all);
    }

    // Ujian "Semua kelas" untuk ustadz: hitung hanya dari kelas yang ia ajar (satu query)
    const idDibatasi = list.filter((u) => batasPerUjian.get(u.id)).map((u) => u.id);
    if (idDibatasi.length) {
      const barisNilai = await this.prisma.nilaiUjian.findMany({
        where: { tenantId, ujianId: { in: idDibatasi }, ...hanyaBernilai },
        select: { ujianId: true, santri: { select: { kelasId: true } } },
      });
      for (const b of barisNilai) {
        const batas = batasPerUjian.get(b.ujianId);
        if (batas && b.santri.kelasId && batas.includes(b.santri.kelasId)) {
          dinilaiPerUjian.set(b.ujianId, (dinilaiPerUjian.get(b.ujianId) ?? 0) + 1);
        }
      }
    }

    // Nama pembuat: dibuatOleh hanya berisi userId, jadi cari namanya sekali untuk semua ujian
    const pembuatIds = [...new Set(list.map((u) => u.dibuatOleh).filter((x): x is string => !!x))];
    const pembuatUsers = pembuatIds.length
      ? await this.prisma.user.findMany({
          where: { id: { in: pembuatIds }, tenantId },
          select: { id: true, nama: true },
        })
      : [];
    const namaPembuat = new Map(pembuatUsers.map((p) => [p.id, p.nama]));

    return list.map((u) => {
      const batas = batasPerUjian.get(u.id);
      const totalSantri = u.kelasId
        ? perKelas.get(u.kelasId) ?? 0
        : batas
          ? batas.reduce((s, k) => s + (perKelas.get(k) ?? 0), 0)
          : totalSemua;
      return {
        ...u,
        // Jumlah yang benar-benar sudah bernilai (bukan sekadar punya baris nilai)
        _count: { ...u._count, nilais: dinilaiPerUjian.get(u.id) ?? 0 },
        // KKM efektif: ikut mata pelajaran (cadangan: KKM lama di ujian)
        kkm: u.mapel?.kkm ?? u.kkm,
        terkunci: !!u.dikunciPada,
        totalSantri,
        dibuatOlehNama: u.dibuatOleh ? namaPembuat.get(u.dibuatOleh) ?? null : null,
      };
    });
  }

  // Mapel + kelas yang boleh dipilih di form ujian.
  // dibatasi=false (admin/pimpinan) berarti semua pilihan boleh.
  async penugasanSaya(tenantId: string, user?: RequestUser) {
    const actor = this.actor(user);
    if (actor.role !== Role.USTADZ) return { dibatasi: false, items: [] };
    const ustadz = await this.prisma.ustadz.findFirst({
      where: { tenantId, userId: actor.id ?? '__none__' },
      select: { id: true },
    });
    if (!ustadz) return { dibatasi: true, items: [] };
    const items = await this.prisma.ustadzMengajar.findMany({
      where: { tenantId, ustadzId: ustadz.id },
      select: {
        mapel: { select: { id: true, namaMapel: true, kkm: true } },
        kelas: { select: { id: true, namaKelas: true } },
      },    
    });
    return { dibatasi: true, items };
  }

  async getUjian(tenantId: string, id: string, user?: RequestUser) {
    const actor = this.actor(user);
    const ujian = await this.prisma.ujian.findFirst({
      where: { id, tenantId },
      include: {
        mapel: { select: { id: true, namaMapel: true, kkm: true } },
        kelas: { select: { id: true, namaKelas: true } },
        nilais: {
          include: { santri: { select: { id: true, nama: true, nis: true, kelasId: true } } },
          orderBy: { createdAt: 'asc' },
        },
      },
    });
    if (!ujian) throw new NotFoundException('Ujian tidak ditemukan.');
    await this.assertBolehKelola(tenantId, ujian, actor);

    // Ustadz pada ujian "Semua kelas": hanya santri di kelas yang ia ajar
    const kelasIds = await this.kelasDipegang(tenantId, ujian, actor);
    const nilais = kelasIds
      ? ujian.nilais.filter((n) => n.santri.kelasId && kelasIds.includes(n.santri.kelasId))
      : ujian.nilais;

    // Ustadz pada ujian "Semua kelas": daftar peserta hanya santri aktif di kelas yang ia ajar
    const santris = kelasIds
      ? await this.prisma.santri.findMany({
          where: { tenantId, status: SantriStatus.AKTIF, kelasId: { in: kelasIds } },
          select: {
            id: true,
            nama: true,
            nis: true,
            status: true,
            kelasId: true,
            kelas: { select: { id: true, namaKelas: true } },
          },
          orderBy: { nama: 'asc' },
        })
      : undefined;

    const pembuat = ujian.dibuatOleh
      ? await this.prisma.user.findFirst({
          where: { id: ujian.dibuatOleh, tenantId },
          select: { nama: true },
        })
      : null;

    return {
      ...ujian,
      dibuatOlehNama: pembuat?.nama ?? null,
      nilais,
      ...(santris ? { santris } : {}),
      // KKM efektif: ikut mata pelajaran (cadangan: KKM lama di ujian)
      kkm: ujian.mapel?.kkm ?? ujian.kkm,
      terkunci: !!ujian.dikunciPada,
      bolehKunci: !(actor.role === Role.USTADZ && ujian.mapelId && !ujian.kelasId),
    };
  }

  async createUjian(tenantId: string, dto: CreateUjianDto, user?: RequestUser) {
    const actor = this.actor(user);
    this.assertTanggalUjianValid(dto.tanggal);
    const terpusat = JENIS_TERPUSAT.includes((dto.jenis ?? '').toUpperCase());

    if (terpusat && actor.role === Role.USTADZ) {
      if (!dto.mapelId || !dto.kelasId) {
        throw new BadRequestException('Untuk UTS/UAS, mapel dan kelas wajib dipilih.');
      }
      if (!(await this.punyaPenugasan(tenantId, actor, dto.mapelId, dto.kelasId))) {
        throw new ForbiddenException('Anda tidak mengajar mapel ini di kelas tersebut.');
      }
    }
    if (terpusat && dto.mapelId && dto.kelasId) {
      await this.assertTidakDuplikat(tenantId, dto.jenis as string, dto.mapelId, dto.kelasId);
    }

    return this.prisma.ujian.create({
      data: {
        tenantId,
        nama: dto.nama,
        jenis: dto.jenis ?? 'ULANGAN',
        mapelId: dto.mapelId ?? null,
        kelasId: dto.kelasId ?? null,
        tanggal: dto.tanggal ? new Date(dto.tanggal) : null,
        periode: periodeDariTanggal(dto.tanggal ? new Date(dto.tanggal) : new Date()),
        durasiMenit: dto.durasiMenit ?? null,
        kkm: dto.kkm ?? 75,
        dibuatOleh: actor.id,
      },
      include: {
        mapel: { select: { id: true, namaMapel: true } },
        kelas: { select: { id: true, namaKelas: true } },
      },
    });
  }

  async updateUjian(tenantId: string, id: string, dto: UpdateUjianDto, user?: RequestUser) {
    const actor = this.actor(user);
    const found = await this.getUjianRingkas(tenantId, id);
    await this.assertBolehKelola(tenantId, found, actor);
    this.assertTerbuka(found);
    this.assertTanggalUjianValid(dto.tanggal);

    const mapelBaru = dto.mapelId ?? found.mapelId;
    const kelasBaru = dto.kelasId ?? found.kelasId;
    const jenisBaru = dto.jenis ?? found.jenis;
    const terpusat = JENIS_TERPUSAT.includes((jenisBaru ?? '').toUpperCase());
    if (terpusat && actor.role === Role.USTADZ && (dto.mapelId || dto.kelasId || dto.jenis)) {
      if (!(await this.punyaPenugasan(tenantId, actor, mapelBaru, kelasBaru))) {
        throw new ForbiddenException('Anda tidak mengajar mapel ini di kelas tersebut.');
      }
    }
    if (terpusat && mapelBaru && kelasBaru) {
      await this.assertTidakDuplikat(tenantId, jenisBaru, mapelBaru, kelasBaru, id);
    }

    return this.prisma.ujian.update({
      where: { id },
      data: {
        nama: dto.nama,
        jenis: dto.jenis,
        mapelId: dto.mapelId ?? undefined,
        kelasId: dto.kelasId ?? undefined,
        tanggal: dto.tanggal ? new Date(dto.tanggal) : undefined,
        periode: dto.tanggal ? periodeDariTanggal(new Date(dto.tanggal)) : undefined,
        durasiMenit: dto.durasiMenit,
        kkm: dto.kkm,
      },
    });
  }

  async removeUjian(tenantId: string, id: string, user?: RequestUser) {
    const actor = this.actor(user);
    const found = await this.getUjianRingkas(tenantId, id);
    await this.assertBolehKelola(tenantId, found, actor);
    this.assertTerbuka(found);
    await this.prisma.nilaiUjian.deleteMany({ where: { ujianId: id } });
    await this.prisma.remedial.updateMany({ where: { ujianId: id }, data: { ujianId: null } });
    return this.prisma.ujian.delete({ where: { id } });
  }

  // ===== KUNCI & BUKA KUNCI =====
  async kunciUjian(tenantId: string, ujianId: string, user?: RequestUser) {
    const actor = this.actor(user);
    const ujian = await this.getUjianRingkas(tenantId, ujianId);
    
    await this.assertBolehKelola(tenantId, ujian, actor);
    this.assertBolehKunci(ujian, actor);
    if (ujian.dikunciPada) throw new ConflictException('Nilai ujian ini sudah dikunci.');
    const nilais = await this.prisma.nilaiUjian.findMany({ where: { ujianId, tenantId } });
    if (nilais.length === 0) throw new BadRequestException('Belum ada nilai yang diinput untuk ujian ini.');

    // Semua santri aktif yang menjadi peserta (satu kelas, atau seluruh pondok bila "Semua kelas")
    // harus punya nilai atau keterangan kehadiran (sakit/izin/alpa)
    const aktif = await this.prisma.santri.findMany({
      where: {
        tenantId,
        status: SantriStatus.AKTIF,
        ...(ujian.kelasId ? { kelasId: ujian.kelasId } : {}),
      },
      select: { id: true, nama: true },
    });
    const sudah = new Set(nilais.map((n) => n.santriId));
    const kosong = aktif.filter((s) => !sudah.has(s.id));
    if (kosong.length > 0) {
      const contoh = kosong.slice(0, 5).map((s) => s.nama).join(', ');
      throw new BadRequestException(
        `${kosong.length} santri belum punya nilai atau keterangan kehadiran: ${contoh}${kosong.length > 5 ? ', dst.' : ''}.`,
      );
    }

    // Remedial yang sudah dijadwalkan harus sudah diisi nilai perbaikannya
    const remedials = await this.prisma.remedial.findMany({ where: { tenantId, ujianId } });
    const belumSelesai = remedials.filter((r) => r.nilaiRemedial === null).length;
    if (belumSelesai > 0) {
      throw new BadRequestException(
        `${belumSelesai} remedial belum diisi nilai perbaikannya. Isi nilainya, atau hapus remedial yang tidak jadi dilaksanakan.`,
      );
    }

    const kkm = await this.getKkm(tenantId, ujian);
    const hadir = nilais.filter((n) => n.status === StatusKehadiranUjian.HADIR && n.nilai !== null);
    const dibawahKkm = hadir.filter((n) => (n.nilai as number) < kkm);
    const idRemedial = new Set(remedials.map((r) => r.santriId));
    const ringkasan = {
      kkm,
      totalPeserta: nilais.length,
      tuntasLangsung: hadir.length - dibawahKkm.length,
      dibawahKkm: dibawahKkm.length,
      ikutRemedial: dibawahKkm.filter((n) => idRemedial.has(n.santriId)).length,
      tanpaRemedial: dibawahKkm.filter((n) => !idRemedial.has(n.santriId)).length,
      perluSusulan: nilais.length - hadir.length,
    };

    const sekarang = new Date();
    const [updated] = await this.prisma.$transaction([
      this.prisma.ujian.update({
        where: { id: ujianId },
        data: { dikunciPada: sekarang, dikunciOleh: actor.id },
      }),
      this.prisma.auditLog.create({
        data: this.audit(
          tenantId,
          actor,
          'UJIAN_KUNCI',
          ujianId,
          'Nilai ujian dikunci',
          `Nilai ujian "${ujian.nama}" dikunci.`,
          ringkasan,
        ),
      }),
    ]);
    return { ...updated, terkunci: true, ringkasan };
  }

  async bukaKunciUjian(tenantId: string, ujianId: string, dto: BukaKunciDto, user?: RequestUser) {
    const actor = this.actor(user);
    const ujian = await this.getUjianRingkas(tenantId, ujianId);
    // SESUDAH
    await this.assertBolehKelola(tenantId, ujian, actor);
    this.assertBolehKunci(ujian, actor);
    if (!ujian.dikunciPada) throw new ConflictException('Nilai ujian ini belum dikunci.');

    const alasan = dto.alasan.trim();
    if (alasan.length < 10) throw new BadRequestException('Alasan buka kunci minimal 10 karakter.');

    // Jika nilai sudah masuk rapor yang terbit, hanya Admin/Pimpinan yang boleh membuka kunci
    const periodeUjian = ujian.periode ?? periodeDariTanggal(ujian.tanggal ?? ujian.createdAt);
    if (periodeUjian) {
      const peserta = await this.prisma.nilaiUjian.findMany({
        where: { ujianId, tenantId },
        select: { santriId: true },
      });
      const raporTerbit = await this.prisma.rapor.count({
        where: {
          tenantId,
          periode: periodeUjian,
          status: StatusRapor.TERBIT,
          santriId: { in: peserta.map((p) => p.santriId) },
        },
      });
      if (raporTerbit > 0 && actor.role !== Role.ADMIN && actor.role !== Role.PIMPINAN) {
        throw new ForbiddenException('Nilai sudah masuk rapor yang terbit. Hanya Admin atau Pimpinan yang bisa membuka kunci.');
      }
    }

    const [updated] = await this.prisma.$transaction([
      this.prisma.ujian.update({
        where: { id: ujianId },
        data: { dikunciPada: null, dikunciOleh: null },
      }),
      this.prisma.auditLog.create({
        data: this.audit(
          tenantId,
          actor,
          'UJIAN_BUKA_KUNCI',
          ujianId,
          'Kunci nilai ujian dibuka',
          `Kunci nilai ujian "${ujian.nama}" dibuka. Alasan: ${alasan}`,
          {
            alasan,
            dikunciPadaSebelumnya: ujian.dikunciPada.toISOString(),
            dikunciOlehSebelumnya: ujian.dikunciOleh,
          },
          AuditTingkat.WARNING,
        ),
      }),
    ]);
    return { ...updated, terkunci: false };
  }

  // ===== NILAI UJIAN =====
  async listNilaiUjian(tenantId: string, ujianId: string, user?: RequestUser) {
    const actor = this.actor(user);
    const ujian = await this.getUjianRingkas(tenantId, ujianId);
    await this.assertBolehKelola(tenantId, ujian, actor);
    const kelasIds = await this.kelasDipegang(tenantId, ujian, actor);
    return this.prisma.nilaiUjian.findMany({
      where: { ujianId, tenantId, ...(kelasIds ? { santri: { kelasId: { in: kelasIds } } } : {}) },
      include: { santri: { select: { id: true, nama: true, nis: true, kelas: { select: { namaKelas: true } } } } },
      orderBy: { santri: { nama: 'asc' } },
    });
  }

private async simpanNilai(
  tx: Prisma.TransactionClient,
  tenantId: string,
  ujian: Ujian,
  dto: InputNilaiUjianDto,
  actor: Actor,
  kkm: number,
) {
  const { status, nilai } = this.normalisasiNilai(dto);
  const ujianId = ujian.id;
  const lama = await tx.nilaiUjian.findUnique({
    where: { ujianId_santriId: { ujianId, santriId: dto.santriId } },
  });
  const berubah = !!lama && (lama.nilai !== nilai || lama.status !== status);
  const susulan = this.adalahSusulanMasuk(lama, dto);

  const hasil = await tx.nilaiUjian.upsert({
            where: { ujianId_santriId: { ujianId, santriId: dto.santriId } },
        create: {
          tenantId,
          ujianId,
          santriId: dto.santriId,
          nilai,
          status,
          catatan: dto.catatan,
          inputOleh: actor.id,
        },
        update: { nilai, status, catatan: dto.catatan, inputOleh: actor.id },
        include: { santri: { select: { id: true, nama: true, nis: true } } },
      });

      if (lama && berubah) {
        const terkunci = !!ujian.dikunciPada;
        await tx.auditLog.create({
          data: this.audit(
            tenantId,
            actor,
            susulan ? 'NILAI_SUSULAN_MASUK' : 'NILAI_UJIAN_UBAH',
            ujianId,
            susulan ? 'Nilai susulan diinput' : 'Nilai ujian diubah',
            susulan
              ? `Nilai susulan ${hasil.santri.nama} pada ujian "${ujian.nama}" diinput${terkunci ? ' (saat nilai terkunci)' : ''}.`
              : `Nilai ${hasil.santri.nama} pada ujian "${ujian.nama}" diubah.`,
            {
              santriId: dto.santriId,
              lama: { nilai: lama.nilai, status: lama.status },
              baru: { nilai, status },
              terkunci,
            },
          ),
        });

        // Jaga agar remedial santri ini tetap sinkron dengan nilai ujian terbaru
        if (nilai !== null) {
          const rem = await tx.remedial.findUnique({
            where: { ujianId_santriId: { ujianId, santriId: dto.santriId } },
          });
          if (rem) {
            if (rem.nilaiRemedial === null) {
              if (nilai >= kkm) {
                // Nilai sudah mencapai KKM dan remedial belum dinilai,
                // jadi remedial tidak diperlukan lagi.
                await tx.remedial.delete({ where: { id: rem.id } });
              } else {
                await tx.remedial.update({ where: { id: rem.id }, data: { nilaiAwal: nilai } });
              }
            } else if (nilai < kkm) {
              // Remedial sudah dinilai: hitung ulang nilai akhir dan statusnya
              const hitung = this.hitungRemedial(nilai, rem.nilaiRemedial, kkm);
              await tx.remedial.update({
                where: { id: rem.id },
                data: {
                  nilaiAwal: nilai,
                  nilaiAkhir: hitung.nilaiAkhir,
                  status: hitung.status,
                  hasil: hitung.status,
                },
              });
            }
          }
        }
      }
      return hasil;
  }

  async inputNilaiUjian(tenantId: string, ujianId: string, dto: InputNilaiUjianDto, user?: RequestUser) {
    const actor = this.actor(user);
    const ujian = await this.getUjianRingkas(tenantId, ujianId);
    await this.assertBolehKelola(tenantId, ujian, actor);
    await this.assertSantri(tenantId, dto.santriId);
    await this.assertSantriDipegang(tenantId, ujian, actor, [dto.santriId]);
    await this.assertBolehInput(tenantId, ujian, [dto]);
    const kkm = await this.getKkm(tenantId, ujian);
    return this.prisma.$transaction((tx) => this.simpanNilai(tx, tenantId, ujian, dto, actor, kkm));  }

  async inputNilaiUjianBulk(tenantId: string, ujianId: string, items: InputNilaiUjianDto[], user?: RequestUser) {
    const actor = this.actor(user);
    const ujian = await this.getUjianRingkas(tenantId, ujianId);
    await this.assertBolehKelola(tenantId, ujian, actor);

    // Validasi semua item dulu supaya tidak ada yang tersimpan separuh jalan
    items.forEach((item, i) => {
      try {
        this.normalisasiNilai(item);
      } catch (e) {
        throw new BadRequestException(`Baris ${i + 1}: ${(e as Error).message}`);
      }
    });
    const ids = [...new Set(items.map((i) => i.santriId))];
    const ditemukan = await this.prisma.santri.count({ where: { tenantId, id: { in: ids } } });
    if (ditemukan !== ids.length) throw new NotFoundException('Ada santri yang tidak ditemukan di pondok ini.');
    await this.assertSantriDipegang(tenantId, ujian, actor, ids);

    // Saat terkunci, semua item harus berupa nilai susulan; kalau ada satu saja yang bukan, seluruhnya ditolak
    await this.assertBolehInput(tenantId, ujian, items);

// KKM diambil sekali, lalu semua item disimpan dalam satu transaksi:
// kalau satu gagal, seluruhnya dibatalkan.
const kkm = await this.getKkm(tenantId, ujian);
return this.prisma.$transaction(
  async (tx) => {
    const hasil = [];
    for (const item of items) {
      hasil.push(await this.simpanNilai(tx, tenantId, ujian, item, actor, kkm));
    }
    return hasil;
  },
  { timeout: 30000 },
);
  }

  async removeNilaiUjian(tenantId: string, ujianId: string, nilaiId: string, user?: RequestUser) {
    const actor = this.actor(user);
    const ujian = await this.getUjianRingkas(tenantId, ujianId);
    await this.assertBolehKelola(tenantId, ujian, actor);
    this.assertTerbuka(ujian);
    const found = await this.prisma.nilaiUjian.findFirst({
      where: { id: nilaiId, ujianId, tenantId },
      include: { santri: { select: { nama: true } } },
    });
    if (!found) throw new NotFoundException('Nilai tidak ditemukan.');
    await this.assertSantriDipegang(tenantId, ujian, actor, [found.santriId]);

    const [deleted] = await this.prisma.$transaction([
      this.prisma.nilaiUjian.delete({ where: { id: nilaiId } }),
      this.prisma.auditLog.create({
        data: this.audit(
          tenantId,
          actor,
          'NILAI_UJIAN_HAPUS',
          ujianId,
          'Nilai ujian dihapus',
          `Nilai ${found.santri.nama} pada ujian "${ujian.nama}" dihapus.`,
          { santriId: found.santriId, lama: { nilai: found.nilai, status: found.status } },
        ),
      }),
    ]);
    return deleted;
  }

  // ===== REMEDIAL =====
  async findAllRemedial(tenantId: string, santriId?: string) {
    return this.prisma.remedial.findMany({
      where: { tenantId, ...(santriId ? { santriId } : {}) },
      include: {
        santri: { select: { id: true, nama: true, nis: true, kelas: { select: { namaKelas: true } } } },
        ujian: { select: { id: true, nama: true } },
        mapel: { select: { id: true, namaMapel: true } },
      },
      orderBy: { tanggal: 'desc' },
    });
  }

  async createRemedial(tenantId: string, dto: CreateRemedialDto, user?: RequestUser) {
    const actor = this.actor(user);
    const santri = await this.assertSantri(tenantId, dto.santriId);
    if (dto.ujianId) {
      const ujian = await this.prisma.ujian.findFirst({ where: { id: dto.ujianId, tenantId } });
      if (!ujian) throw new NotFoundException('Ujian tidak ditemukan.');
      await this.assertBolehKelola(tenantId, ujian, actor);
      await this.assertSantriDipegang(tenantId, ujian, actor, [dto.santriId]);
      this.assertTerbuka(ujian);
    } else if (actor.role === Role.USTADZ) {
      // Tanpa ujian, ustadz harus mengajar mapel itu di kelas si santri
      if (!(await this.punyaPenugasan(tenantId, actor, dto.mapelId, santri.kelasId))) {
        throw new ForbiddenException('Anda tidak mengajar mapel ini di kelas santri tersebut.');
      }
    }    
return this.prisma.remedial.create({
      data: {
        tenantId,
        santriId: dto.santriId,
        ujianId: dto.ujianId ?? null,
        mapelId: dto.mapelId ?? null,
        keterangan: dto.keterangan,
        hasil: dto.hasil ?? 'PROSES',
        tanggal: dto.tanggal ? new Date(dto.tanggal) : new Date(),
      },
      include: {
        santri: { select: { id: true, nama: true, nis: true } },
        ujian: { select: { id: true, nama: true } },
      },
    });
  }

  async updateRemedial(tenantId: string, id: string, dto: UpdateRemedialDto, user?: RequestUser) {
    const actor = this.actor(user);
    const found = await this.prisma.remedial.findFirst({ where: { id, tenantId } });
    if (!found) throw new NotFoundException('Remedial tidak ditemukan.');
    await this.assertBolehKelolaRemedial(tenantId, found, actor);
    await this.assertUjianTerbukaById(tenantId, found.ujianId);
    return this.prisma.remedial.update({
      where: { id },
      data: {
        keterangan: dto.keterangan,
        hasil: dto.hasil,
        tanggal: dto.tanggal ? new Date(dto.tanggal) : undefined,
      },
    });
  }

  async removeRemedial(tenantId: string, id: string, user?: RequestUser) {
    const actor = this.actor(user);
    const found = await this.prisma.remedial.findFirst({ where: { id, tenantId } });
    if (!found) throw new NotFoundException('Remedial tidak ditemukan.');
    await this.assertBolehKelolaRemedial(tenantId, found, actor);
    await this.assertUjianTerbukaById(tenantId, found.ujianId);
    return this.prisma.remedial.delete({ where: { id } });
  }

  async listRemedialUjian(tenantId: string, ujianId: string, user?: RequestUser) {
    const actor = this.actor(user);
    const ujian = await this.getUjianRingkas(tenantId, ujianId);
    await this.assertBolehKelola(tenantId, ujian, actor);
    const kelasIds = await this.kelasDipegang(tenantId, ujian, actor);
    return this.prisma.remedial.findMany({
      where: { tenantId, ujianId, ...(kelasIds ? { santri: { kelasId: { in: kelasIds } } } : {}) },
      include: { santri: { select: { id: true, nama: true, nis: true } } },
      orderBy: { createdAt: 'desc' },
    });
  }

  async simpanRemedialUjian(tenantId: string, ujianId: string, dto: SimpanRemedialDto, user?: RequestUser) {
    const actor = this.actor(user);
    const { santriId, keterangan, status, catatan, nilaiRemedial, jadwal, ruang, tenggat } = dto;

    const [ujian, santri] = await Promise.all([
      this.prisma.ujian.findFirst({ where: { id: ujianId, tenantId } }),
      this.prisma.santri.findFirst({ where: { id: santriId, tenantId } }),
    ]);
    if (!ujian) throw new NotFoundException('Ujian tidak ditemukan');
    if (!santri) throw new NotFoundException('Santri tidak ditemukan');
    await this.assertBolehKelola(tenantId, ujian, actor);
    await this.assertSantriDipegang(tenantId, ujian, actor, [santriId]);

    const kkm = await this.getKkm(tenantId, ujian);

    // Remedial hanya untuk santri yang sudah punya nilai (hadir atau sudah susulan) dan di bawah KKM
    const nilaiUtama = await this.prisma.nilaiUjian.findUnique({
      where: { ujianId_santriId: { ujianId, santriId } },
    });
    // Ujian terkunci: remedial hanya boleh untuk santri hasil susulan (nilainya masuk setelah dikunci)
    this.assertRemedialBolehSaatTerkunci(ujian, nilaiUtama);
    if (!nilaiUtama || nilaiUtama.status !== StatusKehadiranUjian.HADIR || nilaiUtama.nilai === null) {
      throw new BadRequestException(
        'Santri ini belum punya nilai ujian. Santri yang sakit/izin/alpa harus mengikuti ujian susulan dulu; remedial bisa dibuat setelah nilai susulannya masuk.',
      );
    }
    if (nilaiUtama.nilai >= kkm) {
      throw new BadRequestException(`Nilai santri (${nilaiUtama.nilai}) sudah mencapai KKM ${kkm}, tidak perlu remedial.`);
    }

    // Nilai remedial: pakai kiriman baru, kalau tidak ada pakai yang sudah tersimpan
    const lama = await this.prisma.remedial.findUnique({
      where: { ujianId_santriId: { ujianId, santriId } },
    });
    const nilaiRem =
      nilaiRemedial !== undefined && nilaiRemedial !== null
        ? Number(nilaiRemedial)
        : lama?.nilaiRemedial ?? null;
    if (nilaiRem !== null && (Number.isNaN(nilaiRem) || nilaiRem < 0 || nilaiRem > 100)) {
      throw new BadRequestException('Nilai perbaikan harus antara 0 sampai 100.');
    }

    // Status dan nilai akhir ditentukan sistem
    let statusFinal: StatusRemedial;
    let nilaiAkhir: number | null = null;
    if (nilaiRem !== null) {
      const hasil = this.hitungRemedial(nilaiUtama.nilai, nilaiRem, kkm);
      nilaiAkhir = hasil.nilaiAkhir;
      statusFinal = hasil.status;
    } else {
      const input = String(status ?? 'BELUM_TES').toUpperCase();
      if (input === 'TUNTAS' || input === 'BELUM_TUNTAS') {
        throw new BadRequestException(
          'Status Tuntas / Belum Tuntas ditentukan otomatis setelah nilai remedial diisi.',
        );
      }
      statusFinal = input === 'PROSES' ? StatusRemedial.PROSES : StatusRemedial.BELUM_TES;
    }

    const data = {
      keterangan: keterangan.trim(),
      status: statusFinal,
      hasil: statusFinal,
      catatan,
      nilaiAwal: nilaiUtama.nilai,
      nilaiRemedial: nilaiRem,
      nilaiAkhir,
      jadwal: jadwal ? parseWaktuWib(jadwal) : undefined,
      tenggat: tenggat ? parseWaktuWib(tenggat) : undefined,
      ruang,
    };

    const hasil = await this.prisma.remedial.upsert({
  where: { ujianId_santriId: { ujianId, santriId } },
  update: data,
  create: { ...data, tenantId, ujianId, santriId, mapelId: ujian.mapelId },
});

await this.prisma.auditLog.create({
  data: this.audit(
    tenantId,
    actor,
    lama ? 'REMEDIAL_UBAH' : 'REMEDIAL_SIMPAN',
    ujianId,
    lama ? 'Remedial diubah' : 'Remedial disimpan',
    `Remedial ${santri.nama} pada ujian "${ujian.nama}" ${lama ? 'diubah' : 'disimpan'}.`,
    {
      santriId,
      lama: lama ? { nilaiRemedial: lama.nilaiRemedial, nilaiAkhir: lama.nilaiAkhir, status: lama.status } : null,
      baru: { nilaiRemedial: nilaiRem, nilaiAkhir, status: statusFinal },
    },
  ),
});
return hasil;
  }

    // Santri yang boleh dibuatkan rapor oleh user ini (ustadz: hanya kelas yang ia walikan).
  async santriRapor(tenantId: string, user?: RequestUser) {
    const actor = this.actor(user);
    const batasan: Prisma.SantriWhereInput =
      actor.role === Role.USTADZ
        ? { kelasId: { in: await this.kelasWaliSaya(tenantId, actor) } }
        : {};
    return this.prisma.santri.findMany({
      where: { tenantId, status: SantriStatus.AKTIF, ...batasan },
      select: {
        id: true,
        nama: true,
        nis: true,
        kelasId: true,
        kelas: { select: { id: true, namaKelas: true } },
      },
      orderBy: { nama: 'asc' },
    });
  }

  // ===== RAPOR =====
  async findAllRapor(tenantId: string, santriId?: string, periode?: string, user?: RequestUser) {
    const actor = this.actor(user);
    let batasan: Prisma.RaporWhereInput = {};
    if (actor.role === Role.USTADZ) {
      batasan = { santri: { kelasId: { in: await this.kelasWaliSaya(tenantId, actor) } } };
    } else if (actor.role === Role.WALI_SANTRI) {
      // Wali hanya melihat rapor anaknya yang sudah terbit
      batasan = {
        status: StatusRapor.TERBIT,
        santri: { waliId: { in: await this.waliIdsSaya(tenantId, actor) } },
      };
    }
    return this.prisma.rapor.findMany({
      where: { tenantId, ...batasan, ...(santriId ? { santriId } : {}), ...(periode ? { periode } : {}) },
      include: { santri: { select: { id: true, nama: true, nis: true, kelas: { select: { namaKelas: true } } } } },
      orderBy: { periode: 'desc' },
    });
  }

    async getRapor(tenantId: string, id: string, user?: RequestUser) {
    const actor = this.actor(user);
    const rapor = await this.prisma.rapor.findFirst({
      where: { id, tenantId },
      include: { santri: { select: { id: true, nama: true, nis: true, kelasId: true, waliId: true, kelas: { select: { namaKelas: true } } } } },
    });
    if (!rapor) throw new NotFoundException('Rapor tidak ditemukan.');
    if (actor.role === Role.WALI_SANTRI) {
      const waliIds = await this.waliIdsSaya(tenantId, actor);
      const anaknya = !!rapor.santri.waliId && waliIds.includes(rapor.santri.waliId);
      // 404 (bukan 403) supaya wali tidak bisa menebak id rapor orang lain
      if (!anaknya || rapor.status !== StatusRapor.TERBIT) {
        throw new NotFoundException('Rapor tidak ditemukan.');
      }
    }
    await this.assertWaliKelasSantri(tenantId, rapor.santri, actor);
    return rapor;
  }

  async generateRapor(tenantId: string, dto: GenerateRaporDto, user?: RequestUser) {
    const actor = this.actor(user);
    const santri = await this.assertSantri(tenantId, dto.santriId);
    await this.assertWaliKelasSantri(tenantId, santri, actor);

    // Rapor yang sudah terbit tidak boleh tertimpa (dicek di awal, sebelum menghitung)
    const ada = await this.prisma.rapor.findUnique({
      where: { tenantId_santriId_periode: { tenantId, santriId: dto.santriId, periode: dto.periode } },
      select: { status: true },
    });
    if (ada?.status === StatusRapor.TERBIT) {
      throw new ConflictException('Rapor periode ini sudah diterbitkan dan tidak dapat digenerate ulang.');
    }

    // Rentang tanggal periode (null = format tidak dikenal, tidak menyaring)
    const rentang = rentangPeriode(dto.periode);
    const batasTanggal = rentang ? { tanggal: rentang } : {};

    // Nilai non-ujian: rata-rata per mapel dalam periode
    const nilaiHarianList = await this.prisma.nilai.findMany({
      where: { tenantId, santriId: dto.santriId, jenis: { in: JENIS_NILAI_RAPOR }, ...batasTanggal },
      select: { mapelId: true, jenis: true, skill: true, nilai: true, tanggal: true, urutan: true },
      orderBy: [{ tanggal: 'asc' }, { urutan: 'asc' }],
    });
    const nilaiHarianPerMapel = new Map<string, typeof nilaiHarianList>();
    for (const n of nilaiHarianList) {
      nilaiHarianPerMapel.set(n.mapelId, [...(nilaiHarianPerMapel.get(n.mapelId) ?? []), n]);
    }
    const harianPerMapel = new Map(
      [...nilaiHarianPerMapel].map(([id, list]) => [id, list.reduce((s, x) => s + x.nilai, 0) / list.length]),
    );

    // Ujian dalam periode: periode cocok, atau tanggal di rentang,
    // atau (ujian tanpa tanggal) dibuat dalam rentang
    const filterUjian: Prisma.UjianWhereInput = rentang
      ? { OR: [{ periode: dto.periode }, { tanggal: rentang }, { tanggal: null, createdAt: rentang }] }
      : {};

    // Nilai ujian santri (hanya yang hadir dan sudah bernilai)
    const nilaiUjianList = await this.prisma.nilaiUjian.findMany({
      where: {
        tenantId,
        santriId: dto.santriId,
        status: StatusKehadiranUjian.HADIR,
        nilai: { not: null },
        ujian: filterUjian,
      },
      select: {
        ujianId: true,
        nilai: true,
        ujian: { select: { nama: true, mapelId: true, mapel: { select: { namaMapel: true } } } },
      },
    });

    // Hasil remedial untuk ujian di periode ini: nilai akhir menggantikan nilai awal,
    // hanya jika remedial itu dihitung dari nilai awal yang masih berlaku
    const remedialList = await this.prisma.remedial.findMany({
      where: {
        tenantId,
        santriId: dto.santriId,
        ujianId: { in: nilaiUjianList.map((n) => n.ujianId) },
        nilaiAkhir: { not: null },
      },
      select: { ujianId: true, nilaiAwal: true, nilaiAkhir: true },
    });
    const nilaiAwalMap = new Map(nilaiUjianList.map((n) => [n.ujianId, n.nilai]));
    const akhirMap = new Map(
      remedialList
        .filter((r) => r.nilaiAwal === nilaiAwalMap.get(r.ujianId as string))
        .map((r) => [r.ujianId as string, r.nilaiAkhir as number]),
    );

    // Nilai ujian per mapel (pakai nilai akhir remedial kalau ada)
    const ujianPerMapel = new Map<string, number[]>();
    for (const n of nilaiUjianList) {
      const mapelId = n.ujian.mapelId;
      if (!mapelId) continue;
      const dipakai = akhirMap.get(n.ujianId) ?? (n.nilai as number);
      ujianPerMapel.set(mapelId, [...(ujianPerMapel.get(mapelId) ?? []), dipakai]);
    }

    // Nama mapel untuk semua mapel yang punya nilai harian atau ujian
    const semuaMapelId = [...new Set([...harianPerMapel.keys(), ...ujianPerMapel.keys()])];
    const mapels = await this.prisma.mataPelajaran.findMany({
      where: { tenantId, id: { in: semuaMapelId } },
    });
    const namaMapel = new Map(mapels.map((m) => [m.id, m.namaMapel]));
    const kkmMapel = new Map(mapels.map((m) => [m.id, m.kkm]));

    // SESUDAH
    const rata = (a: number[]) => a.reduce((s, x) => s + x, 0) / a.length;
    const mapelRingkas = semuaMapelId
      .filter((id) => namaMapel.has(id))
      .map((id) => {
        const harian = harianPerMapel.has(id) ? (harianPerMapel.get(id) as number) : null;
        const ujianList = ujianPerMapel.get(id);
        const ujianRata = ujianList && ujianList.length ? rata(ujianList) : null;
        // Kalau hanya salah satu yang ada, pakai itu saja (tidak dibobot dengan nol)
        const akhir =
          harian !== null && ujianRata !== null
            ? harian * BOBOT_HARIAN + ujianRata * BOBOT_UJIAN
            : harian ?? ujianRata ?? 0;
        return {
          mapel: namaMapel.get(id),
          kkm: kkmMapel.get(id) ?? null,
          harian: harian !== null ? Number(harian.toFixed(1)) : null,
          // Tambahan: tiap nilai harian (key baru, layar Flutter lama tidak terpengaruh)
          rincianHarian: (nilaiHarianPerMapel.get(id) ?? []).map((x) => ({
            tanggal: x.tanggal.toISOString().slice(0, 10),
            jenis: x.jenis,
            skill: x.skill || null,
            nilai: x.nilai,
          })),
          ujian: ujianRata !== null ? Number(ujianRata.toFixed(1)) : null,
          rataRata: Number(akhir.toFixed(1)),
        };
      });

    // Kehadiran dalam periode, dengan rincian
    const absensiGroup = await this.prisma.absensi.groupBy({
      by: ['status'],
      where: { tenantId, santriId: dto.santriId, ...batasTanggal },
      _count: { _all: true },
    });
    const hitung = (s: AbsensiStatus) => absensiGroup.find((g) => g.status === s)?._count._all ?? 0;
    const hadir = hitung(AbsensiStatus.HADIR);
    const sakit = hitung(AbsensiStatus.SAKIT);
    const izin = hitung(AbsensiStatus.IZIN);
    const alpa = hitung(AbsensiStatus.ALPA);

    const ringkasan: Prisma.JsonObject = {
      mapel: mapelRingkas,
      ujian: nilaiUjianList.map((n) => {
        const awal = n.nilai as number;
        const akhir = akhirMap.get(n.ujianId);
        return {
          ujian: n.ujian.mapel?.namaMapel ?? n.ujian.nama,
          kkm: kkmMapel.get(n.ujian.mapelId ?? '') ?? null,
          nilaiAwal: awal,
          nilaiAkhir: akhir ?? awal,
          remedial: akhir !== undefined,
          rataRata: Number((akhir ?? awal).toFixed(1)),
        };
      }),
      // key hadir dan total tetap ada, jadi layar Flutter lama tidak rusak
      kehadiran: { hadir, sakit, izin, alpa, total: hadir + sakit + izin + alpa },
    };

    // Rata-rata rapor = rata-rata nilai akhir semua mapel
    const rataRata = mapelRingkas.length
      ? Number((mapelRingkas.reduce((s, m) => s + m.rataRata, 0) / mapelRingkas.length).toFixed(1))
      : null;

    const status = dto.status === 'TERBIT' ? StatusRapor.TERBIT : StatusRapor.DRAFT;

    return this.prisma.rapor.upsert({
      where: { tenantId_santriId_periode: { tenantId, santriId: dto.santriId, periode: dto.periode } },
      create: { tenantId, santriId: dto.santriId, periode: dto.periode, ringkasan, rataRata, status },
      update: { ringkasan, rataRata, status },
      include: { santri: { select: { id: true, nama: true, nis: true, kelas: { select: { namaKelas: true } } } } },
    });
  }

    async terbitRapor(tenantId: string, id: string, user?: RequestUser) {
    const actor = this.actor(user);
    const found = await this.prisma.rapor.findFirst({
      where: { id, tenantId },
      include: { santri: { select: { kelasId: true } } },
    });
    if (!found) throw new NotFoundException('Rapor tidak ditemukan.');
    await this.assertWaliKelasSantri(tenantId, found.santri, actor);
    return this.prisma.rapor.update({ where: { id }, data: { status: StatusRapor.TERBIT } });
  }

  async removeRapor(tenantId: string, id: string, user?: RequestUser) {
    const actor = this.actor(user);
    const found = await this.prisma.rapor.findFirst({
      where: { id, tenantId },
      include: { santri: { select: { kelasId: true } } },
    });
    if (!found) throw new NotFoundException('Rapor tidak ditemukan.');
    await this.assertWaliKelasSantri(tenantId, found.santri, actor);
    return this.prisma.rapor.delete({ where: { id } });
  }

  // ===== KELULUSAN =====
  async findAllKelulusan(tenantId: string, user?: RequestUser) {
    const actor = this.actor(user);
    let batasan: Prisma.KelulusanWhereInput = {};
    if (actor.role === Role.WALI_SANTRI) {
      // Wali hanya melihat kelulusan anaknya sendiri
      batasan = { santri: { waliId: { in: await this.waliIdsSaya(tenantId, actor) } } };
    } else if (actor.role === Role.USTADZ) {
      // Ustadz hanya melihat santri di kelas yang ia walikan (sama seperti rapor)
      batasan = { santri: { kelasId: { in: await this.kelasWaliSaya(tenantId, actor) } } };
    }
    return this.prisma.kelulusan.findMany({
      where: { tenantId, ...batasan },
      include: {
        santri: {
          select: {
            id: true,
            nama: true,
            nis: true,
            kelasId: true,
            kelas: { select: { id: true, namaKelas: true } },
          },
        },
      },
      orderBy: { tanggalKelulusan: 'desc' },
    });
  }

  async createKelulusan(tenantId: string, dto: CreateKelulusanDto, user?: RequestUser) {
    const santri = await this.assertSantri(tenantId, dto.santriId);
    await this.assertWaliKelasSantri(tenantId, santri, this.actor(user));
    let predikat: PredikatKelulusan | undefined;
    if (dto.predikat) {
      predikat = PredikatKelulusan[dto.predikat as keyof typeof PredikatKelulusan];
      if (!predikat) throw new BadRequestException('Predikat tidak valid.');
    }
    return this.prisma.kelulusan.upsert({
      where: { tenantId_santriId: { tenantId, santriId: dto.santriId } },
      create: {
        tenantId,
        santriId: dto.santriId,
        status: dto.status ?? 'LULUS',
        tanggalKelulusan: dto.tanggalKelulusan ? new Date(dto.tanggalKelulusan) : new Date(),
        predikat,
        juzYangDiHafal: dto.juzYangDiHafal ?? null,
        catatan: dto.catatan ?? null,
      },
      update: {
        status: dto.status,
        tanggalKelulusan: dto.tanggalKelulusan ? new Date(dto.tanggalKelulusan) : undefined,
        predikat,
        juzYangDiHafal: dto.juzYangDiHafal,
        catatan: dto.catatan,
      },
      include: { santri: { select: { id: true, nama: true, nis: true } } },
    });
  }

  async updateKelulusan(tenantId: string, id: string, dto: UpdateKelulusanDto, user?: RequestUser) {
    const found = await this.prisma.kelulusan.findFirst({
      where: { id, tenantId },
      include: { santri: { select: { kelasId: true } } },
    });
    if (!found) throw new NotFoundException('Data kelulusan tidak ditemukan.');
    await this.assertWaliKelasSantri(tenantId, found.santri, this.actor(user));
    let predikat: PredikatKelulusan | undefined;
    if (dto.predikat) {
      predikat = PredikatKelulusan[dto.predikat as keyof typeof PredikatKelulusan];
      if (!predikat) throw new BadRequestException('Predikat tidak valid.');
    }
    return this.prisma.kelulusan.update({
      where: { id },
      data: {
        status: dto.status,
        tanggalKelulusan: dto.tanggalKelulusan ? new Date(dto.tanggalKelulusan) : undefined,
        predikat,
        juzYangDiHafal: dto.juzYangDiHafal,
        catatan: dto.catatan,
      },
    });
  }

  async removeKelulusan(tenantId: string, id: string) {
    const found = await this.prisma.kelulusan.findFirst({ where: { id, tenantId } });
    if (!found) throw new NotFoundException('Data kelulusan tidak ditemukan.');
    return this.prisma.kelulusan.delete({ where: { id } });
  }
}