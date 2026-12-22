# MuéveteUIO – Contrato de arquitectura (prototipo v0.1)

> "Waze para pobres": navegación en bus para Quito y valles. Cobertura inicial: Calderón (norte) – Guamaní (sur).
> Este documento es el **contrato compartido** entre los agentes (research, design, core, ui, qa). Si cambias algo aquí, avísalo en tu reporte final.

## Stack
- Flutter 3.47 / Dart 3.13 (stable). Plataforma objetivo: **Android** (minSdk 23 → ~99 % de dispositivos activos). `web` sólo para previsualizar.
- Estado: `flutter_riverpod` (sin codegen, para que compile sin build_runner).
- Navegación: `go_router`.
- Mapas: `flutter_map` + `latlong2` con teselas raster de `tile.openstreetmap.org` (**sin API key**; en tema oscuro se aplica `darkModeTileBuilder`; atribución OSM visible). Animaciones tipo Strava sobre `PolylineLayer`.
- Nombres populares: cada línea trae `popularName` (cooperativa o sistema), `badge` (chip diferenciado, p. ej. "CATAR Marín" / "CATAR Ejido") y `sign` (texto del letrero). La UI usa `badgeLabel` y `displayName`.
- Ubicación: `geolocator` (permiso pedido en contexto, nunca al arrancar).
- Persistencia local: `shared_preferences` (favoritos, onboarding).
- Datos de transporte: archivo offline `assets/data/transit_uio.json` (esquema abajo). Fuente remota futura: GTFS / Firebase.

## Estructura de carpetas (feature-first, capas limpias)
```
lib/
  main.dart                      # bootstrap, ProviderScope
  app.dart                       # MaterialApp.router, tema, rutas         (ui)
  core/
    theme/                       # tokens + ThemeData claro/oscuro          (design)
    geo/                         # haversine, utilidades geográficas         (core)
    widgets/                     # componentes reutilizables                 (ui)
  data/
    models/                      # Stop, TransitLine, TransitNetwork, Report (core)
    repositories/                # TransitRepository (abstracto + asset impl),
                                 # ReportsRepository (abstracto + memoria)   (core)
  features/
    routing/domain/              # motor de rutas multicriterio              (core)
    routing/presentation/        # pantallas de búsqueda/resultados          (ui)
    map/                         # mapa dinámico, capas, animaciones         (core: widgets base; ui: pantallas)
    lines/                       # explorador de líneas y horarios           (ui)
    reports/                     # retroalimentación en tiempo real          (ui)
    planner/                     # planificación estudiantes/trabajadores    (ui)
assets/data/transit_uio.json     # dataset                                   (research)
docs/RESEARCH.md                 # fuentes, normas, tecnologías              (research)
DESIGN.md (raíz)                 # sistema de diseño y pantallas             (design)
test/                            # tests unitarios y de widgets              (core/qa)
```
Regla de propiedad: cada agente sólo crea/edita los archivos de su columna. `pubspec.yaml` lo edita **core**.

