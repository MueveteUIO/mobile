import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../profile/application/settings_controller.dart';
import 'network_poster.dart';

/// S0 · First launch: the city, one sentence and the only question that
/// changes what the rider pays. Everything else explains itself in use.
class OnboardingScreen extends ConsumerWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tt = Theme.of(context).textTheme;
    final network = ref.watch(transitNetworkProvider).value;
    final settings = ref.read(settingsProvider.notifier);
    return Scaffold(
      body: SafeArea(
        // The city takes whatever the words leave, and the button is always in
        // sight; with very large text the page scrolls.
        child: CustomScrollView(
          slivers: [
            SliverFillRemaining(
              hasScrollBody: false,
              child: Column(
                children: [
                  Expanded(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(
                        minHeight: 220,
                        minWidth: double.infinity,
                      ),
                      child: network == null
                          ? null
                          : NetworkPoster(network: network),
                    ),
                  ),
                  ReadableWidth(
                    child: Padding(
                      padding: const EdgeInsets.all(AppSpacing.gutter),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Semantics(
                            header: true,
                            child: Text('MuéveteUIO', style: tt.displaySmall),
                          ),
                          const SizedBox(height: AppSpacing.sm),
                          Text(
                            'Di a dónde vas. Te decimos qué bus tomar, cuánto '
                            'cuesta y si está pasando.',
                            style: tt.bodyLarge,
                          ),
                          const SizedBox(height: AppSpacing.md),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            value: ref.watch(
                              settingsProvider.select((s) => s.reducedFare),
                            ),
                            onChanged: settings.setReducedFare,
                            title: const Text('Pago tarifa reducida'),
                            subtitle: const Text(
                              'Estudiantes, tercera edad o discapacidad',
                            ),
                          ),
                          const SizedBox(height: AppSpacing.md),
                          FilledButton(
                            onPressed: () {
                              settings.completeOnboarding();
                              context.go('/');
                            },
                            child: const Text('Empezar'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
