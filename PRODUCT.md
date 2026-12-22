# Product

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Users

Pasajeros diarios del transporte público de Quito (Metro, Trolebús, Ecovía, corredores, buses urbanos, alimentadores e interparroquiales). Los estudiantes universitarios son parte de este grupo, no un segmento aparte. Usan la app en la calle o dentro de un bus en movimiento: con una mano, a pleno sol de altura, con prisa y a veces sin señal. Su trabajo: saber cómo llegar, qué bus tomar, cuándo pasa y cómo está el tráfico, y avisar a otros de lo que pasa.

## Product Purpose

MuéveteUIO planifica viajes en el transporte público de Quito (Calderón – Guamaní), muestra líneas y paradas en un mapa, estima el tráfico de las avenidas principales y recoge reportes de la comunidad (bus lleno, demora, desvío, tráfico, accidente, vía cerrada, inseguridad). El objetivo ahora es publicarla para usuarios reales. Éxito: un pasajero llega a su destino eligiendo la ruta correcta sin preguntar a nadie, y confía en lo que la app le dice.

## Positioning

Red de transporte de Quito 2026 completa y offline (dataset propio con tarifas 2026, transbordos y caso de prueba El Recreo → EPN), combinada con reportes comunitarios estilo Waze y una estimación de tráfico honesta para una ciudad sin datos abiertos de tráfico en tiempo real. Habla en español de Ecuador.

## Operating Context

- Uso en movimiento: parada de bus, dentro del bus, caminando; sol fuerte, una mano, conexión intermitente.
- Mapa como pantalla principal con hoja inferior; navegación inferior con Mapa, Líneas, Planificar y Perfil.
- Reportes anónimos de 1 toque, deshacibles, que caducan a los 30 minutos.

## Capabilities and Constraints

- Flutter 3.47 / Dart 3.13, Riverpod 3, go_router, flutter_map 8 (teselas OSM, Esri, OpenTopoMap, ÖPNVKarte; sin API keys), Firebase Auth + Firestore.
- Planificador de rutas propio sobre el dataset offline (`assets/data/`). Vías principales de OpenStreetMap al 17-nov-2026.
- Tráfico: estimado por defecto (patrón horario + tipo de vía + reportes); en vivo solo con `--dart-define=TOMTOM_KEY`. La UI debe decir siempre cuál de los dos es.
- Entrega actual: APK Android. iOS es objetivo, aún no compilado ni probado.
- Pendiente: desplegar `firestore.rules` con los nuevos tipos de reporte.

## Brand Commitments

- Nombre `MuéveteUIO`, siempre con tilde (`mueveteuio` donde no se permiten tildes).
- Tono cercano quiteño ("¡Gracias, pana!"), español de Ecuador, sin jerga técnica.
- Honestidad de datos: lo aproximado se rotula "aprox." o "estimado"; líneas no verificadas muestran "Dato aproximado".
- Reportes sin nombres ni fotos de personas.

## Evidence on Hand

- Dataset de red, tarifas y fuentes: `assets/data/`, `docs/RESEARCH.md` (fuentes consultadas 16/17-nov-2026).
- No hay usuarios, testimonios ni métricas de uso reales todavía; no inventarlos.

## Product Principles

1. Legible bajo el sol, con una mano, en un bus en movimiento.
2. Una decisión por pantalla: ¿a dónde?, ¿cuál ruta?, ¿qué hago ahora?
3. Funciona sin señal; dice con claridad qué es en vivo y qué es estimado.
4. La comunidad ayuda con respeto: reportar en 1 toque, deshacer siempre.
5. Ligera en gama media: nada que ralentice el mapa.

## Accessibility & Inclusion

WCAG 2.2 AA como mínimo: texto principal ≥ 6:1, objetivos táctiles ≥ 48 dp (44 pt en iOS), el color nunca va solo, soporte de texto grande hasta 200 %, lector de pantalla (TalkBack/VoiceOver) y reducir movimiento.
