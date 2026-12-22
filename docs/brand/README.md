# Identidad visual de MuéveteUIO

North Star (DESIGN.md): **"Quito 2026: bandera, sol equinoccial y andesita"**.

## La marca

Una sola línea de ruta que dibuja el perfil del **Pichincha** y termina en una
**parada** (nodo blanco con centro rojo), bajo un **sol equinoccial** cortado
por la línea del ecuador. Se lee: *tu ruta por la ciudad andina*.

| Elemento | Color | Rol |
|---|---|---|
| Fondo | `#183E92` (azul bandera, muestreado del arte; `primary` es `#1C4396`) | Acción, confianza |
| Ruta | `#FFFFFF` | El viaje |
| Parada | `#B5141B` (rojo Quito, `secondary`) | Comunidad, destino |
| Sol | `#FFD66B` (`tertiary-container`) | Equinoccio |

Tipografía: Barlow Condensed (display y números) + Atkinson Hyperlegible
(texto). La marca no lleva letras: funciona a 48 px y en el ícono temático
monocromo de Android 13.

## Archivos

| Archivo | Origen | Uso |
|---|---|---|
| `source/icon_chatgpt.png` | ChatGPT (generación de imágenes), 1254 px | Original del ícono |
| `source/onboarding_*_gemini.jpg` | Gemini (Nano Banana), 2752×1536 | Originales de la serie |
| `icon_master_1024.png`, `icon_play_store_512.png` | Derivados | App Store / Google Play |
| `assets/images/onboarding_{ruta,avisos,lugares}.jpg` | Derivados (1440 px, JPEG 84) | Bienvenida |
| `assets/images/app_icon.png` | Derivado (180 px) | Cabecera de Perfil |
| `android/app/src/main/res/` | Derivados | Ícono adaptativo (fondo + primer plano + monocromo), íconos legacy, splash |
| `ios/Runner/Assets.xcassets/AppIcon.appiconset/` | Derivados | 15 tamaños opacos |

Los derivados se generan separando la marca del fondo plano (alfa por
distancia de color, bordes "desmezclados") y recolocándola: 74 % del ancho en
íconos cuadrados, 58 % en el primer plano adaptativo (dentro del círculo
seguro de 66 dp). Para regenerarlos: `powershell -File tool/brand_assets.ps1 -Root .` (Windows, sin dependencias).

## Prompts (para iterar la serie)

**Ícono (ChatGPT):** pictograma geométrico plano estilo señalética modernista
de metro de los años 70; una línea de ruta continua y gruesa con remates
redondeados que dibuja el Pichincha y termina en un nodo de parada; medio sol
equinoccial detrás cortado por una línea horizontal; máximo 3 colores planos
con la paleta exacta de arriba; marca en el 60 % central; prohibido:
degradados, sombras, 3D, texto, pines de mapa, globos, buses literales,
paletas morado/turquesa.

**Ilustraciones (Gemini, Nano Banana):** afiche de viaje modernista en
serigrafía/risografía, planos de color recortados, registro levemente
desfasado, grano muy sutil, horizonte bajo, mucho aire; inspiración en
carteles de transporte de mediados del siglo XX y azulejos quiteños.
Paleta estricta: `#1C4396`, `#DCE4FA`, `#B5141B`, `#FFD66B`, `#5B6470`,
`#F7F8FB`. Pasajeros sólo en silueta, sin rostros (regla de PRODUCT.md:
reportes sin personas identificables). Sin texto ni logotipos. Para las
páginas 2 y 3 se pidió "exactamente el mismo estilo, paleta, trazo y encuadre"
en la misma conversación para que la serie sea coherente.

1. *Llega a tu destino en bus*: bus articulado genérico, Pichincha, casas del
   Centro Histórico, línea de ruta con nodos.
2. *Avisa y entérate*: parada con pasajeros en silueta y tres señales
   (megáfono rojo, reloj de arena amarillo, desvío azul).
3. *Tu tarifa, tus lugares*: casa, universidad y oficina unidas por la ruta;
   estudiante de espaldas con mochila.

## Reglas de uso

- La marca siempre sobre el azul de fondo o sobre blanco; nunca sobre fotos.
- No recolorear la parada: el rojo es "comunidad" (The Flag Roles Rule).
- Las ilustraciones son decorativas (`excludeFromSemantics`): el título de
  cada pantalla dice lo mismo para TalkBack/VoiceOver.
