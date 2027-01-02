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
  mode-metro: "#B30338"
  mode-trolebus: "#0D52B3"
  mode-ecovia: "#085C19"
  mode-corredor: "#6B015F"
  mode-bus-urbano: "#AC6122"
  mode-alimentador: "#087F8B"
  mode-interparroquial: "#432B1D"
  mode-walk: "#5B6470"
  mode-metro-dark: "#F4666F"
  mode-trolebus-dark: "#5792F2"
  mode-ecovia-dark: "#57EC93"
  mode-corredor-dark: "#F7A0F2"
  mode-bus-urbano-dark: "#EDA126"
  mode-alimentador-dark: "#46BABD"
  mode-interparroquial-dark: "#F1E1D2"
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

# Sistema de diseño de MuéveteUIO

**Norte: «Quito 2026: bandera, sol equinoccial y andesita».** La ciudad es blanca y gris, con el azul y rojo de su bandera y un sol que cae recto. La app se ve así: superficies claras y planas, azul para actuar, rojo para la gente, y el color fuerte reservado a las líneas de transporte.

Los valores de arriba viven en `lib/core/theme/app_tokens.dart` y `app_theme.dart`. Los widgets leen el tema; ninguno escribe un color.

## Reglas

- **Roles de la bandera.** Azul es acción y selección; rojo es comunidad y alerta.
- **El color nunca va solo.** Siempre lo acompaña un ícono, un texto o una forma.
- **Contraste.** Texto principal ≥ 6:1, texto ≥ 4,5:1, lo demás ≥ 3:1, en los dos temas.
- **Números.** Horas y precios usan `NumText` (Barlow Condensed): el cero con barra de Atkinson se lee como «Ø».
- **Doce como mínimo.** Nada bajo 12 sp, y horas, precios y avisos nunca en `bodySmall`.
- **Plano.** Si una superficie separa, no hace falta sombra. Solo flotan la hoja, el buscador y Reportar.

## Identidad

La marca es un viaje: una ruta sube el Pichincha, pasa ante el sol que el ecuador corta en dos y llega a una parada ([docs/brand](docs/brand/README.md)). La app la usa cuando significa eso, no como adorno.

- **Abrir**: la ruta se traza y se abre su parada. Dura menos de un segundo y no hace esperar a nadie.
- **Bienvenida**: Quito colgado del ecuador, donde está de verdad, dibujado por sus líneas. La web empieza igual.
- **Buscar**: la marca de un color está en «¿A dónde vas?», donde empieza cada viaje.
- **Sin nada que mostrar**: la misma ruta termina en una parada con el ícono de esa pantalla (`RouteToStop`).
- **Llegar**: la marca a color se traza sola. Es la única celebración.
- **Compartir**: la ruta viaja como imagen (`RoutePicture`), blanca sobre las líneas de la ciudad y hasta su parada roja: cada viaje dibuja su propia marca. Va con el texto, que llega aunque la imagen no cargue. Empieza en la primera parada, nunca donde está quien la envía.

El azul de la marca (`AppBrandColors`) es igual de día y de noche, y sobre él se toca lo amarillo.

## Pantallas

- **Tres pestañas**: Mapa, Líneas y Mis viajes.
- **Inicio**: el mapa, «¿A dónde vas?» y lo que pasa cerca. Una sola acción principal.
- **Resultados**: la mejor ruta primero. Las líneas que quizá no pasan van al final, con el motivo.
- **En viaje**: una instrucción a la vez. Si la espera se alarga, ofrece otra ruta. Lo que va por horario se dice con «unas», «~» o «puede ser», y no se pinta de alerta.
- **Reportar**: ocho opciones en dos filas y una pregunta. Se envía al tocar y se puede deshacer 5 segundos.
- **Bienvenida**: una frase y una sola pregunta, la que cambia el precio.

## Mapa

