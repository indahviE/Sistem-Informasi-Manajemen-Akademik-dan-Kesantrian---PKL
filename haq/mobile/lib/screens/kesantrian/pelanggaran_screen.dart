import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../services/api_client.dart';
import '../../services/app_scope.dart';
import '../ui_utils.dart';
import '../p_theme.dart';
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
  'Peringatan Tertulis (SP 2)',
  'Peringatan Tertulis (SP 3)',
  'Panggilan Orang Tua / Wali',
  'Skorsing Asrama',
];

const _hariIndo = ['', 'Senin', 'Selasa', 'Rabu', 'Kamis', "Jum'at", 'Sabtu', 'Minggu'];
const _bulanPendekPelanggaran = ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Ags', 'Sep', 'Okt', 'Nov', 'Des'];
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
  'Desember'
];

const Color _kBorder = Color(0xFFE9E8E2);
const Color _kRed = Color(0xFFBE123C);
const Color _kAmber = Color(0xFF92650C);

/// Warna status sanksi (kode dari backend: SP1, SP2, SP3, BERAT).
Color _sanksiFg(String? kode) {
  switch (kode) {
    case 'SP1':
      return _kAmber;
    case 'SP2':
      return const Color(0xFFC2410C);
    case 'SP3':
    case 'BERAT':
      return _kRed;
    default:
      return PTheme.primary;
  }
}

Color _sanksiBg(String? kode) {
  switch (kode) {
    case 'SP1':
      return const Color(0xFFFEF0CC);
    case 'SP2':
      return const Color(0xFFFFEDD5);
    case 'SP3':
    case 'BERAT':
      return const Color(0xFFFFE4E6);
    default:
      return const Color(0xFFDDF0E3);
  }
}

String _initialsOf(String nama) {
  final parts = nama.trim().split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
  if (parts.isEmpty) return '?';
  if (parts.length == 1) return parts[0].substring(0, parts[0].length >= 2 ? 2 : 1).toUpperCase();
  return (parts[0][0] + parts[1][0]).toUpperCase();
}

