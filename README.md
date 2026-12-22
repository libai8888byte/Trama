# Trama · prototipo 0.1

Chat personal de archivos para tus propios dispositivos en una red de confianza. Interfaz en español e inglés. **Versión experimental en código fuente.** Sin validación física en macOS, Windows, Android, iPhone ni iPad. Hay paquetes experimentales para Mac y Android sin firma de distribución comercial. Usa datos de prueba hasta validar la conexión, la conservación y el almacenamiento seguro en tus equipos. Conserva los originales.

[Instalar los paquetes de Mac y Android](INSTALAR.md) · [Comparativa y decisión técnica](DECISION.md) · [Pruebas y limitaciones](PRUEBAS.md) · [Vista móvil](docs/trama-390.png) · [Vista de escritorio](docs/trama-1120.png)

Las vistas son capturas del código Flutter con datos ficticios en Linux. Los nombres de los equipos solo ilustran el flujo.

## Si quieres enviar algo hoy

En LocalSend puedes usar **Enviar → engranaje de modo de envío → Múltiples destinos**. Elige los archivos una vez, toca cada ordenador y acepta en cada uno. La versión revisada conserva hasta 30 entradas recibidas por dispositivo. Si lo prioritario es un chat sincronizado y aceptas usar un servicio externo, consulta Notas privadas de Signal en la comparativa.

## Instalar para desarrollo

