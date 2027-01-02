# Cómo calcula

Cada fórmula está en un archivo con sus pruebas. Lo que es un supuesto y no una
medición lo dice.

## La mejor ruta

`route_planner.dart`: McRAPTOR (Delling, Pajor y Werneck, 2012), la familia de
algoritmos que usa OpenTripPlanner 2.

Avanza por rondas: la ronda *k* encuentra lo mejor con *k* vehículos. En cada
parada guarda todas las opciones que ninguna otra supera a la vez en hora de
llegada, precio y pasaje integrado ya pagado. Por eso la más barata y la más rápida salen de una
sola búsqueda, y ordenar no vuelve a calcular.

El precio usa la tarifa vigente **el día del viaje**: una búsqueda para el 2 de
enero de 2027 ya cobra 0,40.

Los buses a las parroquias rurales cobran **por tramo** desde ese día, así que lo que cuesta un
viaje depende de dónde te bajas y no se sabe al subir. Si dos opciones van en el mismo bus, la que
subió antes solo descarta a la otra cuando no sale más cara en ninguna de las paradas que quedan.
Por eso aparece la opción de caminar hasta la parada donde empieza el tramo barato.

Si dos opciones se hacen igual (cada tramo, con la misma línea o con otra que ya aparece como
«la que pase primero»), se enseña solo la que no es más lenta ni más cara.

Los horarios son estimados, así que ganar un par de minutos no es ganar. Una opción con un bus más, o
más cara, se enseña solo si llega más de 3 minutos antes (o el 3 % del viaje, si es más) o si ahorra
más de 300 m a pie. Si usa otras líneas se queda como plan B: «Si no pasa…».

Nadie se baja de un bus para subir a otro igual que va al mismo sitio. Si el que llevas también para
donde te dejaría el siguiente, quedarte cuesta menos y cambiar ahorra menos de 10 minutos, la app
propone quedarte: por la misma calle, esa diferencia es ruido de la estimación. En 150 viajes con
ritmos aprendidos distintos, las opciones con un cambio así pasaron de 24 a 3.

Un bus que no gana tiempo ni ahorra 500 m a pie no se enseña.

### Cuánto se camina

Se camina para llegar de la casa a la parada y de la parada al destino, no para reemplazar un bus.
Ninguna caminata pasa de 15 minutos por las calles, con las cuestas contadas. Solo donde no hay
ninguna parada a 15 minutos se aceptan las tres más cercanas, hasta 25, y la de enfrente de la primera.

Entre las rutas que quedan, cada minuto a pie después de los 10 primeros pesa como tres de viaje:
una parada a 14 minutos tiene que ahorrar bastante para ganarle a la de la esquina.

Entre un bus y otro se camina a la parada más cercana de cada línea, no a las siguientes: nadie
pasa de largo una parada para esperar el mismo bus en la otra.

Ir todo a pie se ofrece hasta 15 minutos. Hasta 25, solo si son menos de 2 km en línea recta o si
llega antes que cualquier bus.

Si a esa hora no hay ningún bus cerca, la app no alarga la caminata por su cuenta: dice desde
cuándo vuelve a haber y deja un botón para ver el bus que pide caminar más, con sus minutos.

Antes se buscaba solo hasta 2 km. En 860 viajes por 215 barrios, 194 pedían más de 15 minutos a
pie y el peor 52. Con los límites, ninguno pasa de 24.

## Qué horario toca

Antes de buscar hay que saber qué clase de día es. Los feriados nacionales y los de
Quito se calculan para cualquier año, con sus traslados y con la Pascua, sin una lista
que caduque.

En feriado casi todas las líneas van con el horario del domingo. El Trolebús, la Ecovía
y sus alimentadores no: si cae martes o viernes, van con el del sábado. Es lo que tienen
en común los avisos de los ocho feriados de 2026 que se encontraron; la Empresa de
Pasajeros no publica la regla. Cada 1 de enero van como un domingo y empiezan a las
08:00: así fue en 2026 y en 2027. Que un feriado en sábado siga igual es un supuesto.

## Hasta dónde llegas

`soonest_rides.dart`, `reach.dart` y `contours.dart`.

