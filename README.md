<p align="center"><img src="assets/logo.png" alt="Logo de AX18 Controller" width="128"></p>

# AX18 Controller for Mac

Herramienta local para macOS que programa el mini teclado macro **EnergyFort AX18** (3 teclas + 1 perilla giratoria, USB VID `0x514C`, PID `0x8851`; la herramienta acepta solo ese PID). Incluye una app SwiftUI, **AX18 Controller** (bundle `dist/AX18 Controller.app`), y una CLI, `ax18`. La carpeta de datos guardados sigue siendo `~/Library/Application Support/AX18 Control`. En el modo CAPAS las asignaciones se guardan en el propio teclado, así que no hace falta que ningún software siga corriendo después de programarlo. El modo PERFILES (ver [Modo PERFILES](#modo-perfiles)) es la excepción: necesita la app abierta y el permiso de Accesibilidad.

## Descargar e instalar

Descarga la última versión desde [Releases](https://github.com/pabhoz/AX18-Controller-for-Mac/releases/latest). La app no está notarizada por Apple, así que la primera apertura requiere pulsar «Abrir igualmente» en Ajustes del Sistema › Privacidad y seguridad. Guía paso a paso: [`docs/INSTALL.md`](docs/INSTALL.md).

## Capturas

![Panel multimedia](docs/images/media.png)

Perilla (giro derecho) con el panel Multimedia: Vol +.

![Macro en la tecla 3](docs/images/keys.png)

Tecla 3 con una macro de 6 pasos (⌘ espacio, t, e, r, m, ⏎) que abre Terminal.

![Panel LED](docs/images/led.png)

Capa 2 con atajos de deshacer/zoom y el panel LED con la lista de modos con nombre (modo 1, «Al pulsar», morado).

![Registro USB](docs/images/log.png)

MODO PRUEBA: el registro USB muestra los bytes de cada capa sin enviarlos.

![Modo PERFILES](docs/images/perfiles.png)

Modo PERFILES: el perfil «Edición» (2 de 3) en el carril de perfiles.

## Por qué existe

El manual pide instalar la app del fabricante, `MINI_KEYBOARD.app`. Antes de usarla la auditamos de forma estática (nunca se ejecutó):

- No está firmada y es solo `x86_64` (Qt 5.12 con hidapi 0.12 incluido).
- Su binario importa únicamente hidapi (`hid_enumerate`, `hid_open_path`, `hid_write`, `hid_read`, `hid_close`), libc básica y clases GUI de Qt.
- No hay red, ejecución de procesos, acceso a archivos ni a ajustes, persistencia, llavero ni *event taps*.
- Aun así, en lugar de depender de ella, reconstruimos su protocolo a partir del desensamblado y escribimos esta herramienta. Referencia técnica: [`docs/PROTOCOL.md`](docs/PROTOCOL.md).

## Requisitos

- macOS 13 o superior.
- Command Line Tools con Swift 6 (no se requiere Xcode).
- Las Command Line Tools no traen XCTest ni los plugins de macros de swift-testing / SwiftUI. Por eso las pruebas son un ejecutable normal (`ax18-checks`) y la app evita `@State`.

## Compilar y ejecutar

```sh
./scripts/build-app.sh
```

Genera `dist/AX18 Controller.app` (binario universal, firma ad-hoc, solo para uso local) y `dist/ax18`.

Para preparar una versión publicable:

```sh
VERSION=0.2.0 ./scripts/package-release.sh
```

Compila la app universal, ejecuta `ax18-checks` y deja en `dist/` los dos zips y `SHA256SUMS.txt`.

Desarrollo:

```sh
swift run AX18Control
swift run ax18 info
```

## Usar la app

- **Modo:** los chips **CAPAS / PERFILES** de la parte superior de la ventana eligen cómo se usa el teclado (ver [Modo PERFILES](#modo-perfiles)).
- **Carriles de capa:** CAPA 01 / 02 / 03.
- **Editar un control:** haz clic en una tecla, en su callout o en la perilla. Un control sin acción muestra «Sin cambiar» en el callout. En la perilla, el tercio izquierdo es *girar a la izquierda*, el centro es *presionar* y el tercio derecho es *girar a la derecha*.
- **Pestañas del editor:**
  - **TECLA:** captura una combinación (Esc cancela la captura; para asignar Escape, pon `"esc"` en un perfil importado; las teclas no soportadas muestran una pista). **+ PASO** agrega pasos para macros (hasta 20). Los chips de modificadores actúan sobre el último paso. macOS se queda con algunos atajos del sistema (⌘⇧3/4/5…) antes de que la captura los vea; para esos, usa el campo **«o escribe: cmd+shift+4»**: **USAR** reemplaza la acción y **+** agrega un paso. Acepta la sintaxis de acciones (ver [Formato del perfil JSON](#formato-del-perfil-json)), macros separadas por comas (`cmd+space, t, enter`) y `media:` / `mouse:`.
  - **MEDIA:** teclas multimedia.
  - **MOUSE:** clics y rueda.
- **LED:** botón al final del carril (modo 0–5, 7 colores). El panel lista los modos como «N · NOMBRE» en una sola columna (significados en [Modos de LED](#modos-de-led)). «NO CAMBIAR LA LUZ» deja el LED como esté; el perfil inicial de la primera ejecución tampoco toca el LED.
- **Sin asignar = no cambiar:** no se decodificó ningún comando para borrar un slot (los botones de borrar del fabricante solo ponen en cero su copia en memoria). Por eso un control sin acción nunca se envía y conserva lo que el teclado ya tenga. El botón del editor es «NO CAMBIAR ESTA TECLA».
- **MODO PRUEBA:** muestra los bytes en «REGISTRO USB» sin enviarlos.
- **ESCRIBIR:** reescribe solo las capas con slots pendientes (todos los registros asignados de esas capas, más el guardado), ~1 s por capa. «N cambios sin escribir» cuenta solo los slots/LED asignados cuyo valor difiere de lo último que escribió esta app (guardado por slot en `~/Library/Application Support/AX18 Control/written.json`). Si no hay nada pendiente: «✓ el teclado tiene todo lo asignado».
- **Seguridad al escribir:** antes de cualquier escritura (app y `ax18 write`) la herramienta consulta el teclado y se niega a escribir salvo que reporte 3 teclas + 1 perilla; la respuesta debe empezar con `03 FB`. La consulta enviada al conectar queda en REGISTRO USB; las líneas TX se registran solo después de que IOKit acepta cada reporte. Todo el I/O del dispositivo corre en una única cola serial.
- **Perfil:** se guarda solo en `~/Library/Application Support/AX18 Control/profile.json`, y solo si al recargarlo resulta idéntico. Si no se puede leer, se renombra a `profile.ilegible-<fecha>.json`, la app arranca con un perfil vacío y muestra un error (nunca recurre en silencio al perfil de ejemplo). Importar / exportar JSON con ⌘O / ⌘E; escribir con ⌘⏎.
- **Permisos:** no requiere permiso de Input Monitoring, porque la interfaz de configuración es la página de proveedor `0xFF00`.

### Modo PERFILES

El AX18 tiene 3 capas de hardware, pero no se decodificó ningún comando para cambiar la capa activa (el `SendLayer` de la app del fabricante solo cambia su propia pantalla). En el AX18 del autor el teclado siempre se comporta como capa 1 y no se conoce un interruptor físico de capa, así que los slots de las capas 2 y 3 podrían no usarse nunca. El modo PERFILES evita el problema cambiando de perfil por software.

**Cómo funciona.** **PROGRAMAR ▸** escribe una sola vez un «puente» en las 3 capas de hardware: tecla 1→F13, tecla 2→F16, tecla 3→F17, perilla izquierda→F18, perilla presionar→F19, perilla derecha→F20 (se omiten F14 y F15 porque macOS los usa para el brillo de pantalla; F21–F24 no tienen código de tecla en macOS), más el LED del modo perfiles (un solo LED para todos los perfiles). La app registra esas teclas como atajos globales (Carbon: sin permisos, y las demás apps nunca las ven) y ejecuta la acción del perfil activo con eventos del sistema, lo que requiere el permiso de **Accesibilidad**. Detalle de los bytes: [`docs/PROTOCOL.md`](docs/PROTOCOL.md#puente-del-modo-perfiles).

**Perfiles.** Tienen nombre, hasta 12. El carril de la izquierda los muestra (**+** agrega uno) y la barra superior tiene el campo de nombre, **DUPLICAR** y **BORRAR**. Se guardan en `~/Library/Application Support/AX18 Control/perfiles.json`, con la misma sintaxis de acciones que los perfiles de capa:

```json
{ "enabled": true, "active": 0,
  "led": { "mode": 4, "color": "cyan" },
  "profiles": [ { "name": "Música", "keys": { "key1": "media:prev" } } ] }
```

La primera vez que cambias a PERFILES, las capas actuales que tengan asignaciones se convierten en perfiles llamados «Capa N».

**Cambiar de perfil.** Mantén presionada la perilla ~0,6 s para pasar al siguiente perfil; un aviso en pantalla (HUD) muestra el nombre y «Perfil N de M». Una pulsación corta sigue haciendo la acción de perilla presionada. También puedes cambiar desde el ícono de la barra de menús, que muestra el nombre del perfil activo, lista los perfiles y ofrece «Abrir AX18 Controller» y «Salir». Cambiar de perfil es instantáneo y no escribe al teclado.

**Requisitos y límites.**

- La app debe seguir abierta: con la ventana cerrada sigue corriendo en la barra de menús (solo en modo perfiles). Sin la app, los controles programados no hacen nada.
- Requiere el permiso de Accesibilidad. Como la app tiene firma ad-hoc (no notarizada), **cada versión nueva necesita el permiso otra vez**: en Ajustes del Sistema › Privacidad y seguridad › Accesibilidad, quita AX18 Controller con «−» y agrégalo de nuevo (o apaga y enciende el interruptor). Si falta, la app muestra «DAR PERMISO».
- Multimedia «Stop» no tiene equivalente en Mac en este modo; calculadora, correo, «mi equipo» y reproductor abren Calculadora, Mail, Finder y Música; atrás / adelante / recargar / inicio pasan a ⌘[ ⌘] ⌘R ⌘⇧H.
- F13 y F16–F20 sin modificadores no se pueden usar como acciones en modo perfiles.
- Si mantienes un modificador del teclado del Mac (p. ej. ⌘) mientras usas el pad, esa tecla del pad no se detecta.

**Volver a CAPAS.** Elige CAPAS y pulsa ESCRIBIR. Si algún control sigue enviando F13–F20 (no asignado en el perfil de capa), la app avisa «N controles aún envían F13–F20».

**Importar / exportar.** En modo PERFILES, exportar escribe la biblioteca de perfiles (`ax18-perfiles.json`); importar detecta cualquiera de los dos formatos.

### Modo captura

Al lanzar el ejecutable con `-AX18Screenshot media|keys|led|log|perfiles` se abre un perfil de demostración; nunca guarda a disco ni escribe al teclado (el modo `log` solo usa MODO PRUEBA). Se usó para generar las imágenes de este README, por ejemplo:

```sh
"dist/AX18 Controller.app/Contents/MacOS/AX18Control" -AX18Screenshot keys
```

## CLI

| Comando | Qué hace |
|---|---|
| `ax18 info` | Consulta el teclado (número de teclas y perillas). |
| `ax18 dump <perfil.json> [--layer N]` | Muestra los bytes que se enviarían, sin escribir. |
| `ax18 write <perfil.json> [--layer N]` | Verifica el teclado, escribe el perfil (o una capa) e imprime cada reporte tras enviarlo. |
| `ax18 keys` | Lista todas las teclas y nombres soportados. |

`--layer` exige 1, 2 o 3. Las opciones mal formadas o desconocidas son error (nunca se cae a escribir todas las capas).

## Formato del perfil JSON

Ejemplo completo en [`examples/perfil-ejemplo.json`](examples/perfil-ejemplo.json).

```json
{ "layers": [
  { "keys": { "key1": "cmd+c", "key2": "cmd+v", "key3": ["cmd+space", "t", "e", "r", "m", "enter"],
              "knob_left": "media:voldown", "knob_press": "media:mute", "knob_right": "media:volup" } },
  { "keys": { "knob_press": "mouse:left" } },
  {}
] }
```

**Controles:** `key1`, `key2`, `key3`, `knob_left`, `knob_press`, `knob_right`.

**Sintaxis de acciones:**

| Tipo | Sintaxis |
|---|---|
| Combinación | `mod+mod+tecla`. Modificadores: `ctrl`/`control`, `shift`, `alt`/`opt`/`option`, `cmd`/`command`, y los derechos `rctrl`, `rshift`, `ralt`, `rcmd`. |
| Teclas | `a`–`z`, `0`–`9`, `f1`–`f24`, `enter`, `esc`, `backspace`, `tab`, `space`, `- = [ ] \ ; ' \` , . /`, flechas `up`/`down`/`left`/`right`, `home`, `end`, `pageup`, `pagedown`, `delete`, `insert`, teclado numérico `kp0`–`kp9`, `kpplus`, `kpminus`, `kpmul`, `kpdiv`, `kpdot`, `kpequal`, `kpenter` (no se usa `+` porque es el separador), usages crudos `0xNN` (p. ej. `shift+0x87`) y más (lista completa con `ax18 keys`). Los pasos vacíos de una macro se rechazan. |
| Macro | Arreglo JSON de combinaciones (máximo 20). |
| Media | `media:<nombre>`: `playpause next prev stop mute volup voldown brightup brightdown calculator email mycomputer mediaselect home back forward refresh`, o `media:0xNNNN` (solo `0x0001`–`0x02FF`, el rango consumer del descriptor HID del dispositivo). Se toleran espacios tras `media:` / `mouse:`. |
| Mouse | `mouse:left`, `right`, `middle`, `wheelup`, `wheeldown`, `ctrl+wheelup`, `ctrl+wheeldown`, `shift+wheelup`, `shift+wheeldown`, `alt+wheelup`, `alt+wheeldown`. |

**LED:** opcional por capa, por ejemplo `"led": { "mode": 4, "color": "blue" }`. Colores `red orange yellow green cyan blue purple`; modos 0–5. Si no pones `led`, la capa deja el LED como esté («no cambiar»). El perfil inicial y `examples/perfil-ejemplo.json` no definen LED.

### Modos de LED

Significados **observados en un AX18 real**; no son oficiales y el firmware puede variar. `ax18 keys` imprime estos mismos nombres.

| Modo | Nombre | Comportamiento observado |
|---|---|---|
| 0 | Apagado | Las teclas quedan sin luz (supuesto). |
| 1 | Al pulsar | La tecla se enciende al pulsarla. |
| 2 | Al pulsar | Mismo comportamiento observado que el modo 1. |
| 3 | Al pulsar + respira | Se enciende al pulsar y parece «respirar». |
| 4 | Fijo, color | Siempre encendida con el color elegido. |
| 5 | Fijo, blanco | Siempre encendida en blanco (el color se ignora). |

La perilla no tiene luz en ningún modo.

## Validación

- `swift run ax18-checks` — 73 comprobaciones sobre `AX18Core`.
- `swift run ax18 info` — el dispositivo real respondió `03 FB 03 01` (3 teclas, 1 perilla).

## Estructura

| Ruta | Contenido |
|---|---|
| `Sources/AX18Core` | Lógica pura: protocolo, teclas, sintaxis de acciones, perfil. |
| `Sources/AX18HID` | Transporte IOKit HID y `DeviceWatcher`. |
| `Sources/AX18Control` | App SwiftUI (diseño «1b Holograma»). |
| `Sources/ax18` | CLI. |
| `Sources/ax18-checks` | Comprobaciones automáticas. |
| `scripts/build-app.sh` | Empaqueta la app y la CLI en `dist/`. |

## Límites conocidos

- No se implementó leer la configuración actual desde el teclado (la app del fabricante tiene una rutina de lectura que no decodificamos).
- No se conoce un comando para cambiar la capa activa del teclado (ver [Cambio de capa](docs/PROTOCOL.md#cambio-de-capa)); por eso existe el modo PERFILES.
- El modo PERFILES necesita la app abierta y el permiso de Accesibilidad, que hay que volver a conceder tras cada actualización (firma ad-hoc).
- Los significados de los modos de LED son observados en un equipo real, no oficiales; el firmware puede variar (ver [Modos de LED](#modos-de-led)).
- El ícono de la app es un cuadrado a sangre; macOS 26 le aplica su propia máscara redondeada, pero en macOS 13–15 se muestra como cuadrado sin esquinas redondeadas.
- El protocolo se verificó solo con el PID `0x8851`; el `0x8850` que acepta la app del fabricante se descartó en esta herramienta hasta verificarlo.
- No existe borrado de slots: lo ya guardado en el teclado solo se sobrescribe asignando otra acción.
- El modo «macro con retardo» (tipo 5) de la app del fabricante no se decodificó.

## Licencia

GPL-3.0. Consulta [`LICENSE`](LICENSE).

## Créditos

El logo (`assets/logo.png`) y el ícono de la app (`assets/AppIcon.png`) se generaron con la generación de imágenes de OpenAI Codex a partir de un diseño elegido por el autor.

## Aviso

Proyecto independiente, sin afiliación con EnergyFort ni con el fabricante del teclado; los nombres son de sus dueños y se usan solo para identificar el hardware compatible. El protocolo se reconstruyó para interoperabilidad mediante análisis estático; el repositorio no incluye código ni binarios del fabricante. Úsalo bajo tu propio riesgo: escribir al teclado cambia su memoria (se puede reprogramar).
