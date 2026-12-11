# Protocolo del EnergyFort AX18

Referencia técnica del protocolo de configuración (USB VID `0x514C`, PID `0x8851`; la app del fabricante también acepta `0x8850`). Código: `Sources/AX18Core/Protocol.swift`.

**Método:** análisis estático con `otool`, `nm` y `strings` de `MINI_KEYBOARD.app`. La app del fabricante nunca se ejecutó. SHA-256 del bundle: `12fd850873119f5a91a8b1413cb90b78bf51e0993dcc17131a82334c4ce99597`.

## Transporte

- Interfaz HID con *primary usage page* `0xFF00` (usage 1). La interfaz de teclado (usage page 1 / usage 6) es otra, independiente.
- Reportes de salida de 65 bytes; el primero es el report id `0x03` (hidapi en macOS pasa el byte de id a `IOHIDDeviceSetReport`).
- La app del fabricante abre la interfaz enumerada con `interface_number` 0.

## Interfaz HID (descriptor)

- El descriptor de la interfaz de proveedor declara el report id 3 con 64 bytes de entrada y 64 de salida.
- El usage máximo de la colección consumer es `0x02FF`; nuestra herramienta limita `media:` a `0x0001`–`0x02FF`.
- No se encontró ningún comando para borrar un slot: los botones de borrar de la app del fabricante solo reinician su estado local.
- Nuestra herramienta acepta únicamente el PID `0x8851` (el `0x8850` queda descartado hasta verificarlo) y, antes de escribir, exige que la consulta responda `03 FB` con 3 teclas y 1 perilla.

## Consulta

Enviar `03 FB FB FB` (resto en cero). Respuesta (input report):

| Byte | Significado |
|---|---|
| `[2]` | número de teclas |
| `[3]` | número de perillas |
| `[4]` | se lee, significado desconocido |

Nuestro AX18 respondió `03 FB 03 01`. La app del fabricante asocia (teclas, perillas) a una disposición; (3, 1) = «3add1».

## Registro de asignación

50 bytes justo después del report id.

| Offset | Valor |
|---|---|
| `rec[0]` | `0xFD` |
| `rec[1]` | id físico de la tecla |
| `rec[2]` | capa 1–3 |
| `rec[3]` | tipo: 1 teclado, 2 media/consumer, 3 mouse, 8 LED (la UI del fabricante también tiene el tipo 5, sin decodificar) |
| `rec[4..8]` | 0 |
| `rec[9]` | número de entradas |
| `rec[10…]` | entradas (ver abajo) |

Entradas por tipo:

| Tipo | Entradas |
|---|---|
| Teclado | Pares (byte de modificadores, usage HID de teclado) por paso; máximo 20 por tamaño. |
| Media | `rec[10]` = byte bajo del usage, `rec[11]` = byte alto; `rec[9]` = 2 (como hace la app del fabricante). |
| Mouse | `rec[9]` = 1; `rec[10]` = modificador (1 ctrl, 2 shift, 4 alt; solo con rueda); `rec[11]` = botones (1 izq., 2 der., 4 central); `rec[14]` = rueda (`0x01` arriba, `0xFF` abajo). |

### Ids físicos (modelo 3+1)

| Control | Id |
|---|---|
| Teclas 1, 2, 3 | 1, 2, 3 |
| Perilla, giro izquierda | 16 (`0x10`) |
| Perilla, presionar | 17 (`0x11`) |
| Perilla, giro derecha | 18 (`0x12`) |

Los ids de la perilla provienen de los ids del `QButtonGroup` de la app del fabricante (widgets mostrados por `Widget::Set_Keyboard_3add1`).

### Bits de modificadores

| Bit | Tecla | Bit | Tecla |
|---|---|---|---|
| `0x01` | LCtrl | `0x10` | RCtrl |
| `0x02` | LShift | `0x20` | RShift |
| `0x04` | LAlt | `0x40` | RAlt |
| `0x08` | LGUI (⌘) | `0x80` | RGUI |

## Registro de LED

| Offset | Valor |
|---|---|
| `rec[0]` | `0xFE` |
| `rec[1]` | `0xB0` |
| `rec[2]` | capa |
| `rec[3]` | 8 |
| `rec[9]` | 1 |
| `rec[11]` | `(color << 4) \| modo` |

