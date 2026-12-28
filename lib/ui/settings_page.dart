import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/calendar_source.dart';
import '../core/prayer.dart';
import '../data/update_service.dart';
import '../l10n/app_localizations.dart';
import '../state/app_state.dart';
import '../platform/service_bridge.dart';
import 'city_search_page.dart';
import 'diagnostics_page.dart';
import 'widgets/permission_cards.dart';
import 'widgets/update_card.dart';

/// Kısa satırlar; uzun listeler kendi sayfasında açılır.
class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings =
        ref.watch(homeControllerProvider.select((s) => s.settings));
    final controller = ref.read(homeControllerProvider.notifier);
    final supported = settings.source.supportedPrayers;

    void open(Widget page) => Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => page));

    return Scaffold(
      appBar: AppBar(title: Text(l10n.settings)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          const PermissionCards(margin: EdgeInsets.only(bottom: 10)),
          _Section(title: l10n.sectionTimes, children: [
            _LinkTile(
              icon: Icons.place_outlined,
              title: l10n.city,
              value: settings.cityId <= 0
                  ? l10n.citySearchTitle
                  : settings.cityDisplayName,
              onTap: () => open(const CitySearchPage()),
            ),
            _LinkTile(
              icon: Icons.calendar_today_outlined,
              title: l10n.calendarSourceTitle,
              value: settings.source == CalendarSource.fazilet &&
                      settings.hasPlace
                  ? l10n.withReserve(settings.source.displayName,
                      CalendarSource.hesap.displayName)
                  : settings.source.displayName,
              onTap: () => open(const _CalendarPage()),
            ),
            _LinkTile(
              icon: Icons.checklist,
              title: l10n.visiblePrayersTitle,
              value: l10n.selectedCount(
                  settings.visiblePrayers.where(supported.contains).length),
              onTap: () => open(const _VisiblePrayersPage()),
            ),
          ]),
          _Section(title: l10n.sectionNotification, children: [
            SwitchListTile(
              secondary: const Icon(Icons.schedule),
              value: settings.persistentNotification,
              title: Text(l10n.persistentNotification),
              subtitle: Text(l10n.persistentNotificationSubtitle),
              onChanged: controller.setPersistentNotification,
            ),
            _LinkTile(
              icon: Icons.notifications_outlined,
              title: l10n.prayerNotifications,
              value: settings.notificationsEnabled
                  ? l10n.onWithCount(settings.effectiveNotifyPrayers.length)
                  : l10n.off,
              onTap: () => open(const _AlertsPage()),
            ),
          ]),
          _Section(title: l10n.sectionAppearance, children: [
            _LinkTile(
              icon: Icons.dark_mode_outlined,
              title: l10n.theme,
              value: _themeName(l10n, settings.themeMode),
              onTap: () => _choose<ThemeMode>(
                context,
                title: l10n.theme,
                selected: settings.themeMode,
                options: {
                  for (final m in ThemeMode.values) m: _themeName(l10n, m),
                },
                onSelected: controller.setThemeMode,
              ),
            ),
            _LinkTile(
              icon: Icons.language,
              title: l10n.language,
              value: _languageName(l10n, settings.languageCode ?? ''),
              onTap: () => _choose<String>(
                context,
                title: l10n.language,
                selected: settings.languageCode ?? '',
                options: {
                  for (final c in const ['', 'tr', 'en'])
                    c: _languageName(l10n, c),
                },
                onSelected: (c) =>
                    controller.setLanguage(c.isEmpty ? null : c),
              ),
            ),
            SwitchListTile(
              secondary: const Icon(Icons.timer_outlined),
              value: settings.showSecondsInCountdown,
              title: Text(l10n.showSeconds),
              onChanged: controller.setShowSeconds,
            ),
          ]),
          _Section(title: l10n.sectionApp, children: [
            const _VersionTile(),
            ListTile(
              leading: const Icon(Icons.rocket_launch_outlined),
              title: Text(l10n.autostartTitle),
              subtitle: Text(l10n.autostartSubtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: ServiceBridge.openAutostartSettings,
            ),
            _LinkTile(
              icon: Icons.fact_check_outlined,
              title: l10n.diagnosticsTitle,
              value: l10n.diagnosticsSubtitle,
              onTap: () => open(const DiagnosticsPage()),
            ),
          ]),
        ],
      ),
    );
  }
}

