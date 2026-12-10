import 'api_client.dart';

/// Nama tahun ajaran aktif dari server (mis. "2025/2026").
/// Null bila belum diatur atau gagal dimuat.
Future<String?> tahunAjaranAktifNama(ApiClient api) async {
  try {
    final res = await api.get(ApiUrl.tahunAjaranAktif);
    if (res is Map) {
      final nama = '${res['nama'] ?? ''}'.trim();
      if (nama.isNotEmpty) return nama;
    }
  } catch (_) {
    // Diamkan: tampilan memakai perkiraan dari tanggal perangkat.
  }
  return null;
}

/// Tahun ajaran dimulai bulan Juli.
String tahunAjaranDariTanggal([DateTime? tanggal]) {
  final t = tanggal ?? DateTime.now();
  final mulai = t.month >= 7 ? t.year : t.year - 1;
  return '$mulai/${mulai + 1}';
}

/// Nama tahun ajaran: pakai hasil server bila ada, kalau tidak perkiraan
/// dari tanggal perangkat.
String labelTahunAjaran(String? aktifNama, [DateTime? tanggal]) {
  final nama = aktifNama?.trim();
  if (nama != null && nama.isNotEmpty) return nama;
  return tahunAjaranDariTanggal(tanggal);
}

/// Juli-Desember = Ganjil, Januari-Juni = Genap.
String semesterBerjalan([DateTime? tanggal]) {
  final t = tanggal ?? DateTime.now();
  return t.month >= 7 ? 'Ganjil' : 'Genap';
}