## Esquema `assets/data/transit_uio.json`
```jsonc
{
  "meta": {
    "version": "2026.11.0",
    "generatedAt": "2026-11-16",
    "coverage": "Calderón – Guamaní",
    "currency": "USD",
    "sources": [{ "name": "…", "url": "…", "accessed": "2026-11-16" }],
    "disclaimer": "…"
  },
  "fares": [
    // tarifa por modo; reduced = estudiantes/3ra edad/discapacidad
    { "mode": "metro", "full": 0.45, "reduced": 0.22, "notes": "…" }
  ],
  "stops": [
    { "id": "metro_el_recreo", "name": "El Recreo", "lat": -0.2522, "lng": -78.5225,
      "modes": ["metro"], "parish": "La Magdalena" }
  ],
  "lines": [
    {
      "id": "metro_l1",
      "code": "L1",
      "name": "Metro de Quito Línea 1",
      "mode": "metro",            // metro | trolebus | ecovia | corredor | bus_urbano | alimentador | interparroquial
      "operator": "EPMMQ",
      "color": "#E30613",
      "stopIds": ["metro_quitumbe", "…"],   // orden de recorrido (sentido A→B); se asume bidireccional salvo "oneWay": true
      "oneWay": false,
      "shape": [[-0.29, -78.55], [-0.28, -78.54]],   // [lat, lng] polilínea; si falta, se une stopIds
      "avgSpeedKmh": 35,
      "headwayMin": { "peak": 4, "offPeak": 8 },
      "schedule": {
        "weekday":  { "start": "05:30", "end": "23:00" },
        "saturday": { "start": "06:00", "end": "22:00" },
        "sunday":   { "start": "07:00", "end": "21:00" }
      },
      "verified": true,             // false = dato aproximado/pendiente de verificar en campo
      "source": "https://…",
      "lastVerified": "2026-11-16"
    }
  ]
}
```

## Motor de rutas (`features/routing/domain`)
- Grafo: nodos = paradas; aristas de viaje = paradas consecutivas de una línea (tiempo = distancia/avgSpeed + espera media = headway/2 al abordar); aristas a pie entre paradas a ≤ 500 m (5 km/h, factor de rodeo 1.3) y desde origen/destino a paradas cercanas (≤ 1 km).
- Algoritmo: búsqueda tipo RAPTOR/Dijkstra multicriterio por rondas (máx. 3 transbordos) que produce un conjunto Pareto y permite ordenar por:
  - `RouteCriterion.fewestTransfers` – menor número de buses
  - `RouteCriterion.cheapest` – menor costo (suma de tarifas; integración Metro↔Trole/Ecovía según `fares.notes`)
  - `RouteCriterion.fastest` – menor tiempo total / trayectoria
- API pública:
  ```dart
  abstract class RoutePlanner {
    Future<List<Itinerary>> plan({required LatLng origin, required LatLng destination,
        DateTime? departAt, RouteCriterion criterion = RouteCriterion.fastest, bool reducedFare = false});
  }
  ```
  `Itinerary { List<Leg> legs; Duration duration; double cost; int transfers; double walkMeters; }`
  `Leg { LegType type (walk|ride); TransitLine? line; Stop from; Stop to; List<Stop> intermediate; List<LatLng> path; Duration duration; }`

## Caso de prueba de referencia
CC El Recreo (≈ -0.2526, -78.5222) → Escuela Politécnica Nacional, Ladrón de Guevara E11-253 (≈ -0.2105, -78.4891). Debe devolver al menos una ruta en Metro y una alternativa en Trolebús/Ecovía/bus.

## Firebase (proyecto `edcc2026bmovgr2`)
- App Android registrada: `ec.edu.epn.movilidad_uio`. Configuración en `lib/firebase_options.dart` (equivalente a `flutterfire configure`; sólo Android — web/escritorio usan modo local).
- `main.dart` inicializa Firebase (timeout 8 s, nunca bloquea ni tumba la app) y abre sesión **anónima** (Firebase Auth, limpieza automática de cuentas > 30 días).
- `firebaseReadyProvider` decide el repositorio de reportes: `FirestoreReportsRepository` (compartido, tiempo real) o `InMemoryReportsRepository` (local + simulación demo).
- Firestore `(default)`, ubicación `nam5`, edición Standard (plan Spark). Colección `reports`:
  `type, lineId?, stopId?, lat, lng, createdAt (server), expiresAt (≤ 31 min), votes, voters{uid: -1|0|1}, authorUid`.
- Reglas en `firestore.rules` (publicadas en consola, verificadas end-to-end): sólo usuarios autenticados; creación validada (tipo, área de Quito, expiración, autor = uid); un voto por usuario y `votes` = suma de `voters`; sin borrado; todo lo demás cerrado.
- Reportes con `votes ≤ -3` se ocultan (`kHideReportAtVotes`).
- Para desplegar reglas por CLI: `npm i -g firebase-tools`, `firebase login`, `firebase deploy --only firestore:rules` (`firebase.json` y `.firebaserc` ya existen).

