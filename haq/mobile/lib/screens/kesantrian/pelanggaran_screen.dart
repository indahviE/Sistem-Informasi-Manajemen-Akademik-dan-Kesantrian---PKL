import 'package:flutter/material.dart';

import '../../services/api_client.dart';
import '../../services/app_scope.dart';
import '../ui_utils.dart';
import '../p_theme.dart';
import '../wali/wali_ui.dart';
import '../signup_screen.dart' show PText;

// ============================================================================
// Catatan field yang diasumsikan dikirim/diterima backend untuk Pelanggaran:
// Field inti (id, santriId, jenisPelanggaran, poin, tanggal, pelaporId,
// tindakLanjut, status) sudah ada di schema. Field berikut masih ASUMSI
// opsional — kalau backend belum punya kolomnya, nilainya cukup diabaikan
// tanpa bikin request gagal, dan baris terkait di UI otomatis disembunyikan:
//   - keterangan     : String  (deskripsi detail pelanggaran, textarea)
//   - santri (nested): { id, nama, nis, asrama, kelas: { namaKelas } }
//     -> kalau endpoint GET /api/pelanggaran belum nge-include relasi ini,
//        kode akan fallback cari dari daftar /api/santri berdasarkan santriId.
// ============================================================================

const List<Map<String, Object>> _jenisPelanggaranPresets = [
  {'label': 'Keluar Tanpa Izin', 'poin': 3},
  {'label': 'Tidak Jamaah', 'poin': 2},
  {'label': 'Tidak Disiplin', 'poin': 1},
  {'label': 'Terlambat Masuk Jam Belajar', 'poin': 1},
  {'label': 'Membawa Barang Terlarang / HP', 'poin': 5},
];

const List<String> _tindakLanjutOptions = [
  'Tidak ada',
  'Peringatan Lisan',
  'Peringatan Tertulis (SP 1)',
  'Panggilan Orang Tua / Wali',
  'Skorsing Asrama',
];

const _hariIndo = [
  '',
  'Senin',
  'Selasa',
  'Rabu',
  'Kamis',
  "Jum'at",
  'Sabtu',
  'Minggu',
];
const _bulanPendekPelanggaran = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'Mei',
  'Jun',
  'Jul',
  'Ags',
  'Sep',
  'Okt',
  'Nov',
  'Des',
];
const _bulanPanjangPelanggaran = [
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

const Color _kBorder = Color(0xFFE9E8E2);
const Color _kRed = Color(0xFFBE123C);
const Color _kAmber = Color(0xFF92650C);

String _initialsOf(String nama) {
  final parts = nama
      .trim()
      .split(RegExp(r'\s+'))
      .where((e) => e.isNotEmpty)
      .toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1)
    return parts[0].substring(0, parts[0].length >= 2 ? 2 : 1).toUpperCase();
  return (parts[0][0] + parts[1][0]).toUpperCase();
}

String _fmtTanggalLengkap(DateTime t) {
  final hari = _hariIndo[t.weekday];
  final jam =
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  return '$hari, ${t.day} ${_bulanPendekPelanggaran[t.month - 1]} ${t.year} • $jam WIB';
}

Color _poinBg(int poin) {
  if (poin >= 4) return const Color(0xFFFFE4E6);
  if (poin >= 2) return const Color(0xFFFEF0CC);
  return const Color(0xFFDDF0E3);
}

Color _poinFg(int poin) {
  if (poin >= 4) return _kRed;
  if (poin >= 2) return _kAmber;
  return PTheme.primary;
}

String _kategoriPoin(int poin) {
  if (poin >= 4) return 'Berat';
  if (poin >= 2) return 'Sedang';
  return 'Ringan';
}

IconData _poinIcon(int poin) {
  if (poin >= 4) return Icons.report_rounded;
  if (poin >= 2) return Icons.warning_amber_rounded;
  return Icons.info_outline_rounded;
}

