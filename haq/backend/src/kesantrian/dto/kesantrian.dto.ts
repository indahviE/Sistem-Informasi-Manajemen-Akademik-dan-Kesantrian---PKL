import {
  IsBoolean,
  IsDateString,
  IsEnum,
  IsInt,
  IsNotEmpty,
  IsOptional,
  IsString,
  Max,
  MaxLength,
  Min,
} from 'class-validator';
import { Type } from 'class-transformer';
import { JenisPerizinan, StatusApproval, StatusKesehatan } from '@prisma/client';

export class CreatePelanggaranDto {
  @IsString()
  @IsNotEmpty()
  santriId: string;

  @IsString()
  @IsNotEmpty()
  jenisPelanggaran: string;

  @IsInt({ message: 'Poin harus angka' })
  @Min(1, { message: 'Poin minimal 1' })
  @Max(100, { message: 'Poin maksimal 100' })
  poin: number;

  @IsDateString()
  tanggal: string;

  @IsOptional()
  @IsString()
  pelaporId?: string;

  @IsOptional()
  @IsString()
  tindakLanjut?: string;
}

export class CreateJenisPelanggaranDto {
  @IsString()
  @IsNotEmpty({ message: 'Nama jenis pelanggaran wajib diisi' })
  @MaxLength(100)
  nama: string;

  @IsInt({ message: 'Poin harus angka' })
  @Min(1, { message: 'Poin minimal 1' })
  @Max(100, { message: 'Poin maksimal 100' })
  poin: number;
}

export class UpdateJenisPelanggaranDto {
  @IsOptional()
  @IsString()
  @IsNotEmpty()
  @MaxLength(100)
  nama?: string;

  @IsOptional()
  @IsInt()
  @Min(1)
  @Max(100)
  poin?: number;

  @IsOptional()
  @IsBoolean()
  aktif?: boolean;
}

export class UpdatePelanggaranDto {
  @IsOptional()
  @IsString()
  jenisPelanggaran?: string;

  @IsOptional()
  @IsInt()
  poin?: number;

  @IsOptional()
  @IsString()
  tindakLanjut?: string;

  @IsOptional()
  @IsString()
  status?: string;
}

export class CreatePerizinanDto {
  @IsString()
  @IsNotEmpty()
  santriId: string;

  @IsEnum(JenisPerizinan, { message: 'Jenis perizinan tidak valid' })
  jenis: JenisPerizinan;

  @IsDateString()
  tanggalKeluar: string;

  @IsOptional()
  @IsDateString()
  tanggalKembali?: string;

  @IsOptional()
  @IsDateString()
  rencanaKembali?: string;

  @IsString()
  @IsNotEmpty()
  alasan: string;

  @IsOptional()
  @IsString()
  catatan?: string;
}

export class UpdatePerizinanDto {
  @IsEnum(StatusApproval, { message: 'Status approval tidak valid' })
  statusApproval: StatusApproval;

  @IsOptional()
  @IsString()
  disetujuiOleh?: string;

  @IsOptional()
  @IsDateString()
  tanggalKembali?: string;

  @IsOptional()
  @IsString()
  catatan?: string;

  @IsOptional()
  @IsDateString()
  rencanaKembali?: string;

  @IsOptional()
  @IsString()
  pendamping?: string;
}

export class CreateKesehatanDto {
  @IsString()
  @IsNotEmpty()
  santriId: string;

  @IsString()
  @IsNotEmpty()
  keluhan: string;

  @IsOptional()
  @IsString()
  diagnosa?: string;

  @IsOptional()
  @IsString()
  tindakan?: string;

  @IsOptional()
  @IsString()
  obat?: string;

  @IsOptional()
  @IsString()
  tempat?: string;

  @IsDateString()
  tanggal: string;

  @IsOptional()
  @IsEnum(StatusKesehatan)
  status?: StatusKesehatan;
}

export class CreateKunjunganDto {
  @IsString()
  @IsNotEmpty()
  santriId: string;

  @IsOptional()
  @IsString()
  waliId?: string;

  @IsDateString()
  tanggal: string;

  @IsOptional()
  @IsString()
  catatan?: string;

  @IsOptional()
  @IsString()
  namaWali?: string;
}

export class CreateTataTertibDto {
  @IsString()
  @IsNotEmpty()
  judul: string;

  @IsString()
  @IsNotEmpty()
  isi: string;
}

export class QueryKesantrianDto {
  @IsOptional()
  @IsString()
  santriId?: string;

  @IsOptional()
  @IsString()
  kelasId?: string;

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

export class UpdateKesehatanDto {
  @IsOptional()
  @IsEnum(StatusKesehatan, { message: 'Status kesehatan tidak valid' })
  status?: StatusKesehatan;

  @IsOptional()
  @IsString()
  diagnosa?: string;

  @IsOptional()
  @IsString()
  tindakan?: string;

  @IsOptional()
  @IsString()
  obat?: string;
}