Colores: 1 rojo, 2 naranja, 3 amarillo, 4 verde, 5 cian, 6 azul, 7 morado. Modos 0–5 (etiquetas del fabricante «LED Mode0..5»). Si no se elige color, la app del fabricante usa 5.

Comportamiento de cada modo, observado en un AX18 real (no oficial; el firmware puede variar):

| Modo | Observado |
|---|---|
| 0 | Apagado (supuesto; las teclas quedan sin luz). |
| 1 | Al pulsar: la tecla se enciende al pulsarla. |
| 2 | Al pulsar: mismo comportamiento observado que el 1. |
| 3 | Al pulsar + respira: se enciende al pulsar y parece «respirar». |
| 4 | Fijo, color: siempre encendida con el color elegido. |
| 5 | Fijo, blanco: siempre encendida en blanco (el color se ignora). |

La perilla no tiene luz en ningún modo.

## Secuencia de escritura por capa

1. Por cada slot modificado, en orden ascendente (el LED es el slot 0), enviar su registro.
2. Enviar `03 FD FE FF` (guardar) y esperar 1 s.

Nuestra herramienta separa los envíos por 10 ms.

## Ejemplos (primeros bytes completos)

| Acción | Reporte |
|---|---|
| ⌘C en tecla 1, capa 1 | `03 FD 01 01 01 00 00 00 00 00 01 08 06` |
| Vol− en perilla izquierda, capa 2 | `03 FD 10 02 02 00 00 00 00 00 02 EA 00` |
| Clic derecho en perilla (presionar), capa 1 | `03 FD 11 01 03 00 00 00 00 00 01 00 02` |
| LED modo 2, azul, capa 1 | `03 FE B0 01 08 00 00 00 00 00 01 00 62` |

## Cambio de capa

No se encontró ningún comando para cambiar la capa activa del teclado. El `SendLayer` de la app del fabricante solo cambia su propia pantalla (no envía nada al dispositivo), y `Select_PHY_Key_Layer` solo elige la capa que se está editando. En el AX18 del autor el teclado siempre se comporta como capa 1 y no se conoce un interruptor físico de capa, así que las asignaciones de las capas 2 y 3 podrían no usarse nunca. Por eso el modo PERFILES cambia de perfil por software.

## Puente del modo perfiles

En modo PERFILES la app escribe los mismos registros de teclado (tipo 1, un paso, sin modificadores) en las 3 capas, de modo que cada control envía una tecla de función que la app captura como atajo global:

| Control | Id físico | Tecla | Usage HID |
|---|---|---|---|
| Tecla 1 | 1 | F13 | `0x68` |
| Tecla 2 | 2 | F16 | `0x6B` |
| Tecla 3 | 3 | F17 | `0x6C` |
| Perilla, giro izquierda | 16 | F18 | `0x6D` |
| Perilla, presionar | 17 | F19 | `0x6E` |
| Perilla, giro derecha | 18 | F20 | `0x6F` |

Se omiten F14 y F15 (macOS los usa para el brillo de pantalla) y F21–F24 (no tienen código de tecla en macOS). El LED del modo perfiles se escribe como en [Registro de LED](#registro-de-led).

Ejemplo, tecla 1 en la capa 1 (F13): `03 FD 01 01 01 00 00 00 00 00 01 00 68`.

## Procedencia

| Hecho | Función de la app del fabricante |
|---|---|
| Bucle de 3 capas × 60 slots, paso de 50 bytes, guardar + `QThread::sleep(1)` | `Widget::HID_write` |
| Consulta `FB` | `Widget::Read_KeyBoard_KeyNum` |
| Bytes de cabecera `FD` / tecla / capa | `Widget::on_changeButtonGroup` |
| Entradas por tipo | `SetBasicKey`, `SetFunKey`, `SetMulKey`, `SetMousePage`, `SetRgb_Led_Key` |
| Tipos 1, 2, 8, 3, 5 según la pestaña | `on_tabWidget_currentChanged` |
| VID `0x514C`, PIDs `0x8850` / `0x8851`, interfaz 0 | `Widget::timeoutSlot` |
| Tabla de códigos (usages HID estándar, incluye F13–F24), copiada con `memcpy` a `Widget+0xFF0` (0xDB bytes) | inicialización de `Widget` |
