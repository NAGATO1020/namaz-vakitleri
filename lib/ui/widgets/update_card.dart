import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/update_service.dart';
import '../../l10n/app_localizations.dart';
import '../../platform/service_bridge.dart';

final updateServiceProvider = Provider<UpdateService>((ref) => UpdateService());

/// Yeni sürüm varsa gösterir ve tek dokunuşla kurar. Android 12 ve sonrasında
/// uygulama kapalıyken kendiliğinden de güncellenir (bkz. `SelfUpdater.kt`).
class UpdateCard extends ConsumerStatefulWidget {
  const UpdateCard({super.key, this.release});

  /// Verilirse yeniden denetlenmez (ayarlar ekranı).
  final AppRelease? release;

  @override
  ConsumerState<UpdateCard> createState() => _UpdateCardState();
}

enum _Stage { idle, downloading, installing, failed }

class _UpdateCardState extends ConsumerState<UpdateCard>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  /// Kaydırınca liste kartı atmasın; süren indirme ekrandan kaybolurdu.
  @override
  bool get wantKeepAlive => true;

  AppRelease? _release;
  _Stage _stage = _Stage.idle;
  double? _progress;
  bool _dismissed = false;
  bool _awaitingPermission = false;

  /// Kaçıncı kurulum denemesi; eski denemenin geç gelen sonucu sayılmaz.
  int _attempt = 0;
  String _reason = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _release = widget.release;
    if (_release == null) _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    // Kurulum izni ekranından dönüldüyse kaldığı yerden sürsün.
    if (_awaitingPermission) {
      _awaitingPermission = false;
      _resumeAfterPermission();
    } else if (_stage == _Stage.installing) {
      // Kurulum ekranı kapatıldı ama uygulama hâlâ eski sürüm.
      setState(() => _stage = _Stage.idle);
    } else if (_release == null) {
      _check();
    }
  }

  Future<void> _resumeAfterPermission() async {
    if (await ref.read(updateServiceProvider).canInstall()) await _update();
  }

  Future<void> _check() async {
    try {
      final release = await ref.read(updateServiceProvider).check();
      if (mounted && release != null) setState(() => _release = release);
    } catch (e) {
      debugPrint('Güncelleme denetlenemedi: $e');
    }
  }

  /// Deneme başarısız. Bazı telefonlar ilk kurulumu reddedip ikincisini kabul
  /// ediyor; bu yüzden bir kez kendiliğinden yinelenir.
  void _failed(int attempt, String reason, {required bool retried}) {
    if (!mounted || attempt != _attempt) return;
    _attempt++;
    debugPrint('Güncelleme kurulamadı: $reason');
    if (reason == UpdateService.cancelled) {
      setState(() => _stage = _Stage.idle);
      return;
    }
    setState(() {
      _stage = _Stage.failed;
      _reason = reason;
    });
    if (!retried) _update(retried: true);
  }

  Future<void> _update({bool retried = false}) async {
    final release = _release;
    if (release == null || _stage == _Stage.downloading) return;

    if (!await ref.read(updateServiceProvider).canInstall()) {
      _awaitingPermission = true;
      await ServiceBridge.openInstallPermissionSettings();
      return;
    }

    if (!mounted) return;
    final attempt = ++_attempt;
    setState(() {
      _stage = _Stage.downloading;
      _progress = null;
    });

    try {
      await ref.read(updateServiceProvider).install(release, (fraction) {
        if (!mounted || attempt != _attempt) return;
        setState(() {
          _progress = fraction;
          if (fraction >= 0.999) _stage = _Stage.installing;
        });
      }, (reason) => _failed(attempt, reason, retried: retried));
      if (mounted && attempt == _attempt) {
        setState(() => _stage = _Stage.installing);
      }
    } catch (e) {
      _failed(attempt, e is PlatformException ? '${e.message}' : '$e',
          retried: retried);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final release = _release;
    if (release == null || _dismissed) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(16, 14, 12, 14),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer,
        borderRadius: BorderRadius.circular(18),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.system_update_alt,
                size: 20,
                color: theme.colorScheme.onPrimaryContainer,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.updateAvailable(release.versionName),
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: theme.colorScheme.onPrimaryContainer,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (_stage == _Stage.idle)
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: Icon(
                    Icons.close,
                    size: 18,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                  tooltip: l10n.later,
                  onPressed: () => setState(() => _dismissed = true),
                ),
            ],
          ),
          if (release.notes.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              release.notes,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
                height: 1.3,
              ),
            ),
          ],
          if (_stage == _Stage.downloading || _stage == _Stage.installing) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: _stage == _Stage.installing ? null : _progress,
                minHeight: 5,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              _stage == _Stage.installing
                  ? l10n.updateInstalling
                  : _progress == null
                  ? l10n.updateDownloading
                  : l10n.updateDownloadingPercent((_progress! * 100).round()),
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ] else ...[
            const SizedBox(height: 10),
            Row(
              children: [
                if (_stage == _Stage.failed)
                  Expanded(
                    child: Text(
                      '${l10n.updateFailed}\n$_reason',
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                  )
                else
                  const Spacer(),
                FilledButton(
                  onPressed: () => _update(),
                  child: Text(
                    _stage == _Stage.failed ? l10n.retry : l10n.updateNow,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}