String _fmtTanggalLengkap(DateTime t) {
  final hari = _hariIndo[t.weekday];
  final jam = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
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
      res = await api.get(ApiUrl.santri, query: {'perPage': '$perPage', 'page': '$page'});
    } catch (_) {
      if (page == 1) rethrow;
      break;
    }
    final raw = res is List ? res : (res is Map ? (res['items'] ?? res['data']) : null);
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
  const PelanggaranScreen({super.key, this.onBack, this.subtitle = 'Musyrif • Riwayat Pelanggaran'});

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

  bool get _isWali => AppScope.of(context).user?.isWali == true;
  bool get _isPimpinan => AppScope.of(context).user?.isPimpinan == true;

  /// Tombol kembali: hanya untuk non-wali (wali sudah punya tab bawah).
  bool get _showBack => !_isWali && (widget.onBack != null || Navigator.of(context).canPop());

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
    _searchCtrl.addListener(() => setState(() => _query = _searchCtrl.text.trim().toLowerCase()));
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
        api.get(ApiUrl.pelanggaran, query: {'page': '1', 'perPage': '$_perPage'}),
        isWali ? api.get(ApiUrl.waliMe) : _fetchSemuaSantri(api),
      ]);
      final pelanggaranRaw = results[0];
      final santriRaw = isWali ? (results[1] is Map ? (results[1] as Map)['santris'] : null) : results[1];
      final list = (pelanggaranRaw is List ? pelanggaranRaw : (pelanggaranRaw['items'] as List? ?? []))
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();
      final santris = (santriRaw is List ? santriRaw : (santriRaw is Map ? (santriRaw['items'] as List? ?? []) : []))
          .map((e) => (e as Map).cast<String, dynamic>())
          .toList();
      final total = pelanggaranRaw is Map
          ? ((pelanggaranRaw['total'] as num?)?.toInt() ?? list.length)
          : list.length; // BARU
      list.sort((a, b) {
        final ta = DateTime.tryParse(a['tanggal']?.toString() ?? '')?.toLocal() ?? DateTime(2000);
        final tb = DateTime.tryParse(b['tanggal']?.toString() ?? '')?.toLocal() ?? DateTime(2000);
        return tb.compareTo(ta);
      });
      if (!mounted) return;
      setState(() {
        _all = list;
        _santris = santris;
        _page = 1;       // BARU
        _total = total;  // BARU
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
      final res = await api.get(ApiUrl.pelanggaran,
          query: {'page': '${_page + 1}', 'perPage': '$_perPage'});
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
    if (kelasRaw is Map) return (kelasRaw['namaKelas'] ?? kelasRaw['nama'] ?? '-').toString();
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
    if (filter == 'Bulan Ini') return t.year == now.year && t.month == now.month;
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
      final matchQuery = _query.isEmpty || nama.contains(_query) || nis.contains(_query) || jenis.contains(_query);

      final matchRoom = _roomFilter == 'Semua Kamar' || (santri?['asrama']?.toString() == _roomFilter);

      final t = DateTime.tryParse(p['tanggal']?.toString() ?? '')?.toLocal();
      final matchTime = t == null || _matchesTime(t, _timeFilter);

      return matchQuery && matchRoom && matchTime;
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
              color: error ? errorText.withOpacity(0.25) : gold.withOpacity(0.5),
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
                    Text(title,
                        style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w800, color: fg)),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(subtitle,
                          style: TextStyle(fontSize: 11.5, color: fg.withOpacity(0.75))),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
  }

  Future<void> _openInput({String? santriIdAwal}) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _InputPelanggaranDialog(
        santris: _santris,
        allPelanggaran: _all,
        initialSantriId: santriIdAwal,
      ),
    );
    if (result == null) return;
    // Penanda internal dialog, jangan ikut dikirim ke backend.
    final tambahLagi = result.remove('tambahLagi') == true;
    final kodeSebelum = result.remove('sanksiKodeSebelum')?.toString();
    result.remove('totalSebelum');
    // Daftar jenis pelanggaran yang dipilih (bisa lebih dari satu).
    final items = (result.remove('items') as List? ?? const [])
        .whereType<Map>()
        .map((e) => e.cast<String, dynamic>())
        .toList();
    try {
      final api = AppScope.of(context).api;

      // Backend menerima 1 pelanggaran per request, jadi tiap jenis dikirim
      // berurutan dalam satu proses simpan (sanksi dihitung backend per catatan).
      var berhasil = 0;
      var poinMasuk = 0;
      String? pesanGagal;
      for (final j in items) {
        try {
          await api.post(ApiUrl.pelanggaran, {
            ...result,
            'jenisPelanggaran': j['label'],
            'poin': j['poin'],
          });
          berhasil++;
          poinMasuk += (j['poin'] as num?)?.toInt() ?? 0;
        } on ApiException catch (e) {
          pesanGagal = e.message;
          break;
        }
      }
      if (berhasil > 0) _load(showSpinner: false);
      if (!mounted) return;
      if (pesanGagal != null) {
        // Gagal di tengah jalan: beri tahu berapa yang sempat tersimpan.
        _toast(
          berhasil == 0 ? pesanGagal : '$berhasil dari ${items.length} pelanggaran tersimpan',
          subtitle: berhasil == 0 ? null : 'Sisanya gagal: $pesanGagal',
          error: true,
        );
        return;
      }
      String? nama;
      for (final s in _santris) {
        if (s['id'] == result['santriId']) nama = s['nama']?.toString();
      }
      // Ambil total poin & sanksi terbaru untuk ditampilkan di notifikasi.
      var info = '';
      var naikTingkat = false;
      try {
        final r = await api.get('${ApiUrl.pelanggaran}/riwayat/${result['santriId']}');
        if (r is Map) {
          final total = (r['totalPoin'] as num?)?.toInt();
          final sk = r['sanksi'];
          final kode = sk is Map ? sk['kode']?.toString() : null;
          final label = sk is Map ? sk['label']?.toString() : null;
          if (total != null) info += ' • Total $total poin';
          if (label != null) info += ' • $label';
          naikTingkat = kode != null && kode != kodeSebelum;
        }
      } catch (_) {}
      if (!mounted) return;
      final judulToast = items.length > 1 ? '${items.length} pelanggaran berhasil dicatat' : 'Pelanggaran berhasil dicatat';
      _toast(naikTingkat ? '$judulToast, sanksi naik' : judulToast,
          subtitle: '${nama ?? 'Santri'} • +$poinMasuk poin$info');
    } on ApiException catch (e) {
      if (!mounted) return;
      _toast(e.message, error: true);
      return;
    }
    // "Simpan & tambah lagi": buka form baru dengan santri yang sama.
    if (tambahLagi && mounted) {
      await _openInput(santriIdAwal: result['santriId']?.toString());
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
                                          physics: const AlwaysScrollableScrollPhysics(),
                                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                                          children: [
                                            _buildFilterBar(),
                                            emptyView(_all.isEmpty
                                                ? 'Belum ada catatan pelanggaran.'
                                                : 'Tidak ada hasil yang cocok.'),
                                            if (_hasMore) _loadMoreButton(), // BARU
                                          ], 
                                        )
                                      : ListView(
                                          physics: const AlwaysScrollableScrollPhysics(),
                                          padding: EdgeInsets.fromLTRB(16, 8, 16, (isWali || _isPimpinan) ? 24 : 100),
                                          children: _buildListChildren(filtered, isWali),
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
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
                      icon: const Icon(Icons.add_rounded),
                      label: const Text('Catat Pelanggaran',
                          style: TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w800)),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildListChildren(List<Map<String, dynamic>> filtered, bool isWali) {
    final children = <Widget>[_buildFilterBar(), _buildRingkasan(filtered)];
    String? lastKey;
    for (final p in filtered) {
      final t = DateTime.tryParse(p['tanggal']?.toString() ?? '')?.toLocal();
      final key = t == null ? '-' : '${t.year}-${t.month}';
      if (key != lastKey) {
        children.add(_groupHeader(t == null ? 'Tanpa Tanggal' : '${_bulanPanjangPelanggaran[t.month - 1]} ${t.year}'));
        lastKey = key;
      }
      children.add(_pelanggaranCard(p));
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
                child: CircularProgressIndicator(strokeWidth: 2, color: PTheme.primary),
              )
            : OutlinedButton.icon(
                onPressed: _loadMore,
                icon: const Icon(Icons.expand_more_rounded, size: 18),
                label: Text('Muat lebih banyak (${_all.length} dari $_total)',
                    style: const TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w700)),
                style: OutlinedButton.styleFrom(
                  foregroundColor: PTheme.primary,
                  side: const BorderSide(color: _kBorder),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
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
                icon: Icon(Icons.arrow_back_rounded, color: PTheme.primary, size: 20),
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
                const Text('Riwayat Pelanggaran',
                    style: TextStyle(
                        fontFamily: 'Nunito',
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                        color: Color(0xFF1B1C1A))),
                const SizedBox(height: 2),
                Text(_isWali ? 'Riwayat pelanggaran anak Anda' : widget.subtitle,
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: PText.bodySm),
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
                Icon(Icons.folder_open_rounded, size: 13, color: PTheme.primary),
                const SizedBox(width: 5),
                Text('$_total',
                    style: TextStyle(
                        fontFamily: 'Nunito', fontSize: 12, fontWeight: FontWeight.w800, color: PTheme.primary)),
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
          Container(
            height: 48,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: _kBorder),
              boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.025), blurRadius: 8, offset: const Offset(0, 2))],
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
                prefixIcon: const Icon(Icons.search_rounded, size: 20, color: PTheme.inkSecondary),
                suffixIcon: _query.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: () => _searchCtrl.clear()),
              ),
            ),
          ),
          const SizedBox(height: 10),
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
                    icon: i == 0 ? Icons.apps_rounded : Icons.meeting_room_outlined,
                    selected: _roomFilter == r,
                    onTap: () => setState(() => _roomFilter = r),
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
                color: selected ? Colors.white.withOpacity(0.22) : PTheme.background,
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
                Icon(icon, size: 14, color: selected ? Colors.white : PTheme.inkSecondary),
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

    Widget stat(String value, String label, IconData icon) => Expanded(
          child: Column(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: Colors.white.withOpacity(0.14), shape: BoxShape.circle),
                child: Icon(icon, size: 16, color: Colors.white),
              ),
              const SizedBox(height: 8),
              Text(value,
                  style: const TextStyle(
                      fontFamily: 'Nunito', fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
              const SizedBox(height: 1),
              Text(label,
                  style: TextStyle(
                      fontFamily: 'Nunito',
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: Colors.white.withOpacity(0.8))),
            ],
          ),
        );

    Widget divider() => Container(width: 1, height: 50, color: Colors.white.withOpacity(0.18));

    Widget legend(Color c, String label, int n) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: c, shape: BoxShape.circle)),
            const SizedBox(width: 5),
            Text('$label $n',
                style: TextStyle(
                    fontFamily: 'Nunito',
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: Colors.white.withOpacity(0.85))),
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
        boxShadow: [BoxShadow(color: PTheme.primary.withOpacity(0.22), blurRadius: 18, offset: const Offset(0, 8))],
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
              stat('$berat', 'Kategori Berat', Icons.warning_amber_rounded),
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
                    if (ringan > 0) Expanded(flex: ringan, child: Container(color: cRingan)),
                    if (sedang > 0) Expanded(flex: sedang, child: Container(color: cSedang)),
                    if (berat > 0) Expanded(flex: berat, child: Container(color: cBerat)),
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
          Icon(Icons.calendar_month_rounded, size: 14, color: PTheme.inkSecondary),
          const SizedBox(width: 6),
          Text(label.toUpperCase(),
              style: TextStyle(
                  fontFamily: 'Nunito',
                  fontSize: 11.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                  color: PTheme.inkSecondary)),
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
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  child: Icon(_poinIcon(contohPoin), size: 17, color: _poinFg(contohPoin)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(judul,
                          style: PText.bodyMd.copyWith(color: PTheme.ink, fontWeight: FontWeight.w800, fontSize: 13)),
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
                    color: PTheme.primary.withOpacity(0.10), borderRadius: BorderRadius.circular(10)),
                child: Icon(Icons.info_outline_rounded, size: 17, color: PTheme.primary),
              ),
              const SizedBox(width: 10),
              Text('Cara membaca poin', style: PText.bodyMd.copyWith(color: PTheme.ink, fontWeight: FontWeight.w800)),
            ],
          ),
          const SizedBox(height: 8),
          Text('Poin pelanggaran bersifat akumulatif. Semakin besar poin, semakin berat kategorinya.',
              style: PText.bodySm.copyWith(fontSize: 11.5, height: 1.4)),
          baris('Ringan', '1 poin', 1),
          baris('Sedang', '2 - 3 poin', 2),
          baris('Berat', '4 poin ke atas', 5),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: PTheme.background, borderRadius: BorderRadius.circular(12)),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.support_agent_rounded, size: 16, color: PTheme.inkSecondary),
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
          border: Border.all(color: selesai ? Colors.transparent : _kBorder)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(selesai ? Icons.check_circle_rounded : Icons.edit_note_rounded,
            size: 12, color: selesai ? PTheme.primary : PTheme.inkSecondary),
        const SizedBox(width: 4),
        Text(selesai ? 'Selesai' : 'Tercatat',
            style: TextStyle(
                fontFamily: 'Nunito',
                fontSize: 10.5,
                fontWeight: FontWeight.w800,
                color: selesai ? PTheme.primary : PTheme.inkSecondary)),
      ]),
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
    final tanggal = DateTime.tryParse(p['tanggal']?.toString() ?? '')?.toLocal();
    final accent = _poinFg(poin);
    final adaTindakLanjut = tindakLanjut != null && tindakLanjut.isNotEmpty && tindakLanjut != 'Tidak ada';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _kBorder),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.035), blurRadius: 12, offset: const Offset(0, 4))],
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
                      decoration: BoxDecoration(color: PTheme.primary.withOpacity(0.10), shape: BoxShape.circle),
                      alignment: Alignment.center,
                      child: Text(_initialsOf(nama),
                          style: TextStyle(
                              fontFamily: 'Nunito',
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: PTheme.primary)),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(nama,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PText.bodyMd
                                  .copyWith(color: PTheme.ink, fontWeight: FontWeight.w800, fontSize: 14.5)),
                          const SizedBox(height: 1),
                          Text('NIS $nis • Kelas $kelas',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PText.bodySm.copyWith(fontSize: 11)),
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
                            decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                            child: Icon(_poinIcon(poin), size: 19, color: accent),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(jenis,
                                    style: PText.bodyMd
                                        .copyWith(color: PTheme.ink, fontWeight: FontWeight.w800, fontSize: 13.5)),
                                const SizedBox(height: 2),
                                Text('Kategori ${_kategoriPoin(poin)}',
                                    style: TextStyle(
                                        fontFamily: 'Nunito',
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: accent)),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                            decoration: BoxDecoration(color: accent, borderRadius: BorderRadius.circular(999)),
                            child: Text(
                              isWali ? '$poin Poin' : '+$poin Poin',
                              style: const TextStyle(
                                  fontFamily: 'Nunito',
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white),
                            ),
                          ),
                        ],
                      ),
                      if (keterangan != null && keterangan.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(keterangan,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: PText.bodySm.copyWith(fontSize: 12, height: 1.45, color: PTheme.ink)),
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
                          const Icon(Icons.schedule_rounded, size: 14, color: PTheme.inkSecondary),
                          const SizedBox(width: 5),
                          Expanded(
                            child: Text(_fmtTanggalLengkap(tanggal),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: PText.bodySm.copyWith(fontSize: 11.5)),
                          ),
                        ] else
                          const Spacer(),
                        Text('Detail',
                            style: TextStyle(
                                fontFamily: 'Nunito',
                                fontSize: 11.5,
                                fontWeight: FontWeight.w800,
                                color: PTheme.primary)),
                        Icon(Icons.chevron_right_rounded, size: 16, color: PTheme.primary),
                      ],
                    ),
                    if (adaTindakLanjut) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                        decoration: BoxDecoration(
                          color: PTheme.primary.withOpacity(0.08),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.fact_check_outlined, size: 13, color: PTheme.primary),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text('Tindak Lanjut: $tindakLanjut',
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontFamily: 'Nunito',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: PTheme.primary)),
                          ),
                        ]),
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
    final tanggal = DateTime.tryParse(p['tanggal']?.toString() ?? '')?.toLocal();
    final accent = _poinFg(poin);

    Widget row(IconData icon, String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(color: PTheme.background, borderRadius: BorderRadius.circular(10)),
                child: Icon(icon, size: 16, color: PTheme.inkSecondary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: PText.bodySm.copyWith(fontSize: 11)),
                    const SizedBox(height: 2),
                    Text(value,
                        style: PText.bodyMd
                            .copyWith(color: PTheme.ink, fontWeight: FontWeight.w700, fontSize: 13.5, height: 1.4)),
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
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.85),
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
                        color: PTheme.inkSecondary.withOpacity(0.25), borderRadius: BorderRadius.circular(999)),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(color: PTheme.primary, shape: BoxShape.circle),
                      alignment: Alignment.center,
                      child: Text(_initialsOf(nama),
                          style: const TextStyle(
                              fontFamily: 'Nunito', fontSize: 16, fontWeight: FontWeight.w800, color: Colors.white)),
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
                        decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                        child: Icon(_poinIcon(poin), size: 22, color: accent),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(jenis,
                                style: PText.bodyMd
                                    .copyWith(color: PTheme.ink, fontWeight: FontWeight.w800, fontSize: 14.5)),
                            const SizedBox(height: 2),
                            Text('Kategori ${_kategoriPoin(poin)}',
                                style: TextStyle(
                                    fontFamily: 'Nunito',
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: accent)),
                          ],
                        ),
                      ),
                      Column(
                        children: [
                          Text('$poin',
                              style: TextStyle(
                                  fontFamily: 'Nunito', fontSize: 24, fontWeight: FontWeight.w800, color: accent)),
                          Text('poin',
                              style: TextStyle(
                                  fontFamily: 'Nunito', fontSize: 11, fontWeight: FontWeight.w700, color: accent)),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 10),
                row(Icons.school_outlined, 'Kelas & Kamar', 'Kelas $kelas • Kamar $asrama'),
                if (tanggal != null) row(Icons.schedule_rounded, 'Waktu Kejadian', _fmtTanggalLengkap(tanggal)),
                if (keterangan != null && keterangan.isNotEmpty) row(Icons.notes_rounded, 'Keterangan', keterangan),
                row(Icons.fact_check_outlined, 'Tindak Lanjut',
                    (tindakLanjut == null || tindakLanjut.isEmpty) ? 'Tidak ada' : tindakLanjut),
                const SizedBox(height: 10),
                if (p['santriId'] != null) ...[
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showRiwayatSantri(context, p['santriId'].toString(), nama);
                      },
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: PTheme.primary.withOpacity(0.5)),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                      ),
                      icon: Icon(Icons.history_rounded, size: 18, color: PTheme.primary),
                      label: Text('Lihat Riwayat & Sanksi Santri',
                          style: TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w800, color: PTheme.primary)),
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                SizedBox(
                  width: double.infinity,
                  height: 48,
                  child: FilledButton(
                    onPressed: () => Navigator.pop(ctx),
                    style: FilledButton.styleFrom(
                      backgroundColor: PTheme.primary,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                    ),
                    child: const Text('Tutup', style: TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w800)),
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
  const _InputPelanggaranDialog({required this.santris, required this.allPelanggaran, this.initialSantriId});
  final List<Map<String, dynamic>> santris;
  final List<Map<String, dynamic>> allPelanggaran;
  final String? initialSantriId;

  @override
  State<_InputPelanggaranDialog> createState() => _InputPelanggaranDialogState();
}