En vez de un destino, todos. Primero, lo antes que te bajas en cada parada. Después
se camina desde todas a la vez por las calles (Dijkstra con cientos de salidas, cada
una con su hora y con los metros que le quedan) y el tiempo se anota en una
cuadrícula de 75 m. Las líneas de 15, 30, 45 y 60 minutos salen de ahí con
*marching squares*, como las curvas de nivel de un mapa de montaña.

El tiempo de un punto se calcula sobre su calle, no sobre la cuadrícula, y coincide
con el de la mejor ruta. Puede ganarle por unos minutos cuando para llegar hay
que caminar más de 15 minutos desde la última parada, porque el planificador no propone
esas caminatas.

## El último bus

`last_departure.dart`: la misma búsqueda, al revés.

Para saber hasta qué hora hay vuelta no se prueba minuto a minuto. Se parte del
destino y, ronda por ronda, se guarda en cada parada lo más tarde que puedes
estar esperando ahí:

$$t(p) = \min\left(\text{cierre},\; b(q) - \text{viaje}_{p \to q} - E[W]\right)$$

donde $b(q)$ es lo más tarde que puedes bajarte en la parada $q$ y aún alcanzar lo
que sigue. Manda lo que ocurra primero: que la línea cierre o que se pierda el
transbordo. Sale en unos 5 ms, contra 140 de una búsqueda normal, y las pruebas
comprueban que coincide con lo que encuentra el planificador.

El primero del día es la misma cuenta en un espejo: $t(p)$ pasa a ser lo más temprano que
sirve estar en la parada, y manda la apertura en vez del cierre.

Con las dos horas, `service_gap.dart` dice por qué no salió ninguna ruta, en este orden:
no hay parada a la que llegar a pie (y cuál es la más cercana), todavía no empiezan los
buses, o ya se acabaron (y a qué hora vuelven, buscando hasta una semana). Si es mediodía
y tampoco hay, no le echa la culpa a la hora.

La hora del último se redondea a cinco minutos hacia abajo y la del primero hacia arriba,
con un par de minutos de margen. Solo es tan buena como los
horarios de cierre, y los de los buses convencionales son aproximados: por eso la
app dice «casi no hay buses» y no «no hay».

## Caminar

`walking.dart`: Tobler (1993) y Dijkstra sobre las calles de OpenStreetMap.