1. Descomprime el ZIP. Instala [Flutter](https://docs.flutter.dev/install) y las herramientas de los destinos que vayas a probar. Se usaron Flutter 3.50.4 y Dart 3.14.4 en Linux. El proyecto incluye el archivo de bloqueo de dependencias y los cuatro proyectos de plataforma.
2. Abre la carpeta que contiene `pubspec.yaml` en una terminal. La preparación inicial descarga herramientas y dependencias públicas. El intercambio en ejecución no requiere un servicio externo.

```sh
flutter doctor -v
flutter pub get
flutter analyze
flutter test
flutter devices
```

3. Para la primera prueba usa un ordenador y un teléfono físico. Ejecuta un comando de escritorio en ese ordenador y abre otra terminal para el teléfono. Sustituye DEVICE_ID por el identificador que muestra Flutter.

| Destino | Preparación | Arranque de desarrollo |
|---|---|---|
| macOS | Mac con Xcode, herramientas de línea de comandos y CocoaPods si lo pide Flutter. Autoriza la red local y el llavero. | `flutter run -d macos` |
| Windows | En Windows instala Visual Studio con desarrollo de escritorio en C++, SDK de Windows y las herramientas que pida Flutter. Habilita el modo de desarrollador si se requieren enlaces simbólicos. | `flutter run -d windows` |
| Android | Instala Android Studio, SDK y herramientas de plataforma compatibles. Configura un móvil con depuración USB autorizada. El proyecto fija target 36. | `flutter run -d DEVICE_ID` |
| iPhone o iPad | En Mac abre `ios/Runner.xcworkspace` con Xcode. Selecciona un equipo de firma y un identificador único en Runner. Revisa Keychain Sharing, activa el modo desarrollador del dispositivo y autoriza el Mac. | `flutter run -d DEVICE_ID` |

La clave de depuración de Android es solo para pruebas. La distribución requiere firma propia. Las versiones de Apple requieren perfiles y, según el canal, notarización o revisión. El APK se compila en Linux. La aplicación Flutter nativa de macOS requiere Xcode. La versión portátil de Mac usa el mismo motor con una interfaz local para el navegador.

## Configurar los cuatro equipos

1. Instala y abre Trama en cada equipo. El icono de dispositivos abre el panel en móvil. En escritorio está a la izquierda. Toca el lápiz para poner un nombre reconocible que puedas mostrar en tu red.
2. En la misma red doméstica activa **Buscar en esta red** en ambos. Espera unos segundos. Si falla, introduce en **Dirección local** la IPv4 privada que aparece bajo el nombre del otro. El puerto predeterminado es 46281. Si no se ven en sentido inverso, introduce la dirección también en el otro. En iOS puede ser necesario hacerlo así desde el principio.
3. Selecciona cada equipo en la pantalla del otro. **Compara en persona los cinco grupos completos**. Confirma en los dos solo si son idénticos. Verifica que ambos figuren en línea. Al vincular autorizas las notas y descripciones de archivos del historial común, incluidas las anteriores. Vincula solo equipos propios.
4. Para un historial de cuatro orígenes, vincula las seis parejas una vez. Si únicamente quieres enviar del teléfono a dos ordenadores bastan dos parejas. Los dos ordenadores pueden seguir abiertos simultáneamente.
5. En cada origen activa **Opciones → Historial común** para las próximas entradas que quieras consultar en todos. Se recuerda en ese equipo. Por privacidad comienza apagado. Las entradas anteriores enviadas solo a los destinos conservan su alcance.
6. En **Para** marca uno o varios equipos. Pulsa **+** para añadir fotos, vídeos u otros archivos y escribe una nota si quieres. Revisa la selección antes de enviar. Se conserva para el envío siguiente. El alcance del historial se indica bajo el cuadro de texto.
7. En destino, pulsa **Aceptar** para descargar a la biblioteca privada de Trama o **Rechazar**. Para conservar una copia externa elige **Guardar en…**. En escritorio elige carpeta. En iOS se propone exportar el lote a Archivos y en Android guardar cada documento. Son integraciones pendientes de prueba. Se puede pausar y reintentar, o rechazar para descartar los fragmentos parciales. **Retirar archivos** impide nuevas descargas en origen. No revoca copias existentes.
8. Busca por texto, archivo o equipo con la lupa. Para recuperar mensajes enviados en tu ausencia, abre la app en ambos extremos y permite que vuelvan a conectarse. Cada origen debe seguir conservando su historial. La ordenación depende del reloj de cada dispositivo.

**Ejemplo.** Desde el teléfono marca Mac y PC, deja la tableta sin marcar y activa Historial común. Los dos ordenadores podrán aceptar los archivos por separado. La tableta vinculada al teléfono verá la nota, los nombres y datos de la entrada, sin acceso a esos adjuntos. Si tampoco quieres que vea la nota, desactiva Historial común antes de enviar.

## Privacidad y funcionamiento

- Cada instalación sirve únicamente sus envíos. La detección opcional anuncia por UDP el identificador estable y el puerto. Apagarla detiene los anuncios. El servidor TLS sigue escuchando y puede mostrar alias, clave pública y certificado a conexiones locales para permitir el enlace manual. Evita usar nombres sensibles. Se admiten IPv4 privadas RFC 1918, locales de enlace y de bucle. Una VPN con direcciones privadas puede ser alcanzable.
- Las conexiones usan TLS 1.2 como mínimo. La identidad combina certificado autofirmado y clave pública Ed25519. El cliente comprueba la huella del servidor en la conexión antes de solicitar datos. El servidor pide una firma sobre un reto aleatorio y su identificador, y verifica los permisos de cada adjunto. Un cambio de clave requiere volver a vincular. La comparación manual inicial es esencial. Sin auditoría criptográfica independiente.
- Se usa el almacenamiento seguro de la plataforma para el material privado de identidad. El subdirectorio `trama-v1` en Application Support contiene `index.json`, las copias locales por SHA-256 y los parciales. Incluye alias, dirección de última conexión, claves públicas, destinos, preferencias, estados, texto, fecha, nombres, tamaños y sumas de comprobación. El índice y los contenidos **no tienen cifrado propio en reposo**. Activa el cifrado de disco y protege tu cuenta. No hay telemetría ni registro de contenidos en el código de transferencia.
- Se importan copias, sin compartir carpetas. Los ficheros recibidos necesitan consentimiento por lote. Las notas y los metadatos autorizados al emparejar se sincronizan automáticamente. Cada envío acepta hasta 40 adjuntos y 4000 caracteres. Los archivos idénticos reutilizan la copia interna. Exportar en escritorio evita sobrescribir un nombre existente. La fecha de modificación es opcional y depende del selector y del destino. No se eliminan EXIF, ubicación u otros metadatos internos. Los proveedores de fotos pueden convertir archivos.
- No se ha integrado ningún servicio de nube, relé ni alternativa por internet. Evita elegir iCloud, OneDrive u otra carpeta sincronizada si quieres mantener todo local. Un selector del sistema puede acceder a proveedores que tengas configurados. Se desactiva la copia automática de Android y se solicita excluir la biblioteca de las copias de iOS. Estos controles dependen del sistema y no cubren otros programas de respaldo ni las exportaciones.
- **Vaciar historial local** elimina la biblioteca interna de este dispositivo, incluidos los envíos todavía pendientes y los archivos aceptados. Mantiene vínculos, preferencias y cursores de sincronización. Las demás copias y las exportaciones siguen existiendo. El selector o una importación interrumpida pueden dejar temporales. Desvincula en ambos extremos para cortar la relación. No hay borrado remoto.

## Código

- `lib/main.dart` contiene la interfaz adaptable, selectores, almacenamiento seguro y exportación.
- `lib/wire.dart` contiene el transporte TLS, la identidad y los mensajes de control con longitud limitada.
- `lib/node.dart` implementa detección, consulta a cada origen, permisos, confirmaciones y transferencia por bloques de hasta 128 KiB con reanudación por posición y tres intentos.
- `lib/store.dart` gestiona copias, historial, permisos de destinatarios, deduplicación y SHA-256. El índice se reescribe mediante un temporal. Para historiales muy grandes conviene migrar a una base transaccional e indexada.
- Los proyectos nativos se generaron con Flutter. Las dependencias se identifican en `pubspec.yaml` y `pubspec.lock`. Antes de distribuir, revisa las licencias de Flutter y sus dependencias y los avisos que correspondan. No se incluye código, marca o interfaz de LocalSend.

## Reproducir los paquetes experimentales

Para Android usa Flutter 3.50.4 con las herramientas de Android y JDK 21. La variante release del prototipo usa la clave de desarrollo y no es apta para publicación en tienda. La versión portátil de Mac requiere Python 3.10 o posterior, curl y Dart 3.14.4. El script descarga los dos SDK oficiales de Dart y verifica sus hashes antes de empaquetar los motores en la primera ejecución. Usa una carpeta de compilación de confianza.

```sh
flutter pub get
flutter test
flutter build apk --release --target-platform android-arm64
python3 portable/package_mac.py
```

Los resultados están en `build/app/outputs/flutter-apk/app-release.apk` y `build/Trama-Mac.zip`. No se guardan en Git las claves de firma ni los binarios. La compilación portátil se abre en el navegador del Mac, con un servidor de control limitado a la dirección de bucle local. El enlace entre dispositivos sigue usando TLS en la LAN. Consulta [Instalar](INSTALAR.md) para conocer los límites específicos.
