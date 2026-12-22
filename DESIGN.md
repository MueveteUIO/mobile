---
name: MuéveteUIO
description: Transporte público de Quito, legible a pleno sol, con una mano y sin señal.
colors:
  primary: "#1C4396"
  on-primary: "#FFFFFF"
  primary-container: "#DCE4FA"
  on-primary-container: "#0A1E4F"
  secondary: "#B5141B"
  on-secondary: "#FFFFFF"
  secondary-container: "#FFDAD5"
  on-secondary-container: "#410003"
  tertiary: "#7A5800"
  on-tertiary: "#FFFFFF"
  tertiary-container: "#FFD66B"
  on-tertiary-container: "#261A00"
  error: "#B3261E"
  error-container: "#F9DEDC"
  on-error-container: "#410E0B"
  success: "#1D7A36"
  success-container: "#C8EFCF"
  on-success-container: "#00210B"
  warning: "#7D5300"
  warning-container: "#FFDEA6"
  on-warning-container: "#281800"
  surface: "#F7F8FB"
  on-surface: "#191C22"
  on-surface-variant: "#434750"
  surface-container-lowest: "#FFFFFF"
  surface-container-low: "#F1F3F7"
  surface-container: "#EBEEF3"
  surface-container-high: "#E5E8EE"
  surface-container-highest: "#DFE2E9"
  outline: "#73767E"
  outline-variant: "#C5C6CC"
  inverse-surface: "#2B2F38"
  inverse-primary: "#B3C5FF"
  primary-dark: "#B3C5FF"
  primary-container-dark: "#1F3F8F"
  secondary-dark: "#FFB3AC"
  secondary-container-dark: "#93000F"
  tertiary-dark: "#F7C548"
  surface-dark: "#12151C"
  on-surface-dark: "#E2E4EC"
  on-surface-variant-dark: "#C5C6CD"
  surface-container-dark: "#1E222A"
  outline-dark: "#8F9098"
  mode-metro: "#C8102E"
  mode-trolebus: "#0067B1"
  mode-ecovia: "#007A55"
  mode-corredor: "#A1267F"
  mode-bus-urbano: "#B35C00"
  mode-alimentador: "#007A94"
  mode-interparroquial: "#4E3A33"
  mode-walk: "#5B6470"
  mode-metro-dark: "#FF6B6B"
  mode-trolebus-dark: "#5AADFF"
  mode-ecovia-dark: "#2FCB86"
  mode-corredor-dark: "#F08FD0"
  mode-bus-urbano-dark: "#FFB347"
  mode-alimentador-dark: "#8DE6F7"
  mode-interparroquial-dark: "#D9C6B8"
  mode-walk-dark: "#AEB6C2"
  traffic-fluido: "#1E9E5A"
  traffic-moderado: "#E8A200"
  traffic-lento: "#E0521B"
  traffic-detenido: "#9E1C1C"
  heat-teja: "#E4572E"
typography:
  display:
    fontFamily: "BarlowCondensed, Roboto, sans-serif"
    fontSize: "36px"
    fontWeight: 700
    lineHeight: 1.11
    letterSpacing: "0em"
  headline:
    fontFamily: "BarlowCondensed, Roboto, sans-serif"
    fontSize: "24px"
    fontWeight: 700
    lineHeight: 1.17
    letterSpacing: "0em"
  title:
    fontFamily: "BarlowCondensed, Roboto, sans-serif"
    fontSize: "23px"
    fontWeight: 700
    lineHeight: 1.22
    letterSpacing: "0em"
  title-list:
    fontFamily: "AtkinsonHyperlegible, Roboto, sans-serif"
    fontSize: "16px"
    fontWeight: 700
    lineHeight: 1.375
    letterSpacing: "0em"
  body:
    fontFamily: "AtkinsonHyperlegible, Roboto, sans-serif"
    fontSize: "16px"
    fontWeight: 400
    lineHeight: 1.5
    letterSpacing: "0em"
  body-secondary:
    fontFamily: "AtkinsonHyperlegible, Roboto, sans-serif"
    fontSize: "14px"
    fontWeight: 400
    lineHeight: 1.43
    letterSpacing: "0em"
  label:
    fontFamily: "AtkinsonHyperlegible, Roboto, sans-serif"
    fontSize: "15px"
    fontWeight: 600
    lineHeight: 1.33
    letterSpacing: "0.1px"
  numerals:
    fontFamily: "BarlowCondensed, Roboto, sans-serif"
    fontWeight: 600
    fontFeature: "tnum"
rounded:
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "16px"
  xl: "28px"
  full: "999px"
spacing:
  xxs: "2px"
  xs: "4px"
  sm: "8px"
  md: "12px"
  lg: "16px"
  xl: "24px"
  xxl: "32px"
  xxxl: "48px"
  gutter: "16px"
  gutter-wide: "24px"
