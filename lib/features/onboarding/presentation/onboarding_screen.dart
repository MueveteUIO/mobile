import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/widgets.dart';
import '../../profile/application/settings_controller.dart';

class _Page {
  const _Page(this.image, this.title, this.body);

  /// Illustration of the series (decorative: the title says it all).
  final String image;
  final String title;
  final String body;
}

const _pages = [
  _Page(
    'assets/images/onboarding_ruta.jpg',
    'Llega a tu destino en bus',
    'Combina Metro, Trolebús, Ecovía y buses urbanos de Calderón a Guamaní. '
        'Elige la ruta más rápida, la más barata o la de menos buses.',
  ),
  _Page(
    'assets/images/onboarding_avisos.jpg',
    'Avisa y entérate',
    'Con un toque reporta si el bus va lleno, hay demora o un desvío. '
        'Los reportes son anónimos y duran 30 minutos.',
  ),
  _Page(
    'assets/images/onboarding_lugares.jpg',
    'Tu tarifa, tus lugares',
    'Guarda tu casa, la U y el trabajo. Si tienes tarifa reducida, '
        'actívala para ver el costo correcto.',
  ),
];

/// S0 · First-launch onboarding (3 pages, skippable).
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _controller = PageController();
  int _page = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Decode the series up front so swiping never shows an empty frame.
    for (final p in _pages) {
      precacheImage(AssetImage(p.image), context);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _finish() {
    ref.read(settingsProvider.notifier).completeOnboarding();
    context.go('/');
  }

  void _next() {
    if (_page == _pages.length - 1) return _finish();
    _controller.nextPage(
      duration: AppMotion.of(context, AppDurations.medium),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final tt = Theme.of(context).textTheme;
    final cs = Theme.of(context).colorScheme;
    final last = _page == _pages.length - 1;
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.sm),
                child: TextButton(
                  onPressed: _finish,
                  child: const Text('Saltar'),
                ),
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _pages.length,
                onPageChanged: (i) => setState(() => _page = i),
                itemBuilder: (context, i) {
                  final p = _pages[i];
                  return SingleChildScrollView(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xl,
                    ),
                    child: Column(
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 480),
                          child: ClipRRect(
                            borderRadius: AppRadii.card,
                            child: AspectRatio(
                              aspectRatio: 16 / 9,
                              child: Image.asset(
                                p.image,
                                fit: BoxFit.cover,
                                excludeFromSemantics: true,
                                gaplessPlayback: true,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: AppSpacing.xl),
                        Semantics(
                          header: true,
                          child: Text(
                            p.title,
                            style: tt.headlineMedium,
                            textAlign: TextAlign.center,
                          ),
                        ),
                        const SizedBox(height: AppSpacing.md),
                        NumText(
                          p.body,
                          style: tt.bodyLarge,
                          textAlign: TextAlign.center,
                        ),
                        if (i == _pages.length - 1) ...[
                          const SizedBox(height: AppSpacing.lg),
                          Consumer(
                            builder: (context, ref, _) =>
                                SwitchListTile.adaptive(
                                  value: ref.watch(
                                    settingsProvider.select(
                                      (s) => s.reducedFare,
                                    ),
                                  ),
                                  onChanged: ref
                                      .read(settingsProvider.notifier)
                                      .setReducedFare,
                                  title: const Text('Tengo tarifa reducida'),
                                  subtitle: const Text(
                                    'Estudiantes, tercera edad y personas con discapacidad',
                                  ),
                                ),
                          ),
                        ],
                        const SizedBox(height: AppSpacing.lg),
                      ],
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(AppSpacing.gutter),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: AppSpacing.sm,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: AppSpacing.lg),
                    child: Semantics(
                      label: 'Paso ${_page + 1} de ${_pages.length}',
                      excludeSemantics: true,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var i = 0; i < _pages.length; i++)
                            AnimatedContainer(
                              duration: AppMotion.of(
                                context,
                                AppDurations.fast,
                              ),
                              margin: const EdgeInsets.only(right: 6),
                              width: i == _page ? 24 : 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: i == _page
                                    ? cs.primary
                                    : cs.outlineVariant,
                                borderRadius: AppRadii.pill,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  FilledButton(
                    onPressed: _next,
                    child: Text(last ? 'Empezar' : 'Siguiente'),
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
