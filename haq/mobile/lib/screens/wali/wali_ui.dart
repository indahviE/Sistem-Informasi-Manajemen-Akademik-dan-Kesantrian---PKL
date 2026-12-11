import 'package:flutter/material.dart';

import '../../services/tahun_ajaran.dart';
import '../santri/santri_ui.dart' show SC, LatticePainter, softShadow;

/// Token visual khusus area Wali. Semua warna utama mengikuti branding pondok
/// lewat [SC], jadi tetap konsisten saat warna pondok diganti.
class WU {
  WU._();

  static Color get primary => SC.primary;
  static Color get primaryEnd => SC.primaryEnd;
  static Color get mint => SC.mint;
  static Color get sage => SC.sage;

  static const gold = SC.gold;
  static const goldSurface = SC.goldSurface;
  static const background = SC.background;
  static const surface = SC.surface;
  static const surfaceDim = SC.surfaceDim;
  static const ink = SC.ink;
  static const inkSecondary = SC.inkSecondary;
  static const border = SC.border;

  static const successBg = SC.successBg;
  static const successText = SC.successText;
  static const pendingBg = SC.pendingBg;
  static const pendingText = SC.pendingText;
  static const errorBg = SC.errorBg;
  static const errorText = SC.errorText;
}

const List<String> _bulanPanjang = [
  'Januari',
  'Februari',
  'Maret',
  'April',
  'Mei',
  'Juni',
  'Juli',
  'Agustus',
  'September',
  'Oktober',
  'November',
  'Desember',
];

const List<String> _bulanPendek = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Agu',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];

const List<String> _hariPanjang = [
  '',
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  "Jum'at",
  'Sabtu',
  'Minggu',
];

/// Tanggal gaya pondok: "Senin, 8 Des 2026" (opsional dengan jam).
String tanggalIndo(
  DateTime? dt, {
  bool withHari = false,
  bool withTime = false,
}) {
  if (dt == null) return '-';
  final t = dt.toLocal();
  final inti = '${t.day} ${_bulanPendek[t.month - 1]} ${t.year}';
  final hasil = withHari ? '${_hariPanjang[t.weekday]}, $inti' : inti;
  if (!withTime) return hasil;
  final jam =
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  return '$hasil • $jam WIB';
}

/// "Hari ini", "Kemarin", atau tanggal lengkap.
String labelHari(DateTime? dt, {bool withTime = false}) {
  if (dt == null) return 'Tanpa tanggal';
  final t = dt.toLocal();
  final now = DateTime.now();
  final selisih = DateTime(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime(t.year, t.month, t.day)).inDays;
  if (selisih == 0) return 'Hari ini';
  if (selisih == 1) return 'Kemarin';
  return tanggalIndo(t, withHari: true, withTime: withTime);
}

/// "Desember 2026"
String bulanTahun(DateTime? dt) {
  if (dt == null) return 'Tanpa tanggal';
  final t = dt.toLocal();
  return '${_bulanPanjang[t.month - 1]} ${t.year}';
}

/// Label tahun ajaran dari tanggal (mis. "2025/2026").
String taDariTanggal(DateTime? dt) =>
    dt == null ? '-' : tahunAjaranDariTanggal(dt.toLocal());

/// Label jenis nilai yang ramah untuk wali.
String labelJenisNilai(dynamic jenis) {
  final j = '${jenis ?? ''}'.toUpperCase();
  switch (j) {
    case 'HARIAN':
      return 'Harian';
    case 'ULANGAN':
      return 'Ulangan';
    case 'TAHFIDZ':
      return 'Tahfidz';
    case 'BAHASA_ARAB':
      return 'Bahasa Arab';
    default:
      return j.isEmpty ? 'Nilai' : j;
  }
}

/// Label skill Bahasa Arab.
String labelSkillNilai(dynamic skill) {
  final s = '${skill ?? ''}'.toLowerCase();
  switch (s) {
    case 'muhadatsah':
      return 'Muhadatsah';
    case 'qiraah':
      return "Qira'ah";
    case 'kitabah':
      return 'Kitabah';
    case 'istima':
      return "Istima'";
    default:
      return s.isEmpty ? '' : skill.toString();
  }
}

double angkaNilai(dynamic v) {
  if (v is num) return v.toDouble();
  return double.tryParse('${v ?? ''}') ?? 0;
}

Color warnaNilai(double v) {
  if (v >= 85) return WU.successText;
  if (v >= 70) return WU.pendingText;
  return WU.errorText;
}

Color latarNilai(double v) {
  if (v >= 85) return WU.successBg;
  if (v >= 70) return WU.pendingBg;
  return WU.errorBg;
}

/// Kartu dasar area wali: putih, sudut membulat, border krem, shadow halus.
/// [lattice] menambahkan motif bintang delapan emas tipis khas pondok.
class WaliCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final bool lattice;
  final double radius;

  const WaliCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.lattice = false,
    this.radius = 18,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: WU.surface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: WU.border),
        boxShadow: softShadow,
      ),
      child: Stack(
        children: [
          if (lattice)
            const Positioned.fill(
              child: IgnorePointer(
                child: CustomPaint(painter: LatticePainter()),
              ),
            ),
          Padding(padding: padding, child: child),
        ],
      ),
    );
  }
}

/// Judul bagian dengan ikon emas/primary.
class WaliSectionTitle extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? trailing;

  const WaliSectionTitle({
    super.key,
    required this.icon,
    required this.title,
    this.trailing,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 18, color: WU.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(
              fontFamily: 'Nunito',
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: WU.ink,
            ),
          ),
        ),
        if (trailing != null)
          Text(
            trailing!,
            style: const TextStyle(
              fontFamily: 'Nunito',
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: WU.inkSecondary,
            ),
          ),
      ],
    );
  }
}

/// Chip/pill kecil.
class WaliPill extends StatelessWidget {
  final String label;
  final Color bg;
  final Color fg;
  final IconData? icon;

  const WaliPill({
    super.key,
    required this.label,
    required this.bg,
    required this.fg,
    this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 12, color: fg),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontFamily: 'Nunito',
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Badge nilai bulat.
class ScoreBadge extends StatelessWidget {
  final double value;
  final double size;

  const ScoreBadge({super.key, required this.value, this.size = 46});

  @override
  Widget build(BuildContext context) {
    final fg = warnaNilai(value);
    final bg = latarNilai(value);
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      child: Text(
        value.toStringAsFixed(0),
        style: TextStyle(
          fontFamily: 'Nunito',
          fontSize: size * 0.30,
          fontWeight: FontWeight.w800,
          color: fg,
        ),
      ),
    );
  }
}

/// Empty state bertema pondok.
class WaliEmpty extends StatelessWidget {
  final String message;
  final IconData icon;

  const WaliEmpty({
    super.key,
    required this.message,
    this.icon = Icons.inbox_outlined,
  });

  @override
  Widget build(BuildContext context) {
    return WaliCard(
      lattice: true,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 28),
      child: SizedBox(
        width: double.infinity,
        child: Column(
          children: [
            Container(
              width: 54,
              height: 54,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: WU.goldSurface,
                shape: BoxShape.circle,
                border: Border.all(color: WU.gold.withOpacity(0.35)),
              ),
              child: Center(child: Icon(icon, size: 26, color: WU.gold)),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Nunito',
                fontSize: 12.5,
                height: 1.4,
                color: WU.inkSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