components:
  button-filled:
    backgroundColor: "{colors.primary}"
    textColor: "{colors.on-primary}"
    typography: "{typography.label}"
    rounded: "{rounded.full}"
    padding: "0 24px"
    height: "52px"
  button-outlined:
    backgroundColor: "transparent"
    textColor: "{colors.primary}"
    typography: "{typography.label}"
    rounded: "{rounded.full}"
    padding: "0 24px"
    height: "52px"
  fab-report:
    backgroundColor: "{colors.secondary-container}"
    textColor: "{colors.on-secondary-container}"
    typography: "{typography.label}"
    rounded: "{rounded.lg}"
    padding: "0 24px"
    height: "56px"
  search-pill:
    backgroundColor: "{colors.surface-container-lowest}"
    textColor: "{colors.on-surface-variant}"
    typography: "{typography.body}"
    rounded: "{rounded.full}"
    height: "56px"
  chip-filter:
    backgroundColor: "{colors.surface-container-low}"
    textColor: "{colors.on-surface}"
    typography: "{typography.label}"
    rounded: "{rounded.sm}"
    padding: "8px 12px"
    height: "48px"
  chip-filter-selected:
    backgroundColor: "{colors.primary-container}"
    textColor: "{colors.on-primary-container}"
    typography: "{typography.label}"
    rounded: "{rounded.sm}"
    padding: "8px 12px"
    height: "48px"
  card:
    backgroundColor: "{colors.surface-container-lowest}"
    textColor: "{colors.on-surface}"
    rounded: "{rounded.lg}"
    padding: "16px"
  input-field:
    backgroundColor: "{colors.surface-container-lowest}"
    textColor: "{colors.on-surface}"
    typography: "{typography.body}"
    rounded: "{rounded.md}"
    padding: "16px"
    height: "56px"
  badge-mode:
    backgroundColor: "{colors.mode-metro}"
    textColor: "{colors.on-primary}"
    typography: "{typography.numerals}"
    rounded: "{rounded.sm}"
    padding: "2px 8px 2px 6px"
    height: "24px"
  bottom-sheet:
    backgroundColor: "{colors.surface-container-low}"
    textColor: "{colors.on-surface}"
    rounded: "{rounded.xl}"
  nav-bar:
    backgroundColor: "{colors.surface-container}"
    textColor: "{colors.on-surface-variant}"
    typography: "{typography.label}"
    height: "72px"
---

# Design System: MuéveteUIO

<!-- impeccable:design-map -->
Name: MuéveteUIO
Colors: primary: primary #1C4396; secondary: secondary #B5141B; tertiary: tertiary #7A5800; neutral: surface #F7F8FB; neutral: surface-dark #12151C; neutral: on-surface #191C22 (+3 more in the sidecar)
Fonts: BarlowCondensed (display, headline, title, numerals); AtkinsonHyperlegible (title-list, body, body-secondary, label)
Spacing: xxs 2px, xs 4px, sm 8px, md 12px, lg 16px, xl 24px, xxl 32px, xxxl 48px, gutter 16px, gutter-wide 24px
Radius: xs 4px, sm 8px, md 12px, lg 16px, xl 28px, full 999px
North Star: "Quito 2026: bandera, sol equinoccial y andesita"
Rules:
- The Flag Roles Rule. Azul es acción y selección; rojo es comunidad y alerta.
- The Never Alone Rule. El color nunca va solo.
- The Contrast Floor Rule. Texto principal ≥ 6:1, texto ≥ 4,5:1, no-texto ≥ 3:1 en ambos temas.
- The Numerals Rule. Atkinson dibuja el cero con barra, que en horas y precios se lee como "Ø".
- The Twelve Floor Rule. Mínimo absoluto 12 sp; letterSpacing 0 en títulos; sin MAYÚSCULAS sostenidas (TalkBack las deletrea y cuestan bajo sol), salvo el letrero del bus, que imita uno real.
- The Flat-By-Default Rule. Nada proyecta sombra si puede separarse con una superficie.
Elevation:
- Nivel 1 (1 dp): hoja inferior.
- Nivel 2 (3 dp): barra de navegación, buscador flotante, app bar con scroll.
- Nivel 3 (6 dp): botón Reportar, snackbar.
- Nivel 4 (8 dp): botón flotante al pasar el puntero.
- Halo de marcadores: sombra de 3 dp al 33 % de negro bajo los marcadores de parada, para separarlos de cualquier tesela.
Don't:
- Don't usar emoji como íconos; sólo Material Icons.
- Don't poner sombras, blur o gradientes detrás de texto.
- Don't subir el azulejo por encima de 0,10 ni ponerlo sin desvanecido.
- Don't dejar que el color sea el único indicador de estado.
- Don't usar `bodySmall` para información crítica (horas, precios, avisos).
- Don't dibujar el tráfico "fluido" a ancho completo: va sólo en troncales, a media anchura y alfa 0,5.
- Don't escribir hex en widgets; leer de `colorScheme`, `AppSemanticColors` o `TransitModeStyle`.
Map: lib/core/theme/app_tokens.dart
Map: lib/core/theme/app_theme.dart
Map: assets/fonts/
Map: lib/core/widgets/num_text.dart
Map: docs/presentacion/mockups.html
Map: docs/presentacion/mockups/
Map: docs/FIGMA.md
Map: .impeccable/shots/after/
Full: .impeccable/design-full.md (read a section when you need its detail)
