import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../profile/application/settings_controller.dart';
import 'network_poster.dart';

/// S0: first launch, on the blue the app starts with. The city, one sentence
/// and the only question that changes what the rider pays. Everything else
/// explains itself in use.
class OnboardingScreen extends ConsumerWidget {
  const OnboardingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => StatusBarIcons(
    light: true,
    child: Theme(
      data: AppTheme.brand(),
      child: Builder(builder: (context) => _page(context, ref)),
    ),
  );

  Widget _page(BuildContext context, WidgetRef ref) {
    final city = NetworkPoster(
      network: ref.watch(transitNetworkProvider).value,
      top: MediaQuery.paddingOf(context).top,
    );
    const words = _Words();
    final size = MediaQuery.sizeOf(context);
    // A phone on its side: under the city there would be no room for the
    // button.
    if (size.width > size.height && size.height < AppBreakpoints.medium) {
      return Scaffold(
        body: Row(
          children: [
            Expanded(child: city),
            Expanded(
              child: Center(
                child: SingleChildScrollView(
                  child: SafeArea(left: false, child: words),
                ),
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        top: false,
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
                        minHeight: 260,
                        minWidth: double.infinity,
                      ),
                      child: city,
                    ),
                  ),
                  ReadableWidth(child: words),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Words extends ConsumerWidget {
  const _Words();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tt = Theme.of(context).textTheme;
    final settings = ref.read(settingsProvider.notifier);
    return Padding(
      padding: const EdgeInsets.all(AppSpacing.gutter),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: Text('MuéveteUIO', style: tt.displayMedium),
          ),
          const SizedBox(height: AppSpacing.sm),
          Text(
            'Di a dónde vas. Te decimos qué bus tomar, cuánto cuesta y si está '
            'pasando.',
            style: tt.bodyLarge,
          ),
          const SizedBox(height: AppSpacing.md),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            value: ref.watch(settingsProvider.select((s) => s.reducedFare)),
            onChanged: settings.setReducedFare,
            title: const Text('Pago tarifa reducida'),
            subtitle: const Text('Escuela, colegio y tercera edad'),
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
    );
  }
}
