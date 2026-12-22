# MuéveteUIO

Navegación en transporte público para Quito: Metro, Trolebús, Ecovía, Metrobus-Q,
alimentadores y buses urbanos en una sola app, sin cuenta y con datos guardados solo en el teléfono.

Hecha en **Flutter + Dart** (Material Design 3), con Riverpod, go_router, MapLibre
y un `MethodChannel` hacia **Kotlin** para el Toast nativo de Android.

## Proyecto 01 — Interfaces (T.05 Mock-CRUD)

**Objetivo:** que un estudiante o trabajador de Quito sepa qué bus, trole o metro tomar,
a qué hora salir y cuánto pagará, y que pueda guardar sus lugares y viajes frecuentes.

🎬 **Video demo:** [`docs/proyecto01/MueveteUIO_demo.mp4`](docs/proyecto01/MueveteUIO_demo.mp4)

![Pantallas de MuéveteUIO](docs/proyecto01/collage.png)

### Cómo cumple la T.05

| Requisito | Dónde está en la app |
|---|---|
| **Read**: lista con imagen, título y subtítulo | *Líneas* (`ListView.builder`, ícono + nombre + horario), *Planificar* (lugares y viajes frecuentes), resultados de búsqueda |
| **Create**: FAB | *Planificar* → botón flotante **Nuevo viaje** y chips *Añadir universidad / trabajo / otro lugar* |
| **Update**: tocar el ítem | Tocar un viaje o el lápiz de un lugar abre el formulario en modo edición |
| Formulario con `TextField`, `TimePicker`, `Switch`, chips | *Nuevo lugar* y *Nuevo viaje frecuente* (hora de llegada, días, preferencia, aviso) |
| **Delete**: long press / botón destructivo → `showDialog` → Toast | Mantener presionado un viaje o lugar, o el ícono de basurero en *Editar viaje* |
| Toast nativo vía `MethodChannel` | [`MainActivity.kt`](android/app/src/main/kotlin/ec/edu/epn/movilidad_uio/MainActivity.kt) + [`native_toast.dart`](lib/core/platform/native_toast.dart) |

### Pantallas

| | | | |
|---|---|---|---|
| ![](docs/proyecto01/capturas/01_mapa.png) Mapa | ![](docs/proyecto01/capturas/02_buscar.png) Buscar | ![](docs/proyecto01/capturas/03_resultados.png) Resultados | ![](docs/proyecto01/capturas/04_itinerario.png) Itinerario |
| ![](docs/proyecto01/capturas/05_lineas_lista.png) Líneas | ![](docs/proyecto01/capturas/06_detalle_linea.png) Detalle de línea | ![](docs/proyecto01/capturas/07_planificar_lista.png) Planificar (Read) | ![](docs/proyecto01/capturas/08_form_lugar.png) Nuevo lugar (Create) |
| ![](docs/proyecto01/capturas/09_form_viaje.png) Nuevo viaje | ![](docs/proyecto01/capturas/10_time_picker.png) TimePicker | ![](docs/proyecto01/capturas/11_editar_viaje.png) Editar (Update) | ![](docs/proyecto01/capturas/12_dialogo_eliminar.png) Diálogo (Delete) |
| ![](docs/proyecto01/capturas/13_toast_nativo.png) Toast nativo | ![](docs/proyecto01/capturas/14_perfil.png) Perfil | | |

## Examen 01 — CRUD funcional en memoria

**Objetivo:** que el CRUD de *Mis lugares* y *Viajes frecuentes* funcione de verdad: crear, listar,
editar y eliminar datos que viven en el estado de la app y se validan con reglas de negocio.

🎬 **Video:** [`docs/examen01/MueveteUIO_Examen01_CRUD.mp4`](docs/examen01/MueveteUIO_Examen01_CRUD.mp4)

![CRUD de MuéveteUIO](docs/examen01/collage.png)

### Cómo funciona

- **Estado en memoria:** dos `Notifier` de Riverpod ([`saved_places.dart`](lib/features/planner/application/saved_places.dart),
  [`recurring_trips.dart`](lib/features/planner/application/recurring_trips.dart)) guardan la lista y exponen
  `upsert`, `remove` y `byId`. La pantalla se redibuja sola al cambiar el estado, y cada cambio también se
  guarda en el teléfono con `shared_preferences` para que no se pierda al cerrar la app.