String _themeName(AppLocalizations l10n, ThemeMode mode) => switch (mode) {
      ThemeMode.system => l10n.themeSystem,
      ThemeMode.light => l10n.themeLight,
      ThemeMode.dark => l10n.themeDark,
    };

/// Boş kod: telefonun dili.
String _languageName(AppLocalizations l10n, String code) => switch (code) {
      'tr' => l10n.languageTurkish,
      'en' => l10n.languageEnglish,
      _ => l10n.languageSystem,
    };

/// Birkaç seçenekten biri; seçince kapanır.
Future<void> _choose<T>(
  BuildContext context, {
  required String title,
  required T selected,
  required Map<T, String> options,
  required void Function(T) onSelected,
}) async {
  final value = await showDialog<T>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(title),
      children: [
        RadioGroup<T>(
          groupValue: selected,
          onChanged: (v) => Navigator.of(context).pop(v),
          child: Column(
            children: [
              for (final MapEntry(:key, :value) in options.entries)
                RadioListTile<T>(value: key, title: Text(value)),
            ],
          ),
        ),
      ],
    ),
  );
  if (value != null) onSelected(value);
}

/// Hangi takvim kullanılsın.
class _CalendarPage extends ConsumerWidget {
  const _CalendarPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final source =
        ref.watch(homeControllerProvider.select((s) => s.settings.source));
    return Scaffold(
      appBar: AppBar(title: Text(l10n.calendarSourceTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          _Hint(l10n.calendarSourceSubtitle),
          _Section(children: [
            RadioGroup<CalendarSource>(
              groupValue: source,
              onChanged: (value) {
                if (value != null) _confirmSourceChange(context, ref, value);
              },
              child: Column(
                children: [
                  for (final s in CalendarSource.values)
                    RadioListTile<CalendarSource>(
                      value: s,
                      title: Text(s.displayName),
                      subtitle: Text(
                        s == CalendarSource.hesap
                            ? l10n.sourceOwn
                            : s.supportsArbitraryDate
                                ? l10n.sourceFull(s.supportedPrayers.length)
                                : l10n.sourceLimited(s.supportedPrayers.length),
                      ),
                    ),
                ],
              ),
            ),
          ]),
          _Section(title: l10n.sourceTitle, children: [
            if (source == CalendarSource.hesap)
              ListTile(
                leading: const Icon(Icons.calculate_outlined),
                title: Text(l10n.computedOwn),
                subtitle: Text(l10n.computedRules),
              )
            else
              ListTile(
                leading: const Icon(Icons.public),
                title: Text(l10n.sourceNote(source.displayName)),
                subtitle:
                    Text(l10n.openSource(Uri.parse(source.homepage).host)),
                onTap: () => launchUrl(
                  Uri.parse(source.homepage),
                  mode: LaunchMode.externalApplication,
                ),
              ),
          ]),
        ],
      ),
    );
  }
}

/// Ana ekranda ve widget'larda görünen vakitler.
class _VisiblePrayersPage extends ConsumerWidget {
  const _VisiblePrayersPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings =
        ref.watch(homeControllerProvider.select((s) => s.settings));
    final controller = ref.read(homeControllerProvider.notifier);
    final language = Localizations.localeOf(context).languageCode;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.visiblePrayersTitle)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          _Hint(l10n.visiblePrayersSubtitle),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                icon: const Icon(Icons.done_all, size: 18),
                label: Text(l10n.selectAll),
                onPressed: () => controller.setVisible(Prayer.values.toSet()),
              ),
              TextButton.icon(
                icon: const Icon(Icons.remove_done, size: 18),
                label: Text(l10n.clearAll),
                onPressed: () => controller.setVisible(const {}),
              ),
            ],
          ),
          // Seçili kaynağın vermediği vakitler listelenmez; olmayan bir vakti
          // açtırmak yanıltıcı olurdu.
          _Section(children: [
            for (final prayer in Prayer.values)
              if (settings.source.supportedPrayers.contains(prayer))
                CheckboxListTile(
                  value: settings.visiblePrayers.contains(prayer),
                  title: Text(prayer.localizedName(language)),
                  onChanged: (_) => controller.toggleVisible(prayer),
                ),
          ]),
        ],
      ),
    );
  }
}

