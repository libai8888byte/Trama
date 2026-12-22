# Trama 0.1 para Mac y Android

Versión experimental para una red privada. Los dos paquetes usan el mismo protocolo y el mismo código Dart para la transferencia. No hace falta instalar Flutter, Dart, Java ni un servidor. Elige archivos de prueba y conserva los originales.

## Mac

1. Descarga **Trama-Mac.zip** y ábrelo con Utilidad de Compresión de macOS. Mueve **Trama.app** a Aplicaciones. El paquete incluye los motores para Mac con chip de Apple e Intel. Se ha fijado macOS 13 o posterior.
2. Haz doble clic. Esta versión no está firmada con Developer ID ni notarizada. macOS puede bloquearla. Si conoces el origen y has verificado la descarga, usa la opción individual de **Ajustes del Sistema → Privacidad y seguridad → Abrir igualmente** si aparece. No desactives Gatekeeper. Si el sistema avisa de que contiene software malicioso o está dañada, detente.
3. Se abrirá una pestaña en el navegador predeterminado. La interfaz solo escucha en la dirección interna del Mac, 127.0.0.1, con un puerto aleatorio. No compartas la URL de sesión. Autoriza el acceso a red local y conexiones entrantes solo en tu red de confianza.
4. Pulsa **Salir** para detener Trama. Si solo se cierra la pestaña, el proceso puede seguir activo unos minutos. Tras cinco minutos sin comunicación con la interfaz y sin transferencias activas, se programa el cierre automático. Si la pestaña queda suspendida, quizá debas reabrir la aplicación.

La versión portátil usa el selector de archivos y de carpetas de macOS mediante AppleScript. La interfaz de escritorio Flutter sigue en el código fuente como otra opción que requiere Xcode. No abras las dos versiones al mismo tiempo. No comparten biblioteca ni identidad.

## Android

1. Copia **Trama-Android-arm64.apk** al teléfono por USB o descárgalo desde este chat. Requiere Android 7.0 o posterior y sistema ARM de 64 bits. No está destinado a procesadores x86 ni a sistemas de 32 bits.
2. Abre el APK desde Archivos. Si Android lo solicita y confías en el archivo, autoriza temporalmente a esa aplicación a instalar aplicaciones desconocidas y revoca el permiso después. Conserva Play Protect habilitado.
3. Abre **Trama** y toca el icono de dispositivos. Es una compilación de prueba firmada con clave de desarrollo. No está publicada en Google Play. Para instalar actualizaciones con otra firma podría ser necesario desinstalar primero, perdiendo la biblioteca local. Exporta antes tus archivos.

## Conectar

- Pon el Mac y el móvil en la misma wifi sin aislamiento. Activa **Buscar en esta red** en ambos. Si no se detectan, introduce en cada uno la dirección local que aparece en el otro. No abras puertos de internet. En la red privada deben poder comunicarse por TCP 46281 y, para los anuncios, UDP 46281.
- Selecciona cada dispositivo en la pantalla del otro. Confirma en ambos solo si los cinco grupos de caracteres coinciden. La vinculación concede acceso a notas y datos del historial común, incluidos los anteriores.
- Marca los destinatarios, adjunta una foto y envía. El receptor debe pulsar **Aceptar** y después **Guardar en…** para exportarla. Mantén ambos dispositivos despiertos, la app Android visible y la pestaña del Mac abierta.
- Repite con el segundo ordenador. Activa **Historial común** en cada origen para compartir los nuevos mensajes con todos los equipos vinculados a él. Solo los destinatarios seleccionados pueden descargar el contenido. Para sincronizar todo el hilo, vincula todas las parejas y vuelve a conectar cada origen cuando haya estado ausente.

## Privacidad y límites

La versión portátil guarda la identidad, la biblioteca y el índice en `~/Library/Application Support/Trama Portable`. El lanzador limita los permisos de archivos nuevos al usuario del Mac. La clave privada está en un archivo local protegido por esos permisos, fuera del llavero. La copia de Android emplea almacenamiento seguro para la identidad. Los mensajes y adjuntos de ambos quedan sin cifrado adicional en disco. Protege tu sesión y activa FileVault en Mac. Ni el historial ni los archivos del usuario forman parte del repositorio.

No hay relé, sincronización remota ni carpeta compartida automáticamente. Los servicios de copias de seguridad del sistema o carpetas sincronizadas que elijas pueden transferir datos por su cuenta. El emparejamiento inicial, la detección por wifi y el uso de los selectores requieren validación en dispositivos físicos. El arranque de macOS y la instalación del APK no se han podido comprobar en este entorno Linux.