- El mapa se abre donde el teléfono estuvo por última vez, no en el Centro. Sin ese dato, enseña la ciudad.
- Un solo estilo propio (`map_style.dart`) en todas las vistas, claro y oscuro: manzanas blanqueadas, calles de andesita, avenidas en tono sol, relieve y quebradas. De noche las avenidas son grises: en dorado parecían la línea de un bus.
- Solo hay dos mapas: el propio y la foto satelital. Los mapas de otros traen su propio idioma y tapan el nuestro. Bajo la foto van las calles, para que sin internet nunca quede en negro.
- De lejos se lee la ciudad: su mancha es clara y el relieve se queda atrás. El relieve crece al acercarse y se va al llegar a la calle.
- Las letras del mapa son las de la app: Barlow Condensed en calles y barrios, Atkinson en los lugares, y nunca un cero tachado.
- Los lugares llevan el pictograma y el color de lo que son. Primero los que la gente usa para ubicarse: estaciones, centros comerciales, universidades, hospitales y mercados.
- La ruta manda sobre el mapa: se dibuja con el color de su modo y un borde de la superficie. Solo caminar es punteado: una línea de bus es continua. Las esquinas se redondean 12 m, nunca más: la línea no se sale de la calle. El trazo es ancho (7 a 8 px, `route_line.dart`) y lleva flechas hacia donde va el bus.
- El mapa llega hasta arriba, pero se desvanece detrás de la hora y la batería del teléfono (`MapSheetLayout`): ningún nombre de calle las cruza.
- Una línea nunca es solo un color: lleva su letrero a lo largo del trazo, el mismo de las listas (`signs.dart`). A cualquier distancia quedan igual de separados y siempre hay uno a la vista. Tocarlo abre la línea.
- Las paradas aparecen por importancia: primero el Metro, luego Trole y Ecovía, y las de la calle al llegar a ella. Los dos andenes de una estación son un solo punto hasta que caben los dos.
- Los lugares de cada persona son soles: los guardados y los tres a los que más va. Nada más en el mapa lleva ese color de relleno.
- En una ruta se dice qué hacer y dónde: «Sube en», «Cambia en», «Baja en». Un nombre solo no le dice nada a quien no conoce Quito. Nada tapa lo que se camina y, con la ruta entera a la vista, ningún nombre del mapa la cruza. Las paradas de paso aparecen al acercarse: de lejos eran una fila de cuentas que escondía la línea.
- En una ruta, cada nombre va del lado donde no tapa el trazo, ni se corta en el borde, ni queda bajo un panel (`route_labels.dart`). Eligen primero dónde subir y bajar, luego un letrero de cada línea, luego lo que cambian las otras rutas y al final lo demás. Lo que no cabe aparece al acercarse. El viaje entero, visto desde el modo viaje, sigue las mismas reglas y se vuelve a encuadrar cuando cambia el panel.
- Detrás de una ruta van hasta dos formas distintas de llegar, en gris y más finas, con lo que cambian escrito donde se separan: «4 min más», no otra hora que haya que restar. Al tocarlas toman su lugar. Se apartan cuando se mira un solo tramo.
- Un mapa pequeño es un dibujo: no se arrastra, y al tocarlo se abre entero. Al elegir un punto, un panel dice en palabras dónde está.
- Un viaje que aún no sale no guía a nadie: dice cuándo sale y a qué distancia empieza, con el recorrido entero a la vista. Empieza a guiar 10 minutos antes, o cuando la persona llega.
- El mapa se queda donde la persona lo dejó. Solo en el viaje vuelve a ella, y no antes de 15 segundos.
- Los recorridos estimados se dicen con texto en su página.
- De lejos solo se ven el Metro, el Trole, la Ecovía y los corredores: son las pocas líneas que se aprenden primero, y cada una se nombra una vez antes de que otra se repita. Ese primer letrero va, si se puede, donde la línea corre sola y sin tapar a los demás (`sign_homes.dart`). Los buses de los valles son hilos finos que se engruesan al acercarse. Los alimentadores llegan con su barrio y los buses de la calle más cerca todavía, con un trazo más fino. Las líneas que pasan junto a uno se ven siempre, y de cerca la ida y la vuelta van lado a lado.
- Los colores de los modos se eligieron juntos, con cálculo: ningún par se confunde sin ver bien el rojo, el verde o el azul (ΔE de 7 o más) y el texto del letrero se lee sobre todos (4,7:1 o más).

## Lenguaje

- Los verbos dicen lo que pasa: «Empezar», «Ir por otra ruta», «Avisar que no pasa».
- Un título basta. Si una frase explica el botón de al lado, sobra una de las dos.
- Nombres como los dice la gente: el distintivo del bus antes que el código.

## No

- Emoji como íconos, texto sobre degradados o desenfoques, tarjetas dentro de tarjetas.
- Ilustraciones de archivo o generadas. Lo que se muestra es Quito: su mapa y su red.
- Etiquetas pequeñas encima de los títulos, barras de color a un lado, mayúsculas sostenidas (salvo el letrero del bus).
- Mostrar como hecho algo que es una estimación.
