import {
  ArrayMaxSize,
  IsArray,
  IsEmail,
  IsNotEmpty,
  IsOptional,
  IsString,
  Matches,
  MaxLength,
  MinLength,
  ValidateNested,
} from 'class-validator';
import { Type } from 'class-transformer';
import { IsUrlOrDataUri } from '../../common/validators/is-url-or-data-uri.validator';

export class BerkasDto {
  @IsString()
  @IsNotEmpty()
  @MaxLength(100)
  nama: string;

  @IsString()
  @MaxLength(200)
  namaFile: string;

  @IsString()
  @Matches(/^data:(image\/png|image\/jpeg|application\/pdf);base64,/, {
    message: 'Format berkas harus JPG, PNG, atau PDF',
  })
  @MaxLength(3_000_000, { message: 'Ukuran berkas maksimal 2MB' })
  data: string;
}

export class SignupTenantDto {
  @IsString()
  @IsNotEmpty({ message: 'Nama pondok wajib diisi' })
  namaPondok: string;

  @IsString()
  @IsNotEmpty({ message: 'Kode tenant wajib diisi' })
  @MinLength(3, { message: 'Kode tenant minimal 3 karakter' })
  @MaxLength(30, { message: 'Kode tenant maksimal 30 karakter' })
  @Matches(/^[a-z0-9-]+$/, {
    message: 'Kode tenant hanya boleh huruf kecil, angka, dan tanda strip (-)',
  })
  kodeTenant: string;

  @IsOptional()
  @IsUrlOrDataUri()
  logoUrl?: string;

  @IsOptional()
  @IsString()
  alamat?: string;

  @IsOptional()
  @IsArray()
  @IsString({ each: true })
  karakteristik?: string[];

  @IsString()
  @IsNotEmpty({ message: 'Nama admin awal wajib diisi' })
  adminNama: string;

  @IsEmail({}, { message: 'Email admin tidak valid' })
  adminEmail: string;

  @IsString()
  @MinLength(6, { message: 'Password minimal 6 karakter' })
  adminPassword: string;

  @IsOptional()
  @IsString()
  @MaxLength(20)
  adminPhone?: string;

  @IsOptional()
  @IsArray()
  @ArrayMaxSize(5)
  @ValidateNested({ each: true })
  @Type(() => BerkasDto)
  berkas?: BerkasDto[];
}

export class UpdateBrandingDto {
  @IsOptional()
  @IsString()
  namaPondok?: string;

  @IsOptional()
  @IsUrlOrDataUri()
  logoUrl?: string;

  @IsOptional()
  @Matches(/^#[0-9a-fA-F]{6}$/, { message: 'Warna tema harus format hex (mis. #10b981)' })
  warnaTema?: string;
}

export class ApproveTenantDto {
  @IsString()
  @IsNotEmpty()
  tenantId: string;
}

export class RejectTenantDto {
  @IsString()
  @IsNotEmpty()
  tenantId: string;

  @IsOptional()
  @IsString()
  alasan?: string;
}