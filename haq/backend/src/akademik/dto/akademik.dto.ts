import {
  ArrayMaxSize,
  ArrayMinSize,
  IsArray,
  IsBoolean,
  IsDateString,
  IsEnum,
  IsIn,
  IsInt,
  IsNotEmpty,
  IsNumber,
  IsOptional,
  IsString,
  Min,
  Max,
  MaxLength,
  ValidateNested,
} from 'class-validator';
import { Type } from 'class-transformer';
import { AbsensiStatus, JenisNilai, JenisSetoran, KualitasSetoran } from '@prisma/client';

export class CreateAbsensiDto {
  @IsString()
  @IsNotEmpty()
  santriId: string;

  @IsOptional()
  @IsString()
  kelasId?: string;

  @IsOptional()
  @IsString()
  mapelId?: string;

  @IsDateString({}, { message: 'Tanggal tidak valid' })
  tanggal: string;

  @IsEnum(AbsensiStatus, { message: 'Status absensi tidak valid' })
  status: AbsensiStatus;

  @IsOptional()
  @IsString()
  catatan?: string;
}

export class BulkAbsensiItemDto {
  @IsString()
  @IsNotEmpty()
  santriId: string;

  @IsEnum(AbsensiStatus, { message: 'Status absensi tidak valid' })
  status: AbsensiStatus;

  @IsOptional()
  @IsString()
  @MaxLength(150, { message: 'Keterangan maksimal 150 karakter' })
  catatan?: string;
}

export class BulkAbsensiDto {
  @IsString()
  @IsNotEmpty()
  kelasId: string;

  @IsOptional()
  @IsString()
  mapelId?: string;

  @IsDateString({}, { message: 'Tanggal tidak valid' })
  tanggal: string;

  @IsArray()
  @ArrayMinSize(1, { message: 'Daftar santri tidak boleh kosong' })
  @ValidateNested({ each: true })
  @Type(() => BulkAbsensiItemDto)
  items: BulkAbsensiItemDto[];
}

export class CreateNilaiDto {
  @IsString()
  @IsNotEmpty()
  santriId: string;

  @IsString()
  @IsNotEmpty()
  mapelId: string;

  @IsEnum(JenisNilai, { message: 'Jenis nilai tidak valid' })
  jenis: JenisNilai;

  @IsOptional()
  @IsString()
  tahunAjaranId?: string;

  @IsNumber({}, { message: 'Nilai harus angka' })
  @Min(0, { message: 'Nilai minimal 0' })
  @Max(100, { message: 'Nilai maksimal 100' })
  nilai: number;

  @IsOptional()
  @IsString()
  keterangan?: string;

  // Hanya dipakai kalau jenis = BAHASA_ARAB (mis. muhadatsah, qiraah)
  @IsOptional()
  @IsString()
  @MaxLength(30, { message: 'Skill maksimal 30 karakter' })
  skill?: string;

  @IsDateString()
  tanggal: string;

  // Nilai ke-n pada hari yang sama. Kosong = nilai ke-1 (menimpa bila sudah ada).
  @IsOptional()
  @IsInt({ message: 'Urutan harus bilangan bulat' })
  @Min(1, { message: 'Urutan minimal 1' })
  @Max(20, { message: 'Urutan maksimal 20' })
  urutan?: number;

  // true = simpan sebagai nilai baru pada hari itu (urutan berikutnya), tidak menimpa.
  @IsOptional()
  @IsBoolean({ message: 'tambahBaru harus true atau false' })
  tambahBaru?: boolean;
}

// BARU: satu baris nilai santri di dalam kiriman bulk
export class BulkNilaiItemDto {
  @IsString()
  @IsNotEmpty()
  santriId: string;

  @IsNumber({}, { message: 'Nilai harus angka' })
  @Min(0, { message: 'Nilai minimal 0' })
  @Max(100, { message: 'Nilai maksimal 100' })
  nilai: number;

  @IsOptional()
  @IsString()
  @MaxLength(150, { message: 'Catatan maksimal 150 karakter' })
  catatan?: string;
}

