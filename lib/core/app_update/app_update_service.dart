import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../features/auth/data/account_switcher.dart';
import '../../router/app_router.dart';
import '../design/bb.dart';
import '../notifications/local_notifications.dart';
import 'apk_update_downloader.dart';

class AppBuildInfo {
  const AppBuildInfo._();
  static const version = '1.8.0';
  static const build = 61;
  static const label = 'v1.8.0';
}

class AppRelease {
  const AppRelease({
    required this.id,
    required this.version,
    required this.buildNumber,
    required this.title,
    required this.message,
    required this.mandatory,
    required this.minimumSupportedBuild,
    required this.androidUrl,
    required this.iosUrl,
    required this.webUrl,
    required this.sha256,
    required this.fileSizeBytes,
  });

  final String id, version, title, message, androidUrl, iosUrl, webUrl, sha256;
  final int buildNumber, minimumSupportedBuild, fileSizeBytes;
  final bool mandatory;

  factory AppRelease.fromMap(Map<String, dynamic> x) => AppRelease(
        id: (x['id'] ?? '').toString(),
        version: (x['version'] ?? '').toString(),
        buildNumber: (x['build_number'] as num?)?.toInt() ?? 0,
        title: (x['title'] ?? 'Yeni BASEBALL güncellemesi').toString(),
        message: (x['message'] ?? 'Yeni sürüm hazır.').toString(),
        mandatory: x['mandatory'] == true,
        minimumSupportedBuild:
            (x['minimum_supported_build'] as num?)?.toInt() ?? 0,
        androidUrl: (x['android_url'] ?? '').toString(),
        iosUrl: (x['ios_url'] ?? '').toString(),
        webUrl: (x['web_url'] ?? '').toString(),
        sha256: (x['sha256'] ?? '').toString().trim().toLowerCase(),
        fileSizeBytes: (x['file_size_bytes'] as num?)?.toInt() ?? 0,
      );

  bool get isNewer => buildNumber > AppBuildInfo.build;
  bool get requiresUpdate =>
      isNewer && (mandatory || AppBuildInfo.build < minimumSupportedBuild);

  String updateUrl() {
    if (kIsWeb) return webUrl;
    return switch (defaultTargetPlatform) {
      TargetPlatform.iOS || TargetPlatform.macOS => iosUrl,
      _ => androidUrl,
    };
  }

  String get fileSizeLabel => fileSizeBytes <= 0
      ? ''
      : '${(fileSizeBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}

Future<bool> openAppReleaseUrl(BuildContext context, AppRelease release) async {
  final raw = release.updateUrl().trim();
  if (raw.isEmpty) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(
        content: Text('Bu platform için güncelleme dosyası henüz yayınlanmadı.'),
      ),
    );
    return false;
  }
  final uri = Uri.tryParse(raw);
  if (uri == null || !uri.hasScheme) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: Text('Güncelleme bağlantısı geçersiz.')),
    );
    return false;
  }
  return launchUrl(
    uri,
    mode: kIsWeb ? LaunchMode.platformDefault : LaunchMode.externalApplication,
  );
}

class AppUpdateRepository {
  final SupabaseClient _client = Supabase.instance.client;

  Future<AppRelease?> latest() async {
    try {
      final row = await _client
          .from('app_releases')
          .select(
            'id,version,build_number,title,message,mandatory,minimum_supported_build,android_url,ios_url,web_url,sha256,file_size_bytes,is_active,published_at',
          )
          .eq('is_active', true)
          .order('build_number', ascending: false)
          .limit(1)
          .maybeSingle();
      return row == null
          ? null
          : AppRelease.fromMap(Map<String, dynamic>.from(row));
    } catch (_) {
      // R15 migration henüz uygulanmamış backendlerde eski release şemasına düş.
      try {
        final row = await _client
            .from('app_releases')
            .select(
              'id,version,build_number,title,message,mandatory,android_url,ios_url,web_url,is_active,published_at',
            )
            .eq('is_active', true)
            .order('build_number', ascending: false)
            .limit(1)
            .maybeSingle();
        return row == null
            ? null
            : AppRelease.fromMap(Map<String, dynamic>.from(row));
      } catch (_) {
        return null;
      }
    }
  }

  Future<void> markUpdateNotificationsRead() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;
    try {
      await _client.rpc('mark_my_update_notifications_read');
      return;
    } catch (_) {}
    try {
      await _client
          .from('notifications')
          .update({'is_read': true})
          .eq('user_id', uid)
          .eq('type', 'app_update')
          .eq('is_read', false);
    } catch (_) {}
  }

  Future<void> clearResolvedUpdateNotifications() async {
    final uid = _client.auth.currentUser?.id;
    if (uid == null) return;
    try {
      await _client.rpc('clear_my_update_notifications');
      return;
    } catch (_) {}
    try {
      await _client
          .from('notifications')
          .delete()
          .eq('user_id', uid)
          .eq('type', 'app_update');
    } catch (_) {
      await markUpdateNotificationsRead();
    }
  }
}

