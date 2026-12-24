# Marca

<img src="mark.svg" width="160" alt="La marca de MuéveteUIO">

Una ruta con los ángulos de un plano de transporte sube el **Pichincha**, pasa
delante del **sol** que el ecuador corta en dos y termina en una **parada**. Es el
viaje en bus por una ciudad de montaña, en una sola línea.

| | Color | Papel |
| --- | --- | --- |
| Fondo | `#1C4396` | Azul de la bandera: actuar |
| Ruta | `#FFFFFF` | El viaje |
| Parada | `#B5141B` | Rojo de la bandera: la gente |
| Sol | `#FFD66B` | Mitad del mundo |

## Archivos

`uv run tool/brand.py` dibuja la marca con geometría y escribe todo lo demás.
Para cambiarla se edita ese archivo, nunca un PNG.

| Archivo | Uso |
| --- | --- |
| `mark.svg` | Con fondo |
| `mark-transparent.svg` | Sobre el azul de la marca |
| `mark-mono.svg` | Un solo color (`currentColor`); la parada es un hueco |
| `icon_master_1024.png`, `icon_play_store_512.png` | Tiendas |

Las capturas y el gráfico de Google Play salen de `uv run tool/store.py`
(ver [LANZAMIENTO.md](../LANZAMIENTO.md)).

También salen de ahí el ícono adaptativo y temático de Android, la pantalla de
arranque animada, los 15 tamaños de iOS y las medidas con que la app dibuja la
marca (`lib/core/brand/mark_shape.dart`).

## Uso

- El nombre es **MuéveteUIO**, con tilde y sin espacio.
- La marca a color va sobre el azul. Sobre otros fondos, la versión de un color.
- Deja libre a cada lado al menos el ancho de la parada.
- Si se mueve, solo hace una cosa: la ruta se traza y al final se abre la parada.
- En las pantallas sin datos, la ruta termina en una parada más ancha con un ícono
  dentro. Es un recurso de la app, no otra versión de la marca.
- No se inclina, no lleva sombra y la parada no cambia de color.

## Letra

**Barlow Condensed** para títulos y números, como los letreros de los buses.
**Atkinson Hyperlegible** para leer: la diseñó el Braille Institute para baja
visión.
