# Cómo calcula

Cada fórmula está en un archivo con sus pruebas. Lo que es un supuesto y no una
medición lo dice.

## La mejor ruta

`route_planner.dart` · McRAPTOR (Delling, Pajor y Werneck, 2012), la familia de
algoritmos que usa OpenTripPlanner 2.

Avanza por rondas: la ronda *k* encuentra lo mejor con *k* vehículos. En cada
parada guarda todas las opciones que ninguna otra supera a la vez en hora de
llegada, precio y pasaje integrado ya pagado. Por eso la más barata y la más rápida salen de una
sola búsqueda, y ordenar no vuelve a calcular.

El precio usa la tarifa vigente **el día del viaje**: una búsqueda para el 2 de
enero de 2027 ya cobra 0,40.

## La espera

`service_times.dart` · Osuna y Newell, 1972.

Esperar la mitad de la frecuencia solo es cierto si los buses pasan parejos. La
gente llega más veces en los huecos largos:

$$E[W] = \frac{H}{2}\,(1 + CV^2)$$

Si varias líneas sirven igual, se suman sus frecuencias: tomas la primera que
llegue. El *CV* por modo es un supuesto inicial que los viajes van corrigiendo.

## Dónde estás

`route_matcher.dart` · Modelo oculto de Markov (Newson y Krumm, 2009) en línea.

El GPS salta entre edificios. En vez de pegar el punto a lo más cercano, cada
posición posible sobre la ruta compite por dos cosas: qué tan cerca queda del GPS
y si el avance desde el punto anterior es creíble. Como la ruta ya se conoce,
basta una dimensión: los metros recorridos.

## Cuándo llegas

`pace_estimator.dart` · Estimador bayesiano gamma.

El horario cuenta como unos metros ya observados y cada tramo real se suma. Lo
viejo se desvanece, así que un trancón se nota en un par de minutos y se olvida
cuando pasa.

En la parada, lo que falta de espera es $(H - w)/2$ si ya esperaste $w$: baja
mientras esperas, pero un bus atrasado nunca aparece como «ya llega». Antes del
primer bus del día, se cuenta desde que empieza el servicio.

Estar en la parada no es haberse subido. La app te da por embarcado cuando
avanzas 100 m por la ruta más rápido de lo que camina una persona (2,5 m/s), o
400 m a cualquier velocidad.

## Lo que aprende

`learning.dart`, en el teléfono.

- **Tiempos** por línea y franja. Con pocos viajes pesa más el promedio del modo;
  con muchos, los tuyos. Si aceptas compartirlos, los de la comunidad entran como
  una capa intermedia, nunca más de 40 viajes equivalentes.
- **Gustos** (`rider_choice.dart`): un logit multinomial (McFadden, 1974). Cada
  vez que empiezas un viaje ajusta cuánto te pesan el tiempo, el precio, caminar
  y hacer transbordo. Una elección rara no voltea el orden.

## ¿Está pasando?

Lo decide la API con Bayes y dos testigos
([`database`](https://github.com/MueveteUIO/database)). La app pregunta «¿No
pasa?» cuando esperas el doble de lo normal, entre 8 y 60 minutos, y ofrece otra
ruta sin esa línea.

## Fuentes

- Delling, Pajor, Werneck. *Round-Based Public Transit Routing*. ALENEX 2012.
- Newson, Krumm. *Hidden Markov Map Matching Through Noise and Sparseness*. ACM GIS 2009.
- Osuna, Newell. *Control Strategies for an Idealized Public Transportation System*. Transportation Science, 1972.
- McFadden. *Conditional Logit Analysis of Qualitative Choice Behavior*. 1974.
- [OpenTripPlanner 2](https://docs.opentripplanner.org/)
