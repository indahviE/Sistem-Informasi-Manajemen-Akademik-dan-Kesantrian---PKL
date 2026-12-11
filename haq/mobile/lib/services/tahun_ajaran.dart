import 'api_client.dart';

/// Nama tahun ajaran aktif dari server (mis. "2025/2026").
/// Null bila belum diatur atau gagal dimuat.
///
/// Ambil dari daftar `/tahun-ajaran` lalu cari yang `aktif == true` (endpoint
/// ini sudah lama ada). Kalau gagal, coba endpoint ringkas
/// `/tahun-ajaran/aktif`.
Future<String?> tahunAjaranAktifNama(ApiClient api) async {
  try {
    final res = await api.get(ApiUrl.tahunAjaran);
    final nama = _namaDari(res, cariAktif: true);
    if (nama != null) return nama;
  } catch (_) {
    // Gagal: coba endpoint ringkas di bawah.
  }
  try {
    final res = await api.get(ApiUrl.tahunAjaranAktif);
    return _namaDari(res, cariAktif: false);
  } catch (_) {
    // Diamkan: tampilan memakai perkiraan dari tanggal perangkat.
  }
  return null;
}

String? _namaDari(dynamic res, {required bool cariAktif}) {
  // Endpoint /tahun-ajaran/aktif mengembalikan objek { id, nama }.
  if (res is Map && !cariAktif) {
    final nama = '${res['nama'] ?? ''}'.trim();
    if (nama.isNotEmpty) return nama;
  }
  final raw = res is List
      ? res
      : (res is Map ? (res['items'] ?? res['data']) : null);
  if (raw is! List) return null;
  for (final e in raw.whereType<Map>()) {
    if (cariAktif && e['aktif'] != true) continue;
    final nama = '${e['nama'] ?? ''}'.trim();
    if (nama.isNotEmpty) return nama;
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

/// Tahun awal dari nama tahun ajaran, mis. "2025/2026" -> 2025.
int? tahunAwalTahunAjaran(String? nama) {
  final m = RegExp(r'^(\d{4})').firstMatch(nama?.trim() ?? '');
  return m == null ? null : int.parse(m.group(1)!);
}

/// Juli-Desember = Ganjil, Januari-Juni = Genap.
String semesterBerjalan([DateTime? tanggal]) {
  final t = tanggal ?? DateTime.now();
  return t.month >= 7 ? 'Ganjil' : 'Genap';
}