final appUpdateRepositoryProvider =
    Provider<AppUpdateRepository>((_) => AppUpdateRepository());

/// En yeni sürüm; yayınlandığı an ve uygulamaya dönünce yeniden bakılır.
final latestAppReleaseProvider = FutureProvider<AppRelease?>((ref) {
  ref.watch(authScopeProvider);
  final channel = Supabase.instance.client
      .channel('app_releases_${identityHashCode(ref)}')
      .onPostgresChanges(event: PostgresChangeEvent.all, schema: 'public', table: 'app_releases', callback: (_) => ref.invalidateSelf())
      .subscribe();
  ref.onDispose(channel.unsubscribe);
  return ref.read(appUpdateRepositoryProvider).latest();
});

Future<void> startAppUpdate(
  BuildContext context,
  WidgetRef ref,
  AppRelease release,
) async {
  final raw = release.updateUrl().trim();
  if (raw.isEmpty) {
    await openAppReleaseUrl(context, release);
    return;
  }

  if (!ApkUpdateDownloader.supported) {
    await openAppReleaseUrl(context, release);
    return;
  }

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UpdateInstallDialog(
      release: release,
      onInstalled: () async {
        await ref.read(appUpdateRepositoryProvider).markUpdateNotificationsRead();
      },
    ),
  );
}

class _UpdateInstallDialog extends StatefulWidget {
  const _UpdateInstallDialog({
    required this.release,
    required this.onInstalled,
  });
  final AppRelease release;
  final Future<void> Function() onInstalled;

  @override
  State<_UpdateInstallDialog> createState() => _UpdateInstallDialogState();
}

class _UpdateInstallDialogState extends State<_UpdateInstallDialog> {
  int _received = 0;
  int _total = 0;
  bool _running = false;
  bool _finished = false;
  String _status = 'İndirme hazırlanıyor…';
  String _error = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _download());
  }

  Future<void> _download() async {
    if (_running) return;
    setState(() {
      _running = true;
      _finished = false;
      _error = '';
      _status = 'İndirme hazırlanıyor…';
      _received = 0;
      _total = widget.release.fileSizeBytes;
    });
    try {
      await ApkUpdateDownloader.downloadAndInstall(
        url: widget.release.updateUrl(),
        expectedSha256: widget.release.sha256,
        expectedSizeBytes: widget.release.fileSizeBytes,
        onProgress: (received, total) {
          if (!mounted) return;
          setState(() {
            _received = received;
            _total = total;
            final mb = received / (1024 * 1024);
            final totalMb = total / (1024 * 1024);
            _status = total > 0
                ? '${mb.toStringAsFixed(1)} MB / ${totalMb.toStringAsFixed(1)} MB'
                : '${mb.toStringAsFixed(1)} MB indirildi';
          });
        },
      );
      await widget.onInstalled();
      if (!mounted) return;
      setState(() {
        _running = false;
        _finished = true;
        _status = 'İndirildi. Telefonun kurulum ekranı açıldı.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _running = false;
        _finished = true;
        _error = e is ApkUpdateException
            ? e.message
            : 'Güncelleme kuruluma hazırlanamadı. Tekrar deneyebilirsin.';
        _status = 'Güncelleme tamamlanamadı.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final progress = _total > 0
        ? (_received / _total).clamp(0.0, 1.0).toDouble()
        : null;
    return PopScope(
      canPop: _finished && !widget.release.requiresUpdate,
      child: AlertDialog(
        title: Text('BASEBALL ${widget.release.version}'),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.release.message),
            const SizedBox(height: 18),
            ClipRRect(borderRadius: BorderRadius.circular(5), child: LinearProgressIndicator(minHeight: 8, value: _finished ? (_error.isEmpty ? 1 : 0) : progress)),
            const SizedBox(height: 9),
            Text(_error.isEmpty ? _status : _error, style: _error.isEmpty ? null : TextStyle(color: Theme.of(context).colorScheme.error)),
            if (_finished && _error.isEmpty) ...[const SizedBox(height: 10), const Text('Açılan ekranda Güncelle’ye dokun. Telefon izin sorarsa “Bu kaynaktan yüklemeye izin ver” seçeneğini aç.')],
          ]),
        ),
        actions: [
          if (_finished && !widget.release.requiresUpdate) TextButton(onPressed: () => Navigator.pop(context), child: const Text('Kapat')),
          if (_finished) FilledButton(onPressed: _download, child: const Text('Tekrar dene')),
        ],
      ),
    );
  }
}

