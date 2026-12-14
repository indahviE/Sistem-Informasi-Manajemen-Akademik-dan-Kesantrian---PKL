import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../services/api_client.dart';
import '../../services/app_scope.dart';
import '../ui_utils.dart';
import '../santri/santri_ui.dart' show SC, SantriAvatar, SPill, statusColors;
import '../santri/santri_detail_screen.dart';
import 'rapor_wali_screen.dart';
import 'wali_ui.dart';

class _WS {
  _WS._();
  static Color get primary => SC.primary;
  static Color get sage => SC.sage;

  static const gold = Color(0xFFC5A059);
  static const goldSurface = Color(0xFFFAF5EC);
  static const background = Color(0xFFFAF9F5);
  static const surface = Color(0xFFFFFFFF);
  static const surfaceDim = Color(0xFFF5F4EE);
  static const ink = Color(0xFF0F172A);
  static const inkSecondary = Color(0xFF475569);
  static const border = Color(0xFFEAE6DC);

  static const successText = Color(0xFF1B5E20);
  static const pendingText = Color(0xFFB78103);
  static const errorText = Color(0xFF991B1B);
}

List<Map<String, dynamic>> _asList(dynamic res) {
  final raw = res is List
      ? res
      : (res is Map ? (res['data'] ?? res['items']) : null);
  if (raw is! List) return [];
  return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
}

String _tgl(dynamic v) {
  final s = '${v ?? ''}';
  return s.length >= 10 ? s.substring(0, 10) : (s.isEmpty ? '-' : s);
}

String _first(Map<String, dynamic> m, List<String> keys) {
  for (final k in keys) {
    final v = m[k];
    if (v != null && '$v'.trim().isNotEmpty) return '$v';
  }
  return '';
}

class WaliScreen extends StatefulWidget {
  const WaliScreen({super.key});

  @override
  State<WaliScreen> createState() => _WaliScreenState();
}

class _WaliScreenState extends State<WaliScreen> {
  Map<String, dynamic>? _data;
  List<Map<String, dynamic>> _anak = [];
  bool _loading = true;
  String? _error;
  String? _selectedSantriId;

  bool _detailLoading = false;
  final Map<String, List<Map<String, dynamic>>> _nilaiPerAnak = {};
  List<Map<String, dynamic>> _absensi = [];
  List<Map<String, dynamic>> _tahfidz = [];
  bool _nilaiErr = false;
  bool _nilaiLoading = false;
  bool _nilaiSemuaTahun = false;
  bool _absensiErr = false;
  bool _tahfidzErr = false;

  /// Anak yang sedang dipilih (fallback ke anak pertama).
  Map<String, dynamic> get _anakTerpilih => _anak.firstWhere(
    (a) => '${a['id']}' == _selectedSantriId,
    orElse: () => _anak.first,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = AppScope.of(context).api;
      final d = await api.get(ApiUrl.waliMe);
      final anak = _asList(d is Map ? d['santris'] : null);
      if (!mounted) return;
      setState(() {
        _data = d as Map<String, dynamic>;
        _anak = anak;
        _selectedSantriId = anak.isNotEmpty ? '${anak.first['id']}' : null;
        _loading = false;
      });
      if (_selectedSantriId != null) _loadDetail(_selectedSantriId!);
      _loadNilaiSemuaAnak();
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e is ApiException
              ? e.message
              : 'Terjadi kesalahan tak terduga: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadDetail(String id) async {
    setState(() {
      _selectedSantriId = id;
      _detailLoading = true;
    });
    final api = AppScope.of(context).api;

    Future<List<Map<String, dynamic>>?> ambil(
      String url, {
      Map<String, String>? tambahan,
    }) async {
      try {
        return _asList(
          await api.get(url, query: {'santriId': id, ...?tambahan}),
        );
      } catch (e) {
        debugPrint('GAGAL muat $url: $e');
        return null;
      }
    }

    final hasil = await Future.wait([
      ambil(ApiUrl.absensi),
      ambil(ApiUrl.tahfidz),
    ]);
    if (!mounted || _selectedSantriId != id) return;

    int byTanggal(
      Map<String, dynamic> a,
      Map<String, dynamic> b,
      List<String> keys,
    ) => _first(b, keys).compareTo(_first(a, keys));

    setState(() {
      _absensiErr = hasil[0] == null;
      _tahfidzErr = hasil[1] == null;
      _absensi = (hasil[0] ?? [])..sort((a, b) => byTanggal(a, b, ['tanggal']));
      _tahfidz =
          hasil[1] ??
          []; // urutan dari server (tanggalSetor desc, createdAt desc)
      _detailLoading = false;
    });
  }

