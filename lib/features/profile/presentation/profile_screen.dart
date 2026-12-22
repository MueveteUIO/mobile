import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../planner/application/recurring_trips.dart';
import '../../planner/application/saved_places.dart';
import '../../routing/application/learning.dart';
import '../application/settings_controller.dart';

const String kAppVersion = '0.1.0';

/// S11 · Profile & settings.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  Future<void> _confirmClear(BuildContext context, WidgetRef ref) async {
    final ok = await showAdaptiveDialog<bool>(
      context: context,
      builder: (context) => AlertDialog.adaptive(
        title: const Text('¿Borrar tus datos locales?'),
        content: const Text(
          'Se borrarán tus lugares guardados, viajes frecuentes, búsquedas '
          'recientes, líneas favoritas y preferencias de este teléfono.',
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
    await ref.read(settingsProvider.notifier).clearLocalData();
    ref
      ..invalidate(learningProvider)
      ..invalidate(savedPlacesProvider)
      ..invalidate(recentPlacesProvider)
      ..invalidate(favoriteLinesProvider)
      ..invalidate(recurringTripsProvider);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(content: Text('Listo, borramos tus datos locales.')),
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
      appBar: AppBar(title: const Text('Perfil')),
      body: ReadableWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
          children: [
            AzulejoBackground(
              opacity: 0.10,
              fade: AzulejoFade.towardsEnd,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.xl),
                child: Row(
                  children: [
                    // The launcher icon itself: same mark, same corners
                    // as on the home screen.
                    ClipRRect(
                      borderRadius: AppRadii.card,
                      child: Image.asset(
                        'assets/images/app_icon.png',
                        width: 56,
                        height: 56,
                        excludeFromSemantics: true,
                      ),
                    ),
                    const SizedBox(width: AppSpacing.lg),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('MuéveteUIO', style: tt.headlineSmall),
                          Text(
                            'Sin cuenta: todo se guarda solo en este teléfono.',
                            style: tt.bodyMedium,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SectionHeader('Tarifa'),
            SwitchListTile.adaptive(
              value: settings.reducedFare,
              onChanged: ctrl.setReducedFare,
              secondary: const Icon(Icons.school_outlined),
              title: const Text('Tarifa reducida'),
              subtitle: const Text(
                'Estudiantes, tercera edad y personas con discapacidad',
              ),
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
              subtitle: const Text(
                'Al enviar reportes y al acercarte a tu parada',
              ),
            ),
            const SectionHeader('Privacidad'),
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.gutter,
              ),
              child: NumText(
                'Los reportes son anónimos y caducan en 30 minutos. Tu ubicación '
                'se usa solo en el teléfono para buscar paradas y rutas; no la '
                'enviamos a ningún servidor.',
                style: tt.bodyMedium,
              ),
            ),
            ListTile(
              leading: Icon(Icons.delete_outline, color: cs.error),
              title: Text(
                'Borrar mis datos locales',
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
            ListTile(
              leading: const Icon(Icons.layers_outlined),
              title: const Text('Probar el mapa vectorial (beta)'),
              subtitle: const Text('Vista previa del nuevo motor de mapas'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go('/profile/vector-map'),
            ),
            const ListTile(
              leading: Icon(Icons.info_outline),
              title: Text('Versión'),
              trailing: Text(kAppVersion),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.gutter),
              child: Text(
                'Prototipo académico (EPN). No es una app oficial del Municipio '
                'de Quito.',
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
