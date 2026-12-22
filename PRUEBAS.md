# Plan de verificación de Trama

## Evidencia disponible

**Resultado de las pruebas** — [11 pruebas con la interfaz portátil y transferencia de 16 MiB](docs/pruebas-portatil-linux.txt) y [10 pruebas anteriores con 512 MiB](docs/pruebas-linux.txt). El análisis estático de Flutter no notificó problemas. Las comprobaciones nativas y físicas siguen abiertas.

Entorno Debian Linux x64, Flutter 3.50.4 y Dart 3.14.4. `flutter devices` mostró solo Linux. Se usaron nodos Dart distintos en la misma máquina con identidades y directorios independientes, puertos efímeros y conexiones TCP/TLS reales. Se usaron tanto la dirección de bucle como una IPv4 privada del propio entorno. Los nodos de prueba se conectan directamente por dirección. **No se ha validado el descubrimiento UDP entre aparatos ni se ha probado un router físico.** Las vistas de 390 y 1120 píxeles contienen datos ficticios. Los tests de widgets a 360 y 1180 píxeles comprueban navegación, idioma, búsqueda y la selección de dos destinatarios.

Para repetir, desde la raíz del proyecto ejecuta lo siguiente. El último comando requiere al menos 2 GiB libres adicionales. Para probar por la interfaz privada, añade al último comando `--dart-define=TEST_IPV4=IP_DEL_MISMO_EQUIPO` sustituyendo el valor por una IPv4 local de ese ordenador.

```sh
flutter pub get
dart analyze lib test
flutter test -r expanded
flutter test -r expanded --dart-define=MIB=512
```

La batería cubre cuatro nodos, dos destinos, un tercero con acceso solo al historial, consentimiento previo a descargar, autorización, cambio de identidad, persistencia de claves, carga de PKCS#12 en Linux, 36 notas acumuladas y respuesta inversa, duplicados, integridad, interrupción por pausa, reanudación, rechazo, retirada, reintento de un parcial dañado y exportación sin sobrescribir. Se generaron JPEG y MP4 sintéticos con FFmpeg. También se usaron un archivo vacío y un binario de bloques repetidos. El binario grande se genera durante la prueba. No hay datos personales en los ejemplos.

En la última ejecución se añadió una prueba de control local mediante HTTP, comprobación del origen y de la credencial de sesión, vínculo de dos nodos, envío y exportación con comparación de SHA-256. Se simularon los selectores. También se abrió la interfaz del paquete descomprimido con el motor de Linux de la misma revisión en Chromium sin pantalla. Se verificaron el cambio de idioma, bloqueo de peticiones sin autorización y cierre. El ZIP incluye ejecutables Mach-O x86_64 y arm64. No se ejecutaron en macOS.

## Primera prueba física, todavía pendiente

1. Empieza con un Mac o PC y un Android o iPhone, sin VPN, en la wifi principal de casa. Ambos conectados a corriente, apps abiertas. Anota versiones de sistema y de Trama. Usa primero muestras sin información personal.
2. Concede solo red local y acceso a los documentos que selecciones. Intenta detección automática. Si falla, repite por dirección local. Compara el código completo y confirma en ambos. Reinicia las aplicaciones y comprueba que conservan el vínculo y la conversación.
3. En una operación envía una foto, un vídeo, un PDF y un archivo vacío. Antes de aceptar, confirma que solo se ofrecen los nombres y que todavía no hay botón de exportar. Primero rechaza. Repite y acepta, exporta fuera de la biblioteca y compara contenido. Vuelve a enviar con un nombre repetido y contenido distinto. No sobrescribas los originales.
4. Repite al revés. Usa una foto con fecha conocida y otra con EXIF de prueba. Compara Archivos con el selector de fotos. Si el proveedor transforma la imagen, documenta qué representación entregó. La fecha de modificación se intenta conservar al exportar por ruta cuando el emisor la incluyó.
5. Prueba un vídeo de más de 1 GiB y después uno de más de 4 GiB en un volumen compatible. Asegura espacio para el original, copias de caché, la biblioteca y exportación. Pausa, cierra, abre, reintenta. Compara tamaño y SHA-256 del **archivo exportado** con el original usando el mismo selector de archivos. En macOS usa `shasum -a 256 "ruta"` y en Windows `Get-FileHash -Algorithm SHA256 -LiteralPath "ruta"`. Para un teléfono sin herramienta local, devuelve el archivo exportado al ordenador con otro nombre y compara allí. No uses verificadores web.
6. Añade el segundo ordenador y la tableta. Vincula todas las parejas. Activa historial común y envía desde el teléfono a ambos ordenadores. Acepta en uno y rechaza en otro. Verifica que la tableta ve la nota sin poder descargar. Apágala, envía 36 notas y comprueba que se recuperan exactamente una vez al volver a coincidir. Repite con historial común apagado y verifica que la tableta no recibe esas entradas.
7. Prueba retirada durante descarga, disco lleno, permisos denegados, desvinculación, reinstalación con otra clave y dos dispositivos con el mismo alias. Comprueba que nunca se sustituya automáticamente la identidad anterior. Vacía el historial solo con archivos de prueba.

