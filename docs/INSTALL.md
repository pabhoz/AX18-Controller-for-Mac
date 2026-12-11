# Instalar AX18 Controller

Guía para quien solo quiere usar la app, sin compilar nada.

## Qué descargar

Desde la página de [Releases](https://github.com/pabhoz/AX18-Controller-for-Mac/releases):

| Archivo | Contenido |
|---|---|
| `AX18-Controller-0.2.0-macOS.zip` | La app (universal: Apple Silicon + Intel; macOS 13 Ventura o superior). En macOS 13–15 el ícono se ve cuadrado, sin esquinas redondeadas. |
| `ax18-cli-0.2.0-macOS.zip` | La CLI `ax18` (opcional). |
| `SHA256SUMS.txt` | Sumas de verificación. |

Para verificar la descarga:

```sh
shasum -a 256 ~/Downloads/AX18-Controller-0.2.0-macOS.zip
```

Debe coincidir con:

```
0597f12887f39d98a25934d1394b8ed112659a1add7aa629fd5b84291696e22f  AX18-Controller-0.2.0-macOS.zip
bfb582bc0bedcb5e502435faf977e00a92bfc13028f7ca6e0ac927e824e35ec7  ax18-cli-0.2.0-macOS.zip
```

## Por qué hay pasos extra

La app no viene de la App Store y no está notarizada por Apple (tiene firma ad-hoc, sin Apple Developer ID). Por eso Gatekeeper bloquea la primera apertura con un mensaje como «no se puede abrir porque Apple no puede verificar que no contenga malware» (en inglés, «Apple could not verify…»). Es lo esperado. El código fuente es público: si prefieres, compílalo tú mismo (ver [README](../README.md)).

## Pasos

1. Descarga el zip de la app desde Releases.
2. Haz doble clic para descomprimirlo (Safari puede hacerlo automáticamente).
3. Arrastra **AX18 Controller.app** a **Aplicaciones**.
4. Ábrela una vez. macOS la bloqueará: pulsa **Listo** / **Aceptar**. No pulses «Trasladar a la papelera».
5. Ve a **Ajustes del Sistema › Privacidad y seguridad**, baja hasta la sección **Seguridad**, donde dice «Se bloqueó «AX18 Controller»…», pulsa **Abrir igualmente** y autentícate (contraseña o Touch ID).
6. Confirma con **Abrir** en el siguiente diálogo.

Después se abre normalmente.

Notas:

- En macOS 15 Sequoia y posteriores, el atajo antiguo de clic con Control › Abrir ya no evita este bloqueo. En macOS 13–14 también funciona clic derecho › Abrir › Abrir.
- El botón «Abrir igualmente» aparece solo durante aproximadamente una hora después del intento bloqueado; si desaparece, vuelve a abrir la app.

### Alternativa por Terminal (usuarios avanzados)

```sh
xattr -dr com.apple.quarantine "/Applications/AX18 Controller.app"
```

Quita la marca de cuarentena de la descarga. Hazlo solo con software en el que confíes.

## Permisos

- **Modo CAPAS:** la app **no** necesita Accesibilidad ni Monitoreo de entrada (Input Monitoring): solo habla con la interfaz de configuración del teclado.
- **Modo PERFILES:** necesita el permiso de **Accesibilidad**, porque ejecuta las acciones del perfil activo con eventos del sistema. Concédelo en Ajustes del Sistema › Privacidad y seguridad › Accesibilidad (la app muestra «DAR PERMISO» si falta).
- **Tras actualizar:** como la app tiene firma ad-hoc, macOS trata cada versión como una app nueva y pierde el permiso. En Accesibilidad, quita AX18 Controller con «−» y agrégalo de nuevo (o apaga y enciende el interruptor).

No usa internet. Sus datos están en `~/Library/Application Support/AX18 Control`.

## Primer uso

Conecta el AX18 por USB. La barra superior debe mostrar «ENLAZADO / 514C:8851 / 3 TECLAS · 1 PERILLA». Consejo: prueba primero **MODO PRUEBA** para ver los bytes sin enviarlos. Escribir cambia la memoria del teclado (se puede reprogramar).

## Instalar la CLI (opcional)

```sh
mkdir -p ~/bin && mv ax18 ~/bin/
```

(o a `/usr/local/bin` con `sudo`). Si macOS la bloquea:

```sh
xattr -d com.apple.quarantine ~/bin/ax18
```

Luego prueba con `ax18 info`.

## Actualizar y desinstalar

- **Actualizar:** reemplaza la app en Aplicaciones por la nueva versión (puede que debas repetir los pasos de la primera apertura y, si usas el modo PERFILES, volver a conceder Accesibilidad; ver [Permisos](#permisos)).
- **Desinstalar:** borra la app y, si quieres, la carpeta `~/Library/Application Support/AX18 Control`.

## Problemas frecuentes

- **«SIN TECLADO»:** revisa el cable o el hub USB. Solo se admite el PID `0x8851`.
- **La app dice que el teclado reporta otra disposición:** no está soportado; no se escribe nada.
- **Compilar desde el código fuente:** ver el [README](../README.md).