  Future<void> _loadNilaiSemuaAnak() async {
    final api = AppScope.of(context).api;
    if (mounted) setState(() => _nilaiLoading = true);
    try {
      final res = await api.get(
        ApiUrl.nilai,
        query: _nilaiSemuaTahun ? {'tahunAjaranId': 'semua'} : null,
      );
      final grouped = <String, List<Map<String, dynamic>>>{};
      for (final n in _asList(res)) {
        final santriId =
            (n['santriId'] ??
                    (n['santri'] is Map ? n['santri']['id'] : null) ??
                    '')
                .toString();
        if (santriId.isEmpty) continue;
        grouped.putIfAbsent(santriId, () => []).add(n);
      }
      if (!mounted) return;
      setState(() {
        _nilaiPerAnak
          ..clear()
          ..addAll(grouped);
        _nilaiErr = false;
        _nilaiLoading = false;
      });
    } catch (e) {
      debugPrint('GAGAL muat nilai semua anak: $e');
      if (mounted) {
        setState(() {
          _nilaiErr = true;
          _nilaiLoading = false;
        });
      }
    }
  }

  // -------------------------------------------------------------------
  // UI helpers
  // -------------------------------------------------------------------
  Widget _title(IconData icon, String text, {String? trailing}) {
    return Row(
      children: [
        Icon(icon, size: 18, color: _WS.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: _WS.ink,
            ),
          ),
        ),
        if (trailing != null)
          Text(
            trailing,
            style: const TextStyle(fontSize: 11.5, color: _WS.inkSecondary),
          ),
      ],
    );
  }

  Widget _card(List<Widget> children) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: _WS.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _WS.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }

  Widget _info(String text, {bool error = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Text(
        text,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 12.5,
          color: error ? _WS.errorText : _WS.inkSecondary,
        ),
      ),
    );
  }

  void _bukaProfil(Map<String, dynamic> a) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            SantriDetailScreen(santriId: '${a['id']}', readOnly: true),
      ),
    );
  }

  // ----- Selector anak (hanya muncul kalau punya lebih dari satu anak) -----
  Widget _anakSelector() {
    return SizedBox(
      height: 46,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: _anak.length,
        separatorBuilder: (_, __) => const SizedBox(width: 8),
        itemBuilder: (ctx, i) {
          final a = _anak[i];
          final id = '${a['id']}';
          final selected = _selectedSantriId == id;
          final nama = '${a['nama'] ?? 'Santri'}'.trim();
          final inisial = nama.isEmpty
              ? '?'
              : nama.characters.first.toUpperCase();
          final namaDepan = nama.split(' ').first;

          return GestureDetector(
            onTap: () {
              if (!selected) _loadDetail(id);
            },
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              padding: const EdgeInsets.fromLTRB(6, 6, 16, 6),
              decoration: BoxDecoration(
                color: selected ? _WS.primary : _WS.surface,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: selected ? _WS.primary : _WS.border),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 32,
                    height: 32,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected
                          ? Colors.white.withOpacity(0.16)
                          : _WS.sage,
                    ),
                    child: Text(
                      inisial,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: selected ? SC.gold : _WS.primary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    namaDepan,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: selected ? Colors.white : _WS.ink,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  // ----- Kartu profil anak (ketuk untuk membuka profil lengkap) -----
  Widget _profilAnak() {
    final a = _anakTerpilih;
    final nama = '${a['nama'] ?? 'Santri'}';
    final nis = '${a['nis'] ?? '-'}';
    final kelas = (a['kelas'] is Map ? a['kelas']['namaKelas'] : null)
        ?.toString();
    final status = a['status']?.toString();

    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [SC.primary, SC.primaryEnd],
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: SC.primary.withOpacity(0.25),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => _bukaProfil(a),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                right: -34,
                top: -40,
                child: Container(
                  width: 140,
                  height: 140,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white.withOpacity(0.08),
                      width: 1.5,
                    ),
                  ),
                ),
              ),
              Positioned(
                left: -28,
                bottom: -40,
                child: Container(
                  width: 100,
                  height: 100,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: SC.gold.withOpacity(0.08),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    SantriAvatar(
                      name: nama,
                      gender: a['jenisKelamin']?.toString(),
                      size: 60,
                      onDark: true,
                      badge: true,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            nama,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              SPill(
                                'NIS $nis',
                                icon: Icons.tag_rounded,
                                bg: Colors.white.withOpacity(0.14),
                                fg: Colors.white,
                              ),
                              if (kelas != null && kelas.trim().isNotEmpty)
                                SPill(
                                  kelas,
                                  icon: Icons.class_outlined,
                                  bg: SC.mint,
                                  fg: SC.primary,
                                ),
                              if (status != null && status.isNotEmpty)
                                SPill(
                                  status,
                                  bg: statusColors(status).bg,
                                  fg: statusColors(status).fg,
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: Colors.white.withOpacity(0.12),
                        border: Border.all(color: SC.gold.withOpacity(0.6)),
                      ),
                      child: const Icon(
                        Icons.arrow_forward_rounded,
                        size: 18,
                        color: SC.gold,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ----- Rapor Digital -----
  Widget _raporCard() {
    final anak = _anakTerpilih;
    return Container(
      decoration: BoxDecoration(
        color: _WS.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _WS.border),
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => RaporWaliScreen(santri: anak)),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: _WS.sage,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.description_outlined,
                    size: 20,
                    color: _WS.primary,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Rapor Digital',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: _WS.ink,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Lihat rapor ${anak['nama'] ?? 'santri'} yang sudah terbit',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: _WS.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right_rounded, color: _WS.primary),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ----- Kehadiran -----
  Widget _kehadiranSection() {
    int hitung(String s) =>
        _absensi.where((e) => '${e['status'] ?? ''}'.toLowerCase() == s).length;
    final hadir = hitung('hadir');
    final izin = hitung('izin');
    final sakit = hitung('sakit');
    final alpa = hitung('alpa');
    final total = _absensi.length;
    final persen = total > 0 ? (hadir / total * 100).round() : 0;

    const cHadir = _WS.successText;
    const cIzin = _WS.pendingText;
    const cSakit = _WS.gold;
    const cAlpa = _WS.errorText;

    Widget baris(String label, int v, Color c) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: _WS.inkSecondary,
              ),
            ),
          ),
          Text(
            '$v',
            style: const TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w800,
              color: _WS.ink,
            ),
          ),
        ],
      ),
    );

    return _card([
      if (_absensiErr)
        _info('Kehadiran belum bisa dimuat.', error: true)
      else if (total == 0)
        _info('Belum ada data kehadiran.')
      else ...[
        Row(
          children: [
            SizedBox(
              width: 108,
              height: 108,
              child: Stack(
                alignment: Alignment.center,
                children: [
                  CustomPaint(
                    size: const Size(108, 108),
                    painter: _DonutPainter(
                      values: [
                        hadir.toDouble(),
                        izin.toDouble(),
                        sakit.toDouble(),
                        alpa.toDouble(),
                      ],
                      colors: const [cHadir, cIzin, cSakit, cAlpa],
                      track: _WS.surfaceDim,
                      stroke: 12,
                    ),
                  ),
                  Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '$persen%',
                        style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          color: _WS.primary,
                          height: 1.1,
                        ),
                      ),
                      const Text(
                        'hadir',
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: _WS.inkSecondary,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 20),
            Expanded(
              child: Column(
                children: [
                  baris('Hadir', hadir, cHadir),
                  baris('Izin', izin, cIzin),
                  baris('Sakit', sakit, cSakit),
                  baris('Alpa', alpa, cAlpa),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            color: _WS.surfaceDim,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.event_note_outlined,
                size: 15,
                color: _WS.inkSecondary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Hadir $hadir dari $total pertemuan tercatat',
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: _WS.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    ]);
  }

  // ----- Tahfidz -----
  Widget _tahfidzTile(Map<String, dynamic> t) {
    final juz = _first(t, ['juz']);
    final hal = _first(t, ['halaman']);
    final tgl = _tgl(_first(t, ['tanggalSetor', 'tanggal']));
    final cat = _first(t, ['catatanUstadz', 'catatan']);
    final rentang = _rentangAyat(t);
    final jenis = _huruf(_first(t, ['jenis']));
    final kualitas = _huruf(_first(t, ['kualitas']));

    // Halaman hanya ditampilkan untuk data lama, karena di data baru nilainya estimasi.
    final judul = rentang.isNotEmpty
        ? rentang
        : 'Juz ${juz.isEmpty ? '-' : juz}${hal.isEmpty ? '' : ' • Hal. $hal'}';
    final meta = [
      if (rentang.isNotEmpty && juz.isNotEmpty) 'Juz $juz',
      if (jenis.isNotEmpty) jenis,
      if (kualitas.isNotEmpty) kualitas,
      tgl,
    ].join(' • ');

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: const BoxDecoration(
              color: _WS.goldSurface,
              shape: BoxShape.circle,
            ),
            child: Text(
              juz.isEmpty ? '-' : juz,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w800,
                color: _WS.gold,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  judul,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: _WS.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  meta,
                  style: const TextStyle(
                    fontSize: 11.5,
                    color: _WS.inkSecondary,
                  ),
                ),
                if (cat.isNotEmpty) ...[
                  const SizedBox(height: 3),
                  Text(
                    cat,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      fontStyle: FontStyle.italic,
                      color: _WS.inkSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _tahfidzSection() {
    final items = _tahfidz.take(5).toList();
    return _card([
      if (_tahfidzErr)
        _info('Tahfidz belum bisa dimuat.', error: true)
      else if (items.isEmpty)
        _info('Belum ada setoran tahfidz.')
      else
        for (int i = 0; i < items.length; i++) ...[
          if (i > 0) const Divider(height: 1, color: _WS.border),
          _tahfidzTile(items[i]),
        ],
    ]);
  }

  // ----- Nilai -----
  Widget _nilaiSection() {
    final toggle = Row(
      children: [
        _nilaiToggleChip('Tahun aktif', !_nilaiSemuaTahun),
        const SizedBox(width: 8),
        _nilaiToggleChip('Semua tahun', _nilaiSemuaTahun),
        const Spacer(),
        if (_nilaiLoading)
          SizedBox(
            width: 16,
            height: 16,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: _WS.primary,
            ),
          ),
      ],
    );

    if (_nilaiErr) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          toggle,
          const SizedBox(height: 10),
          WaliCard(child: _info('Nilai belum bisa dimuat.', error: true)),
        ],
      );
    }

    final anak = _anakTerpilih;
    final rows =
        _nilaiPerAnak['${anak['id']}'] ?? const <Map<String, dynamic>>[];

    if (_nilaiLoading && rows.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          toggle,
          const SizedBox(height: 10),
          WaliCard(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 18),
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: _WS.primary,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (rows.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          toggle,
          const SizedBox(height: 10),
          const WaliEmpty(
            message: 'Belum ada nilai untuk anak Anda pada periode ini.',
            icon: Icons.grade_outlined,
          ),
        ],
      );
    }

    final perMapel = <String, List<Map<String, dynamic>>>{};
    for (final n in rows) {
      final mapelId =
          (n['mapelId'] ?? (n['mapel'] is Map ? n['mapel']['id'] : null) ?? '')
              .toString();
      perMapel.putIfAbsent(mapelId, () => []).add(n);
    }

    DateTime? terbaru(List<Map<String, dynamic>> list) {
      DateTime? max;
      for (final n in list) {
        final t = DateTime.tryParse('${n['tanggal']}')?.toLocal();
        if (t == null) continue;
        if (max == null || t.isAfter(max)) max = t;
      }
      return max;
    }

    final mapelList = perMapel.entries.toList()
      ..sort((a, b) {
        final da = terbaru(a.value);
        final db = terbaru(b.value);
        if (da == null && db == null) return 0;
        if (da == null) return 1;
        if (db == null) return -1;
        return db.compareTo(da);
      });

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        toggle,
        const SizedBox(height: 10),
        for (final entry in mapelList)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: _NilaiMapelCard(
              entries: entry.value,
              semuaTahun: _nilaiSemuaTahun,
            ),
          ),
      ],
    );
  }

  Widget _nilaiToggleChip(String label, bool selected) {
    return Material(
      color: selected ? _WS.primary : _WS.surface,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: _nilaiLoading
            ? null
            : () {
                final baru = label == 'Semua tahun';
                if (baru == _nilaiSemuaTahun) return;
                setState(() => _nilaiSemuaTahun = baru);
                _loadNilaiSemuaAnak();
              },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? _WS.primary : _WS.border),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontFamily: 'Nunito',
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: selected ? Colors.white : _WS.inkSecondary,
            ),
          ),
        ),
      ),
    );
  }

  // -------------------------------------------------------------------
  // Build
  // -------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    Widget content;
    if (_loading) {
      content = loadingView();
    } else if (_error != null) {
      content = errorView(_error!, _load);
    } else if (_data == null || _anak.isEmpty) {
      content = emptyView('Akun belum terhubung ke data santri.');
    } else {
      content = RefreshIndicator(
        color: _WS.primary,
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
          children: [
            _title(
              Icons.family_restroom_outlined,
              _anak.length > 1 ? 'Anak Saya' : 'Profil Anak',
              trailing: _anak.length > 1 ? '${_anak.length} santri' : null,
            ),
            const SizedBox(height: 12),
            if (_anak.length > 1) ...[
              _anakSelector(),
              const SizedBox(height: 12),
            ],
            _profilAnak(),
            const SizedBox(height: 12),
            _raporCard(),
            const SizedBox(height: 20),
            if (_detailLoading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 32),
                child: Center(child: CircularProgressIndicator()),
              )
            else ...[
              _title(Icons.fact_check_outlined, 'Kehadiran'),
              const SizedBox(height: 10),
              _kehadiranSection(),
              const SizedBox(height: 20),
              _title(
                Icons.auto_stories_outlined,
                'Tahfidz',
                trailing: 'Setoran terbaru',
              ),
              const SizedBox(height: 10),
              _tahfidzSection(),
              const SizedBox(height: 20),
              _title(Icons.grade_outlined, 'Nilai'),
              const SizedBox(height: 10),
              _nilaiSection(),
            ],
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: _WS.background,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: content,
        ),
      ),
    );
  }
}

