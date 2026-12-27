<img src="docs/brand/icon_master_1024.png" width="96" alt="">

# MuéveteUIO para Android y iOS

Di a dónde vas y te dice qué bus tomar, cuánto cuesta y si está pasando. Metro,
Trolebús, Ecovía, corredores, alimentadores y buses de barrio de Quito, sin
cuenta y también sin señal.

| Inicio | Rutas | En viaje | Hasta dónde llego |
| --- | --- | --- | --- |
| ![Mapa de Quito con la pregunta «¿A dónde vas?» y a qué hora salir al próximo viaje](docs/capturas/inicio.webp) | ![Cinco rutas de la EPN a Quitumbe, con su tiempo y su pasaje](docs/capturas/rutas.webp) | ![Dentro del bus: en qué parada bajarse y cuántas faltan](docs/capturas/viaje.webp) | ![Zonas de Quito a 15, 30, 45 y 60 minutos en bus desde la EPN](docs/capturas/alcance.webp) |

## Empezar

Flutter 3.47 y un teléfono o emulador Android.

```bash
flutter pub get
flutter run
flutter test
```

Así funciona sola, con la red que lleva dentro. Para sumar lo que cuentan otros
pasajeros, levanta [`database`](https://github.com/MueveteUIO/database) y
[`api`](https://github.com/MueveteUIO/api) y apunta la app a ellas:

```bash
flutter run --dart-define=MUEVETE_API_URL=http://10.0.2.2:8000
```

## Probar en un bus de verdad

Conecta tu teléfono por USB con la depuración activada:

```bash
tool/qa install   # la app dev, con grabación de viajes
tool/qa report    # al volver: trae los viajes y dice cómo fue cada uno
```

Cada viaje iniciado se graba solo. Marca «Me subí» y «Me bajé» en el momento, y
«Nota» si algo salió raro: el informe compara lo que marcaste con lo que la app
creyó, y vuelve a pasar el GPS por el código de hoy para saber si ya está
arreglado. También se ve en Ajustes › Viajes grabados.

Un viaje grabado dice dónde vives y dónde trabajas. Se queda en el teléfono y en
`qa/`, que git ignora. No lo adjuntes a una incidencia.

## Entornos

| | Identificador | Cómo se construye |
| --- | --- | --- |
| dev | `ec.mueveteuio.app.dev` | cada cambio en `main` deja un APK en la ejecución del CI |
| prod | `ec.mueveteuio.app` | `git tag v1.2.0 && git push origin v1.2.0`, con aprobación |

Los dos se instalan en el mismo teléfono. La firma de producción sale de los
secretos del entorno `prod`: `ANDROID_KEYSTORE_BASE64`,
`ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS` y `ANDROID_KEY_PASSWORD`.

## Cambiar algo

- **Red, horarios o tarifas**: se cambian en `database`. Aquí, `tool/sync_network`.
- **Ícono o marca**: `uv run tool/brand.py` escribe todos los tamaños.
- **Una pantalla**: lee antes [DESIGN.md](DESIGN.md).

[Cómo está hecha](docs/ARCHITECTURE.md), [cómo calcula](docs/CALCULO.md),
[producto](PRODUCT.md) y [marca](docs/brand/README.md).

## Licencia

© 2026 MuéveteUIO (github.com/Squierdan), todos los derechos reservados
([LICENSE](LICENSE)). La red, las calles, los lugares conocidos y el
mapa contienen datos de [OpenStreetMap](https://www.openstreetmap.org/copyright)
(ODbL 1.0), y los negocios, de
[Overture Maps](https://docs.overturemaps.org/guides/places/), puestos en su esquina con
OpenStreetMap, así que ese archivo también se comparte con ODbL.
Tipografías: SIL Open Font License 1.1. Signos del mapa: Material Icons, Apache 2.0.
