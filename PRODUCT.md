# Product

<!-- impeccable:product-schema 1 -->

## Platform

adaptive

## Users

Pasajeros diarios del transporte público de Quito. Dos situaciones mandan:

- **Quien recorre la ciudad a diario** y necesita saber qué buses hay, cuándo pasa el suyo y, si no pasa, por dónde irse.
- **Quien acaba de llegar**, muchas veces estudiante de otra provincia, que solo tiene para el bus y no conoce ni los nombres de los paraderos.

La usan en la calle o dentro de un bus: con una mano, a pleno sol, con prisa y a veces sin señal.

## Product Purpose

Di a dónde vas y te dice qué bus tomar, cuánto cuesta y si está pasando. Éxito: un pasajero llega por la ruta correcta sin preguntar a nadie, y vuelve a confiar en la app mañana.

## Positioning

Google Maps y Waze resuelven el carro. Aquí el bus es el centro: rutas de barrio con su nombre popular, el precio exacto del viaje el día que viajas, y un plan B cuando el bus no aparece. Aprende de cada viaje en el propio teléfono y funciona sin señal.

## Capabilities and Constraints

- Red de 110 líneas y 899 paradas dentro de la app; 18 líneas están verificadas y 8 recorridos son estimados. Se actualiza sola cuando hay API.
- Desde el 1 de enero de 2027 el pasaje urbano pasa a USD 0,40. Lo que aún no tiene fuente (Metro 2027, tarifa por discapacidad) se muestra «Por confirmar».
- Quito no publica GPS de buses ni GTFS. «¿Está pasando?» sale de lo que cuentan los pasajeros, con al menos dos testigos.
- El tráfico es una estimación por hora y vía, y la app lo dice.
- Android. iOS comparte el código, pero no se ha compilado ni probado.

## Brand Commitments

- Nombre `MuéveteUIO`, siempre con tilde (`mueveteuio` donde no se permiten).
- Español de Ecuador, cercano y sin jerga. Una frase corta gana a una explicación.
- Lo aproximado se dice: «~», «estimado», «Por confirmar».
- Avisos sin nombres ni fotos de personas. Nunca datos ni pasajeros inventados.

## Evidence on Hand

- La red y sus fuentes están en el repositorio `database`.
- Todavía no hay usuarios, testimonios ni métricas reales; no inventarlos.

## Product Principles

1. Una pregunta por pantalla: ¿a dónde?, ¿cuál ruta?, ¿qué hago ahora?
2. El mapa manda; los botones aparecen cuando sirven.
3. Si algo falla en la calle, ofrece otra salida antes que una disculpa.
4. Sin señal también funciona.
5. Ligera en teléfonos de gama media.

## Accessibility & Inclusion

WCAG 2.2 AA como mínimo: texto principal ≥ 6:1, objetivos táctiles ≥ 48 dp (44 pt en iOS), el color nunca va solo, texto hasta 200 %, lector de pantalla y reducir movimiento.