- **Create / Update:** el mismo formulario sirve para crear o editar; en modo edición carga el ítem y el botón
  dice *Guardar cambios*. Al guardar se muestra el Toast nativo (`MethodChannel` → Kotlin).
- **Delete:** pulsación larga en la lista o basurero en el formulario → `showDialog` de confirmación → Toast.
- **Cambios sin guardar:** si sales de un formulario editado, `PopScope` pregunta *¿Descartar los cambios?*

### Reglas de negocio ([`planner_rules.dart`](lib/features/planner/application/planner_rules.dart))

Los errores aparecen bajo cada campo después del primer intento de guardar y se actualizan mientras corriges.

| Entidad | Regla | Mensaje |
|---|---|---|
| Lugar | Nombre obligatorio, máximo 30 caracteres | *Escribe un nombre para el lugar.* |
| Lugar | Nombre único (sin importar mayúsculas) | *Ya tienes un lugar llamado «Casa».* |
| Lugar | Casa, U y Trabajo solo pueden existir una vez | *Ya guardaste tu Casa («Casa»). Edítala o elige otro tipo.* |
| Lugar | Ubicación obligatoria y a más de 150 m de otro lugar guardado | *Esta ubicación ya está guardada como «Casa».* |
| Viaje | Origen y destino obligatorios y distintos | *El origen y el destino no pueden ser el mismo lugar.* |
| Viaje | Al menos un día | *Elige al menos un día.* |
| Viaje | Hora de llegada entre 06:00 y 22:00 | *Elige una hora entre 06:00 y 22:00, cuando hay servicio completo.* |
| Viaje | No repetir el mismo viaje, a la misma hora y en un mismo día | *Ya tienes este viaje a las 07:30 (L M X J V).* |

Las reglas y las pantallas del CRUD están probadas en [`test/widgets/planner_crud_test.dart`](test/widgets/planner_crud_test.dart).

### Capturas

| | | | |
|---|---|---|---|
| ![](docs/examen01/capturas/01_lista_vacia.png) Lista vacía (Read) | ![](docs/examen01/capturas/02_validacion_campos_vacios.png) Campos obligatorios | ![](docs/examen01/capturas/03_create_lugar_toast.png) Create lugar + Toast | ![](docs/examen01/capturas/04_validacion_duplicados.png) Duplicados |
| ![](docs/examen01/capturas/06_validacion_hora.png) Hora fuera de servicio | ![](docs/examen01/capturas/07_create_viaje_toast.png) Create viaje + Toast | ![](docs/examen01/capturas/08_validacion_viaje_duplicado.png) Viaje duplicado | ![](docs/examen01/capturas/09_dialogo_descartar.png) Descartar cambios |
| ![](docs/examen01/capturas/10_editar_viaje.png) Editar viaje | ![](docs/examen01/capturas/11_update_viaje_toast.png) Update + Toast | ![](docs/examen01/capturas/12_editar_lugar.png) Editar lugar | ![](docs/examen01/capturas/13_update_lugar_toast.png) Update lugar + Toast |
| ![](docs/examen01/capturas/14_dialogo_eliminar_viaje.png) Confirmar eliminación | ![](docs/examen01/capturas/15_delete_viaje_toast.png) Delete viaje + Toast | ![](docs/examen01/capturas/16_dialogo_eliminar_lugar.png) Eliminar lugar | ![](docs/examen01/capturas/17_delete_lugar_toast.png) Delete lugar + Toast |

## Ejecutar

```bash
flutter pub get
flutter run            # o: flutter build apk --release
flutter test
```

`lib/firebase_options.dart` no se sube al repositorio (contiene la configuración de Firebase).
Para compilar, genéralo con `flutterfire configure`.

## Más documentación

- [Arquitectura](docs/ARCHITECTURE.md) · [Investigación](docs/RESEARCH.md) · [Diseño](DESIGN.md) · [Producto](PRODUCT.md)