class _InputPelanggaranDialogState extends State<_InputPelanggaranDialog> {
  Map<String, dynamic>? _santri;
  // Multi-pilih: satu catatan bisa berisi beberapa jenis pelanggaran sekaligus.
  List<Map<String, Object>> _jenisTerpilih = [];
  final _keteranganCtrl = TextEditingController();
  String _tindakLanjut = _tindakLanjutOptions[1];
  bool _submitting = false;
  String? _errorSantri;
  String? _errorJenis;

  // Daftar jenis pelanggaran: awalnya bawaan, diganti data server setelah dimuat.
  List<Map<String, Object>> _jenisList = [for (final j in _jenisPelanggaranPresets) Map<String, Object>.from(j)];
  bool _formJenisTerbuka = false;
  bool _savingJenis = false;
  String? _errorJenisBaru;
  final _namaJenisCtrl = TextEditingController();
  final _poinJenisCtrl = TextEditingController();

  // Riwayat santri yang sedang dipilih (total poin & sanksi).
  Map<String, dynamic>? _riwayat;
  bool _loadingRiwayat = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialSantriId != null) {
      for (final s in widget.santris) {
        if (s['id'] == widget.initialSantriId) _santri = s;
      }
    }
    _santri ??= widget.santris.isEmpty ? null : widget.santris.first;
    _keteranganCtrl.addListener(() => setState(() {}));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _muatJenis();
      _muatRiwayat();
    });
  }

  @override
  void dispose() {
    _keteranganCtrl.dispose();
    _namaJenisCtrl.dispose();
    _poinJenisCtrl.dispose();
    super.dispose();
  }

  Future<void> _muatJenis() async {
    try {
      final api = AppScope.of(context).api;
      final res = await api.get('${ApiUrl.pelanggaran}/jenis');
      final raw = res is List ? res : (res is Map ? (res['items'] ?? res['data']) : null);
      final list = <Map<String, Object>>[];
      for (final e in (raw is List ? raw : const [])) {
        if (e is! Map) continue;
        final nama = e['nama']?.toString() ?? '';
        final poin = (e['poin'] as num?)?.toInt();
        if (nama.isEmpty || poin == null) continue;
        list.add({'id': e['id'].toString(), 'label': nama, 'poin': poin});
      }
      if (!mounted || list.isEmpty) return;
      setState(() {
        _jenisList = list;
        // Pilihan yang sudah dipilih tetap dipertahankan kalau masih ada.
        _jenisTerpilih = [
          for (final t in _jenisTerpilih) ...list.where((j) => j['label'] == t['label']).take(1),
        ];
      });
    } catch (_) {
      // Server belum punya endpoint jenis: tetap pakai daftar bawaan.
    }
  }

  Future<void> _muatRiwayat() async {
    final id = _santri?['id']?.toString();
    if (id == null) return;
    setState(() => _loadingRiwayat = true);
    try {
      final api = AppScope.of(context).api;
      final res = await api.get('${ApiUrl.pelanggaran}/riwayat/$id');
      if (!mounted || _santri?['id']?.toString() != id) return;
      setState(() {
        _riwayat = res is Map ? res.cast<String, dynamic>() : null;
        _loadingRiwayat = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _riwayat = null;
        _loadingRiwayat = false;
      });
    }
  }

  int get _totalPoinDipilih => _jenisTerpilih.fold<int>(0, (sum, j) => sum + ((j['poin'] as int?) ?? 0));

  bool _isDipilih(String label) => _jenisTerpilih.any((j) => j['label'] == label);

  int get _totalPoinSaatIni => (_riwayat?['totalPoin'] as num?)?.toInt() ?? 0;

  Map<String, dynamic>? get _sanksiSaatIni {
    final s = _riwayat?['sanksi'];
    return s is Map ? s.cast<String, dynamic>() : null;
  }

  /// Sanksi tertinggi yang tercapai untuk total poin tertentu (pakai tabel tingkat dari server).
  Map<String, dynamic>? _sanksiUntukTotal(int total) {
    final tingkat = _riwayat?['tingkat'];
    if (tingkat is! List) return null;
    Map<String, dynamic>? hasil;
    for (final t in tingkat) {
      if (t is Map && total >= ((t['min'] as num?)?.toInt() ?? 1 << 30)) hasil = t.cast<String, dynamic>();
    }
    return hasil;
  }

  Future<void> _simpanJenisBaru() async {
    final nama = _namaJenisCtrl.text.trim();
    final poin = int.tryParse(_poinJenisCtrl.text.trim());
    String? err;
    if (nama.isEmpty) {
      err = 'Nama jenis pelanggaran wajib diisi.';
    } else if (poin == null || poin < 1 || poin > 100) {
      err = 'Poin harus berupa angka 1 - 100.';
    } else if (_jenisList.any((j) => (j['label'] as String).toLowerCase() == nama.toLowerCase())) {
      err = 'Jenis pelanggaran itu sudah ada di daftar.';
    }
    if (err != null) {
      setState(() => _errorJenisBaru = err);
      return;
    }
    setState(() {
      _savingJenis = true;
      _errorJenisBaru = null;
    });
    try {
      final api = AppScope.of(context).api;
      await api.post('${ApiUrl.pelanggaran}/jenis', {'nama': nama, 'poin': poin});
      await _muatJenis();
      if (!mounted) return;
      setState(() {
        final cocok = _jenisList.where((j) => j['label'] == nama);
        final Map<String, Object> baru = cocok.isEmpty ? {'label': nama, 'poin': poin!} : cocok.first;
        if (!_isDipilih(nama)) _jenisTerpilih = [..._jenisTerpilih, baru];
        _errorJenis = null;
        _formJenisTerbuka = false;
        _savingJenis = false;
        _namaJenisCtrl.clear();
        _poinJenisCtrl.clear();
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _savingJenis = false;
        _errorJenisBaru = e.message;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _savingJenis = false;
        _errorJenisBaru = 'Gagal menyimpan jenis pelanggaran.';
      });
    }
  }

  int _countPelanggaranFor(String santriId) {
    return widget.allPelanggaran.where((p) => p['santriId'] == santriId).length;
  }

  String _kelasKamarLabel(Map<String, dynamic> s) {
    final kelasRaw = s['kelas'];
    final kelas = kelasRaw is Map ? (kelasRaw['namaKelas'] ?? kelasRaw['nama'])?.toString() : kelasRaw?.toString();
    final asramaRaw = s['asrama'];
    final kamar = asramaRaw is Map ? (asramaRaw['nama'])?.toString() : asramaRaw?.toString();
    final parts = [
      if (kelas != null && kelas.isNotEmpty) 'Kelas $kelas',
      if (kamar != null && kamar.isNotEmpty) 'Kamar $kamar'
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
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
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
            padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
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
                            color: PTheme.inkSecondary.withOpacity(0.25), borderRadius: BorderRadius.circular(999)),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      child: Row(
                        children: [
                          Expanded(child: Text('Pilih Santri', style: PText.headlineSm)),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                                color: PTheme.primary.withOpacity(0.10), borderRadius: BorderRadius.circular(999)),
                            child: Text('${list.length} santri',
                                style: TextStyle(
                                    fontFamily: 'Nunito',
                                    fontSize: 11,
                                    fontWeight: FontWeight.w800,
                                    color: PTheme.primary)),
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
                          prefixIcon: const Icon(Icons.search_rounded, size: 20, color: PTheme.inkSecondary),
                          contentPadding: const EdgeInsets.symmetric(vertical: 13),
                          border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Expanded(
                      child: list.isEmpty
                          ? Center(child: Text('Santri tidak ditemukan.', style: PText.bodySm))
                          : ListView.builder(
                              padding: const EdgeInsets.only(bottom: 8),
                              itemCount: list.length,
                              itemBuilder: (_, i) {
                                final s = list[i];
                                final jml = _countPelanggaranFor(s['id'].toString());
                                final dipilih = _santri != null && _santri!['id'] == s['id'];
                                return ListTile(
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 2),
                                  selected: dipilih,
                                  selectedTileColor: PTheme.primary.withOpacity(0.06),
                                  leading: Container(
                                    width: 40,
                                    height: 40,
                                    decoration: BoxDecoration(color: PTheme.primary, shape: BoxShape.circle),
                                    alignment: Alignment.center,
                                    child: Text(_initialsOf(s['nama']?.toString() ?? '-'),
                                        style: const TextStyle(
                                            fontFamily: 'Nunito',
                                            fontSize: 12,
                                            fontWeight: FontWeight.w800,
                                            color: Colors.white)),
                                  ),
                                  title: Text(s['nama']?.toString() ?? '-',
                                      style: PText.bodyMd.copyWith(fontWeight: FontWeight.w700)),
                                  subtitle:
                                      Text('NIS: ${s['nis'] ?? '-'} • ${_kelasKamarLabel(s)}', style: PText.bodySm),
                                  trailing: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: jml == 0 ? const Color(0xFFDDF0E3) : const Color(0xFFFEF0CC),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      jml == 0 ? 'Disiplin' : '$jml Pelanggaran',
                                      style: TextStyle(
                                        fontFamily: 'Nunito',
                                        fontSize: 10.5,
                                        color: jml == 0 ? PTheme.primary : _kAmber,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ),
                                  onTap: () {
                                    setState(() {
                                      _santri = s;
                                      _errorSantri = null;
                                      _riwayat = null;
                                    });
                                    Navigator.pop(ctx);
                                    _muatRiwayat();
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

  void _submit({bool lagi = false}) {
    bool valid = true;
    setState(() {
      _errorSantri = _santri == null ? 'Silakan pilih santri terlebih dahulu.' : null;
      _errorJenis = _jenisTerpilih.isEmpty ? 'Pilih minimal 1 jenis pelanggaran.' : null;
    });
    if (_errorSantri != null || _errorJenis != null) valid = false;
    if (!valid) return;

    setState(() => _submitting = true);
    Navigator.pop(context, {
      'santriId': _santri!['id'],
      // Semua jenis yang dipilih; dipecah jadi beberapa request di _openInput.
      'items': [
        for (final j in _jenisTerpilih) {'label': j['label'], 'poin': j['poin']},
      ],
      'tanggal': DateTime.now().toUtc().toIso8601String(),
      'tindakLanjut': _tindakLanjut == 'Tidak ada' ? null : _tindakLanjut,
      // Penanda internal (dibuang sebelum dikirim ke backend).
      'tambahLagi': lagi,
      'sanksiKodeSebelum': _sanksiSaatIni?['kode'],
      'totalSebelum': _totalPoinSaatIni,
      // NOTE: 'keterangan' belum tentu punya kolom di schema saat ini — lihat
      // komentar di atas file. Dikirim tetap, aman diabaikan kalau belum ada.
      'keterangan': _keteranganCtrl.text.trim().isEmpty ? null : _keteranganCtrl.text.trim(),
    });
  }

  /// Ringkasan riwayat santri yang dipilih: total poin, jumlah, dan status sanksi.
  Widget _riwayatBanner() {
    if (_santri == null) return const SizedBox.shrink();
    if (_loadingRiwayat && _riwayat == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Text('Memuat riwayat santri...', style: PText.bodySm),
      );
    }
    final r = _riwayat;
    if (r == null) return const SizedBox.shrink();
    final total = _totalPoinSaatIni;
    final jumlah = (r['jumlah'] as num?)?.toInt() ?? 0;
    final sanksi = _sanksiSaatIni;
    final kode = sanksi?['kode']?.toString();
    final fg = sanksi == null ? PTheme.primary : _sanksiFg(kode);
    final bg = sanksi == null ? PTheme.primary.withOpacity(0.07) : _sanksiBg(kode);
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _showRiwayatSantri(context, _santri!['id'].toString(), (_santri!['nama'] ?? '-').toString()),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
          child: Row(
            children: [
              Icon(sanksi == null ? Icons.verified_user_outlined : Icons.gavel_rounded, size: 20, color: fg),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(jumlah == 0 ? 'Belum pernah melanggar' : '$jumlah pelanggaran • $total poin',
                        style: TextStyle(fontFamily: 'Nunito', fontSize: 13, fontWeight: FontWeight.w800, color: fg)),
                    Text(sanksi == null ? 'Belum ada sanksi' : 'Status saat ini: ${sanksi['label']}',
                        style: PText.bodySm.copyWith(fontSize: 11)),
                  ],
                ),
              ),
              Text('Riwayat', style: TextStyle(fontFamily: 'Nunito', fontSize: 11.5, fontWeight: FontWeight.w800, color: fg)),
              Icon(Icons.chevron_right_rounded, size: 18, color: fg),
            ],
          ),
        ),
      ),
    );
  }

  /// Peringatan kalau poin yang akan dicatat membuat santri naik tingkat sanksi.
  Widget _proyeksiSanksi() {
    if (_jenisTerpilih.isEmpty || _riwayat == null) return const SizedBox.shrink();
    final tambah = _totalPoinDipilih;
    final setelah = _totalPoinSaatIni + tambah;
    final sanksiBaru = _sanksiUntukTotal(setelah);
    final kodeLama = _sanksiSaatIni?['kode'];
    if (sanksiBaru == null || sanksiBaru['kode'] == kodeLama) return const SizedBox.shrink();
    final kode = sanksiBaru['kode']?.toString();
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: _sanksiBg(kode),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: _sanksiFg(kode).withOpacity(0.5)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.warning_amber_rounded, size: 20, color: _sanksiFg(kode)),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Total poin menjadi $setelah, santri akan mencapai ${sanksiBaru['label']}. '
                'Tindak lanjut: ${sanksiBaru['tindakan']}.',
                style: PText.bodySm.copyWith(color: _sanksiFg(kode), fontWeight: FontWeight.w700, height: 1.35),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tambahJenisArea() {
    if (!_formJenisTerbuka) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 4),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => setState(() => _formJenisTerbuka = true),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            decoration: BoxDecoration(
              color: PTheme.primary.withOpacity(0.05),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: PTheme.primary.withOpacity(0.4)),
            ),
            child: Row(
              children: [
                Icon(Icons.add_circle_outline_rounded, size: 20, color: PTheme.primary),
                const SizedBox(width: 10),
                Text('Tambah jenis pelanggaran lain',
                    style: TextStyle(fontFamily: 'Nunito', fontSize: 13.5, fontWeight: FontWeight.w800, color: PTheme.primary)),
              ],
            ),
          ),
        ),
      );
    }
    InputDecoration deco(String hint) => InputDecoration(
          isDense: true,
          counterText: '',
          filled: true,
          fillColor: Colors.white,
          hintText: hint,
          hintStyle: PText.bodySm,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          enabledBorder:
              OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _kBorder)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: PTheme.primary, width: 1.5)),
        );
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: PTheme.primary.withOpacity(0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: PTheme.primary.withOpacity(0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Jenis pelanggaran baru',
              style: TextStyle(fontFamily: 'Nunito', fontSize: 13, fontWeight: FontWeight.w800, color: PTheme.primary)),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _namaJenisCtrl,
                  maxLength: 100,
                  style: PText.bodyMd.copyWith(color: PTheme.ink),
                  decoration: deco('Nama pelanggaran'),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 84,
                child: TextField(
                  controller: _poinJenisCtrl,
                  maxLength: 3,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  style: PText.bodyMd.copyWith(color: PTheme.ink),
                  decoration: deco('Poin'),
                ),
              ),
            ],
          ),
          if (_errorJenisBaru != null) ...[
            const SizedBox(height: 6),
            Text(_errorJenisBaru!, style: const TextStyle(color: Colors.red, fontSize: 12)),
          ],
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: _savingJenis
                    ? null
                    : () => setState(() {
                          _formJenisTerbuka = false;
                          _errorJenisBaru = null;
                        }),
                child: const Text('Batal'),
              ),
              const SizedBox(width: 6),
              FilledButton(
                onPressed: _savingJenis ? null : _simpanJenisBaru,
                style: FilledButton.styleFrom(
                  backgroundColor: PTheme.primary,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                ),
                child: Text(_savingJenis ? 'Menyimpan...' : 'Simpan Jenis',
                    style: const TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w800)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _jenisTile(Map<String, Object> j) {
    final label = j['label'] as String;
    final p = j['poin'] as int;
    final selected = _isDipilih(label);
    final accent = _poinFg(p);

    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => setState(() {
          if (selected) {
            _jenisTerpilih = _jenisTerpilih.where((e) => e['label'] != label).toList();
          } else {
            _jenisTerpilih = [..._jenisTerpilih, j];
          }
          _errorJenis = null;
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          decoration: BoxDecoration(
            color: selected ? accent.withOpacity(0.07) : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: selected ? accent : _kBorder, width: selected ? 1.5 : 1),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: _poinBg(p), shape: BoxShape.circle),
                child: Icon(_poinIcon(p), size: 18, color: accent),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(label,
                    style: PText.bodyMd.copyWith(
                        color: PTheme.ink, fontWeight: selected ? FontWeight.w800 : FontWeight.w600, fontSize: 13.5)),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(color: _poinBg(p), borderRadius: BorderRadius.circular(999)),
                child: Text('$p poin',
                    style: TextStyle(fontFamily: 'Nunito', fontSize: 11, fontWeight: FontWeight.w800, color: accent)),
              ),
              const SizedBox(width: 8),
              Icon(selected ? Icons.check_box_rounded : Icons.check_box_outline_blank_rounded,
                  size: 22, color: selected ? accent : PTheme.inkSecondary.withOpacity(0.6)),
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
    final poin = _totalPoinDipilih;
    final adaPilihan = _jenisTerpilih.isNotEmpty;

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      backgroundColor: Colors.transparent,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420, maxHeight: 700),
        child: Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: PTheme.surface, borderRadius: BorderRadius.circular(28)),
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
                          color: Colors.white.withOpacity(0.16), borderRadius: BorderRadius.circular(14)),
                      child: const Icon(Icons.gavel_rounded, color: Colors.white, size: 21),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Input Pelanggaran',
                              style: TextStyle(
                                  fontFamily: 'Nunito',
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                  color: Colors.white)),
                          const SizedBox(height: 1),
                          Text('Form Pencatatan Resmi',
                              style: TextStyle(
                                  fontFamily: 'Nunito',
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Colors.white.withOpacity(0.8))),
                        ],
                      ),
                    ),
                    IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded, size: 21, color: Colors.white),
                        tooltip: 'Tutup'),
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
                                color: _errorSantri != null ? Colors.red : _kBorder,
                                width: _errorSantri != null ? 1.4 : 1),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(color: PTheme.primary, shape: BoxShape.circle),
                                alignment: Alignment.center,
                                child: Text(_initialsOf(nama),
                                    style: const TextStyle(
                                        fontFamily: 'Nunito',
                                        fontSize: 13,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white)),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(nama,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: PText.bodyMd.copyWith(color: PTheme.ink, fontWeight: FontWeight.w800)),
                                    const SizedBox(height: 2),
                                    Text('NIS: $nis${_santri != null ? ' • ${_kelasKamarLabel(_santri!)}' : ''}',
                                        maxLines: 1, overflow: TextOverflow.ellipsis, style: PText.bodySm),
                                  ],
                                ),
                              ),
                              if (widget.santris.length > 1)
                                const Icon(Icons.unfold_more_rounded, size: 20, color: PTheme.inkSecondary),
                            ],
                          ),
                        ),
                      ),
                      if (_errorSantri != null) ...[
                        const SizedBox(height: 4),
                        Text(_errorSantri!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                      ],
                      _riwayatBanner(),
                      const SizedBox(height: 22),
                      _sectionTitle(2, 'Jenis Pelanggaran', required: true, trailing: '${_jenisTerpilih.length} dipilih'),
                      const SizedBox(height: 4),
                      Text('Bisa pilih lebih dari satu jenis sekaligus.', style: PText.bodySm.copyWith(fontSize: 11.5)),
                      const SizedBox(height: 10),
                      for (final j in _jenisList) _jenisTile(j),
                      _tambahJenisArea(),
                      if (_errorJenis != null) ...[
                        const SizedBox(height: 2),
                        Text(_errorJenis!, style: const TextStyle(color: Colors.red, fontSize: 12)),
                      ],
                      const SizedBox(height: 10),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                        decoration: BoxDecoration(
                          color: !adaPilihan
                              ? PTheme.primary.withOpacity(0.07)
                              : _poinBg(poin).withOpacity(0.7),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.stars_rounded,
                                size: 20, color: !adaPilihan ? PTheme.primary : _poinFg(poin)),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(_jenisTerpilih.length > 1 ? '$poin Total Poin' : '$poin Poin Pelanggaran',
                                      style: TextStyle(
                                          fontFamily: 'Nunito',
                                          fontSize: 14,
                                          fontWeight: FontWeight.w800,
                                          color: !adaPilihan ? PTheme.primary : _poinFg(poin))),
                                  Text(
                                      _jenisTerpilih.length > 1
                                          ? 'Dijumlahkan dari ${_jenisTerpilih.length} jenis pelanggaran'
                                          : 'Otomatis terisi berdasarkan jenis',
                                      style: PText.bodySm.copyWith(fontSize: 11)),
                                ],
                              ),
                            ),
                            if (adaPilihan)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                decoration: BoxDecoration(color: _poinFg(poin), borderRadius: BorderRadius.circular(999)),
                                child: Text(_jenisTerpilih.length > 1 ? '${_jenisTerpilih.length} jenis' : _kategoriPoin(poin),
                                    style: const TextStyle(
                                        fontFamily: 'Nunito',
                                        fontSize: 11,
                                        fontWeight: FontWeight.w800,
                                        color: Colors.white)),
                              ),
                          ],
                        ),
                      ),
                      _proyeksiSanksi(),
                      const SizedBox(height: 22),
                      _sectionTitle(3, 'Keterangan', trailing: '${_keteranganCtrl.text.length}/500'),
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
                          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                          enabledBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: _kBorder)),
                          focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide(color: PTheme.primary, width: 1.5)),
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
                            items: [for (final t in _tindakLanjutOptions) DropdownMenuItem(value: t, child: Text(t))],
                            onChanged: (v) => setState(() => _tindakLanjut = v ?? _tindakLanjut),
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
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: SizedBox(
                            height: 50,
                            child: OutlinedButton(
                              onPressed: () => Navigator.pop(context),
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(color: _kBorder),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                              ),
                              child: Text('Batal',
                                  style: PText.bodyMd.copyWith(color: PTheme.ink, fontWeight: FontWeight.w700)),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 3,
                          child: SizedBox(
                            height: 50,
                            child: FilledButton.icon(
                              onPressed: _submitting ? null : () => _submit(),
                              style: FilledButton.styleFrom(
                                backgroundColor: PTheme.primary,
                                foregroundColor: Colors.white,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
                              ),
                              icon: const Icon(Icons.save_outlined, size: 18),
                              label: Text(
                                  _jenisTerpilih.length > 1 ? 'Simpan ${_jenisTerpilih.length} Pelanggaran' : 'Simpan',
                                  style: const TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w800)),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      height: 42,
                      child: TextButton.icon(
                        onPressed: _submitting ? null : () => _submit(lagi: true),
                        icon: Icon(Icons.playlist_add_rounded, size: 18, color: PTheme.primary),
                        label: Text('Simpan & catat pelanggaran lain',
                            style: TextStyle(fontFamily: 'Nunito', fontWeight: FontWeight.w800, color: PTheme.primary)),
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

  Widget _sectionTitle(int no, String text, {bool required = false, String? trailing}) {
    return Row(
      children: [
        Container(
          width: 22,
          height: 22,
          alignment: Alignment.center,
          decoration: BoxDecoration(color: PTheme.primary.withOpacity(0.12), shape: BoxShape.circle),
          child: Text('$no',
              style: TextStyle(
                  fontFamily: 'Nunito', fontSize: 11.5, fontWeight: FontWeight.w800, color: PTheme.primary)),
        ),
        const SizedBox(width: 8),
        Text.rich(TextSpan(text: text, style: PText.labelMd.copyWith(color: PTheme.ink), children: [
          if (required) const TextSpan(text: ' *', style: TextStyle(color: Colors.red, fontWeight: FontWeight.w800)),
          if (!required && trailing == null && no >= 3) TextSpan(text: '  (Opsional)', style: PText.bodySm),
          if (!required && trailing != null) TextSpan(text: '  (Opsional)', style: PText.bodySm),
        ])),
        if (trailing != null) ...[
          const Spacer(),
          Text(trailing, style: PText.bodySm),
        ],
      ],
    );
  }
}

// ===========================================================================
// Riwayat pelanggaran per santri: total poin, status sanksi, dan daftar kejadian
// ===========================================================================
Future<void> _showRiwayatSantri(BuildContext context, String santriId, String nama) async {
  final api = AppScope.of(context).api;
  final future = api.get('${ApiUrl.pelanggaran}/riwayat/$santriId');
  await showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    backgroundColor: PTheme.surface,
    constraints: const BoxConstraints(maxWidth: 480),
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
    builder: (ctx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.88),
        child: FutureBuilder<dynamic>(
          future: future,
          builder: (ctx, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const SizedBox(height: 220, child: Center(child: CircularProgressIndicator()));
            }
            if (snap.hasError || snap.data is! Map) {
              // Tampilkan penyebab aslinya supaya gampang dilacak.
              final err = snap.error;
              final detail = err is ApiException
                  ? err.message
                  : (snap.hasError ? err.toString() : 'Format respons server tidak dikenali.');
              return SizedBox(
                height: 220,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('Gagal memuat riwayat pelanggaran.', style: PText.bodySm),
                        const SizedBox(height: 8),
                        Text(detail,
                            textAlign: TextAlign.center,
                            style: PText.bodySm.copyWith(fontSize: 11.5, color: _kRed)),
                      ],
                    ),
                  ),
                ),
              );
            }
            return _RiwayatPelanggaranView(data: (snap.data as Map).cast<String, dynamic>(), fallbackNama: nama);
          },
        ),
      ),
    ),
  );
}

