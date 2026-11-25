import { Body, Controller, Get, Param, Patch, Post, Query, Req, Res, UseGuards } from '@nestjs/common';
import type { Response } from 'express';
import { TenantsService } from './tenants.service';
import { JwtAuthGuard } from '../auth/guards/jwt-auth.guard';
import { RolesGuard } from '../auth/guards/roles.guard';
import { Public, Roles } from '../common/decorators/roles.decorator';
import { Role, TenantStatus } from '@prisma/client';
import { ApproveTenantDto, SignupTenantDto, UpdateBrandingDto } from './dto/tenant.dto';
import { CurrentUser, RequestUser, TenantId } from '../common/decorators/current-user.decorator';

@Controller('tenants')
export class TenantsController {
  constructor(private tenantsService: TenantsService) {}

  @Public()
  @Post('signup')
  signup(@Body() dto: SignupTenantDto, @Req() req: { ip?: string }) {
    return this.tenantsService.signup(dto, req.ip);
  }

  @Public()
  @Get('check-slug')
  checkSlug(@Query('kode') kode: string) {
    return this.tenantsService
      .isSlugAvailable(kode)
      .then((available) => ({ available }));
  }

  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.SUPER_ADMIN)
  @Get()
  findAll(@Query('status') status?: TenantStatus) {
    return this.tenantsService.findAll(status);
  }

  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.SUPER_ADMIN)
  @Post('approve')
  approve(@Body() dto: ApproveTenantDto, @CurrentUser() user: RequestUser, @Req() req: { ip?: string }) {
    return this.tenantsService.approve(dto.tenantId, user, req.ip);
  }

  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.SUPER_ADMIN)
  @Post('suspend')
  suspend(@Body() dto: ApproveTenantDto, @CurrentUser() user: RequestUser, @Req() req: { ip?: string }) {
    return this.tenantsService.suspend(dto.tenantId, user, req.ip);
  }

  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.SUPER_ADMIN)
  @Post('archive')
  archive(@Body() dto: ApproveTenantDto, @CurrentUser() user: RequestUser, @Req() req: { ip?: string }) {
    return this.tenantsService.archive(dto.tenantId, user, req.ip);
  }

  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.SUPER_ADMIN)
  @Post('unarchive')
  unarchive(@Body() dto: ApproveTenantDto, @CurrentUser() user: RequestUser, @Req() req: { ip?: string }) {
    return this.tenantsService.unarchive(dto.tenantId, user, req.ip);
  }

  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.SUPER_ADMIN)
  @Post('delete-pending')
  deletePending(@Body() dto: ApproveTenantDto, @CurrentUser() user: RequestUser, @Req() req: { ip?: string }) {
    return this.tenantsService.deletePending(dto.tenantId, user, req.ip);
  }

  // ===== Sampah (Trash) =====

  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.SUPER_ADMIN)
  @Get('trash')
  findTrashed() {
    return this.tenantsService.findTrashed();
  }

  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.SUPER_ADMIN)
  @Post('trash')
  pindahKeSampah(@Body() dto: ApproveTenantDto, @CurrentUser() user: RequestUser, @Req() req: { ip?: string }) {
    return this.tenantsService.pindahKeSampah(dto.tenantId, user, req.ip);
  }

  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.SUPER_ADMIN)
  @Post('trash/restore')
  pulihkanDariSampah(@Body() dto: ApproveTenantDto, @CurrentUser() user: RequestUser, @Req() req: { ip?: string }) {
    return this.tenantsService.pulihkanDariSampah(dto.tenantId, user, req.ip);
  }

  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.SUPER_ADMIN)
  @Post('trash/delete-permanent')
  hapusPermanen(@Body() dto: ApproveTenantDto, @CurrentUser() user: RequestUser, @Req() req: { ip?: string }) {
    return this.tenantsService.hapusPermanen(dto.tenantId, user, req.ip);
  }

  // Super Admin meminta link sementara untuk membuka satu berkas
  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.SUPER_ADMIN)
  @Get('berkas/:id/link')
  linkBerkas(@Param('id') id: string) {
    return this.tenantsService.buatLinkBerkas(id);
  }

  // Dibuka lewat browser; keamanan lewat token bertanda tangan + kedaluwarsa 5 menit
  @Public()
  @Get('berkas/file')
  async berkasFile(
    @Query('token') token: string,
    @Query('download') download: string | undefined,
    @Res() res: Response,
  ) {
    const berkas = await this.tenantsService.ambilBerkasDenganToken(token);
    const mode = download === '1' ? 'attachment' : 'inline';
    res.set({
      'Content-Type': berkas.mime,
      'Content-Disposition': `${mode}; filename*=UTF-8''${encodeURIComponent(berkas.namaFile || berkas.nama)}`,
      'X-Content-Type-Options': 'nosniff',
      'Cache-Control': 'private, no-store',
    });
    res.send(berkas.data);
  }

  @UseGuards(JwtAuthGuard)
  @Get('me')
  getMyTenant(@TenantId() tenantId: string | undefined) {
    return tenantId
      ? this.tenantsService.getByTenantId(tenantId)
      : { note: 'Super Admin tidak memiliki tenant' };
  }

  @Public()
  @Get('branding')
  getBranding(@Query('kodeTenant') kodeTenant: string) {
    return this.tenantsService.getBranding(kodeTenant);
  }

  // Semua role yang login (admin, pimpinan, ustadz, wali, santri) boleh baca
  // branding tenant-nya sendiri. tenantId diambil dari akun yang terautentikasi
  // (JwtStrategy membacanya dari database), bukan dari input.
  @UseGuards(JwtAuthGuard)
  @Get('branding/me')
  getMyBranding(@TenantId() tenantId: string) {
    return this.tenantsService.getMyBranding(tenantId);
  }

  @UseGuards(JwtAuthGuard, RolesGuard)
  @Roles(Role.ADMIN)
  @Patch('branding')
  updateBranding(@TenantId() tenantId: string, @Body() dto: UpdateBrandingDto) {
    return this.tenantsService.updateBranding(tenantId, dto);
  }
}