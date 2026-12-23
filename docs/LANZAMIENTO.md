# Lanzamiento

Cómo presentar MuéveteUIO. La marca y sus reglas están en
[`brand`](brand/README.md); el tono, en [`PRODUCT.md`](../PRODUCT.md).

## La idea

**Quito en bus, de puerta a puerta.** Di a dónde vas y te dice qué bus tomar,
cuánto cuesta y si está pasando.

Para ver calles la gente ya tiene Google Maps y Waze. Aquí lo principal es otra
cosa: el nombre del bus que hay que parar, el pasaje de cada tramo, a qué hora
pasa el último y qué cambia el 1 de enero de 2027.

## A quién

| Persona | Le pesa | Qué enseñarle primero |
| --- | --- | --- |
| Estudiante que llegó de otra provincia | No conoce la ciudad y cuenta cada pasaje | Hasta dónde llega en 30 minutos, para buscar cuarto; la ruta más barata |
| Quien va en bus todos los días | Salir a tiempo y no quedarse sin bus de vuelta | La hora de salir en la pantalla de inicio; el último bus |
| Quien vive en los valles o una parroquia | Su pasaje cambia según el tramo | El precio de su tramo, hoy y desde enero |
| Quien espera a alguien | No saber por dónde viene | La hora de llegada compartida |

## Cuándo

El pasaje urbano sube de 0,35 a 0,40 dólares el 1 de enero de 2027, y el rural
cambia por tramos. Esa semana todo el mundo se pregunta cuánto va a pagar: es
el momento de publicar la tabla de tarifas de la web, que responde sin instalar
nada. La app se ofrece después, no antes. Para eso la web tiene que estar ya
publicada.

Lo segundo es el inicio de clases, cuando llegan estudiantes de fuera. Ahí va
el mapa de hasta dónde se llega.

## Textos

Para un grupo de WhatsApp de la universidad:

> ¿Buscas cuarto? Pon tu facultad y mira hasta dónde llegas en bus en 15, 30 o
> 45 minutos. Funciona sin señal y no pide cuenta.

Para la semana del pasaje:

> Desde el 1 de enero el pasaje urbano cuesta 40 centavos y la tarifa reducida,
> 20. ¿Vas a los valles? Busca tu ruta y mira cuánto pagas en tu tramo.

Para una parada:

> ¿Pasa por aquí? Escribe a dónde vas.

## Qué no decir

- Que muestra los buses en vivo. Quito no publica esa información.
- Que es la app oficial, del Municipio, del Metro o de una cooperativa.
- Que los horarios de los buses de barrio son exactos. Son aproximados.
- Cifras de usuarios o de tiempo ahorrado que no hayamos medido.

## La tienda

Los textos y las imágenes de Google Play están en
`android/fastlane/metadata/android/es-419`. Las imágenes salen de `capturas`:

```bash
uv run tool/store.py               # escribe las imágenes
uv run tool/store.py muestra.png   # solo una muestra
```

`test/store_test.dart` avisa si un texto no cabe, si una imagen no tiene la
medida o si cambió el número de líneas.
