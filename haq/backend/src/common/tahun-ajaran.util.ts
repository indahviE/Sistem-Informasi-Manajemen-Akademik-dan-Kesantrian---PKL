// Helper bersama untuk aturan tahun ajaran.
// Model TahunAjaran hanya menyimpan `nama` (mis. "2026/2027"), jadi rentang
// tanggal dan batas "belum waktunya" diturunkan dari nama tersebut.

/** Bulan dimulainya tahun ajaran (7 = Juli). Selaras dengan UI. */
export const BULAN_MULAI_TAHUN_AJARAN = 7;

/** Tahun pertama (tahun mulai) dari nama, mis. "2025/2026" -> 2025. */
export function tahunMulaiDariNama(nama: string): number | null {
  const m = String(nama ?? '').match(/(\d{4})\s*[\/\-]\s*(\d{4})/);
  if (!m) return null;
  return Number(m[1]);
}

/** Tahun akhir dari nama, mis. "2025/2026" -> 2026. */
export function tahunAkhirDariNama(nama: string): number | null {
  const m = String(nama ?? '').match(/(\d{4})\s*[\/\-]\s*(\d{4})/);
  if (!m) return null;
  return Number(m[2]);
}

/** Tahun mulai tahun ajaran yang seharusnya berjalan pada tanggal tertentu. */
export function tahunBerjalan(now: Date = new Date()): number {
  const bulan = now.getMonth() + 1;
  return bulan >= BULAN_MULAI_TAHUN_AJARAN ? now.getFullYear() : now.getFullYear() - 1;
}

/**
 * Tahun masuk default untuk santri baru:
 * - tahun kalender sekarang masih di rentang nama TA -> tahun sekarang
 * - TA sudah lewat / belum masuk -> tahun awal TA
 * - nama tidak berpola -> tahun sekarang
 */
export function tahunMasukDefaultDariNama(nama: string, now: Date = new Date()): number {
  const mulai = tahunMulaiDariNama(nama);
  const akhir = tahunAkhirDariNama(nama);
  if (mulai === null || akhir === null) return now.getFullYear();
  const tahunSekarang = now.getFullYear();
  return tahunSekarang >= mulai && tahunSekarang <= akhir ? tahunSekarang : mulai;
}

/**
 * Tahun ajaran boleh diaktifkan bila tahun mulainya <= tahun berjalan.
 * Tahun depan boleh dibuat, tetapi belum boleh diaktifkan.
 * Nama tanpa pola tanggal tidak diblokir (tidak bisa dinilai).
 */
export function bisaDiaktifkan(nama: string, now: Date = new Date()): boolean {
  const mulai = tahunMulaiDariNama(nama);
  if (mulai === null) return true;
  return mulai <= tahunBerjalan(now);
}

/**
 * Turunkan rentang tanggal dari nama, mis. "2025/2026" ->
 * { dari: "2025-07-01", sampai: "2026-06-30" }. null kalau tidak berpola.
 */
export function periodeDariNama(nama: string): { dari: string; sampai: string } | null {
  const m = String(nama ?? '').match(/(\d{4})\s*[\/\-]\s*(\d{4})/);
  if (!m) return null;
  return { dari: `${m[1]}-07-01`, sampai: `${m[2]}-06-30` };
}