| Par físico, probar ambos sentidos | Lote y hash | Archivos grandes e interrupción | Historial y permisos |
|---|---|---|---|
| macOS y Windows | Pendiente | Pendiente | Pendiente |
| macOS y Android | Pendiente | Pendiente | Pendiente |
| macOS e iOS/iPadOS | Pendiente | Pendiente | Pendiente |
| Windows y Android | Pendiente | Pendiente | Pendiente |
| Windows e iOS/iPadOS | Pendiente | Pendiente | Pendiente |
| Android e iOS/iPadOS | Pendiente | Pendiente | Pendiente |

## Pruebas de red y energía

Todos los escenarios siguientes están pendientes en equipos físicos. Los comportamientos descritos son hipótesis y criterios de prueba.

| Escenario | Prueba y pauta de diagnóstico |
|---|---|
| Dos routers domésticos distintos | Repetir en cada casa con ambos aparatos en la red principal. Probar Ethernet con wifi y bandas distintas. Si funciona por dirección y falla la búsqueda, comprobar broadcast UDP 46281. |
| Invitados o aislamiento de clientes | Comparar con la red principal. Si el router aísla clientes, la dirección manual tampoco bastará. Usar una red privada propia que permita comunicación entre pares. Conservar el aislamiento de invitados. |
| VPN | Comparar con y sin VPN solo donde esté permitido. Ver si admite acceso a LAN. Las rutas privadas, la selección de interfaz y los anuncios pueden cambiar. |
| Firewall | Permitir la app en la red privada de confianza en ambos equipos. TCP 46281 transporta datos y UDP 46281 sirve para detección. No abrir puertos hacia internet ni desactivar el firewall globalmente. |
| Cambio de wifi | Cortar al 30 %, reunir ambos en la nueva red, actualizar y reintentar. Una IP anterior puede quedar obsoleta. Repetir el contacto por dirección, verificar identidad y hash. |
| Bloqueo y suspensión | Bloquear el teléfono, poner la app en segundo plano o suspender el ordenador a mitad del envío. Medir si se corta. Volver a abrir en ambos, esperar reconexión y reintentar. No dar por válido un archivo parcial. |

Registrar para cada intento el par, sentido, versiones, configuración, tamaño, progreso previo al corte, resultado, coincidencia del hash y tiempo de recuperación. Omitir nombres privados y contenidos.

## Pendiente antes de distribuir

- Probar físicamente los paquetes de Mac y Android. Compilar también los clientes nativos de Apple y Windows, preparar la firma de distribución y revisar permisos y llaveros. Verificar el selector y el menú Compartir de Android. En iOS solo se ha preparado selección desde la aplicación y exportación a Archivos. Falta la extensión para recibir desde Compartir.
- Probar descubrimiento en interfaces múltiples y resolver las limitaciones de broadcast de Apple. Se implementó la vía manual IPv4. No hay QR, IPv6, descubrimiento fiable en todas las redes ni emparejamiento grupal en un paso.
- Aún no hay entrega garantizada en segundo plano, envío a través de internet, relé opcional, sincronización de carpetas, miniaturas, importación desde WeChat ni compatibilidad con el protocolo de LocalSend. Un equipo sin acceso al origen puede conservar el historial ya recibido, pero no recuperar datos nuevos de ese origen.
- Endurecer almacenamiento ante disco lleno y fallos de alimentación, limitar uso de espacio, gestionar cachés, soportar grandes historiales con base de datos, añadir diagnósticos de red más precisos y auditar protocolo, cifrado en reposo y gestión de claves. El prototipo guarda todo el índice en memoria. No ofrece recuperación de claves perdidas.