class _RiwayatPelanggaranView extends StatelessWidget {
  const _RiwayatPelanggaranView({required this.data, required this.fallbackNama});
  final Map<String, dynamic> data;
  final String fallbackNama;

  List<Map<String, dynamic>> _listOf(String key) {
    final raw = data[key];
    if (raw is! List) return const [];
    return raw.whereType<Map>().map((e) => e.cast<String, dynamic>()).toList();
  }

  String _tgl(String? iso) {
    final t = DateTime.tryParse(iso ?? '')?.toLocal();
    if (t == null) return '-';
    return '${t.day} ${_bulanPendekPelanggaran[t.month - 1]} ${t.year}';
  }

  @override
  Widget build(BuildContext context) {
    final santri = data['santri'] is Map ? (data['santri'] as Map).cast<String, dynamic>() : <String, dynamic>{};
    final nama = (santri['nama'] ?? fallbackNama).toString();
    final nis = (santri['nis'] ?? '-').toString();
    final total = (data['totalPoin'] as num?)?.toInt() ?? 0;
    final jumlah = (data['jumlah'] as num?)?.toInt() ?? 0;
    final sanksi = data['sanksi'] is Map ? (data['sanksi'] as Map).cast<String, dynamic>() : null;
    final berikutnya = data['berikutnya'] is Map ? (data['berikutnya'] as Map).cast<String, dynamic>() : null;
    final kode = sanksi?['kode']?.toString();
    final fg = sanksi == null ? PTheme.primary : _sanksiFg(kode);
    final bg = sanksi == null ? const Color(0xFFDDF0E3) : _sanksiBg(kode);
    final batasBerikut = (berikutnya?['min'] as num?)?.toDouble() ?? 0;
    final progres = batasBerikut <= 0 ? 0.0 : (total / batasBerikut).clamp(0.0, 1.0).toDouble();
    final tingkat = _listOf('tingkat');
    final rincian = _listOf('rincian');
    final items = _listOf('items');

    Widget judul(String text) => Padding(
          padding: const EdgeInsets.only(top: 20, bottom: 8),
          child: Text(text, style: PText.labelMd.copyWith(color: PTheme.ink, fontWeight: FontWeight.w800)),
        );

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                  color: PTheme.inkSecondary.withOpacity(0.25), borderRadius: BorderRadius.circular(999)),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: PTheme.primary, shape: BoxShape.circle),
                child: Text(_initialsOf(nama),
                    style: const TextStyle(
                        fontFamily: 'Nunito', fontSize: 14, fontWeight: FontWeight.w800, color: Colors.white)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(nama, style: PText.headlineSm),
                    Text('NIS: $nis • Riwayat Pelanggaran', style: PText.bodySm),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(18)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text('$total',
                        style: TextStyle(fontFamily: 'Nunito', fontSize: 38, fontWeight: FontWeight.w800, color: fg, height: 1)),
                    const SizedBox(width: 6),
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text('total poin',
                          style: TextStyle(fontFamily: 'Nunito', fontSize: 13, fontWeight: FontWeight.w700, color: fg)),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                      decoration: BoxDecoration(color: fg, borderRadius: BorderRadius.circular(999)),
                      child: Text(sanksi == null ? 'Belum ada sanksi' : (sanksi['label'] ?? '').toString(),
                          style: const TextStyle(
                              fontFamily: 'Nunito', fontSize: 12, fontWeight: FontWeight.w800, color: Colors.white)),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text('Tercatat melanggar $jumlah kali', style: PText.bodySm.copyWith(color: fg, fontWeight: FontWeight.w700)),
                if (sanksi != null) ...[
                  const SizedBox(height: 6),
                  Text('Tindak lanjut: ${sanksi['tindakan']}',
                      style: PText.bodySm.copyWith(color: PTheme.ink, fontWeight: FontWeight.w700, height: 1.35)),
                ],
                if (berikutnya != null) ...[
                  const SizedBox(height: 12),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      minHeight: 8,
                      value: progres,
                      backgroundColor: Colors.white.withOpacity(0.7),
                      valueColor: AlwaysStoppedAnimation<Color>(fg),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text('${berikutnya['kurangPoin']} poin lagi menuju ${berikutnya['label']}',
                      style: PText.bodySm.copyWith(fontSize: 11.5)),
                ] else if (sanksi != null) ...[
                  const SizedBox(height: 8),
                  Text('Sudah di tingkat sanksi tertinggi.', style: PText.bodySm.copyWith(fontSize: 11.5)),
                ],
              ],
            ),
          ),
          if (tingkat.isNotEmpty) ...[
            judul('Aturan Sanksi'),
            for (final t in tingkat)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Icon(
                      total >= ((t['min'] as num?)?.toInt() ?? 1 << 30)
                          ? Icons.check_circle_rounded
                          : Icons.radio_button_unchecked_rounded,
                      size: 18,
                      color: total >= ((t['min'] as num?)?.toInt() ?? 1 << 30)
                          ? _sanksiFg(t['kode']?.toString())
                          : PTheme.inkSecondary.withOpacity(0.6),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('${t['min']} poin • ${t['label']}: ${t['tindakan']}',
                          style: PText.bodySm.copyWith(color: PTheme.ink, height: 1.3)),
                    ),
                  ],
                ),
              ),
          ],
          if (rincian.isNotEmpty) ...[
            judul('Rincian per Jenis'),
            for (final r in rincian)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('${r['jenis']}',
                          style: PText.bodyMd.copyWith(color: PTheme.ink, fontWeight: FontWeight.w600, fontSize: 13.5)),
                    ),
                    Text('${r['jumlah']}x • ${r['poin']} poin',
                        style: PText.bodySm.copyWith(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
          ],
          judul('Riwayat Kejadian (${items.length})'),
          if (items.isEmpty) Text('Belum ada pelanggaran tercatat.', style: PText.bodySm),
          for (final p in items)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _kBorder),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                        color: _poinBg((p['poin'] as num?)?.toInt() ?? 0), shape: BoxShape.circle),
                    child: Icon(_poinIcon((p['poin'] as num?)?.toInt() ?? 0),
                        size: 18, color: _poinFg((p['poin'] as num?)?.toInt() ?? 0)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('${p['jenisPelanggaran'] ?? '-'}',
                            style: PText.bodyMd.copyWith(color: PTheme.ink, fontWeight: FontWeight.w800, fontSize: 13.5)),
                        const SizedBox(height: 2),
                        Text(_tgl(p['tanggal']?.toString()), style: PText.bodySm.copyWith(fontSize: 11.5)),
                        if ((p['tindakLanjut'] ?? '').toString().trim().isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 2),
                            child: Text('Tindak lanjut: ${p['tindakLanjut']}',
                                style: PText.bodySm.copyWith(fontSize: 11.5, height: 1.3)),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text('+${p['poin'] ?? 0}',
                      style: TextStyle(
                          fontFamily: 'Nunito',
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: _poinFg((p['poin'] as num?)?.toInt() ?? 0))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}