import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/clock.dart';
import 'core/notifications.dart';
import 'core/platform/home_widget.dart';
import 'core/theme/app_theme.dart';
import 'core/widgets/adaptive.dart';
import 'core/widgets/state_views.dart';
import 'features/lines/presentation/line_detail_screen.dart';
import 'features/lines/presentation/line_map_screen.dart';
import 'features/lines/presentation/lines_screen.dart';
import 'features/map/presentation/home_map_screen.dart';
import 'features/map/presentation/pick_on_map_screen.dart';
import 'features/onboarding/presentation/onboarding_screen.dart';
import 'features/planner/application/departure_notices.dart';
import 'features/planner/application/departures.dart';
import 'features/planner/application/saved_places.dart';
import 'features/planner/presentation/place_editor_screen.dart';
import 'features/planner/presentation/planner_screen.dart';
import 'features/planner/presentation/trip_editor_screen.dart';
import 'features/profile/application/settings_controller.dart';
import 'features/profile/presentation/data_sources_screen.dart';
import 'features/profile/presentation/profile_screen.dart';
import 'features/qa/application/qa_recorder.dart';
import 'features/qa/presentation/qa_screen.dart';
import 'features/routing/application/route_query.dart';
import 'features/routing/presentation/itinerary_detail_screen.dart';
import 'features/routing/presentation/reach_screen.dart';
import 'features/routing/presentation/results_screen.dart';
import 'features/routing/presentation/search_screen.dart';
import 'features/routing/presentation/trip_mode_screen.dart';
import 'features/routing/presentation/widgets/live_trip_bar.dart';
import 'features/tracking/application/live_trip.dart';

final _rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

