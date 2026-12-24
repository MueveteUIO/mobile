import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/widgets/open_link.dart';
import '../../../core/widgets/widgets.dart';
import '../../../data/providers.dart';
import '../../map/traffic/traffic_model.dart';
import '../../map/widgets/map_credits.dart';
import 'profile_screen.dart';

/// `/profile/sources`: data sources, disclaimer and map attribution.
class DataSourcesScreen extends ConsumerWidget {
  const DataSourcesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final net = ref.watch(transitNetworkProvider);
    final tt = Theme.of(context).textTheme;
    final meta = net.value?.meta;
    return Scaffold(
      appBar: AppBar(title: const Text('Fuentes de datos')),
      body: ReadableWidth(
        child: ListView(
          padding: const EdgeInsets.only(bottom: AppSpacing.xxl),
          children: [
            Padding(
              padding: const EdgeInsets.all(AppSpacing.gutter),
              child: Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.warning_amber_rounded),
                          const SizedBox(width: AppSpacing.sm),
                          Expanded(
                            child: Text(
                              'Aviso importante',
                              style: tt.titleMedium,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      NumText(
                        meta?.disclaimer ??
                            'Los recorridos, horarios, frecuencias y tarifas son '
                                'aproximados y pueden cambiar. Confirma en las fuentes '
                                'oficiales antes de viajar.',
                        style: tt.bodyMedium,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SectionHeader('Mapa'),
            ListTile(
              leading: const Icon(Icons.map_outlined),
              title: const Text('© colaboradores de OpenStreetMap'),
              subtitle: const Text(
                'Mapa, recorridos, calles para caminar y lugares conocidos. '
                'Licencia ODbL',
              ),
              onTap: () =>
                  openLink(context, 'https://www.openstreetmap.org/copyright'),
            ),
            ListTile(
              leading: const Icon(Icons.layers_outlined),
              title: const Text('© OpenMapTiles'),
              subtitle: const Text(
                'Orden de los datos del mapa, con licencia CC-BY',
              ),
              onTap: () => openLink(context, 'https://www.openmaptiles.org/'),
            ),
            ListTile(
              leading: const Icon(Icons.terrain_outlined),
              title: const Text('Terrain Tiles de AWS Open Data'),
              subtitle: const Text(
                'Relieve y cuestas. SRTM data courtesy of the '
                'U.S. Geological Survey',
              ),
              onTap: () => openLink(
                context,
                'https://registry.opendata.aws/terrain-tiles/',
              ),
            ),
            for (final (icon, use, credit) in [
              (Icons.satellite_alt_outlined, 'Mapa Satélite', MapSource.esri),
              (Icons.terrain_outlined, 'Mapa Relieve', MapSource.openTopoMap),
              (Icons.directions_bus_outlined, 'Mapa Buses', MapSource.memomaps),
              if (liveTrafficAvailable)
                (Icons.traffic_outlined, 'Tráfico en vivo', MapSource.tomTom),
            ])
              ListTile(
                leading: Icon(icon),
                title: Text(credit.label),
                subtitle: Text(use),
                onTap: () => openLink(context, credit.url),
              ),
            const SectionHeader('Lugares del buscador'),
            ListTile(
              leading: const Icon(Icons.storefront_outlined),
              title: const Text('Overture Maps Foundation – Places'),
              subtitle: const NumText(
                'Negocios y sitios de Quito (versión 2026-12-16). Licencia '
                'CDLA Permissive 2.0 / Apache 2.0; incluye datos de Meta, '
                'Microsoft y Foursquare',
              ),
              onTap: () => openLink(
                context,
                'https://docs.overturemaps.org/attribution/',
              ),
            ),
            const ListTile(
              leading: Icon(Icons.fact_check_outlined),
              title: NumText('Aperturas 2026 verificadas a mano'),
              subtitle: Text(
                'Nombre, dirección y fecha, según prensa y fuentes municipales',
              ),
            ),
            const SectionHeader('Líneas, horarios y tarifas'),
            if (net.isLoading)
              const SkeletonList(
                count: 3,
                height: 56,
                label: 'Cargando fuentes',
              )
            else if (net.hasError)
              ErrorState(
                message: 'No pudimos leer los datos de líneas.',
                onRetry: () => ref.invalidate(transitNetworkProvider),
              )
            else if (meta != null) ...[
              ListTile(
                title: NumText(
                  [
                    'Versión ${meta.version}',
                    if (meta.generatedAt != null)
                      'del ${_day(meta.generatedAt!)}',
                  ].join(', '),
                ),
                subtitle: meta.coverage == null ? null : Text(meta.coverage!),
              ),
              for (final s in meta.sources)
                ListTile(
                  title: NumText(s.name),
                  subtitle: NumText(
                    [
                      if (s.url != null) _site(s.url!),
                      if (s.accessed != null)
                        'consultado el ${_day(s.accessed!)}',
                    ].join(', '),
                  ),
                  onTap: s.url == null ? null : () => openLink(context, s.url!),
                ),
            ],
            const SectionHeader('Software'),
            ListTile(
              leading: const Icon(Icons.description_outlined),
              title: const Text('Licencias de código abierto'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => showLicensePage(
                context: context,
                applicationName: 'MuéveteUIO',
                applicationVersion: kAppVersion,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "2026-11-17" as "17 nov 2026".
String _day(String iso) {
  final d = DateTime.tryParse(iso);
  return d == null ? iso : Fmt.shortDate(d);
}

/// The site of [url]; the whole address says nothing more to a reader.
String _site(String url) =>
    (Uri.tryParse(url)?.host ?? url).replaceFirst(RegExp('^www\\.'), '');