## Estándares
- Accesibilidad WCAG 2.2 AA (contraste 4.5:1, targets ≥ 48 dp, `Semantics` en iconos), soporte de texto escalado y modo oscuro.
- Material 3, Android guidelines, `flutter_lints` sin warnings, null-safety.
- Privacidad: ubicación sólo con consentimiento; reportes anónimos (LOPDP Ecuador 2021).
- Atribución OSM visible en el mapa (licencia ODbL).
- Idioma de la UI: español (Ecuador).

## Dataset de rutas (actualizado 17-nov-2026)

`assets/data/transit_uio.json`: **110 líneas, 899 paradas**. Metro L1, Trole, Ecovía, corredores y alimentadores curados a mano; **85 rutas de buses urbanos privados** de 40 operadoras (84 tomadas de OpenStreetMap, más la 144 de 7 de Mayo).

Pipeline (`database/tools/`):
1. `select_osm_routes.py osm_bus_tags_2026-11-17.json <osm_dir>`: una relación por empresa + número de ruta. Se queda con el sentido de trazado más completo y descarta las rutas con menos de 3 km mapeados. Escribe `osm_routes.json`.
2. `mkmeta.py <meta.json>`: metadatos más nombres populares (`names_uio.py`: empresa, distintivo, letrero, tildes restauradas; overrides curados Alborada, Guadalajara y CATAR).
3. `build.py <osm_dir> <meta.json> <out.json>`, luego `fix_stop_order.py`, `add_popular_names.py` y `check.py`.

Las relaciones completas se descargan de `https://api.openstreetmap.org/api/0.6/relation/<id>/full.json`; las paradas, de Overpass (espejo maps.mail.ru). Las rutas privadas quedan con `verified: false`, horario y frecuencia aproximados.

## Mapa: tipos de vista y tráfico (17-nov-2026)

- **Tipos de mapa** (`features/map/application/map_layers.dart`, persistidos en
  SharedPreferences `map.*`): Predeterminado (OSM), Satélite (Esri World Imagery +
  etiquetas Esri), Relieve (OpenTopoMap) y Transporte (ÖPNVKarte). Ninguno requiere
  API key. ÖPNVKarte no envía cabeceras CORS: en la build web su miniatura no carga
  (en Android sí).
- **Vías**: `assets/data/roads_uio.json` generado por `database/tools/build_roads.py`
  desde OpenStreetMap (Overpass, 17-nov-2026, ODbL): 5 759 tramos troncales,
  primarios, secundarios y enlaces, simplificados a 8 m.
- **Tráfico** (`features/map/traffic/`):
  - En vivo: `flutter build apk --dart-define=TOMTOM_KEY=...` activa las teselas
    TomTom Traffic Flow (plan gratuito).
  - Sin key: `TrafficEstimator` = curva horaria (lunes-viernes, sábado, domingo) ×
    peso de la vía (clase + corredor crítico) × variación determinista; los reportes
    `trafico`, `accidente` y `via_cerrada` de los últimos 30 min lo sobrescriben
    (modelo Waze). La UI siempre lo rotula como "estimado".
- **Cámara**: `MapCameraAnimator` (vuelos con easeInOutCubic, respeta reducir
  movimiento), modo seguir, rotación con dos dedos y brújula.
- **Háptica**: `hapticsProvider` (`core/widgets/haptics.dart`) respeta el ajuste
  "Vibración": selección (chips, capas, pestañas), toque (ubicarme, buscar),
  presión (mantener pulsado) y éxito (reporte enviado).
- **Firestore**: `firestore.rules` admite los nuevos tipos de reporte; hay que
  desplegar con `firebase deploy --only firestore:rules`.