class AppUpdateGate extends ConsumerStatefulWidget {
  const AppUpdateGate({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<AppUpdateGate> createState() => _AppUpdateGateState();
}

class _AppUpdateGateState extends ConsumerState<AppUpdateGate>
    with WidgetsBindingObserver {
  int _dismissedBuild = 0;
  String _notifiedId = '';
  bool _prefsLoaded = false;
  bool _resolvedCleanupScheduled = false;
  bool _installing = false;

  /// Bu katman sayfaların üstünde durur; pencere sayfaların kendi bağlamında açılır.
  Future<void> _install(AppRelease release) async {
    final page = ref.read(routerProvider).routerDelegate.navigatorKey.currentContext;
    if (page == null || _installing) return;
    setState(() => _installing = true);
    await startAppUpdate(page, ref, release);
    if (mounted) setState(() => _installing = false);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadDismissedBuild();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.invalidate(latestAppReleaseProvider);
    }
  }

  @override
  Widget build(BuildContext context) {
    final release = ref.watch(latestAppReleaseProvider).valueOrNull;
    final currentRelease = release;
    if (_prefsLoaded &&
        release != null &&
        release.isNewer &&
        release.buildNumber > _dismissedBuild &&
        release.id != _notifiedId) {
      _notifiedId = release.id;
      WidgetsBinding.instance.addPostFrameCallback((_) => _notifyOnce(release));
    }
    if (release != null && !release.isNewer && !_resolvedCleanupScheduled) {
      _resolvedCleanupScheduled = true;
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _clearResolvedUpdateState());
    }

    final visible = _prefsLoaded &&
        release != null &&
        release.isNewer &&
        (release.requiresUpdate || release.buildNumber > _dismissedBuild);

    if (!visible || currentRelease == null || _installing) return widget.child;
    final c = Theme.of(context).colorScheme;
    if (currentRelease.requiresUpdate) {
      return Material(
        color: c.surface,
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(28),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Yeni sürüm gerekiyor', textAlign: TextAlign.center, style: display(36, color: c.onSurface)),
                const SizedBox(height: 10),
                Text('Devam etmek için BASEBALL ${currentRelease.version} sürümünü kur.\n${currentRelease.message}', textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
                const SizedBox(height: 26),
                FilledButton(onPressed: () => _install(currentRelease), child: const Text('Güncelle')),
              ]),
            ),
          ),
        ),
      );
    }
    return Stack(children: [
      widget.child,
      Positioned(
        left: 12,
        right: 12,
        top: MediaQuery.paddingOf(context).top + 8,
        child: Material(
          color: Palet.navy,
          borderRadius: BorderRadius.circular(20),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 4, 10),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                  Text('BASEBALL ${currentRelease.version} hazır', maxLines: 1, overflow: TextOverflow.ellipsis, style: display(20, color: Palet.cream)),
                  Text(currentRelease.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white, fontSize: 14.5)),
                ]),
              ),
              const SizedBox(width: 10),
              FilledButton(style: FilledButton.styleFrom(backgroundColor: Palet.cream, foregroundColor: Palet.navy, minimumSize: const Size(0, 42), padding: const EdgeInsets.symmetric(horizontal: 16)), onPressed: () => _install(currentRelease), child: const Text('Güncelle')),
              IconButton(onPressed: () => _dismiss(currentRelease), icon: const Icon(Icons.close_rounded, color: Colors.white, semanticLabel: 'Daha sonra')),
            ]),
          ),
        ),
      ),
    ]);
  }

  Future<void> _loadDismissedBuild() async {
    final prefs = await SharedPreferences.getInstance();
    final value = prefs.getInt('app_update_dismissed_build') ?? 0;
    if (!mounted) return;
    setState(() {
      _dismissedBuild = value;
      _prefsLoaded = true;
    });
  }

  Future<void> _dismiss(AppRelease release) async {
    if (release.requiresUpdate) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('app_update_dismissed_build', release.buildNumber);
    if (mounted) setState(() => _dismissedBuild = release.buildNumber);
    await LocalNotifications.cancelUpdate();
    await ref.read(appUpdateRepositoryProvider).markUpdateNotificationsRead();
  }

  Future<void> _clearResolvedUpdateState() async {
    final prefs = await SharedPreferences.getInstance();
    final dismissed = prefs.getInt('app_update_dismissed_build') ?? 0;
    if (dismissed <= AppBuildInfo.build) {
      await prefs.remove('app_update_dismissed_build');
      if (mounted) setState(() => _dismissedBuild = 0);
    }
    await LocalNotifications.cancelUpdate();
    await ref.read(appUpdateRepositoryProvider).clearResolvedUpdateNotifications();
  }

  Future<void> _notifyOnce(AppRelease release) async {
    final prefs = await SharedPreferences.getInstance();
    final key = 'app_release_notified_${release.id}';
    if (prefs.getBool(key) == true) return;
    await prefs.setBool(key, true);
    if (kIsWeb) return;
    try {
      await LocalNotifications.show(
        title: 'BASEBALL ${release.version} hazır',
        body: release.message,
        id: LocalNotifications.updateNotificationId,
        data: const {'type': 'app_update', 'route': '/settings'},
      );
    } catch (_) {}
  }
}