/// Vakit girince gelen bildirimler.
class _AlertsPage extends ConsumerWidget {
  const _AlertsPage();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final settings =
        ref.watch(homeControllerProvider.select((s) => s.settings));
    final controller = ref.read(homeControllerProvider.notifier);
    final language = Localizations.localeOf(context).languageCode;
    return Scaffold(
      appBar: AppBar(title: Text(l10n.prayerNotifications)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
        children: [
          _Section(children: [
            SwitchListTile(
              value: settings.notificationsEnabled,
              title: Text(settings.notificationsEnabled ? l10n.on : l10n.off),
              subtitle: Text(l10n.prayerNotificationsSubtitle),
              onChanged: controller.setNotificationsEnabled,
            ),
          ]),
          if (settings.notificationsEnabled)
            _Section(title: l10n.notifyPrayersTitle, children: [
              for (final prayer in Prayer.values)
                if (prayer.isInChronologicalChain &&
                    settings.source.supportedPrayers.contains(prayer))
                  CheckboxListTile(
                    value: settings.notifyPrayers.contains(prayer),
                    title: Text(prayer.localizedName(language)),
                    onChanged: (_) => controller.toggleNotify(prayer),
                  ),
            ]),
        ],
      ),
    );
  }
}

/// Kaynak değişimi indirilen vakitleri sildiği için önce onay alınır.
Future<void> _confirmSourceChange(
  BuildContext context,
  WidgetRef ref,
  CalendarSource target,
) async {
  if (ref.read(homeControllerProvider).settings.keepsCity(target)) {
    // Şehir ve inen vakitler korunur; soracak bir şey yok.
    await ref.read(homeControllerProvider.notifier).setSource(target);
    return;
  }
  final l10n = AppLocalizations.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(l10n.sourceChangeTitle(target.displayName)),
      content: Text(l10n.sourceChangeBody),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.done),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  await ref.read(homeControllerProvider.notifier).setSource(target);
  if (!context.mounted) return;
  // Şehir kimlikleri kaynaklar arasında uyuşmuyor; yeni listeden seçtiriyoruz.
  await Navigator.of(context).push(
    MaterialPageRoute<void>(builder: (_) => const CitySearchPage()),
  );
}

/// Kurulu sürümü gösterir; dokununca güncelleme denetler.
class _VersionTile extends ConsumerStatefulWidget {
  const _VersionTile();

  @override
  ConsumerState<_VersionTile> createState() => _VersionTileState();
}

class _VersionTileState extends ConsumerState<_VersionTile> {
  String? _version;
  bool _checking = false;
  AppRelease? _release;

  @override
  void initState() {
    super.initState();
    UpdateService.currentVersion().then((v) {
      if (mounted) setState(() => _version = v);
    });
  }

  Future<void> _check() async {
    setState(() => _checking = true);
    AppRelease? release;
    var failed = false;
    try {
      release = await ref.read(updateServiceProvider).check();
    } catch (_) {
      failed = true;
    }
    if (!mounted) return;
    setState(() {
      _checking = false;
      _release = release;
    });
    if (release != null) return; // kart hemen altta beliriyor
    final l10n = AppLocalizations.of(context);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(failed ? l10n.updateCheckFailed : l10n.updateUpToDate),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final tile = ListTile(
      leading: const Icon(Icons.info_outline),
      title: Text(_version == null
          ? l10n.updateCheck
          : l10n.updateCurrentVersion(_version!)),
      subtitle: Text(l10n.updateCheck),
      trailing: _checking
          ? const SizedBox(
              width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
          : null,
      onTap: _checking ? null : _check,
    );
    final release = _release;
    if (release == null) return tile;
    return Column(children: [
      tile,
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: UpdateCard(release: release),
      ),
    ]);
  }
}

/// Başlıklı kart; satırların arasına ince çizgi koyar.
class _Section extends StatelessWidget {
  const _Section({this.title, required this.children});

  final String? title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 6),
              child: Text(
                title!,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ),
          Card(
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                for (final (i, child) in children.indexed) ...[
                  if (i > 0) const Divider(indent: 16, endIndent: 16),
                  child,
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Adı, o anki değeri ve ok: dokununca ayar açılır.
class _LinkTile extends StatelessWidget {
  const _LinkTile({
    required this.icon,
    required this.title,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: Icon(icon),
        title: Text(title),
        subtitle: Text(value),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Text(
        text,
        style: theme.textTheme.bodySmall
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    );
  }
}
