# RetroDeck TV

**Juega en Android TV y usa el teléfono como mando.** Envía tus juegos y carátulas por la red local, guarda partidas y conecta hasta ocho mandos a una sala.

[Descargar el APK](https://github.com/PabuUwU/RetroDeckTV/releases/latest/download/RetroDeckTV.apk) · [Notas de versión](https://github.com/PabuUwU/RetroDeckTV/releases/latest) · [Reportar un problema](https://github.com/PabuUwU/RetroDeckTV/issues)

## Instalación

| Dispositivo | Cómo instalar |
| --- | --- |
| Android TV, Google TV o dispositivo Android compatible | Abre [Downloader de AFTVnews](https://www.aftvnews.com/downloader/), escribe **[6109107](https://aftv.news/6109107)** y pulsa Go. Comprueba que el destino sea este repositorio. |
| Teléfono Android | Descarga el [mismo APK universal](https://github.com/PabuUwU/RetroDeckTV/releases/latest/download/RetroDeckTV.apk) e instálalo. |

Se necesita Android 7 o posterior en ARMv7, ARM64 o x86-64. Si Android pide autorización para instalar, comprueba primero el origen y confirma con el instalador del sistema. La edición pública usa el paquete `dev.retrodecktv.stable`. Puede coexistir con el prototipo 0.2 sin compartir su biblioteca ni sus partidas. Cierra la otra edición antes de abrir una sala.

Para instalar versiones posteriores abre **Actualizaciones → Buscar actualización** en la pantalla inicial del móvil o de la TV. La app consulta la versión estable de GitHub. Si aceptas la descarga, verifica tamaño, SHA-256, paquete, versión y firma antes de abrir el instalador de Android. También puedes reutilizar el código de Downloader.

Huella SHA-256 del certificado de distribución

```text
1a785c3a41f046f42626aaa1326ff11369ed042d78fdc8ce39009e105f02981d
```

**Trae tus propios juegos.** No se incluyen ROM, BIOS, claves ni núcleos de emulación. Al abrir por primera vez un sistema, la TV necesita Internet para obtener su núcleo desde [Libretro](https://buildbot.libretro.com/nightly/android/latest/). Verifica su firma y conserva una copia privada para usarla sin conexión. Si falla la verificación, la app no lo ejecutará. Cada núcleo conserva su propia licencia, incluidas las [restricciones comerciales de Snes9x](https://docs.libretro.com/library/snes9x/).

## Desde el teléfono

1. Abre la app en ambos dispositivos. Verifica la IP detectada e introduce el PIN actual de la TV. El primer mando, J1, administra la biblioteca.
2. En **Biblioteca → Enviar ROM** selecciona un archivo o hasta doce a la vez. Se admite una ROM por ZIP y un ZIP anidado. La app reconoce una imagen de portada dentro del ZIP. Los originales se conservan en el móvil.
3. Pulsa una ficha para mostrarla en la TV o su botón de reproducción para iniciar el juego. Las flechas izquierda y derecha del mando físico de la TV cambian de título. Usa el menú de tres puntos para editar el título, marcar favoritos, cambiar o quitar la portada y eliminar el juego de la TV.
4. El icono de vibración del mando controla la respuesta táctil y recuerda la elección. El teléfono respeta los ajustes de Android.
5. Si se pierde J1 durante el juego, la TV pausa la partida hasta una nueva vinculación. Desde ☰ puedes abrir Ajustes de control y configurar el tamaño, la altura, la distancia al centro, A/B, los ritmos de vibración y la guía de voz. Cada teléfono recuerda un perfil por sistema. La guía necesita una voz local en español.
6. La vibración por botón se distingue mejor al pulsar de a uno. A da un toque corto, B dos, X uno largo e Y uno largo y otro corto. La cruceta da pulsos leves. Las vibraciones superpuestas pueden cortarse. Para identificar una combinación usa la guía de voz. Los ajustes del sistema y el motor de cada teléfono condicionan el resultado.

## Menú en juego

El administrador puede pausar, reanudar, reiniciar y salir. Abre ☰ para gestionar una ranura manual y otra automática por juego. La automática se escribe al salir normalmente del juego o al pasar la TV a segundo plano. Para volver a ella inicia el juego y elige **Cargar automático**. El núcleo debe admitir estados de hasta 32 MiB. Si se corta la corriente o Android termina el proceso, el último avance puede perderse. La memoria de cartucho expuesta por el núcleo se copia cada minuto y al salir, y se recupera al abrir.

Para exportar pulsa **Guardar estado → Exportar estado manual** y elige un destino en Android. Para importar un archivo .rds elige **Importar guardado** con el mismo juego abierto. La transferencia pausa el juego y reserva J1 durante cinco minutos. Solo se aceptan estados firmados con la clave local de la instalación de esa TV, para el mismo archivo y un núcleo compatible. Borrar los datos de la TV o desinstalar sin conservarlos elimina la clave. La importación cambia la partida activa y conserva la ranura manual previa hasta que vuelvas a guardar.

Trucos envía un código al núcleo o desactiva el anterior. El formato y el efecto varían según el núcleo, que no confirma si lo aplicó. Administrar caché limpia archivos temporales de transferencia e imágenes en memoria del móvil y conserva el catálogo y las partidas.

## Sistemas

| Sistema | Archivos | Núcleo |
| --- | --- | --- |
| NES | .nes | Nestopia |
| SNES | .sfc, .smc | Snes9x |
| Game Boy y Color | .gb, .gbc | Gambatte |
| Game Boy Advance | .gba | mGBA |
| N64 | .z64, .n64, .v64 | Mupen64Plus-Next GLES3 |
| DS | .nds | DeSmuME 2015 |
| 3DS | .3ds, .cci, .cxi, .3dsx compatibles y sin cifrar | Citra, experimental, solo 64 bits |

La sala admite ocho conexiones independientes. El puente transmite ocho máscaras de botones más el número de la plaza más alta. Snes9x usa dos mandos normales, un Multitap desde J3 y dos desde J6. Se recomienda conectar todos antes de arrancar. Mupen64Plus usa cuatro puertos y Nestopia consulta hasta cuatro según el juego. GB, GBA, DS y 3DS reciben un mando por instancia. No se simulan cables de enlace. Cada juego determina cuántos jugadores pueden participar. La sala llena no cambia el número de jugadores que admite la ROM. En DS el recuadro central representa la pantalla táctil inferior. En N64 la cruceta envía direcciones al stick, sin graduación de intensidad. Las capacidades gráficas y la RAM de la TV pueden limitar la emulación. El sistema se identifica por extensión y se hacen comprobaciones básicas de cabecera. No se incluyen ROM, claves ni BIOS.

## Compilar en Windows

Usamos Flutter 3.41.9, Dart 3.11.5, PowerShell 7, JDK 21, Android SDK 36 y NDK 28.2.13676358. El script obtiene una cabecera libretro.h de una revisión fija y valida su SHA-256. Solo compila el puente JNI. Flutter genera los lanzadores de Gradle en la primera compilación.

```powershell
flutter pub get
./tool/build-bridge.ps1
flutter analyze
flutter test
flutter build apk --debug
```

Para publicar una bifurcación usa una clave propia con alias `retrodeck`. Define `RETRO_STORE` con la ruta al almacén y `RETRO_PASS` con su contraseña mediante un gestor de secretos. Cambia el identificador del paquete y el origen de actualizaciones en Updates.kt y updates.dart. Conserva la atribución del proyecto original. Compila con `flutter build apk --release`.

Para cada publicación oficial incrementa la versión y el código en pubspec.yaml, conserva la firma y adjunta el archivo con el nombre exacto `RetroDeckTV.apk` a una versión estable de GitHub con etiqueta `vX.Y.Z`. El enlace permanente de Downloader seguirá apuntando a la versión más reciente.

## Red y persistencia

La búsqueda usa UDP 47321. El control usa WSS y el catálogo HTTPS en el mismo puerto TCP. Cada arranque del proceso genera un certificado local. El móvil confía en el primer certificado de la conexión y exige ese mismo certificado en las transferencias. No hay autoridad externa que verifique la identidad inicial. Utiliza una red privada de confianza y verifica la IP en la pantalla. J1 recibe una autorización temporal para editar. Mientras Android abre el selector, se reserva su plaza durante cinco minutos y se renueva la autorización al volver. El PIN cambia al vincular un jugador.

La TV escribe primero en un archivo temporal, valida el tamaño, la cabecera y el SHA-256, y actualiza el índice privado `library.json`. Las importaciones repetidas se detectan por contenido. Al iniciar sin índice se reconoce la antigua ficha local `game.sfc`.

Con un emulador de Android TV y un teléfono USB se puede utilizar la IP 127.0.0.1 con `adb -s ID_EMULADOR forward tcp:47321 tcp:47321` y `adb -s ID_MOVIL reverse tcp:47321 tcp:47321`. Retira los puentes al volver a una TV física.

## Pruebas de integración

El punto de entrada de desarrollo `tool/lab.dart` es exclusivo para un AVD de TV aislado con datos desechables. Crea ocho clientes WSS locales con PIN rotativo y comprueba las lecturas de los puertos en el núcleo. Usa copias privadas de prueba en files con nombres game.sfc, race.z64, dual.nds, eight.nes, advance.gba y boy.gb. Se omiten archivos ausentes. Sobrescribe los estados de estas copias. Compila con `flutter build apk --debug --target-platform android-x64 --no-pub -t tool/lab.dart` y consulta los mensajes LAB de logcat. Recompila con lib/main.dart para uso normal. El binario de prueba no se distribuye.

En pruebas del prototipo en el AVD se observaron ocho máscaras distintas en un fotograma de Snes9x y cuatro en Mario Kart 64. Se validaron pausa, guardado manual, reinicio, carga, transferencia de ida y vuelta y creación de estado automático en los seis núcleos probados. Esta prueba verifica los puertos que lee el núcleo. Para verificar una partida de ocho personas hace falta un juego de ocho jugadores.

`tool/bench.cpp` mide DeSmuME 2015 sin superficie de vídeo ni salida de audio. En la TCL ARMv7 se midieron 30,3 fotogramas emulados/s con intérprete y 50,6 con JIT con un salto de cuadro de cada dos. La app usa JIT en ARM de 32 bits. SurfaceFlinger registró unas 22 presentaciones/s en el menú de DS en la TV física. No es una medición de niveles en juego.

Referencias para los controles

- [Posición de botones y cruceta de EmulatorJS](https://emulatorjs.org/docs4devs/virtual-gamepad-settings/)
- [Ajuste de controles táctiles de PPSSPP](https://www.ppsspp.org/docs/settings/controls/)
- [Diseño de vibraciones en Android](https://developer.android.com/develop/ui/views/haptics/haptics-principles)
- [Puertos y opciones de Mupen64Plus-Next](https://docs.libretro.com/library/mupen64plus/)

## Licencia y créditos

**RetroDeck TV by PabuUwU — https://github.com/PabuUwU/RetroDeckTV**

La [licencia de atribución de RetroDeck TV](LICENSE) permite uso personal y comercial, modificación y redistribución del código propio. Al compartirlo o publicar un servicio derivado, conserva la licencia y da crédito con el enlace original en un lugar accesible. Consulta los [avisos de terceros](THIRD_PARTY.md). El diseño de la instalación con Downloader toma como referencia [SmartTube](https://github.com/yuliskov/SmartTube).