/// Ambil SEMUA santri (bukan hanya halaman pertama). Loop per halaman sampai
/// habis; kalau backend mengabaikan parameter `page`, loop berhenti sendiri
/// karena tidak ada santri baru.
Future<List<Map<String, dynamic>>> _fetchSemuaSantri(dynamic api) async {
  const perPage = 100;
  final byId = <String, Map<String, dynamic>>{};
  for (var page = 1; page <= 50; page++) {
    dynamic res;
    try {
      res = await api.get(
        ApiUrl.santri,
        query: {'perPage': '$perPage', 'page': '$page'},
      );
    } catch (_) {
      if (page == 1) rethrow;
      break;
    }
    final raw = res is List
        ? res
        : (res is Map ? (res['items'] ?? res['data']) : null);
    final items = (raw is List ? raw : const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    var baru = 0;
    for (final s in items) {
      final id = s['id']?.toString();
      if (id != null && !byId.containsKey(id)) {
        byId[id] = s;
        baru++;
      }
    }
    if (baru == 0 || items.length < perPage) break;
  }
  return byId.values.toList();
}

class PelanggaranScreen extends StatefulWidget {
  final VoidCallback? onBack;
  final String subtitle;
  const PelanggaranScreen({
    super.key,
    this.onBack,
    this.subtitle = 'Musyrif • Riwayat Pelanggaran',
  });

  @override
  State<PelanggaranScreen> createState() => _PelanggaranScreenState();
}

class _PelanggaranScreenState extends State<PelanggaranScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _all = [];
  List<Map<String, dynamic>> _santris = [];

  // BARU: pagination
  static const _perPage = 20;
  int _page = 1;
  int _total = 0;
  bool _loadingMore = false;
  bool get _hasMore => _all.length < _total;

  final _searchCtrl = TextEditingController();
  String _query = '';
  String _timeFilter = 'Semua';
  String _roomFilter = 'Semua Kamar';
  String? _childFilterId;

  bool get _isWali => AppScope.of(context).user?.isWali == true;
  bool get _isPimpinan => AppScope.of(context).user?.isPimpinan == true;

  /// Tombol kembali: hanya untuk non-wali (wali sudah punya tab bawah).
  bool get _showBack =>
      !_isWali && (widget.onBack != null || Navigator.of(context).canPop());

  void _handleBack() {
    if (widget.onBack != null) {
      widget.onBack!();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  void initState() {
    super.initState();
    _searchCtrl.addListener(
      () => setState(() => _query = _searchCtrl.text.trim().toLowerCase()),
    );
    Future.microtask(_load);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool showSpinner = true}) async {
    setState(() {
      if (showSpinner) _loading = true;
      _error = null;
    });
    try {
      final api = AppScope.of(context).api;
      final isWali = _isWali;
      final results = await Future.wait<dynamic>([
        api.get(
          ApiUrl.pelanggaran,
          query: {'page': '1', 'perPage': '$_perPage'},
        ),
        isWali ? api.get(ApiUrl.waliMe) : _fetchSemuaSantri(api),
      ]);
      final pelanggaranRaw = results[0];
      final santriRaw = isWali
          ? (results[1] is Map ? (results[1] as Map)['santris'] : null)
          : results[1];
      final list =
          (pelanggaranRaw is List
                  ? pelanggaranRaw
                  : (pelanggaranRaw['items'] as List? ?? []))
              .map((e) => (e as Map).cast<String, dynamic>())
              .toList();
      final santris =
          (santriRaw is List
                  ? santriRaw
                  : (santriRaw is Map
                        ? (santriRaw['items'] as List? ?? [])
                        : []))
              .map((e) => (e as Map).cast<String, dynamic>())
              .toList();
      final total = pelanggaranRaw is Map
          ? ((pelanggaranRaw['total'] as num?)?.toInt() ?? list.length)
          : list.length; // BARU
      list.sort((a, b) {
        final ta =
            DateTime.tryParse(a['tanggal']?.toString() ?? '')?.toLocal() ??
            DateTime(2000);
        final tb =
            DateTime.tryParse(b['tanggal']?.toString() ?? '')?.toLocal() ??
            DateTime(2000);
        return tb.compareTo(ta);
      });
      if (!mounted) return;
      setState(() {
        _all = list;
        _santris = santris;
        _page = 1; // BARU
        _total = total; // BARU
        _loading = false;
      });
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = 'Gagal memuat data pelanggaran: $e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final api = AppScope.of(context).api;
      final res = await api.get(
        ApiUrl.pelanggaran,
        query: {'page': '${_page + 1}', 'perPage': '$_perPage'},
      );
      final raw = (res is Map ? res['items'] : res) as List? ?? const [];
      final baru = raw.map((e) => (e as Map).cast<String, dynamic>()).toList();
      if (!mounted) return;
      final ids = _all.map((e) => e['id']).toSet();
      setState(() {
        _all = [..._all, ...baru.where((e) => !ids.contains(e['id']))];
        _page++;
        _loadingMore = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      _toast(e.message, error: true);
    } catch (_) {
      if (!mounted) return;
      setState(() => _loadingMore = false);
      _toast('Gagal memuat data berikutnya.', error: true);
    }
  }

  Map<String, dynamic>? _santriOf(Map<String, dynamic> p) {
    final nested = p['santri'];
    if (nested is Map) return nested.cast<String, dynamic>();
    final id = p['santriId'];
    for (final s in _santris) {
      if (s['id'] == id) return s;
    }
    return null;
  }

  String _kelasLabel(Map<String, dynamic>? santri) {
    final kelasRaw = santri?['kelas'];
    if (kelasRaw is Map)
      return (kelasRaw['namaKelas'] ?? kelasRaw['nama'] ?? '-').toString();
    return kelasRaw?.toString() ?? '-';
  }

  String _asramaLabel(Map<String, dynamic>? santri) {
    final raw = santri?['asrama'];
    if (raw is Map) return (raw['nama'] ?? '-').toString();
    final s = raw?.toString() ?? '';
    return s.isEmpty ? '-' : s;
  }

  List<String> get _rooms {
    final set = <String>{};
    for (final p in _all) {
      final asrama = _santriOf(p)?['asrama']?.toString();
      if (asrama != null && asrama.isNotEmpty) set.add(asrama);
    }
    final sorted = set.toList()..sort();
    return ['Semua Kamar', ...sorted];
  }

  bool _matchesTime(DateTime t, String filter) {
    final now = DateTime.now();
    if (filter == 'Minggu Ini') return now.difference(t).inDays <= 7;
    if (filter == 'Bulan Ini')
      return t.year == now.year && t.month == now.month;
    return true;
  }

  int _countTime(String filter) {
    return _all.where((p) {
      final t = DateTime.tryParse(p['tanggal']?.toString() ?? '')?.toLocal();
      return t != null && _matchesTime(t, filter);
    }).length;
  }

  List<Map<String, dynamic>> get _filtered {
    return _all.where((p) {
      final santri = _santriOf(p);
      final nama = (santri?['nama'] ?? '').toString().toLowerCase();
      final nis = (santri?['nis'] ?? '').toString().toLowerCase();
      final jenis = (p['jenisPelanggaran'] ?? '').toString().toLowerCase();
      final matchQuery =
          _query.isEmpty ||
          nama.contains(_query) ||
          nis.contains(_query) ||
          jenis.contains(_query);

      final matchRoom =
          _roomFilter == 'Semua Kamar' ||
          (santri?['asrama']?.toString() == _roomFilter);

      final t = DateTime.tryParse(p['tanggal']?.toString() ?? '')?.toLocal();
      final matchTime = t == null || _matchesTime(t, _timeFilter);

      final matchChild =
          _childFilterId == null || '${p['santriId'] ?? ''}' == _childFilterId;

      return matchQuery && matchRoom && matchTime && matchChild;
    }).toList();
  }

  /// Notifikasi melayang bertema (sama dengan `_toast` di absensi_screen.dart).
  void _toast(String title, {String? subtitle, bool error = false}) {
    if (!mounted) return;
    const gold = Color(0xFFC5A059);
    const errorBg = Color(0xFFFEE2E2);
    const errorText = Color(0xFF991B1B);
    final w = MediaQuery.of(context).size.width;
    final side = w > 472 ? (w - 440) / 2 : 16.0;
    final fg = error ? errorText : Colors.white;

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: error ? errorBg : PTheme.primary,
          elevation: 6,
          margin: EdgeInsets.fromLTRB(side, 0, side, 16),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          duration: Duration(seconds: error ? 4 : 3),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: error
                  ? errorText.withOpacity(0.25)
                  : gold.withOpacity(0.5),
            ),
          ),
          content: Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: error ? Colors.white : gold.withOpacity(0.18),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  error ? Icons.error_outline : Icons.check_rounded,
                  size: 18,
                  color: error ? errorText : gold,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w800,
                        color: fg,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: TextStyle(
                          fontSize: 11.5,
                          color: fg.withOpacity(0.75),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
  }

  Future<void> _openInput() async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) =>
          _InputPelanggaranDialog(santris: _santris, allPelanggaran: _all),
    );
    if (result == null) return;
    try {
      final api = AppScope.of(context).api;
      await api.post(ApiUrl.pelanggaran, result);
      _load(showSpinner: false);
      if (!mounted) return;
      String? nama;
      for (final s in _santris) {
        if (s['id'] == result['santriId']) nama = s['nama']?.toString();
      }
      _toast(
        'Pelanggaran berhasil dicatat',
        subtitle:
            '${nama ?? 'Santri'} • +${result['poin']} poin • Wali telah dinotifikasi',
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      _toast(e.message, error: true);
    }
  }

  // ---------------------------------------------------------------------
  // BUILD
  // ---------------------------------------------------------------------
  @override
  Widget build(BuildContext context) {
    final isWali = _isWali;
    final filtered = _filtered;

    return Scaffold(
      backgroundColor: PTheme.background,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildHeader(),
                    Expanded(
                      child: _loading
                          ? loadingView()
                          : _error != null
                          ? errorView(_error!, _load)
                          : RefreshIndicator(
                              onRefresh: () => _load(showSpinner: false),
                              child: filtered.isEmpty
                                  ? ListView(
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      padding: const EdgeInsets.fromLTRB(
                                        16,
                                        8,
                                        16,
                                        24,
                                      ),
                                      children: [
                                        _buildFilterBar(),
                                        isWali
                                            ? WaliEmpty(
                                                message: _all.isEmpty
                                                    ? 'Belum ada catatan pelanggaran untuk anak Anda.'
                                                    : 'Tidak ada catatan di filter ini.',
                                                icon: Icons
                                                    .verified_user_outlined,
                                              )
                                            : emptyView(
                                                _all.isEmpty
                                                    ? 'Belum ada catatan pelanggaran.'
                                                    : 'Tidak ada hasil yang cocok.',
                                              ),
                                        if (_hasMore) _loadMoreButton(), // BARU
                                      ],
                                    )
                                  : ListView(
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      padding: EdgeInsets.fromLTRB(
                                        16,
                                        8,
                                        16,
                                        (isWali || _isPimpinan) ? 24 : 100,
                                      ),
                                      children: _buildListChildren(
                                        filtered,
                                        isWali,
                                      ),
                                    ),
                            ),
                    ),
                  ],
                ),
                if (!isWali && !_isPimpinan)
                  Positioned(
                    right: 16,
                    bottom: 16,
                    child: FloatingActionButton.extended(
                      onPressed: _openInput,
                      tooltip: 'Catat Pelanggaran',
                      elevation: 4,
                      backgroundColor: PTheme.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text(
                        'Catat Pelanggaran',
                        style: TextStyle(
                          fontFamily: 'Nunito',
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildListChildren(
    List<Map<String, dynamic>> filtered,
    bool isWali,
  ) {
    final children = <Widget>[_buildFilterBar(), _buildRingkasan(filtered)];
    if (isWali) {
      // Wali: satu kartu per anak per bulan. Tanggal menjadi timeline di dalam
      // kartu, bukan satu kartu untuk setiap hari.
      final groups = <String, List<Map<String, dynamic>>>{};
      for (final p in filtered) {
        final t = DateTime.tryParse(p['tanggal']?.toString() ?? '')?.toLocal();
        final bulan = t == null ? '-' : '${t.year}-${t.month}';
        final key = '${p['santriId'] ?? ''}|$bulan';
        groups.putIfAbsent(key, () => []).add(p);
      }
      for (final group in groups.values) {
        children.add(const SizedBox(height: 12));
        children.add(_pelanggaranBulanCard(group));
      }
    } else {
      String? lastKey;
      for (final p in filtered) {
        final t = DateTime.tryParse(p['tanggal']?.toString() ?? '')?.toLocal();
        final key = t == null ? '-' : '${t.year}-${t.month}';
        if (key != lastKey) {
          children.add(
            _groupHeader(
              t == null
                  ? 'Tanpa Tanggal'
                  : '${_bulanPanjangPelanggaran[t.month - 1]} ${t.year}',
            ),
          );
          lastKey = key;
        }
        children.add(_pelanggaranCard(p));
      }
    }
    if (_hasMore) children.add(_loadMoreButton()); // BARU
    if (isWali) children.add(_waliPanduan());
    return children;
  }

  Widget _loadMoreButton() {
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 8),
      child: Center(
        child: _loadingMore
            ? SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: PTheme.primary,
                ),
              )
            : OutlinedButton.icon(
                onPressed: _loadMore,
                icon: const Icon(Icons.expand_more_rounded, size: 18),
                label: Text(
                  'Muat lebih banyak (${_all.length} dari $_total)',
                  style: const TextStyle(
                    fontFamily: 'Nunito',
                    fontWeight: FontWeight.w700,
                  ),
                ),
                style: OutlinedButton.styleFrom(
                  foregroundColor: PTheme.primary,
                  side: const BorderSide(color: _kBorder),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(999),
                  ),
                ),
              ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Header
  // ---------------------------------------------------------------------
  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
      color: PTheme.background,
      child: Row(
        children: [
          if (_showBack)
            Container(
              margin: const EdgeInsets.only(right: 12),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _kBorder),
              ),
              child: IconButton(
                onPressed: _handleBack,
                tooltip: 'Kembali',
                icon: Icon(
                  Icons.arrow_back_rounded,
                  color: PTheme.primary,
                  size: 20,
                ),
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
              ),
            )
          else
            const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Riwayat Pelanggaran',
                  style: TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: Color(0xFF1B1C1A),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _isWali ? 'Riwayat pelanggaran anak Anda' : widget.subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: PText.bodySm,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
            decoration: BoxDecoration(
              color: PTheme.primary.withOpacity(0.10),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.folder_open_rounded,
                  size: 13,
                  color: PTheme.primary,
                ),
                const SizedBox(width: 5),
                Text(
                  '$_total',
                  style: TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 12,
                    fontWeight: FontWeight.w800,
                    color: PTheme.primary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Filter
  // ---------------------------------------------------------------------
  Widget _buildFilterBar() {
    const waktu = ['Semua', 'Minggu Ini', 'Bulan Ini'];
    final rooms = _rooms;

    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!_isWali) ...[
            Container(
              height: 48,
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: _kBorder),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(0.025),
                    blurRadius: 8,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: TextField(
                controller: _searchCtrl,
                style: PText.bodyMd.copyWith(color: PTheme.ink),
                decoration: InputDecoration(
                  border: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 14),
                  hintText: 'Cari nama santri, NIS, atau pelanggaran...',
                  hintStyle: PText.bodySm,
                  prefixIcon: const Icon(
                    Icons.search_rounded,
                    size: 20,
                    color: PTheme.inkSecondary,
                  ),
                  suffixIcon: _query.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close_rounded, size: 18),
                          onPressed: () => _searchCtrl.clear(),
                        ),
                ),
              ),
            ),
            const SizedBox(height: 10),
          ],
          // Segmented control periode
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _kBorder),
            ),
            child: Row(
              children: [
                for (final f in waktu)
                  Expanded(
                    child: _segmentItem(
                      label: f,
                      count: f == 'Semua' ? _all.length : _countTime(f),
                      selected: _timeFilter == f,
                      onTap: () => setState(() => _timeFilter = f),
                    ),
                  ),
              ],
            ),
          ),
          if (!_isWali && rooms.length > 1) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 34,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: rooms.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final r = rooms[i];
                  return _chip(
                    label: r,
                    icon: i == 0
                        ? Icons.apps_rounded
                        : Icons.meeting_room_outlined,
                    selected: _roomFilter == r,
                    onTap: () => setState(() => _roomFilter = r),
                  );
                },
              ),
            ),
          ],
          if (_isWali && _santris.length > 1) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 34,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _santris.length + 1,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, i) {
                  final semua = i == 0;
                  final s = semua ? null : _santris[i - 1];
                  final id = semua ? null : '${s?['id']}';
                  final nama = semua
                      ? 'Semua anak'
                      : '${s?['nama'] ?? 'Santri'}';
                  return _chip(
                    label: nama,
                    icon: semua
                        ? Icons.family_restroom_rounded
                        : Icons.person_outline_rounded,
                    selected: _childFilterId == id,
                    onTap: () => setState(() => _childFilterId = id),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _segmentItem({
    required String label,
    required int count,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 4),
        decoration: BoxDecoration(
          color: selected ? PTheme.primary : Colors.transparent,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w800,
                  color: selected ? Colors.white : PTheme.inkSecondary,
                ),
              ),
            ),
            const SizedBox(width: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: selected
                    ? Colors.white.withOpacity(0.22)
                    : PTheme.background,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count',
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  color: selected ? Colors.white : PTheme.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _chip({
    required String label,
    IconData? icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Material(
      color: selected ? PTheme.primary : Colors.white,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? PTheme.primary : _kBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 14,
                  color: selected ? Colors.white : PTheme.inkSecondary,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : PTheme.inkSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Ringkasan (mengikuti filter yang sedang aktif)
  // ---------------------------------------------------------------------
  Widget _buildRingkasan(List<Map<String, dynamic>> data) {
    var totalPoin = 0;
    var ringan = 0;
    var sedang = 0;
    var berat = 0;
    for (final p in data) {
      final poin = (p['poin'] as num?)?.toInt() ?? 0;
      totalPoin += poin;
      if (poin >= 4) {
        berat++;
      } else if (poin >= 2) {
        sedang++;
      } else {
        ringan++;
      }
    }
    final belum = data
        .where((p) => (p['status'] ?? 'DICATAT').toString() == 'DICATAT')
        .length;

    Widget stat(String value, String label, IconData icon) => Expanded(
      child: Column(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: Colors.white.withOpacity(0.14),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 16, color: Colors.white),
          ),
          const SizedBox(height: 8),
          Text(
            value,
            style: const TextStyle(
              fontFamily: 'Nunito',
              fontSize: 22,
              fontWeight: FontWeight.w800,
              color: Colors.white,
            ),
          ),
          const SizedBox(height: 1),
          Text(
            label,
            style: TextStyle(
              fontFamily: 'Nunito',
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: Colors.white.withOpacity(0.8),
            ),
          ),
        ],
      ),
    );

    Widget divider() =>
        Container(width: 1, height: 50, color: Colors.white.withOpacity(0.18));

    Widget legend(Color c, String label, int n) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: c, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          '$label $n',
          style: TextStyle(
            fontFamily: 'Nunito',
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: Colors.white.withOpacity(0.85),
          ),
        ),
      ],
    );

    const cRingan = Color(0xFF86EFAC);
    const cSedang = Color(0xFFFCD34D);
    const cBerat = Color(0xFFFDA4AF);
    final total = ringan + sedang + berat;

    return Container(
      margin: const EdgeInsets.only(top: 6, bottom: 4),
      padding: const EdgeInsets.fromLTRB(12, 18, 12, 14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [PTheme.primary, PTheme.primary.withOpacity(0.80)],
        ),
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: PTheme.primary.withOpacity(0.22),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              stat('${data.length}', 'Catatan', Icons.description_outlined),
              divider(),
              stat('$totalPoin', 'Total Poin', Icons.stars_rounded),
              divider(),
              stat(
                _isWali ? '$belum' : '$berat',
                _isWali ? 'Belum Ditindak' : 'Kategori Berat',
                _isWali ? Icons.edit_note_rounded : Icons.warning_amber_rounded,
              ),
            ],
          ),
          if (total > 0) ...[
            const SizedBox(height: 16),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 7,
                child: Row(
                  children: [
                    if (ringan > 0)
                      Expanded(
                        flex: ringan,
                        child: Container(color: cRingan),
                      ),
                    if (sedang > 0)
                      Expanded(
                        flex: sedang,
                        child: Container(color: cSedang),
                      ),
                    if (berat > 0)
                      Expanded(
                        flex: berat,
                        child: Container(color: cBerat),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                legend(cRingan, 'Ringan', ringan),
                legend(cSedang, 'Sedang', sedang),
                legend(cBerat, 'Berat', berat),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _groupHeader(String label) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 18, 4, 10),
      child: Row(
        children: [
          Icon(
            Icons.calendar_month_rounded,
            size: 14,
            color: PTheme.inkSecondary,
          ),
          const SizedBox(width: 6),
          Text(
            label.toUpperCase(),
            style: TextStyle(
              fontFamily: 'Nunito',
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: PTheme.inkSecondary,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(child: Container(height: 1, color: _kBorder)),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Khusus wali: panduan membaca poin
  // ---------------------------------------------------------------------
  Widget _waliPanduan() {
    Widget baris(String judul, String ket, int contohPoin) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: _poinBg(contohPoin).withOpacity(0.55),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              child: Icon(
                _poinIcon(contohPoin),
                size: 17,
                color: _poinFg(contohPoin),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    judul,
                    style: PText.bodyMd.copyWith(
                      color: PTheme.ink,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                  Text(ket, style: PText.bodySm.copyWith(fontSize: 11.5)),
                ],
              ),
            ),
          ],
        ),
      ),
    );

    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _kBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: PTheme.primary.withOpacity(0.10),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.info_outline_rounded,
                  size: 17,
                  color: PTheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Cara membaca poin',
                style: PText.bodyMd.copyWith(
                  color: PTheme.ink,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Poin pelanggaran bersifat akumulatif. Semakin besar poin, semakin berat kategorinya.',
            style: PText.bodySm.copyWith(fontSize: 11.5, height: 1.4),
          ),
          baris('Ringan', '1 poin', 1),
          baris('Sedang', '2 - 3 poin', 2),
          baris('Berat', '4 poin ke atas', 5),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: PTheme.background,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.support_agent_rounded,
                  size: 16,
                  color: PTheme.inkSecondary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Ada pertanyaan tentang catatan ini? Silakan hubungi musyrif atau pihak pondok.',
                    style: PText.bodySm.copyWith(fontSize: 11.5, height: 1.4),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Kartu pelanggaran
  // ---------------------------------------------------------------------
  Widget _statusChip(bool selesai) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: selesai ? const Color(0xFFDDF0E3) : PTheme.background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: selesai ? Colors.transparent : _kBorder),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            selesai ? Icons.check_circle_rounded : Icons.edit_note_rounded,
            size: 12,
            color: selesai ? PTheme.primary : PTheme.inkSecondary,
          ),
          const SizedBox(width: 4),
          Text(
            selesai ? 'Selesai' : 'Tercatat',
            style: TextStyle(
              fontFamily: 'Nunito',
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: selesai ? PTheme.primary : PTheme.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }

  /// Satu kartu untuk satu anak dalam satu bulan. Semua tanggal di bulan itu
  /// ditampilkan sebagai timeline di dalam kartu.
  Widget _pelanggaranBulanCard(List<Map<String, dynamic>> items) {
    final first = items.first;
    final santri = _santriOf(first);
    final nama = (santri?['nama'] ?? 'Santri').toString();
    final nis = (santri?['nis'] ?? '-').toString();
    final kelas = _kelasLabel(santri);
    final tanggalAwal = DateTime.tryParse(
      first['tanggal']?.toString() ?? '',
    )?.toLocal();
    final totalPoin = items.fold<int>(
      0,
      (sum, p) => sum + ((p['poin'] as num?)?.toInt() ?? 0),
    );
    final belum = items
        .where((p) => (p['status'] ?? 'DICATAT').toString() == 'DICATAT')
        .length;
    final selesai = belum == 0;

    final perHari = <String, List<Map<String, dynamic>>>{};
    for (final p in items) {
      final t = DateTime.tryParse(p['tanggal']?.toString() ?? '')?.toLocal();
      final key = t == null
          ? '-'
          : '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';
      perHari.putIfAbsent(key, () => []).add(p);
    }
    final hariKeys = perHari.keys.toList();

    return WaliCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: PTheme.primary.withOpacity(0.10),
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    _initialsOf(nama),
                    style: TextStyle(
                      fontFamily: 'Nunito',
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: PTheme.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        nama,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PText.bodyMd.copyWith(
                          color: PTheme.ink,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        'NIS $nis • Kelas $kelas',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: PText.bodySm.copyWith(fontSize: 11),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                WaliPill(
                  label: selesai ? 'Selesai' : '$belum belum ditindak',
                  bg: selesai ? WU.successBg : WU.pendingBg,
                  fg: selesai ? WU.successText : WU.pendingText,
                  icon: selesai
                      ? Icons.check_circle_rounded
                      : Icons.edit_note_rounded,
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
            child: Row(
              children: [
                const Icon(
                  Icons.calendar_month_rounded,
                  size: 14,
                  color: WU.gold,
                ),
                const SizedBox(width: 5),
                Text(
                  bulanTahun(tanggalAwal).toUpperCase(),
                  style: const TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: WU.inkSecondary,
                  ),
                ),
                const Spacer(),
                WaliPill(
                  label: '$totalPoin poin',
                  bg: _poinBg(totalPoin),
                  fg: _poinFg(totalPoin),
                  icon: Icons.stars_rounded,
                ),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: WU.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              children: [
                for (final key in hariKeys)
                  _pelanggaranHariSection(
                    perHari[key]!,
                    isLast: key == hariKeys.last,
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: WU.surfaceDim,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Text(
                    '${items.length} catatan',
                    style: PText.bodySm.copyWith(fontSize: 11.5),
                  ),
                  const Spacer(),
                  Text(
                    belum > 0
                        ? '$belum perlu tindak lanjut'
                        : 'Semua sudah ditindaklanjuti',
                    style: TextStyle(
                      fontFamily: 'Nunito',
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: belum > 0 ? WU.pendingText : WU.successText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pelanggaranHariSection(
    List<Map<String, dynamic>> items, {
    required bool isLast,
  }) {
    final first = items.first;
    final t = DateTime.tryParse(first['tanggal']?.toString() ?? '')?.toLocal();
    final poin = items.fold<int>(
      0,
      (sum, p) => sum + ((p['poin'] as num?)?.toInt() ?? 0),
    );

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 18,
            child: Column(
              children: [
                const SizedBox(height: 5),
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: WU.gold,
                    shape: BoxShape.circle,
                    border: Border.all(color: WU.goldSurface, width: 2),
                  ),
                ),
                if (!isLast)
                  Expanded(child: Container(width: 1.5, color: WU.border)),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(bottom: isLast ? 0 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          labelHari(t),
                          style: const TextStyle(
                            fontFamily: 'Nunito',
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: WU.ink,
                          ),
                        ),
                      ),
                      Text(
                        '${items.length} catatan • $poin poin',
                        style: PText.bodySm.copyWith(fontSize: 10.5),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  for (final p in items) _pelanggaranItemRow(p),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _pelanggaranItemRow(Map<String, dynamic> p) {
    final jenis = (p['jenisPelanggaran'] ?? '-').toString();
    final poin = (p['poin'] as num?)?.toInt() ?? 0;
    final keterangan = p['keterangan']?.toString().trim();
    final accent = _poinFg(poin);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: InkWell(
        onTap: () => _showDetail(p),
        borderRadius: BorderRadius.circular(12),
        child: Row(
          children: [
            Container(
              width: 30,
              height: 30,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: Icon(_poinIcon(poin), size: 16, color: accent),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    jenis,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: PText.bodyMd.copyWith(
                      color: PTheme.ink,
                      fontWeight: FontWeight.w700,
                      fontSize: 12.5,
                    ),
                  ),
                  if (keterangan != null && keterangan.isNotEmpty)
                    Text(
                      keterangan,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: PText.bodySm.copyWith(fontSize: 10.5),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: _poinBg(poin).withOpacity(0.8),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$poin poin',
                style: TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  color: accent,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pelanggaranCard(Map<String, dynamic> p) {
    final isWali = _isWali;
    final santri = _santriOf(p);
    final nama = (santri?['nama'] ?? 'Santri').toString();
    final nis = (santri?['nis'] ?? '-').toString();
    final kelas = _kelasLabel(santri);
    final jenis = (p['jenisPelanggaran'] ?? '-').toString();
    final keterangan = p['keterangan']?.toString().trim();
    final poin = (p['poin'] as num?)?.toInt() ?? 0;
    final status = (p['status'] ?? 'DICATAT').toString();
    final selesai = status != 'DICATAT';
    final tindakLanjut = p['tindakLanjut']?.toString().trim();
    final tanggal = DateTime.tryParse(
      p['tanggal']?.toString() ?? '',
    )?.toLocal();
    final accent = _poinFg(poin);
    final adaTindakLanjut =
        tindakLanjut != null &&
        tindakLanjut.isNotEmpty &&
        tindakLanjut != 'Tidak ada';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _kBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.035),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _showDetail(p),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // --- Identitas santri
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: PTheme.primary.withOpacity(0.10),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        _initialsOf(nama),
                        style: TextStyle(
                          fontFamily: 'Nunito',
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: PTheme.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            nama,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PText.bodyMd.copyWith(
                              color: PTheme.ink,
                              fontWeight: FontWeight.w800,
                              fontSize: 14.5,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            'NIS $nis • Kelas $kelas',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: PText.bodySm.copyWith(fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    _statusChip(selesai),
                  ],
                ),
              ),
              // --- Detail pelanggaran
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _poinBg(poin).withOpacity(0.5),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: accent.withOpacity(0.16)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            width: 36,
                            height: 36,
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              _poinIcon(poin),
                              size: 19,
                              color: accent,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  jenis,
                                  style: PText.bodyMd.copyWith(
                                    color: PTheme.ink,
                                    fontWeight: FontWeight.w800,
                                    fontSize: 13.5,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Kategori ${_kategoriPoin(poin)}',
                                  style: TextStyle(
                                    fontFamily: 'Nunito',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: accent,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              isWali ? '$poin Poin' : '+$poin Poin',
                              style: const TextStyle(
                                fontFamily: 'Nunito',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (keterangan != null && keterangan.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          keterangan,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: PText.bodySm.copyWith(
                            fontSize: 12,
                            height: 1.45,
                            color: PTheme.ink,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              // --- Footer
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (tanggal != null) ...[
                          const Icon(
                            Icons.schedule_rounded,
                            size: 14,
                            color: PTheme.inkSecondary,
                          ),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(
                              _fmtTanggalLengkap(tanggal),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PText.bodySm.copyWith(fontSize: 11.5),
                            ),
                          ),
                        ] else
                          const Spacer(),
                        Text(
                          'Detail',
                          style: TextStyle(
                            fontFamily: 'Nunito',
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: PTheme.primary,
                          ),
                        ),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: PTheme.primary,
                        ),
                      ],
                    ),
                    if (adaTindakLanjut) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: PTheme.primary.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.fact_check_outlined,
                              size: 13,
                              color: PTheme.primary,
                            ),
                            const SizedBox(width: 5),
                            Flexible(
                              child: Text(
                                'Tindak Lanjut: $tindakLanjut',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontFamily: 'Nunito',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: PTheme.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------
  // Bottom sheet detail (hanya tampilan, data dari item yang sama)
  // ---------------------------------------------------------------------
  void _showDetail(Map<String, dynamic> p) {
    final santri = _santriOf(p);
    final nama = (santri?['nama'] ?? 'Santri').toString();
    final nis = (santri?['nis'] ?? '-').toString();
    final kelas = _kelasLabel(santri);
    final asrama = _asramaLabel(santri);
    final jenis = (p['jenisPelanggaran'] ?? '-').toString();
    final keterangan = p['keterangan']?.toString().trim();
    final poin = (p['poin'] as num?)?.toInt() ?? 0;
    final status = (p['status'] ?? 'DICATAT').toString();
    final selesai = status != 'DICATAT';
    final tindakLanjut = p['tindakLanjut']?.toString().trim();
    final tanggal = DateTime.tryParse(
      p['tanggal']?.toString() ?? '',
    )?.toLocal();
    final accent = _poinFg(poin);

    Widget row(IconData icon, String label, String value) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: PTheme.background,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 16, color: PTheme.inkSecondary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: PText.bodySm.copyWith(fontSize: 11)),
                const SizedBox(height: 2),
                Text(
                  value,
                  style: PText.bodyMd.copyWith(
                    color: PTheme.ink,
                    fontWeight: FontWeight.w700,
                    fontSize: 13.5,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: PTheme.surface,
      constraints: const BoxConstraints(maxWidth: 480),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.85,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: PTheme.inkSecondary.withOpacity(0.25),
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        color: PTheme.primary,
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        _initialsOf(nama),
                        style: const TextStyle(
                          fontFamily: 'Nunito',
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          color: Colors.white,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(nama, style: PText.headlineSm),
                          const SizedBox(height: 2),
                          Text('NIS $nis', style: PText.bodySm),
                        ],
                      ),
                    ),
                    _statusChip(selesai),
                  ],
                ),
                const SizedBox(height: 16),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: _poinBg(poin).withOpacity(0.55),
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: accent.withOpacity(0.18)),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: const BoxDecoration(
                          color: Colors.white,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(_poinIcon(poin), size: 22, color: accent),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              jenis,
                              style: PText.bodyMd.copyWith(
                                color: PTheme.ink,
                                fontWeight: FontWeight.w800,
                                fontSize: 14.5,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Kategori ${_kategoriPoin(poin)}',
                              style: TextStyle(
                                fontFamily: 'Nunito',
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: accent,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Column(
                        children: [
                          Text(
                            '$poin',
                            style: TextStyle(
                              fontFamily: 'Nunito',
                              fontSize: 24,
                              fontWeight: FontWeight.w800,
                              color: accent,
                            ),
                          ),
                          Text(
                            'poin',
                            style: TextStyle(
                              fontFamily: 'Nunito',
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                row(
                  Icons.school_outlined,
                  'Kelas & Kamar',
                  'Kelas $kelas • Kamar $asrama',
                ),
                if (tanggal != null)
                  row(
                    Icons.schedule_rounded,
                    'Waktu Kejadian',
                    _fmtTanggalLengkap(tanggal),
                  ),
                if (keterangan != null && keterangan.isNotEmpty)
                  row(Icons.notes_rounded, 'Keterangan', keterangan),
                row(
                  Icons.fact_check_outlined,
                  'Tindak Lanjut',
                  (tindakLanjut == null || tindakLanjut.isEmpty)
                      ? 'Tidak ada'
                      : tindakLanjut,
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(ctx),
                    style: FilledButton.styleFrom(
                      backgroundColor: PTheme.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(999),
                      ),
                    ),
                    child: const Text(
                      'Tutup',
                      style: TextStyle(
                        fontFamily: 'Nunito',
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ===========================================================================
// Dialog "Input Pelanggaran"
// ===========================================================================
class _InputPelanggaranDialog extends StatefulWidget {
  const _InputPelanggaranDialog({
    required this.santris,
    required this.allPelanggaran,
  });
  final List<Map<String, dynamic>> santris;
  final List<Map<String, dynamic>> allPelanggaran;

  @override
  State<_InputPelanggaranDialog> createState() =>
      _InputPelanggaranDialogState();
}

class _InputPelanggaranDialogState extends State<_InputPelanggaranDialog> {
  Map<String, dynamic>? _santri;
  Map<String, Object>? _jenisTerpilih;
  final _keteranganCtrl = TextEditingController();
  String _tindakLanjut = _tindakLanjutOptions[1];
  bool _submitting = false;
  String? _errorSantri;
  String? _errorJenis;

  @override
  void initState() {
    super.initState();
    _santri = widget.santris.isEmpty ? null : widget.santris.first;
    _keteranganCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _keteranganCtrl.dispose();
    super.dispose();
  }

  int _countPelanggaranFor(String santriId) {
    return widget.allPelanggaran.where((p) => p['santriId'] == santriId).length;
  }

  String _kelasKamarLabel(Map<String, dynamic> s) {
    final kelasRaw = s['kelas'];
    final kelas = kelasRaw is Map
        ? (kelasRaw['namaKelas'] ?? kelasRaw['nama'])?.toString()
        : kelasRaw?.toString();
    final asramaRaw = s['asrama'];
    final kamar = asramaRaw is Map
        ? (asramaRaw['nama'])?.toString()
        : asramaRaw?.toString();
    final parts = [
      if (kelas != null && kelas.isNotEmpty) 'Kelas $kelas',
      if (kamar != null && kamar.isNotEmpty) 'Kamar $kamar',
    ];
    return parts.isEmpty ? '-' : parts.join(' • ');
  }

  /// Bottom sheet pilih santri. `isScrollControlled: true` + tinggi tetap
  /// (75% layar) supaya tidak overflow; daftar scroll di dalamnya + ada pencarian.
  void _pilihSantri() {
    if (widget.santris.isEmpty) return;
    String q = '';
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: PTheme.surface,
      constraints: const BoxConstraints(maxWidth: 480),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final query = q.trim().toLowerCase();
          final list = query.isEmpty
              ? widget.santris
              : widget.santris.where((s) {
                  final nama = (s['nama'] ?? '').toString().toLowerCase();
                  final nis = (s['nis'] ?? '').toString().toLowerCase();
                  return nama.contains(query) || nis.contains(query);
                }).toList();

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SafeArea(
              child: SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.75,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 10),
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: PTheme.inkSecondary.withOpacity(0.25),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Pilih Santri',
                              style: PText.headlineSm,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: PTheme.primary.withOpacity(0.10),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${list.length} santri',
                              style: TextStyle(
                                fontFamily: 'Nunito',
                                fontSize: 11,
                                fontWeight: FontWeight.w800,
                                color: PTheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: TextField(
                        onChanged: (v) => setSheet(() => q = v),
                        style: PText.bodyMd.copyWith(color: PTheme.ink),
                        decoration: InputDecoration(
                          isDense: true,
                          filled: true,
                          fillColor: PTheme.background,
                          hintText: 'Cari nama / NIS...',
                          hintStyle: PText.bodySm,
                          prefixIcon: const Icon(
                            Icons.search_rounded,
                            size: 20,
                            color: PTheme.inkSecondary,
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            vertical: 13,
                          ),
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: list.isEmpty
                          ? Center(
                              child: Text(
                                'Santri tidak ditemukan.',
                                style: PText.bodySm,
                              ),
                            )
                          : ListView.builder(
                              padding: const EdgeInsets.only(bottom: 8),
                              itemCount: list.length,
                              itemBuilder: (_, i) {
                                final s = list[i];
                                final jml = _countPelanggaranFor(
                                  s['id'].toString(),
                                );
                                final dipilih =
                                    _santri != null &&
                                    _santri!['id'] == s['id'];
                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 20,
                                    vertical: 2,
                                  ),
                                  selected: dipilih,
                                  selectedTileColor: PTheme.primary.withOpacity(
                                    0.06,
                                  ),
                                  leading: Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(
                                      color: PTheme.primary,
                                      shape: BoxShape.circle,
                                    ),
                                    alignment: Alignment.center,
                                    child: Text(
                                      _initialsOf(s['nama']?.toString() ?? '-'),
                                      style: const TextStyle(
                                        fontFamily: 'Nunito',
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                  title: Text(
                                    s['nama']?.toString() ?? '-',
                                    style: PText.bodyMd.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'NIS: ${s['nis'] ?? '-'} • ${_kelasKamarLabel(s)}',
                                    style: PText.bodySm,
                                  ),
                                  trailing: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: jml == 0
                                          ? const Color(0xFFDDF0E3)
                                          : const Color(0xFFFEF0CC),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      jml == 0
                                          ? 'Disiplin'
                                          : '$jml Pelanggaran',
                                      style: TextStyle(
                                        fontFamily: 'Nunito',
                                        fontSize: 10.5,
                                        color: jml == 0
                                            ? PTheme.primary
                                            : _kAmber,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  onTap: () {
                                    setState(() {
                                      _santri = s;
                                      _errorSantri = null;
                                    });
                                    Navigator.pop(ctx);
                                  },
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  void _submit() {
    bool valid = true;
    setState(() {
      _errorSantri = _santri == null
          ? 'Silakan pilih santri terlebih dahulu.'
          : null;
      _errorJenis = _jenisTerpilih == null
          ? 'Jenis pelanggaran wajib dipilih.'
          : null;
    });
    if (_errorSantri != null || _errorJenis != null) valid = false;
    if (!valid) return;

    setState(() => _submitting = true);
    Navigator.pop(context, {
      'santriId': _santri!['id'],
      'jenisPelanggaran': _jenisTerpilih!['label'],
      'poin': _jenisTerpilih!['poin'],
      'tanggal': DateTime.now().toIso8601String(),
      'tindakLanjut': _tindakLanjut == 'Tidak ada' ? null : _tindakLanjut,
      // NOTE: 'keterangan' belum tentu punya kolom di schema saat ini — lihat
      // komentar di atas file. Dikirim tetap, aman diabaikan kalau belum ada.
      'keterangan': _keteranganCtrl.text.trim().isEmpty
          ? null
          : _keteranganCtrl.text.trim(),
    });
  }

  Widget _jenisTile(Map<String, Object> j) {
    final label = j['label'] as String;
    final p = j['poin'] as int;
    final selected =
        _jenisTerpilih != null && _jenisTerpilih!['label'] == label;
    final accent = _poinFg(p);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() {
          _jenisTerpilih = j;
          _errorJenis = null;
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: selected ? accent.withOpacity(0.07) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? accent : _kBorder,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: _poinBg(p),
                  shape: BoxShape.circle,
                ),
                child: Icon(_poinIcon(p), size: 18, color: accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: PText.bodyMd.copyWith(
                    color: PTheme.ink,
                    fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    fontSize: 13.5,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: _poinBg(p),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$p poin',
                  style: TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: accent,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_off_rounded,
                size: 20,
                color: selected ? accent : PTheme.inkSecondary.withOpacity(0.6),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nama = _santri?['nama']?.toString() ?? 'Belum ada data santri';
    final nis = _santri?['nis']?.toString() ?? '-';
    final poin = (_jenisTerpilih?['poin'] as int?) ?? 0;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 700),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(
            color: PTheme.surface,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // --- Header berwarna
              Container(
                padding: const EdgeInsets.fromLTRB(20, 18, 8, 18),
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [PTheme.primary, PTheme.primary.withOpacity(0.82)],
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.16),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(
                        Icons.gavel_rounded,
                        color: Colors.white,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'Input Pelanggaran',
                            style: TextStyle(
                              fontFamily: 'Nunito',
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: Colors.white,
                            ),
                          ),
                          const SizedBox(height: 1),
                          Text(
                            'Form Pencatatan Resmi',
                            style: TextStyle(
                              fontFamily: 'Nunito',
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Colors.white.withOpacity(0.8),
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(
                        Icons.close_rounded,
                        size: 21,
                        color: Colors.white,
                      ),
                      tooltip: 'Tutup',
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _sectionTitle(1, 'Pilih Santri', required: true),
                      const SizedBox(height: 10),
                      InkWell(
                        onTap: _pilihSantri,
                        borderRadius: BorderRadius.circular(16),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: Colors.white,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: _errorSantri != null
                                  ? Colors.red
                                  : _kBorder,
                              width: _errorSantri != null ? 1.4 : 1,
                            ),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: PTheme.primary,
                                  shape: BoxShape.circle,
                                ),
                                alignment: Alignment.center,
                                child: Text(
                                  _initialsOf(nama),
                                  style: const TextStyle(
                                    fontFamily: 'Nunito',
                                    fontSize: 13,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      nama,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PText.bodyMd.copyWith(
                                        color: PTheme.ink,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'NIS: $nis${_santri != null ? ' • ${_kelasKamarLabel(_santri!)}' : ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: PText.bodySm,
                                    ),
                                  ],
                                ),
                              ),
                              if (widget.santris.length > 1)
                                const Icon(
                                  Icons.unfold_more_rounded,
                                  size: 20,
                                  color: PTheme.inkSecondary,
                                ),
                            ],
                          ),
                        ),
                      ),
                      if (_errorSantri != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          _errorSantri!,
                          style: const TextStyle(
                            color: Colors.red,
                            fontSize: 12,
                          ),
                        ),
                      ],
                      const SizedBox(height: 22),
                      _sectionTitle(2, 'Jenis Pelanggaran', required: true),
                      const SizedBox(height: 10),
                      for (final j in _jenisPelanggaranPresets) _jenisTile(j),
                      if (_errorJenis != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          _errorJenis!,
                          style: const TextStyle(
                            color: Colors.red,
                            fontSize: 12,
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 12,
                        ),
                        decoration: BoxDecoration(
                          color: _jenisTerpilih == null
                              ? PTheme.primary.withOpacity(0.07)
                              : _poinBg(poin).withOpacity(0.7),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.stars_rounded,
                              size: 20,
                              color: _jenisTerpilih == null
                                  ? PTheme.primary
                                  : _poinFg(poin),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '$poin Poin Pelanggaran',
                                    style: TextStyle(
                                      fontFamily: 'Nunito',
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: _jenisTerpilih == null
                                          ? PTheme.primary
                                          : _poinFg(poin),
                                    ),
                                  ),
                                  Text(
                                    'Otomatis terisi berdasarkan jenis',
                                    style: PText.bodySm.copyWith(fontSize: 11),
                                  ),
                                ],
                              ),
                            ),
                            if (_jenisTerpilih != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: _poinFg(poin),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: Text(
                                  _kategoriPoin(poin),
                                  style: const TextStyle(
                                    fontFamily: 'Nunito',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 22),
                      _sectionTitle(
                        3,
                        'Keterangan',
                        trailing: '${_keteranganCtrl.text.length}/500',
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: _keteranganCtrl,
                        maxLength: 500,
                        maxLines: 3,
                        style: PText.bodyMd.copyWith(color: PTheme.ink),
                        decoration: InputDecoration(
                          counterText: '',
                          filled: true,
                          fillColor: Colors.white,
                          hintText: 'Jelaskan detail pelanggaran...',
                          hintStyle: PText.bodySm,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 13,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: const BorderSide(color: _kBorder),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide(
                              color: PTheme.primary,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 22),
                      _sectionTitle(4, 'Tindak Lanjut'),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: _kBorder),
                        ),
                        child: DropdownButtonHideUnderline(
                          child: DropdownButton<String>(
                            value: _tindakLanjut,
                            isExpanded: true,
                            borderRadius: BorderRadius.circular(14),
                            dropdownColor: Colors.white,
                            icon: const Icon(Icons.keyboard_arrow_down_rounded),
                            style: PText.bodyMd.copyWith(color: PTheme.ink),
                            items: [
                              for (final t in _tindakLanjutOptions)
                                DropdownMenuItem(value: t, child: Text(t)),
                            ],
                            onChanged: (v) => setState(
                              () => _tindakLanjut = v ?? _tindakLanjut,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                    ],
                  ),
                ),
              ),
              Container(height: 1, color: _kBorder),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
                child: Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: SizedBox(
                        height: 50,
                        child: OutlinedButton(
                          onPressed: () => Navigator.pop(context),
                          style: OutlinedButton.styleFrom(
                            side: const BorderSide(color: _kBorder),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          child: Text(
                            'Batal',
                            style: PText.bodyMd.copyWith(
                              color: PTheme.ink,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 3,
                      child: SizedBox(
                        height: 50,
                        child: FilledButton.icon(
                          onPressed: _submitting ? null : _submit,
                          style: FilledButton.styleFrom(
                            backgroundColor: PTheme.primary,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(999),
                            ),
                          ),
                          icon: const Icon(Icons.save_outlined, size: 18),
                          label: const Text(
                            'Simpan',
                            style: TextStyle(
                              fontFamily: 'Nunito',
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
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

  Widget _sectionTitle(
    int no,
    String text, {
    bool required = false,
    String? trailing,
  }) {
    return Row(
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: PTheme.primary.withOpacity(0.12),
            shape: BoxShape.circle,
          ),
          child: Text(
            '$no',
            style: TextStyle(
              fontFamily: 'Nunito',
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              color: PTheme.primary,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text.rich(
          TextSpan(
            text: text,
            style: PText.labelMd.copyWith(color: PTheme.ink),
            children: [
              if (required)
                const TextSpan(
                  text: ' *',
                  style: TextStyle(
                    color: Colors.red,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              if (!required && trailing == null && no >= 3)
                TextSpan(text: '  (Opsional)', style: PText.bodySm),
              if (!required && trailing != null)
                TextSpan(text: '  (Opsional)', style: PText.bodySm),
            ],
          ),
        ),
        if (trailing != null) ...[
          const Spacer(),
          Text(trailing, style: PText.bodySm),
        ],
      ],
    );
  }
}