/// Donat bersegmen untuk komposisi kehadiran (hadir / izin / sakit / alpa).
class _NilaiMapelCard extends StatefulWidget {
  final List<Map<String, dynamic>> entries;
  final bool semuaTahun;

  const _NilaiMapelCard({required this.entries, required this.semuaTahun});

  @override
  State<_NilaiMapelCard> createState() => _NilaiMapelCardState();
}

class _NilaiMapelCardState extends State<_NilaiMapelCard> {
  bool _buka = false;

  static DateTime? _tanggal(Map<String, dynamic> n) =>
      DateTime.tryParse('${n['tanggal']}')?.toLocal();

  @override
  Widget build(BuildContext context) {
    final entries = widget.entries;
    final nilaiall = [for (final n in entries) angkaNilai(n['nilai'])];
    final rata = nilaiall.isEmpty
        ? 0.0
        : nilaiall.reduce((a, b) => a + b) / nilaiall.length;

    final urut = [...entries]
      ..sort((a, b) {
        final da = _tanggal(a);
        final db = _tanggal(b);
        if (da != null && db != null && da != db) return db.compareTo(da);
        if (da == null && db != null) return 1;
        if (da != null && db == null) return -1;
        final ua = (a['urutan'] as num?)?.toInt() ?? 0;
        final ub = (b['urutan'] as num?)?.toInt() ?? 0;
        return ub.compareTo(ua);
      });

    final latest = urut.isEmpty ? null : urut.first;
    final latestNilai = latest == null ? null : angkaNilai(latest['nilai']);
    final trend = latestNilai == null ? null : latestNilai - rata;

    final mapel =
        (entries.first['mapel'] is Map
                ? entries.first['mapel']['namaMapel']
                : null)
            ?.toString() ??
        'Mata pelajaran';

    final perTanggal = <String, List<Map<String, dynamic>>>{};
    for (final n in urut) {
      final t = _tanggal(n);
      final key = t == null
          ? '-'
          : '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
      perTanggal.putIfAbsent(key, () => []).add(n);
    }

    return WaliCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: WU.goldSurface,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: WU.gold.withOpacity(0.25)),
                ),
                child: const Center(
                  child: Icon(
                    Icons.menu_book_rounded,
                    size: 20,
                    color: WU.gold,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      mapel,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'Nunito',
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        color: WU.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${entries.length} penilaian • terakhir ${latest == null ? '-' : tanggalIndo(_tanggal(latest))}',
                      style: const TextStyle(
                        fontFamily: 'Nunito',
                        fontSize: 11,
                        color: WU.inkSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                children: [
                  ScoreBadge(value: rata, size: 44),
                  const SizedBox(height: 2),
                  const Text(
                    'rata-rata',
                    style: TextStyle(
                      fontFamily: 'Nunito',
                      fontSize: 9.5,
                      color: WU.inkSecondary,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              value: (rata / 100).clamp(0.0, 1.0).toDouble(),
              minHeight: 6,
              backgroundColor: WU.surfaceDim,
              valueColor: AlwaysStoppedAnimation<Color>(warnaNilai(rata)),
            ),
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              if (trend != null) ...[
                Icon(
                  trend >= 0
                      ? Icons.trending_up_rounded
                      : Icons.trending_down_rounded,
                  size: 14,
                  color: trend >= 0 ? WU.successText : WU.errorText,
                ),
                const SizedBox(width: 3),
                Text(
                  trend >= 0 ? 'Di atas rata-rata' : 'Di bawah rata-rata',
                  style: TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: trend >= 0 ? WU.successText : WU.errorText,
                  ),
                ),
              ],
              const Spacer(),
              TextButton.icon(
                onPressed: () => setState(() => _buka = !_buka),
                icon: Icon(
                  _buka ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  size: 18,
                ),
                label: Text(
                  _buka ? 'Tutup riwayat' : 'Riwayat (${entries.length})',
                  style: const TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: TextButton.styleFrom(
                  foregroundColor: WU.primary,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
          AnimatedCrossFade(
            firstChild: const SizedBox(width: double.infinity),
            secondChild: Column(
              children: [
                const Divider(height: 14, color: WU.border),
                for (final entry in perTanggal.entries)
                  _riwayatTanggal(entry.value),
              ],
            ),
            crossFadeState: _buka
                ? CrossFadeState.showSecond
                : CrossFadeState.showFirst,
            duration: const Duration(milliseconds: 180),
          ),
        ],
      ),
    );
  }

  Widget _riwayatTanggal(List<Map<String, dynamic>> rows) {
    final t = _tanggal(rows.first);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.calendar_today_rounded,
                size: 11,
                color: WU.gold,
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  labelHari(t),
                  style: const TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: WU.inkSecondary,
                  ),
                ),
              ),
              if (widget.semuaTahun)
                Text(
                  'TA ${taDariTanggal(t)}',
                  style: const TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 10,
                    color: WU.inkSecondary,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 5),
          for (final n in rows) _riwayatBaris(n, jumlah: rows.length),
        ],
      ),
    );
  }

  Widget _riwayatBaris(Map<String, dynamic> n, {required int jumlah}) {
    final v = angkaNilai(n['nilai']);
    final jenis = labelJenisNilai(n['jenis']);
    final skill = labelSkillNilai(n['skill']);
    final urutan = (n['urutan'] as num?)?.toInt();
    final sesi = (jumlah > 1 && skill.isEmpty) ? 'Sesi ${urutan ?? 1}' : null;
    final label = skill.isNotEmpty ? '$jenis • $skill' : jenis;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 5,
              runSpacing: 4,
              children: [
                WaliPill(label: label, bg: WU.surfaceDim, fg: WU.inkSecondary),
                if (sesi != null)
                  WaliPill(label: sesi, bg: WU.goldSurface, fg: WU.gold),
              ],
            ),
          ),
          const SizedBox(width: 8),
          WaliPill(
            label: v.toStringAsFixed(0),
            bg: latarNilai(v),
            fg: warnaNilai(v),
          ),
        ],
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  final List<double> values;
  final List<Color> colors;
  final Color track;
  final double stroke;

  _DonutPainter({
    required this.values,
    required this.colors,
    required this.track,
    required this.stroke,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final base = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..isAntiAlias = true;

    canvas.drawArc(rect, 0, math.pi * 2, false, base..color = track);

    final total = values.fold<double>(0, (a, b) => a + b);
    if (total <= 0) return;

    final aktif = values.where((v) => v > 0).length;
    final gap = aktif > 1 ? 0.07 : 0.0;
    var start = -math.pi / 2;

    for (var i = 0; i < values.length; i++) {
      if (values[i] <= 0) continue;
      final sweep = values[i] / total * math.pi * 2;
      final seg = sweep > gap ? sweep - gap : sweep;
      canvas.drawArc(
        rect,
        start + (sweep - seg) / 2,
        seg,
        false,
        base..color = colors[i],
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(covariant _DonutPainter old) =>
      old.values != values || old.colors != colors || old.track != track;
}

const _namaSurat = [
  "Al-Fatihah",
  "Al-Baqarah",
  "Ali 'Imran",
  "An-Nisa'",
  "Al-Ma'idah",
  "Al-An'am",
  "Al-A'raf",
  "Al-Anfal",
  "At-Taubah",
  "Yunus",
  "Hud",
  "Yusuf",
  "Ar-Ra'd",
  "Ibrahim",
  "Al-Hijr",
  "An-Nahl",
  "Al-Isra'",
  "Al-Kahf",
  "Maryam",
  "Ta Ha",
  "Al-Anbiya'",
  "Al-Hajj",
  "Al-Mu'minun",
  "An-Nur",
  "Al-Furqan",
  "Asy-Syu'ara'",
  "An-Naml",
  "Al-Qasas",
  "Al-'Ankabut",
  "Ar-Rum",
  "Luqman",
  "As-Sajdah",
  "Al-Ahzab",
  "Saba'",
  "Fatir",
  "Ya Sin",
  "As-Saffat",
  "Sad",
  "Az-Zumar",
  "Gafir",
  "Fussilat",
  "Asy-Syura",
  "Az-Zukhruf",
  "Ad-Dukhan",
  "Al-Jasiyah",
  "Al-Ahqaf",
  "Muhammad",
  "Al-Fath",
  "Al-Hujurat",
  "Qaf",
  "Az-Zariyat",
  "At-Tur",
  "An-Najm",
  "Al-Qamar",
  "Ar-Rahman",
  "Al-Waqi'ah",
  "Al-Hadid",
  "Al-Mujadalah",
  "Al-Hasyr",
  "Al-Mumtahanah",
  "As-Saff",
  "Al-Jumu'ah",
  "Al-Munafiqun",
  "At-Tagabun",
  "At-Talaq",
  "At-Tahrim",
  "Al-Mulk",
  "Al-Qalam",
  "Al-Haqqah",
  "Al-Ma'arij",
  "Nuh",
  "Al-Jinn",
  "Al-Muzzammil",
  "Al-Muddassir",
  "Al-Qiyamah",
  "Al-Insan",
  "Al-Mursalat",
  "An-Naba'",
  "An-Nazi'at",
  "'Abasa",
  "At-Takwir",
  "Al-Infitar",
  "Al-Mutaffifin",
  "Al-Insyiqaq",
  "Al-Buruj",
  "At-Tariq",
  "Al-A'la",
  "Al-Gasyiyah",
  "Al-Fajr",
  "Al-Balad",
  "Asy-Syams",
  "Al-Lail",
  "Ad-Duha",
  "Asy-Syarh",
  "At-Tin",
  "Al-'Alaq",
  "Al-Qadr",
  "Al-Bayyinah",
  "Az-Zalzalah",
  "Al-'Adiyat",
  "Al-Qari'ah",
  "At-Takasur",
  "Al-'Asr",
  "Al-Humazah",
  "Al-Fil",
  "Quraisy",
  "Al-Ma'un",
  "Al-Kausar",
  "Al-Kafirun",
  "An-Nasr",
  "Al-Masad",
  "Al-Ikhlas",
  "Al-Falaq",
  "An-Nas",
];

String _surat(int? n) =>
    (n != null && n >= 1 && n <= _namaSurat.length) ? _namaSurat[n - 1] : '';

/// "Al-Baqarah 1–20" atau "Al-Baqarah 5 – Ali 'Imran 10".
/// Kosong kalau datanya dari jalur lama (belum ada surat/ayat).
String _rentangAyat(Map<String, dynamic> t) {
  final sm = int.tryParse(_first(t, ['suratMulai']));
  final am = int.tryParse(_first(t, ['ayatMulai']));
  final ss = int.tryParse(_first(t, ['suratSelesai']));
  final as_ = int.tryParse(_first(t, ['ayatSelesai']));
  if (sm == null || am == null || ss == null || as_ == null) return '';
  final nm = _surat(sm), ns = _surat(ss);
  if (nm.isEmpty || ns.isEmpty) return '';
  return sm == ss ? '$nm $am–$as_' : '$nm $am – $ns $as_';
}

String _huruf(String s) =>
    s.isEmpty ? '' : s[0].toUpperCase() + s.substring(1).toLowerCase();
