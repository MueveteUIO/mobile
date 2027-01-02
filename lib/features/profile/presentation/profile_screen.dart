import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/platform/say_aloud.dart';
import '../../../core/platform/share_text.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../planner/application/departure_notices.dart';
import '../../planner/application/habits.dart';
import '../../planner/application/recurring_trips.dart';
import '../../planner/application/saved_places.dart';
import '../../routing/application/learning.dart';
import '../../qa/application/qa_recorder.dart';
import '../../reports/application/corrections.dart';
import '../application/settings_controller.dart';

const String kAppVersion = '0.1.0';

/// S11: Profile & settings.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final ok = await showAdaptiveDialog<bool>(
      context: context,
      builder: (context) => AlertDialog.adaptive(
        title: const Text('¿Borrar tus datos locales?'),
        content: const Text(
          'Se borrarán de este teléfono tus lugares, viajes, búsquedas, líneas '
          'favoritas, preferencias y lo que la app aprendió de ti.',
        ),
        actions: [
          AdaptiveDialogAction(
            label: 'Cancelar',
            onPressed: () => Navigator.of(context).pop(false),
          ),
          AdaptiveDialogAction(
            label: 'Borrar',
            kind: DialogActionKind.destructive,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    // The trips go, and so do the notices already in the phone's hands.
    await ref.read(departureNoticesProvider).schedule(const [], exact: false);
    await ref.read(settingsProvider.notifier).clearLocalData();
    unawaited(forgetShared());
    ref
      ..invalidate(learningProvider)
      ..invalidate(savedPlacesProvider)
      ..invalidate(recentPlacesProvider)
      ..invalidate(habitsProvider)
      ..invalidate(refusedTripsProvider)
      ..invalidate(favoriteLinesProvider)
      ..invalidate(correctionsProvider)
      ..invalidate(recurringTripsProvider);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Listo, borramos tus datos locales.')),
      );
  }

  /// Turning it on is also hearing it: how it sounds and how loud.
  Future<void> _setVoice(BuildContext context, WidgetRef ref, bool on) async {
    final ctrl = ref.read(settingsProvider.notifier)..setVoice(on);
    if (!on) return;
    final messenger = ScaffoldMessenger.of(context);
    if (await sayAloud('Así te aviso dónde girar y cuándo bajarte.')) return;
    ctrl.setVoice(false);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(
            'Tu teléfono no tiene una voz en español. Se instala en los '
            'ajustes de Android, en «Texto a voz».',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final ctrl = ref.read(settingsProvider.notifier);
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final bigText = MediaQuery.textScalerOf(context).scale(14) > 20;
    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ReadableWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
          children: [
            SwitchListTile.adaptive(
              value: settings.reducedFare,
              onChanged: ctrl.setReducedFare,
              secondary: const Icon(Icons.school_outlined),
              title: const Text('Tarifa reducida'),
              subtitle: const Text('Escuela, colegio y tercera edad'),
            ),
            const SectionHeader('Apariencia'),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
              ),
              child: bigText
                  ? RadioGroup<ThemeMode>(
                      groupValue: settings.themeMode,
                      onChanged: (m) => m == null ? null : ctrl.setThemeMode(m),
                      child: const Column(
                        children: [
                          RadioListTile(
                            value: ThemeMode.system,
                            title: Text('Automático'),
                          ),
                          RadioListTile(
                            value: ThemeMode.light,
                            title: Text('Claro'),
                          ),
                          RadioListTile(
                            value: ThemeMode.dark,
                            title: Text('Oscuro'),
                          ),
                        ],
                      ),
                    )
                  : SegmentedButton<ThemeMode>(
                      // Text-only segments: with icons, "Automático" broke
                      // mid-word on a 360 dp phone.
                      segments: const [
                        ButtonSegment(
                          value: ThemeMode.system,
                          label: _OneLine('Automático'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.light,
                          label: _OneLine('Claro'),
                        ),
                        ButtonSegment(
                          value: ThemeMode.dark,
                          label: _OneLine('Oscuro'),
                        ),
                      ],
                      selected: {settings.themeMode},
                      showSelectedIcon: false,
                      onSelectionChanged: (s) => ctrl.setThemeMode(s.first),
                    ),
            ),
            SwitchListTile.adaptive(
              value: settings.reduceMotion,
              onChanged: ctrl.setReduceMotion,
              secondary: const Icon(Icons.motion_photos_off_outlined),
              title: const Text('Reducir animaciones'),
            ),
            SwitchListTile.adaptive(
              value: settings.vibration,
              onChanged: ctrl.setVibration,
              secondary: const Icon(Icons.vibration),
              title: const Text('Vibración'),
              subtitle: const Text('Avisa cuándo bajarte'),
            ),
            if (canSayAloud)
              SwitchListTile.adaptive(
                value: settings.voice,
                onChanged: (on) => _setVoice(context, ref, on),
                secondary: const Icon(Icons.record_voice_over_outlined),
                title: const Text('Avisos por voz'),
                subtitle: const Text(
                  'Con el teléfono en silencio, solo por los audífonos',
                ),
              ),
            const SectionHeader('Privacidad'),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
              ),
              child: Text(
                'Sin cuenta. Tus lugares, tus viajes y lo que la app aprende '
                'de ti se quedan en este teléfono. Un reporte lleva el lugar, '
                'nunca quién eres.',
                style: tt.bodyMedium,
              ),
            ),
            if (ref.watch(mueveteApiProvider) != null)
              SwitchListTile.adaptive(
                value: settings.shareRides,
                onChanged: ctrl.setShareRides,
                secondary: const Icon(Icons.volunteer_activism_outlined),
                title: const Text('Ayudar con mis viajes'),
                subtitle: const Text(
                  'Avisa en qué parada pasó tu bus y cuánto tardó. '
                  'Sin tu nombre ni tu recorrido.',
                ),
              ),
            ListTile(
              leading: Icon(Icons.delete_outline, color: cs.error),
              title: Text(
                'Borrar mis datos',
                style: TextStyle(color: cs.error),
              ),
              onTap: () => _confirmClear(context, ref),
            ),
            const SectionHeader('Acerca de'),
            ListTile(
              leading: const Icon(Icons.source_outlined),
              title: const Text('Fuentes de datos y licencias'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/profile/sources'),
            ),
            if (ref.watch(qaEnabledProvider))
              ListTile(
                leading: const Icon(Icons.fiber_manual_record_outlined),
                title: const Text('Viajes grabados'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => context.go('/profile/qa'),
              ),
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('Versión'),
              trailing: NumText(kAppVersion),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.gutter),
              child: NumText(
                '© 2026 MuéveteUIO. Proyecto independiente del Municipio de '
                'Quito y de los operadores.',
                style: tt.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Segment label that shrinks instead of breaking a word.
class _OneLine extends StatelessWidget {
  const _OneLine(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Text(text, maxLines: 1, softWrap: false),
  );
}
