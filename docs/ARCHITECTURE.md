# Cómo está hecha

```mermaid
flowchart LR
  D[(database)] -->|copia en cada versión| N[assets/data]
  N --> R[Motor de rutas]
  A[api] -.->|red nueva, estado, avisos| R
  R --> P[Pantallas]
  G[GPS] --> T[Seguimiento del viaje] --> P
  T --> L[Lo aprendido] --> R
```

La app está completa sin servidor. La API solo añade lo que un teléfono no puede
saber: si la línea está pasando, los avisos y los tiempos de otros pasajeros.

## Carpetas

| Carpeta | Qué hay |
| --- | --- |
| `lib/core` | Tema, geometría, reloj, widgets compartidos |
| `lib/data` | Modelos, cliente de la API y repositorios |
| `lib/features/routing` | Motor de rutas, tarifas, buscador, resultados y modo viaje |
| `lib/features/tracking` | Posición sobre la ruta y hora de llegada |
| `lib/features/qa` | Grabar un viaje real y repetirlo contra el código. Solo con `MUEVETE_QA` |
| `lib/features/live` | «¿Está pasando?», avisos y tiempos de la comunidad |
| `lib/features/map` | Estilo del mapa, capas, ubicación y tráfico estimado |
| `lib/features/{lines,planner,profile,reports,onboarding}` | El resto de pantallas |

`domain` es Dart puro, sin Flutter, sin reloj y sin red: todo lo que decide algo
se prueba en milisegundos. `application` une el dominio con Riverpod y
`presentation` dibuja.

## Decisiones

- **La red viaja dentro.** Al abrir, la app pregunta a la API si hay una más nueva
  (ETag) y la usa la próxima vez: nunca cambia a mitad de un viaje.
- **El motor corre en el teléfono.** Con 263 líneas y 4.674 paradas responde en unas tres décimas de segundo en una PC, sin optimizar;
  funciona sin señal y nadie más sabe a dónde vas.
- **MapLibre para el mapa.** El estilo se construye en `map_style.dart`, así que
  todas las vistas son el mismo mapa y se puede probar. `flutter_map` queda para la
  web, el escritorio y las pruebas.
- **El mapa también viaja dentro.** `assets/map` lleva la ciudad y su relieve
  (`map_uio.pmtiles` y `relief_uio.pmtiles`, de `database`), las letras de la marca y
  los pictogramas: 10 MB. MapLibre solo abre archivos, así que `MapFiles` los copia al
  teléfono la primera vez que se abre cada versión. Sin señal se ve igual, y nadie sabe
  qué zona miras. Solo la foto de satélite y los otros tipos de mapa salen a la red. Si
  el teléfono no tiene espacio, el mismo estilo dibuja las teselas de OpenFreeMap.
- **Mapbox, no.** Sus rutas cubren auto, a pie y bicicleta, no bus. Sus términos
  prohíben guardar las respuestas y usarlas para entrenar modelos, y aquí todo
  funciona sin señal y aprende de los viajes. MapLibre nació de su misma librería.
- **El viaje sigue con la pantalla apagada.** Un servicio en primer plano, con su
  notificación visible, lee el GPS solo desde «Iniciar viaje» hasta que llegas.
  Los avisos de bajada son notificaciones locales, sin servidor de por medio. Quien
  lo activa también los oye, con la voz del propio teléfono y las mismas palabras:
  baja la música mientras habla y, en silencio, solo suena por los audífonos.
- **«Sal a las 07:12» sin servidor.** La hora de salir se calcula en el teléfono y se
  programa como notificación semanal. Se recalcula una vez al día y cuando cambian los
  viajes o la red. Sin el permiso de alarmas exactas, Android puede retrasarla hasta
  una hora, y la pantalla lo dice.
- **La ruta se comparte como imagen y texto.** `pngOf` dibuja un widget fuera de la
  pantalla, con el mismo tema, y Android la presta a la app que elijas con un permiso
  de lectura para ese único archivo. Solo queda la última, y «Borrar mis datos» la
  quita.
- **El widget solo lee.** En Android, «Próxima salida» muestra en la pantalla de
  inicio las salidas que la app ya calculó para las tres semanas siguientes, con los
  feriados fuera. No despierta a Flutter ni gasta red: cambia al pasar cada salida y a
  medianoche. Si nadie abre la app en ese tiempo, pide abrirla en vez de mostrar una
  hora vieja.
- **Sin votos en los avisos.** Confirmar es avisar también: un testigo más.
- **Sin cuentas.** La API recibe un identificador de instalación al azar que
  convierte en otro distinto cada día. Las consultas van redondeadas a 1 km.
- **Sin datos inventados.** Lo que no está confirmado lleva «~» o «estimado». Sin
  API, la app dice quién vio pasar el bus por última vez y nada más.

## Pruebas

| Qué | Dónde |
| --- | --- |
| Motor, seguimiento, tarifas y aprendizaje | `test/*_test.dart` |
| La red real: rutas conocidas de Quito | `test/real_dataset_test.dart` |
| Un viaje grabado en la calle | `tool/qa report` |
| Pantallas, también con texto al 200 % | `test/widgets/` |
| La app contra la API y la base reales | `test/e2e/`, con `MUEVETE_API_URL` |
