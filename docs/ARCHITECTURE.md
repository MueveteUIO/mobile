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
| `lib/features/live` | «¿Está pasando?», avisos y tiempos de la comunidad |
| `lib/features/map` | Estilo del mapa, capas, ubicación y tráfico estimado |
| `lib/features/{lines,planner,profile,reports,onboarding}` | El resto de pantallas |

`domain` es Dart puro, sin Flutter, sin reloj y sin red: todo lo que decide algo
se prueba en milisegundos. `application` une el dominio con Riverpod y
`presentation` dibuja.

## Decisiones

- **La red viaja dentro.** Al abrir, la app pregunta a la API si hay una más nueva
  (ETag) y la usa la próxima vez: nunca cambia a mitad de un viaje.
- **El motor corre en el teléfono.** Con 110 líneas responde en una décima de segundo,
  funciona sin señal y nadie más sabe a dónde vas.
- **MapLibre para el mapa.** El estilo se construye en `map_style.dart`, así que
  todas las vistas son el mismo mapa y se puede probar. `flutter_map` queda para
  los tipos satélite y relieve, y para las pruebas.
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
| Pantallas, también con texto al 200 % | `test/widgets/` |
| La app contra la API y la base reales | `test/e2e/`, con `MUEVETE_API_URL` |