// BARU: simpan banyak nilai sekaligus (satu mapel, satu jenis, hari ini)
export class BulkNilaiDto {
  @IsString()
  @IsNotEmpty()
  mapelId: string;

  @IsOptional()
  @IsString()
  tahunAjaranId?: string;

  @IsEnum(JenisNilai, { message: 'Jenis nilai tidak valid' })
  jenis: JenisNilai;

  // Hanya dipakai kalau jenis = BAHASA_ARAB
  @IsOptional()
  @IsString()
  @MaxLength(30, { message: 'Skill maksimal 30 karakter' })
  skill?: string;

  // Kalau dikirim, dipakai untuk menimpa nilai sesi pada tanggal itu.
  // Kalau kosong, server memakai tanggal hari ini (WIB).
  @IsOptional()
  @IsDateString({}, { message: 'Tanggal tidak valid' })
  tanggal?: string;

  // Nilai ke-n pada hari yang sama. Kosong = nilai ke-1 (menimpa bila sudah ada).
  @IsOptional()
  @IsInt({ message: 'Urutan harus bilangan bulat' })
  @Min(1, { message: 'Urutan minimal 1' })
  @Max(20, { message: 'Urutan maksimal 20' })
  urutan?: number;

  // true = simpan sebagai nilai baru pada hari itu (urutan berikutnya), tidak menimpa.
  @IsOptional()
  @IsBoolean({ message: 'tambahBaru harus true atau false' })
  tambahBaru?: boolean;

  @IsArray()
  @ArrayMinSize(1, { message: 'Daftar santri tidak boleh kosong' })
  @ArrayMaxSize(300, { message: 'Terlalu banyak santri dalam satu kiriman' })
  @ValidateNested({ each: true })
  @Type(() => BulkNilaiItemDto)
  items: BulkNilaiItemDto[];
}

export class CreateTahfidzDto {
  @IsString()
  @IsNotEmpty()
  santriId: string;

  @IsInt({ message: 'Juz harus angka' })
  @Min(1, { message: 'Juz minimal 1' })
  @Max(30, { message: 'Juz maksimal 30' })
  juz: number;

  // LAMA: masih diterima supaya Flutter lama tidak rusak
  @IsOptional()
  @IsInt({ message: 'Halaman harus angka' })
  @Min(1)
  @Max(20)
  halaman?: number;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(20)
  halamanMulai?: number;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(20)
  halamanSelesai?: number;

  // BARU: setoran per surat & ayat. Kalau dikirim, harus lengkap keempatnya.
  @IsOptional()
  @IsInt({ message: 'Surat mulai harus angka' })
  @Min(1)
  @Max(114)
  suratMulai?: number;

  @IsOptional()
  @IsInt({ message: 'Ayat mulai harus angka' })
  @Min(1)
  @Max(286)
  ayatMulai?: number;

  @IsOptional()
  @IsInt({ message: 'Surat selesai harus angka' })
  @Min(1)
  @Max(114)
  suratSelesai?: number;

  @IsOptional()
  @IsInt({ message: 'Ayat selesai harus angka' })
  @Min(1)
  @Max(286)
  ayatSelesai?: number;

  @IsOptional()
  @IsEnum(JenisSetoran, { message: 'Jenis setoran tidak valid' })
  jenis?: JenisSetoran;

  @IsOptional()
  @IsEnum(KualitasSetoran, { message: 'Kualitas setoran tidak valid' })
  kualitas?: KualitasSetoran;

  @IsOptional()
  @IsString()
  catatanUstadz?: string;

  // DEPRECATED: diabaikan, tanggal diisi server
  @IsOptional()
  @IsDateString()
  tanggalSetor?: string;
}

export class QueryAbsensiDto {
  @IsOptional()
  @IsString()
  santriId?: string;

  @IsOptional()
  @IsString()
  kelasId?: string;

  @IsOptional()
  @IsString()
  mapelId?: string;

  @IsOptional()
  @IsDateString()
  startDate?: string;

  @IsOptional()
  @IsDateString()
  endDate?: string;

  // BARU: pagination (opsional)
  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  page?: number;

  @IsOptional()
  @Type(() => Number)
  @IsInt()
  @Min(1)
  @Max(100)
  perPage?: number;
}