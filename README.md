<img src="docs/brand/icon_master_1024.png" width="96" alt="">

# MuéveteUIO · app

Di a dónde vas y te dice qué bus tomar, cuánto cuesta y si está pasando. Metro,
Trolebús, Ecovía, corredores, alimentadores y buses de barrio de Quito, sin
cuenta y también sin señal.

| Inicio | Rutas | En viaje | Línea |
| --- | --- | --- | --- |
| ![](docs/capturas/inicio.webp) | ![](docs/capturas/rutas.webp) | ![](docs/capturas/viaje.webp) | ![](docs/capturas/linea.webp) |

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

[Cómo está hecha](docs/ARCHITECTURE.md) · [Cómo calcula](docs/CALCULO.md) ·
[Producto](PRODUCT.md) · [Marca](docs/brand/README.md)

## Licencia

© 2026 MuéveteUIO (github.com/Squierdan), todos los derechos reservados
([LICENSE](LICENSE)). La red, las calles y el mapa contienen datos de
[OpenStreetMap](https://www.openstreetmap.org/copyright) (ODbL 1.0), y los
lugares, de [Overture Maps](https://docs.overturemaps.org/guides/places/).
Tipografías: SIL Open Font License 1.1.