Las 227.250 calles alrededor de las paradas van en la app con su altura
([de dónde salen](https://github.com/MueveteUIO/database/blob/main/docs/INVESTIGACION.md)).
La velocidad depende de la pendiente $s$ de cada tramo, y en llano son 5 km/h:

$$v = 5\,e^{-3{,}5\,(|s + 0{,}05| - 0{,}05)}$$

Una bajada suave se camina más rápido que el llano; una cuesta del 10 %, a
3,5 km/h. Las gradas van a 0,5 m/s subiendo y 0,6 bajando.

Tres decisiones, que son criterio y no medición:

- **Elegir no es medir.** Al elegir por dónde ir, un minuto por una avenida cuenta
  como uno; por una calle de barrio, 1,15; por gradas, 1,4; por un callejón, un sendero,
  un paso bajo o una autopista sin vereda, 1,6; por una calle privada, 4. El tiempo
  que ves es el real. Por eso a veces manda por la avenida aunque sea media cuadra más.
- **Cruzar la avenida.** El mapa no tiene todos los cruces peatonales. Si el otro
  lado está a menos de 100 m y el mapa manda a dar una vuelta de más del doble,
  se cuenta el cruce directo más un minuto. Nunca por encima de una autopista.
- **Si no hay camino, no hay parada.** Una parada al otro lado de una quebrada no
  se ofrece aunque esté a 300 m en línea recta.

Sin el archivo de calles, la línea recta por 1,3.

### Cuánto sube

La app avisa de una cuesta cuando la caminata sube 15 m o más y al menos el 3 % de
lo que mide. La altura viene de un satélite y se equivoca unos metros en cada
esquina: sumadas una por una, esas diferencias hacían «subir 40 m» a una caminata
casi plana junto a La Carolina. Por eso `climbOf` cuenta una subida solo desde los
10 m, y lo mismo una bajada en medio. Es el umbral que
[usa Strava](https://support.strava.com/hc/en-us/articles/115001294564-Elevation-on-Strava-FAQs)
cuando no hay barómetro.

En 700 caminatas de un lugar a una parada, los avisos pasan de 148 a 109, contando
también que el relieve ya no trae los techos. Las cuestas conocidas siguen: de la
Plaza Grande a San Juan, de San Blas a Itchimbía. El tiempo no usa este umbral: la
velocidad sale de la pendiente de cada tramo.

### Cuando el bus queda arriba de una loma

La ruta más corta en minutos puede empezar trepando una ladera que nadie sube a pie,
con un alimentador en la puerta. El **esfuerzo** de una caminata son sus metros más ocho
por cada metro que sube, como la regla de Naismith:

$$E = d + 8\,h$$

Si una opción empieza o termina con una subida de 30 m o más y un esfuerzo de 900 o
más, se busca otra vez solo con las paradas de esfuerzo 600 o menos en ese extremo.
Después se quita la de la loma si hay otra que cuesta lo mismo o menos, ahorra 400 de
esfuerzo y demora, como mucho, un segundo más por cada metro ahorrado. Si el otro bus
demora demasiado, la loma se queda: para eso está el aviso de cuesta.

En 150 viajes al azar el tiempo medio no cambia y el precio sube medio centavo. Son criterio, no medición.

En llano, una caminata de hasta 15 minutos no se quita, porque a mucha gente le gusta caminar. Pero si otra
opción ahorra 500 o más de esfuerzo por el mismo dinero, con la misma regla del segundo por
metro, se muestra al lado con la etiqueta «Menos a pie», aunque demore más. Buscar otra vez
también en estos casos duplicaba el tiempo (186 a 343 ms en 276 viajes) y no encontraba nada
nuevo, así que no se hace.

### Cuánto creerle a una línea

Cada línea trae quién la respalda
([FUENTES.md](https://github.com/MueveteUIO/database/blob/main/docs/FUENTES.md)). Una débil:

- no acorta la espera de otra más segura, aunque vayan al mismo sitio;
- suma 12 minutos al orden, lo que cuesta más o menos enterarse en la parada de que no pasa.
  No es un gusto, así que no se aprende;
- cede el primer puesto de la tarjeta a una confirmada que haga el mismo tramo al
  mismo precio;
- lleva el aviso «Línea sin confirmar».

Un servicio especial de madrugada sin horario publicado (la 247) se puede consultar, pero
ningún viaje cuenta con él: nadie debería esperar a las tres de la mañana por una suposición.

### Calle por calle

`walk_steps.dart` convierte el camino en lo que diría una persona: por dónde
empezar, en qué esquina girar y en qué calle.

El mapa parte cada calle en muchos tramos, así que primero se unen los que
siguen por lo mismo. Lo que es muy corto no se dice, y se suma a lo que viene:

- Menos de 40 m sin nombre solo une dos calles.
- Menos de 20 m por una calle es cruzarla, porque una avenida tiene dos lados.
- Unas gradas cuentan desde 15 m de largo o 2 m de altura.

El giro se mide mirando 25 m antes y 25 m después de la esquina: más cerca es la
vereda, más lejos ya es la otra cuadra. Desde 35° es girar. Si la calle conserva
el nombre, solo se avisa cuando dobla 55° o más y hay otra por donde equivocarse.
Un giro que el siguiente deshace en menos de 40 m es cambiar de vereda. Si la
calle solo cambia de nombre, se dice cuando sigue así 150 m o más. «Ladrón de Guevara»
y «Av. Ladrón de Guevara» son la misma calle: el mapa la escribe de las dos formas.

El giro dice también qué hay en su esquina: «junto a la iglesia San Blas». Las señas
vienen con las calles (`landmarks.py`, en `database`), una por esquina. Se usa la que
esté a menos de 15 m del giro. Si la misma se ve más de 40 m antes, desde el giro
anterior, no se dice, porque harías el giro demasiado pronto. En 589 caminatas
corrientes de un lugar a una parada la lleva el 20 % de los giros, y casi la mitad de
las caminatas tiene al menos una.

En el viaje, la tarjeta muestra la próxima esquina y a cuánto está; a menos de
15 m, «Aquí». Sin GPS se dice la caminata entera, porque no se sabe en qué
esquina vas.

Con los avisos por voz, cada giro se oye una vez, a 40 m o menos: medio minuto a pie.
No se dice cuando la calle solo cambia de nombre. En la parada se oye qué bus tomar, y
al final, que llegaste.

Estos límites son criterio, revisados en caminatas por el Centro, La Mariscal y
el Itchimbía.

## La espera

`service_times.dart`: Osuna y Newell, 1972.

Esperar la mitad de la frecuencia solo es cierto si los buses pasan parejos. La
gente llega más veces en los huecos largos:

$$E[W] = \frac{H}{2}\,(1 + CV^2)$$

El *CV* por modo es un supuesto inicial que los viajes van corrigiendo.

**El primero que pase.** Si varias líneas te llevan, no hace falta esperar a una:
se suman sus frecuencias. Pero no todas valen. Una que da la vuelta larga conviene
dejarla pasar si la rápida viene seguido, y conviene tomarla si no. Se ordenan por
lo que tarda el recorrido y se añaden mientras bajen el total (Chriqui y Robillard,
1975):

$$E[T] = \frac{1 + \sum f_i\, t_i}{\sum f_i}$$

con $f_i$ la frecuencia y $t_i$ el recorrido de cada una. Lo que pierden las más
lentas va dentro de la espera, para no prometer el primer bus con el viaje del más
rápido. Solo cuentan las que circulan a esa hora, son del mismo tipo y no cuestan
más.

Las rondas del planificador esperan a una sola línea, porque de cada una guardan
también el precio. Por eso al final `soonest_rides.dart` busca otra vez mirando
solo el tiempo y tomando siempre el primero que pase: así aparece el corredor con
muchos buses que, línea por línea, parecía lento.

## Dónde estás

`route_matcher.dart`: Modelo oculto de Markov (Newson y Krumm, 2009) en línea.

El GPS salta entre edificios. En vez de pegar el punto a lo más cercano, cada
posición posible sobre la ruta compite por dos cosas: qué tan cerca queda del GPS
y si el avance desde el punto anterior es creíble. Como la ruta ya se conoce,
basta una dimensión: los metros recorridos.

## Cuándo llegas

`pace_estimator.dart`: Estimador bayesiano gamma.

El horario cuenta como unos metros ya observados y cada tramo real se suma. Lo
viejo se desvanece, así que un trancón se nota en un par de minutos y se olvida
cuando pasa. A pie, quedarse quieto más de un minuto no es caminar lento: la
llegada se corre lo que dure la pausa y nada más.

En la parada, lo que falta de espera es $(H - w)/2$ si ya esperaste $w$: baja
mientras esperas, pero un bus atrasado nunca aparece como «ya llega». Antes del
primer bus del día, se cuenta desde que empieza el servicio.

Estar en la parada no es haberse subido. La app te da por embarcado cuando
avanzas 100 m por la ruta más rápido de lo que camina una persona (2,5 m/s), o
400 m a cualquier velocidad.

## Cuándo avisar que te bajes

Contar paradas solo sirve donde se conocen todas. En OpenStreetMap faltan muchas: de
4119 tramos entre dos paradas seguidas, 961 pasan de 1 km. Por eso la app cuenta
paradas en el Metro, el Trole, la Ecovía y los corredores, y en un bus cuando las del
tramo están en promedio a menos de 600 m. En el resto dice minutos.

- **Prepárate**: a dos paradas en el Metro, el Trole, la Ecovía y los corredores. En
  un bus, cuando faltan 1500 m o 5 minutos y, si se cuentan, no más de dos paradas.
- **Bájate en la próxima**: cuando es la siguiente y, en un bus, faltan 600 m o 2
  minutos. El último tramo a los valles puede durar veinte.
- Un aviso dado no se retira porque el bus se quede en un trancón.
- **Sin señal en un bus** manda el reloj: el tiempo que faltaba en la última posición
  buena, o el del plan si no hubo ninguna. A 2 minutos avisa aunque falten paradas, sin
  darlo por seguro: «Bájate en unos 2 minutos», «La próxima puede ser la tuya».
- **Te pasaste**: a más de 250 m de la parada y todavía a bordo.

## En el Metro

Bajo tierra no hay GPS. Al tocar «Ya me subí», o desde la última posición buena si
el teléfono la tuvo a bordo, el tren avanza por horario: con 20 segundos sin señal
la app va pasando las estaciones al ritmo previsto, que incluye lo aprendido.

- Lo estimado se dice: «En unas 3 paradas», «Llegas ~08:12».
- Nunca te baja sola. En la última estación espera el botón o el GPS.
- Tocar «Siguiente parada» corrige el horario desde ahí.
- Una posición con más de 100 m de error no cuenta. Cuando vuelve una buena, manda
  ella, aunque haya que retroceder estaciones.

Sin un toque ni una posición a bordo no se sabe qué tren tomaste, así que no se
mueve nada.

## Si vas por otro lado

`trip_follower.dart`. La ruta sigue a la persona, no al revés. Lo primero es saber
si va a pie o en bus, y la velocidad de un instante no lo dice: un tercio del tiempo
en un bus de Quito se pasa parado.

`motion.dart` acumula la evidencia (prueba secuencial de Wald, 1945). Cada segundo
suma a favor del bus si se avanza a más de 2,5 m/s, y a favor de ir a pie si se lleva
15 segundos seguidos a paso de caminata. Quedarse quieto no suma nada:

$$L_t = \operatorname{clip}\Big(L_{t-1} + \log\frac{P(v_t \mid \text{bus})}{P(v_t \mid \text{a pie})}\,\Delta t\Big)$$

Con $L_t > 0$ vas en bus. El límite deja cambiar de idea en medio minuto. Los pesos
salen de viajes reales grabados en la ciudad.

- **A pie por otra calle**: el camino se vuelve a trazar desde donde estás. Si ya
  es 150 m más largo que al empezar, o ninguna calle lleva allá, ese plan no
  sirve y se busca otro.
- **En un bus que se desvía o se queda trancado**: es el mismo bus. El viaje sigue
  al lado de la ruta y los avisos también. Solo se busca otro plan si pasa 45 segundos
  a más de 400 m del recorrido, y el anterior se sigue mirando 15 minutos por si
  vuelve.
- **Si te subes al bus que no es**: `ride_finder.dart` compara tus últimos 1500 m con
  todos los recorridos de la ciudad, con el mismo cálculo que te ubica en la calle, y
  se queda con los buses que explican ese camino. La app avisa solo si ninguno de ellos
  te sirve y todos van a otro lado. Cuánto espera depende de lo que se puede confundir:
  - tu línea en sentido contrario: 250 m de camino;
  - otra línea que pasa por tu parada: 500 m;
  - una que comparte calle con la tuya y luego se separa: cuando está a 300 m de tu
    ruta y lleva 400 m por la suya.

  Si ningún recorrido coincide es un desvío, y vale lo de arriba.
- **El plan nuevo empieza en ese bus** (`aboard.dart`). Sigues a bordo, así que las
  primeras paradas posibles son las que le quedan, sin espera y sin otro pasaje. Si
  varios buses explican el camino, solo cuentan las paradas en que todos coinciden.
- **Si te pasas de la parada**: con 250 m de más y todavía en el bus, la app avisa
  que te bajes en la próxima.
- **Al llegar**: a menos de 60 m del destino. En un centro comercial o un campus,
  donde el punto puede quedar lejos de la puerta, basta quedarse quieto 3 minutos
  a menos de 250 m. Pasar en bus por la puerta no es llegar.

- **En un vehículo que no se reconoce** nadie te manda a caminar: el plan anterior
  se queda y la app avisa que esa no es la ruta. Vuelve a mirar cada 20 segundos,
  hasta que el camino diga qué bus es o te bajes. La excepción es un destino a
  menos de 1 km a pie.

Estar cerca de la ruta no es estar haciéndola. Un paso se da por hecho si vienes de
un tramo anterior o si avanzaste 100 m por este: así, un bus que cruza la ruta por
otra calle, o quien sale desde el destino, no la adelantan.

Antes de salir pasa lo mismo (`whereabouts.dart`). A menos de 300 m del inicio, o a
150 m del camino, el botón es «Iniciar viaje». Si ya estás a menos de 200 m del
destino, propone invertirlo, y desde cualquier otro lado, salir desde donde estás.
Un viaje para más tarde se puede abrir desde cualquier lugar: si faltan más de 10
minutos y no estás donde empieza, dice cuándo sale y a qué distancia, y no guía ni
busca otro plan hasta que llegues o sea la hora.

El viaje no depende de su pantalla: sigue mientras miras el mapa o las líneas, y
acaba cuando lo terminas, media hora después de llegar o tras dos horas sin moverte.

Con GPS todo eso pasa solo. El botón para avanzar a mano aparece cuando no hay, y
en las estaciones del Metro.

## Lo que aprende

`learning.dart`, en el teléfono.

- **Tiempos** por línea y franja. Con pocos viajes pesa más el promedio del modo;
  con muchos, los tuyos. Hacia arriba cada línea cuenta una vez como mucho: el bus
  de todos los días dice mucho de ese bus y poco de los demás. El Metro no
  comparte la calle, así que ni enseña ni aprende de los buses. Si aceptas compartirlos, los de la comunidad entran como
  una capa intermedia, nunca más de 40 viajes equivalentes.
- **Gustos** (`rider_choice.dart`): un logit multinomial (McFadden, 1974). Cada
  vez que empiezas un viaje ajusta cuánto te pesan el tiempo, el precio, caminar
  y hacer transbordo. Una elección rara no voltea el orden.
- **Costumbres** (`habits.dart`): a dónde vas y a qué hora. Cada salida pesa
  $2^{-edad/30\ días} \cdot e^{-\frac12(\Delta t/75\ min)^2}$, y la cuarta parte
  si fue otra clase de día (entre semana, sábado, domingo o feriado). Si un lugar
  junta 1,5 y al menos la mitad del total, su ficha pasa al frente en el inicio.
  Solo esa: reordenar todo un menú hace más lento al que ya se lo sabe (Findlater
  y McGrenere, 2004), y adelantar lo previsto con el resto quieto ayuda (Gajos y
  otros, 2006). Un viaje hecho tres días o más de las últimas cuatro semanas, a
  la misma hora, se ofrece para guardarlo; si dices que no, no insiste.

## ¿Está pasando?

Lo decide la API con Bayes y dos testigos
([`database`](https://github.com/MueveteUIO/database)). La app pregunta «¿No
pasa?» cuando esperas el doble de lo normal, entre 8 y 60 minutos, y ofrece otra
ruta sin esa línea.

## Buscar un lugar

Quien escribe un nombre quiere ese lugar; quien escribe «farmacia» quiere la de al lado. Si lo escrito
es un tipo de lugar, en singular o en plural, la cercanía pesa más que el nombre (`_nearestOfKind`, en
`place_index.dart`), y los lugares que todo el mundo conoce siguen teniendo ventaja. Un lugar guardado
que se llame así va primero.

«10 de Agosto y Colón» es el punto donde se tocan las dos calles en la misma red por la que se camina.
Si hay varias esquinas con esos nombres, y cada pueblo tiene su Bolívar y su Sucre, gana la que tiene
más calle de las dos alrededor. Entre parecidas, la más cercana.

## Fuentes

- Delling, Pajor, Werneck. *Round-Based Public Transit Routing*. ALENEX 2012.
- Newson, Krumm. *Hidden Markov Map Matching Through Noise and Sparseness*. ACM GIS 2009.
- Wald. *Sequential Tests of Statistical Hypotheses*. Annals of Mathematical Statistics, 1945.
- Osuna, Newell. *Control Strategies for an Idealized Public Transportation System*. Transportation Science, 1972.
- Chriqui, Robillard. *Common Bus Lines*. Transportation Science, 1975.
- Lorensen, Cline. *Marching Cubes*. SIGGRAPH 1987 (en dos dimensiones, *marching squares*).
- Tobler. *Three Presentations on Geographical Analysis and Modeling*. NCGIA 93-1, 1993.
- Ross, May, Thompson. [*The Use of Landmarks in Pedestrian Navigation Instructions and the Effects of Context*](https://link.springer.com/doi/10.1007/978-3-540-28637-0_26). Mobile HCI 2004.
- McFadden. *Conditional Logit Analysis of Qualitative Choice Behavior*. 1974.
- Findlater, McGrenere. *A Comparison of Static, Adaptive, and Adaptable Menus*. CHI 2004.
- Gajos, Czerwinski, Tan, Weld. *Exploring the Design Space for Adaptive Graphical User Interfaces*. AVI 2006.
- [Mozilla. *Frecency*](https://firefox-source-docs.mozilla.org/browser/urlbar/ranking.html), de donde sale que lo visto pese la mitad cada 30 días.
- [OpenTripPlanner 2](https://docs.opentripplanner.org/)