/// App router. The initial location is read once so that finishing the
/// onboarding does not rebuild the router.
final routerProvider = Provider<GoRouter>((ref) {
  final onboarded = ref.read(settingsProvider).onboardingDone;
  final router = GoRouter(
    navigatorKey: _rootKey,
    initialLocation: onboarded ? '/' : '/onboarding',
    // A link from outside the app, or an old one.
    errorBuilder: (context, _) => Scaffold(
      appBar: AppBar(automaticallyImplyLeading: false),
      body: EmptyState(
        icon: Icons.wrong_location_outlined,
        title: 'Esta pantalla no existe',
        message: 'El enlace está incompleto o es de otra versión de la app.',
        actionLabel: 'Ir al mapa',
        onAction: () => context.go('/'),
      ),
    ),
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(shell: shell),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/',
                builder: (_, _) => const HomeMapScreen(),
                routes: [
                  GoRoute(
                    path: 'trip',
                    parentNavigatorKey: _rootKey,
                    redirect: (_, _) =>
                        ref.read(liveTripProvider) == null ? '/' : null,
                    builder: (_, _) => const TripModeScreen(),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/lines',
                builder: (_, _) => const LinesScreen(),
                routes: [
                  GoRoute(
                    path: ':id',
                    builder: (_, s) =>
                        LineDetailScreen(lineId: s.pathParameters['id']!),
                    routes: [
                      GoRoute(
                        path: 'map',
                        parentNavigatorKey: _rootKey,
                        builder: (_, s) => LineMapScreen(
                          lineId: s.pathParameters['id']!,
                          back: s.uri.queryParameters['back'] == '1',
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: '/planner',
                builder: (_, _) => const PlannerScreen(),
                routes: [
                  GoRoute(
                    path: 'place/:id',
                    builder: (_, s) => PlaceEditorScreen(
                      placeId: s.pathParameters['id']!,
                      kind: SavedPlaceKind.values
                          .where((k) => k.name == s.uri.queryParameters['kind'])
                          .firstOrNull,
                    ),
                  ),
                  GoRoute(
                    path: 'trip/:id',
                    builder: (_, s) =>
                        TripEditorScreen(tripId: s.pathParameters['id']!),
                  ),
                ],
              ),
              GoRoute(
                path: '/profile',
                builder: (_, _) => const ProfileScreen(),
                routes: [
                  GoRoute(
                    path: 'sources',
                    builder: (_, _) => const DataSourcesScreen(),
                  ),
                  if (kQa)
                    GoRoute(path: 'qa', builder: (_, _) => const QaScreen()),
                ],
              ),
            ],
          ),
        ],
      ),
      GoRoute(
        path: '/onboarding',
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const OnboardingScreen(),
      ),
      GoRoute(
        path: '/search',
        parentNavigatorKey: _rootKey,
        builder: (_, _) => const SearchScreen(),
      ),
      GoRoute(
        path: '/pick',
        parentNavigatorKey: _rootKey,
        builder: (_, s) => PickOnMapScreen(
          title: s.uri.queryParameters['title'] ?? 'Elegir en mapa',
        ),
      ),
      GoRoute(
        path: '/reach',
        parentNavigatorKey: _rootKey,
        builder: (_, s) => ReachRoute(params: s.uri.queryParameters),
      ),
      GoRoute(
        path: '/routes',
        parentNavigatorKey: _rootKey,
        builder: (_, s) => RouteQuery.needsHere(s.uri.queryParameters)
            ? ResultsFromHere(params: s.uri.queryParameters)
            : ResultsScreen(
                query: RouteQuery.fromParams(s.uri.queryParameters),
              ),
        routes: [
          GoRoute(
            path: ':index',
            builder: (_, s) => ItineraryDetailScreen(
              query: RouteQuery.fromParams(s.uri.queryParameters),
              index: int.tryParse(s.pathParameters['index']!) ?? -1,
            ),
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});

/// Shell with the three top-level sections (Mapa, Líneas, Mis viajes): a bottom NavigationBar on phones, a NavigationRail from the
/// medium window size class (>= 600 dp: tablets, foldables, landscape).
class AppShell extends ConsumerWidget {
  const AppShell({super.key, required this.shell});

  final StatefulNavigationShell shell;

  static const _items = [
    (Icons.map_outlined, Icons.map, 'Mapa'),
    (Icons.route_outlined, Icons.route, 'Líneas'),
    (Icons.bookmark_outline, Icons.bookmark, 'Mis viajes'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    void select(int i) {
      if (i != shell.currentIndex) ref.read(hapticsProvider).selection();
      shell.goBranch(i, initialLocation: i == shell.currentIndex);
    }

    if (AppBreakpoints.isWide(context)) {
      return Scaffold(
        body: Row(
          children: [
            SafeArea(
              right: false,
              child: NavigationRail(
                selectedIndex: shell.currentIndex,
                onDestinationSelected: select,
                labelType: NavigationRailLabelType.all,
                groupAlignment: 0,
                destinations: [
                  for (final (icon, selected, label) in _items)
                    NavigationRailDestination(
                      icon: Icon(icon),
                      selectedIcon: Icon(selected),
                      label: Text(label),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Column(
                children: [
                  Expanded(child: shell),
                  const LiveTripBar(lowest: true),
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Scaffold(
      body: shell,
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const LiveTripBar(),
          NavigationBar(
            selectedIndex: shell.currentIndex,
            onDestinationSelected: select,
            destinations: [
              for (final (icon, selected, label) in _items)
                NavigationDestination(
                  icon: Icon(icon),
                  selectedIcon: Icon(selected),
                  label: label,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Root widget.
class MuevemeApp extends ConsumerStatefulWidget {
  const MuevemeApp({super.key});

  @override
  ConsumerState<MuevemeApp> createState() => _MuevemeAppState();
}

class _MuevemeAppState extends ConsumerState<MuevemeApp> {
  late final AppLifecycleListener _lifecycle;

  /// The first screen is up: a link has where to go.
  bool _started = false;
  StreamSubscription<String>? _taps;

  @override
  void initState() {
    super.initState();
    // Permissions change in the phone's settings, and days go by.
    _lifecycle = AppLifecycleListener(
      onResume: () {
        ref
          ..invalidate(screenTimeProvider)
          ..invalidate(noticeAccessProvider)
          ..invalidate(departuresProvider)
          ..invalidate(canPinWidgetProvider);
        if (_started) unawaited(_fromWidget());
      },
    );
    ref
      ..listenManual(noticesSyncProvider, (_, _) {})
      ..listenManual(homeWidgetSyncProvider, (_, _) {});
    final notifications = ref.read(appNotificationsProvider);
    _taps = notifications.taps.listen(_open);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _started = true;
      final link = await notifications.launchPayload();
      if (link != null && mounted) _open(link);
      await _fromWidget();
    });
  }

  Future<void> _fromWidget() async {
    final link = await widgetLink();
    if (link != null && mounted) _open(link);
  }

  /// A notice or the widget lead to their routes, to where the trips are saved
  /// or to the trip going on, and nowhere else. The map stays underneath. Once the hour they
  /// told has passed, the routes are the ones of now.
  void _open(String link) {
    final router = ref.read(routerProvider);
    if (link == '/planner' ||
        link == LiveTrip.link && ref.read(liveTripProvider) != null) {
      router.go(link);
    } else if (link.startsWith('/routes?')) {
      var uri = Uri.parse(link);
      final q = {...uri.queryParameters};
      final at = int.tryParse(q.remove('at') ?? '');
      if (at != null && at < ref.read(clockProvider)().millisecondsSinceEpoch) {
        uri = uri.replace(queryParameters: q);
      }
      if (router.state.uri != uri) unawaited(router.push('$uri'));
    }
  }

  @override
  void dispose() {
    unawaited(_taps?.cancel());
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final router = ref.watch(routerProvider);
    final themeMode = ref.watch(settingsProvider.select((s) => s.themeMode));
    final reduceMotion = ref.watch(
      settingsProvider.select((s) => s.reduceMotion),
    );
    return MaterialApp.router(
      title: 'MuéveteUIO',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      themeAnimationDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 200),
      locale: const Locale('es', 'EC'),
      supportedLocales: const [Locale('es', 'EC'), Locale('es'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: router,
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return StatusBarIcons(
          light: Theme.of(context).brightness == Brightness.dark,
          child: MediaQuery(
            data: reduceMotion ? mq.copyWith(disableAnimations: true) : mq,
            child: child!,
          ),
        );
      },
    );
  }
}
