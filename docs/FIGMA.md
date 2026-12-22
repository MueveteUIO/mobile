# MuéveteUIO en Figma

**Archivo:** [MuéveteUIO – Prototipo v0.1](https://www.figma.com/design/GmhacIEGtOmJkMpGcZyk72)

**Estado:** parcial. El sistema de diseño y la biblioteca de componentes están completos y se verificaron con capturas. Las pantallas, los estados y el flujo **aún no se construyeron**, porque se agotó el cupo de llamadas al MCP de Figma del plan Starter (ver §6).

## 1. Páginas

El plan Starter permite un máximo de 3 páginas, así que la página "Flujo" pedida en DESIGN.md §11 se fusionó con "Pantallas". En Figma, las conexiones de prototipo deben vivir en la misma página que sus pantallas.

| Página | Contenido | Estado |
|---|---|---|
| Design System | Marco **Fundamentos**: colores claro y oscuro, modos de transporte, tipografía, espaciado, radios y elevación. Marco **Componentes**: biblioteca completa. | Hecho y verificado |
| Pantallas y Flujo | S0–S11 en 360×800, versiones oscuras de S1 y S3, conexiones de prototipo | Pendiente (vacía) |
| Estados | Variantes de carga, vacío, error, sin conexión y sin GPS | Pendiente (vacía) |

## 2. Variables y estilos → `app_tokens.dart`

El plan Starter permite **1 modo por colección**, así que los temas claro y oscuro son colecciones separadas con nombres de variable idénticos.

| Colección Figma | Origen en código |
|---|---|
| `Color/Light`: roles M3 (`primary`, `onPrimary`, `surfaceContainerLow`…), `success`/`warning` y sus contenedores, `map/casing`, `map/background`, `heat/base` | `AppColorsLight.*` |
| `Color/Dark`: los mismos nombres | `AppColorsDark.*` |
| `Mode/Light`, `Mode/Dark`: `mode/metro`, `mode/trolebus`, `mode/ecovia`, `mode/corredor`, `mode/bus_urbano`, `mode/alimentador`, `mode/interparroquial`, `mode/walk`, `mode/onMode` | `AppModeColors` (claro y oscuro) |
| `Space`: `space/xxs…xxxl`, `gutter`, `touchGap` | `AppSpacing` |
| `Radius`: `radius/xs…full` | `AppRadii` |
| `Size`: `size/*` (táctil 48, FAB, pill de búsqueda, NavigationBar, etc.) | `AppSizes` |
| Estilos de texto: 12 roles M3 (`displaySmall` … `labelSmall`), Lexend para display, headline y title, y Roboto para body y label | `AppTypography` / `textTheme` |
| Estilos de efecto: `elevation/level1`, `level2`, `level3` | `AppElevation` |

- La descripción de cada variable indica la constante Dart que la origina (por ejemplo, `AppColorsLight.primary`).
- Las variables tienen *code syntax* Android.
- Las variables `map/street`, `map/avenue`, `map/park`, `map/water` y `map/label` existen **solo en Figma**: son los colores del mapa de relleno.

**Tema oscuro en pantallas:** el marco claro se duplica y cada pintura enlazada se reenlaza a la variable con el mismo nombre de `Color/Dark` o `Mode/Dark`.

## 3. Componentes

Todos están en la página *Design System*, marco **Componentes**. Cada componente lleva un título y una descripción que citan el widget Flutter equivalente.

| Componente | Variantes y propiedades |
|---|---|
| ModeBadge | mode = metro…walk · texto `code` |
| ModeIconCircle | mode (32 dp; a pie, 24 dp) |
| ModeFilterChip | mode = todas + 7 modos × selected |
| Button | type = filled, tonal, outlined, text × state = default, disabled · `label`, `iconName`, `showIcon` |
| IconButton | style = standard, tonal, outlined · `icon` |
| FAB | type = extended ("Reportar", secondary), small ("Mi ubicación"), regular |
| ReportChip | type = bus_lleno, demora, desvio, inseguridad, bus_paso × state = default, sent |
| Tag | kind = tonal, neutral, aprox |
| Chip | kind = action, choice, choice-selected |
| Switch | on = true, false |
| SystemBar | type = status, gesture |
| SearchPill | `placeholder` |
| NavigationBar | active = Mapa, Líneas, Planificar, Perfil |
| AppBar | type = back, root · `title`, `actionIcon`, `showAction` |
| SectionHeader | `text` |
| ListTile | leading = icon, badge · `title`, `subtitle`, `showSubtitle`, `showChevron` |
| SwitchListTile | on = true, false |
| InfoBanner | kind = offline, error, info |
| Snackbar | `message`, `action` |
| BottomSheetHeader | — (área de 48 dp con handle de 32×4) |
| TextField | state = default, focused |
| StateView | kind = empty, error, skeleton |
| MapMarker | type = user, stop, report, origin, destination, heat-low, heat-mid, heat-high |
| MapAttribution | "© OpenStreetMap · © CARTO" |
| RouteCard | fare = normal, reducida · `times`, `duration`, `cost`, `walk`, `firstRide`, `tag`, `showReports`, `showApprox` |
| LegItem | kind = origin, walk, ride (+ current), ride-ecovia, destination |
| Map/Base | Mapa vectorial estilizado del centro-sur de Quito: calles, avenidas, parques, río Machángara y barrios. No usa teselas con copyright. |

En un conjunto de variantes, el valor por defecto de una propiedad de texto es el mismo para todas las variantes. Por eso, en la hoja de componentes, por ejemplo, todos los ModeBadge muestran "L1". En cada instancia se debe cambiar el valor.

## 4. Contenido previsto para las pantallas

**Viaje de referencia:** CC El Recreo → Escuela Politécnica Nacional (EPN).

| Ruta | Horario | Duración | Costo | Recorrido |
|---|---|---|---|---|
| Más rápida | 07:12 → 07:42 | 30 min | $0.45 | Camina 4 min · Metro L1 El Recreo → La Alameda (07:16–07:25) · camina 6 min hasta La Marín Central · Ecovía E1 → Eugenio Espejo (07:31–07:35) · camina 7 min |
| Menos buses | 07:12 → 07:43 | 31 min | $0.45 | Metro L1 directo |
| Más barata | 07:12 → 07:46 | 34 min | $0.35 | Ecovía E1 |

Los textos de cada pantalla (S0–S11) siguen literalmente los widgets de `lib/features/*/presentation/`.

## 5. Diferencias con la app

- **Mapa:** en Figma es un dibujo vectorial de relleno. La app usa flutter_map con teselas CARTO y atribución © OpenStreetMap · © CARTO.
- **Cifras:** no se aplicaron cifras tabulares (`tnum`) en los estilos de texto. La app usa `AppTypography.tabular` en horas y precios.
- **Íconos:** son texto con ligaduras de las fuentes *Material Icons* (relleno, como `Icons.*`) y *Material Symbols Rounded* (contorno). No son vectores.
- **SearchPill:** no tiene ícono final, igual que `home_map_screen.dart`. DESIGN.md lo menciona como opcional.
- **Modos de variable:** el tema oscuro está en colecciones aparte (`Color/Dark`, `Mode/Dark`) y no como un modo de variable, por el límite del plan Starter.
- **Tarifa de la ruta más rápida:** $0.45, tomada del brief. La app podría calcular otra tarifa según sus reglas de integración.
- **Skills de Figma:** no estuvieron disponibles como recursos MCP. Se trabajó directamente con la Plugin API.

## 6. Pendiente

La construcción se detuvo por este error del MCP de Figma: *"You've reached the Figma MCP tool call limit on the Starter plan"*.

Cuando el cupo se renueve, o con un plan superior, falta:

1. **Página "Pantallas y Flujo":**
   - S0–S11 a 360×800 con autolayout e instancias de la biblioteca. Además, S1 con la hoja al 50 %.
   - Clones oscuros de S1 y S3.
   - Conexiones de prototipo:
     - Flujo principal: Onboarding → Mapa → Búsqueda → Resultados → Detalle → Modo viaje.
     - Mapa → Reportar.
2. **Página "Estados":** carga, vacío, error, sin conexión y sin GPS para S1, S2, S3, S4, S5, S6 y S7.
3. **Verificación** de todas las pantallas con capturas.
