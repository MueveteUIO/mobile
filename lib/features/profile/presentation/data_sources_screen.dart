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
                      Text(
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
              const SectionHeader('Dataset'),
              ListTile(
                title: const Text('Versión del dataset'),
                trailing: NumText(meta.version),
              ),
              if (meta.generatedAt != null)
                ListTile(
                  title: const Text('Generado'),
                  trailing: NumText(meta.generatedAt!),
                ),
              if (meta.coverage != null)
                ListTile(
                  title: const Text('Cobertura'),
                  subtitle: Text(meta.coverage!),
                ),
              const SectionHeader('Fuentes'),
              for (final s in meta.sources)
                ListTile(
                  leading: const Icon(Icons.link),
                  title: NumText(s.name),
                  subtitle: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (s.url != null) Text(s.url!),
                      if (s.accessed != null)
                        NumText('Consultado: ${s.accessed}'),
                    ],
                  ),
                  onTap: s.url == null ? null : () => openLink(context, s.url!),
                ),
            ],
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
              title: const Text('OpenFreeMap y © OpenMapTiles'),
              subtitle: const Text('Mapa vectorial'),
              onTap: () => openLink(context, 'https://openfreemap.org'),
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
                'Prensa y fuentes municipales de Quito; solo nombre, dirección '
                'y fecha, con enlace a la fuente en el dataset',
              ),
            ),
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
