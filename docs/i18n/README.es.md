Traducido del README en inglés en el commit 2fb0b15; si difieren, el README en inglés es el correcto. [README en inglés](../../README.md). Esta traducción describe la versión 1.5.0; para el estado actual, consulta el [README en inglés](../../README.md).

# Shramko Goggles Link

> Shramko Goggles Link es un proyecto independiente, no oficial y de código abierto. No está hecho, respaldado, patrocinado ni apoyado por DJI (SZ DJI Technology Co., Ltd.) ni por ninguna de sus afiliados. DJI, DJI Goggles, DJI Goggles 3, DJI Goggles 2, DJI Goggles Integra y DJI Goggles N3 son marcas comerciales de sus respectivos propietarios; se usan aquí solo para indicar con qué gafas funciona esta herramienta.

**Muestra la pantalla de tu PC en las DJI Goggles 3 a través del cable USB — vuela cualquier simulador FPV en tus gafas, con seguimiento de cabeza. Gratis y de código abierto.** Sin entradas HDMI, sin tarjeta de captura: un lanzador convierte tu monitor en una pantalla USB para las gafas y lo transmite a 1080p y unos 100 fps.

Traducciones de la parte de usuario: [Français](README.fr.md) · [Nederlands](README.nl.md) · [Türkçe](README.tr.md).

**Funciona con DJI Goggles 3 hoy.** Los pilotos lo usan con firmware 01.00.1300, 1400 y 1600, y hay muchos pilotos que lo usan. Gratis y de código abierto.

El programa usa el modo de servicio de las gafas y coloca un pequeño receptor en ellas. Cuando lo cierras, las gafas vuelven a la pantalla de DJI por sí solas. [Cómo funciona y qué saber →](../../docs/warnings.md)

Usarlo significa aceptar los términos de uso: software libre de código abierto (AGPL-3.0), proporcionado tal cual, usado bajo tu propio riesgo. [Términos →](../../docs/warnings.md#terms-of-use)

**▶ Descarga el instalador listo para usar y ver todo lo que hace → [https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/](https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/)**

**▶ Ver cómo funciona — Demo de 35 s, DJI Goggles 3 conectada a un PC: [https://youtu.be/kaMC9F0RkKg](https://youtu.be/kaMC9F0RkKg)**

> **Estado (v1.5.0):** funciona en vivo en **DJI Goggles 3** (verificado con el instalador 1.4.0 en una unidad, firmware 01.00.1400; el instalador 1.5.0 aún no está confirmado en las gafas, ver [docs/STATUS.md](../../docs/STATUS.md)) — el monitor del PC se muestra dentro de las gafas por USB, a 1080p y 50 o 100 fps (99 fotogramas enviados por segundo en un test de 60 s; 40-50 recibidos con un simulador al frente), con seguimiento de cabeza. Las **DJI Goggles Integra** son compatibles desde la 1.6.1 (solo imagen, sin seguimiento de cabeza); las **Goggles 2** siguen siendo **experimentales** (ver el [README en inglés](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161)). Solo requiere **Windows 10/11 de 64 bits**: cualquier tarjeta gráfica (NVIDIA, AMD o Intel codifica en hardware, si no lo hace el procesador) y **sin software DJI**. La descarga es un archivo nombrado con su versión, `ShramkoGogglesLink-Setup-1.5.0.exe`. Más detalles en [docs/STATUS.md](../../docs/STATUS.md).

> **🍎 macOS (puerto no oficial):** ahora hay una versión para macOS — refleja tu pantalla Mac en las DJI Goggles 3 usando el codificador de hardware de Apple, a unos 100 fps y 1080p con seguimiento de cabeza. Configuración y uso en **[mac/README.md](../../mac-app/README.md)**. Probado en Apple Silicon (M1 Pro), macOS 15+ y Goggles 3 con firmware 01.00.1600.

---

> **Equipo de la comunidad:** Las versiones para macOS, Linux, Goggles 2 y N3 están siendo desarrolladas por colaboradores (Integra es compatible desde la 1.6.1) — [conoce al equipo](../../README.md#build-it-with-us-the-team) y únete.

> **🤝 Ayúdanos a construirlo con tu agente de IA — no necesitas saber programar.** Cada issue abierto tiene un nivel: [plan de chat de $20](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+20%24-chat%22) (investigación, pruebas en tus gafas, traducciones), [agente de código de ~$100](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+agent-100%22), [agente de nivel superior](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+agent-200%22), [pro](https://github.com/AndriiShramko/shramko-goggles-link/issues?q=is%3Aopen+label%3A%22level%3A+pro%22). Todo colaborador recibe crédito. Empieza aquí: **[la guía](https://github.com/AndriiShramko/shramko-goggles-link/discussions/55)** y [CONTRIBUTING.md](../../CONTRIBUTING.md#start-here-contribute-with-your-ai-agent).

## Preguntas que esto responde

- **¿Cómo uso mis DJI Goggles 3 como monitor de PC?** Conecta las gafas a tu PC con el cable USB y ejecuta Shramko Goggles Link. Convierte las gafas en una pantalla USB y transmite tu pantalla de Windows a ellas, sin HDMI ni tarjeta de captura.

- **¿Puedo volar un simulador FPV en las DJI Goggles 3?** Sí. Ejecuta tu simulador (Liftoff, VelociDrone, nuestro [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) gratuito, o cualquier cosa que aparezca en pantalla) y se mostrará en las gafas, con el seguimiento de cabeza de las gafas enviado al simulador.

- **¿Es posible mostrar el PC en las DJI Goggles 3 por USB con seguimiento de cabeza?** Sí, eso es exactamente lo que hace esta herramienta hoy: 1080p, unos 100 fps, seguimiento de cabeza a 100 Hz dirigido a opentrack.

- **¿Necesito una tarjeta de captura o un puerto HDMI en las gafas?** No. Las DJI Goggles 3 no tienen entrada HDMI; esto transmite H.264 codificado por hardware directamente a través del cable USB.

- **¿Puedo obtener seguimiento de cabeza de las DJI Goggles 3 en un juego o simulador de PC?** Sí, la orientación de las gafas (yaw/pitch/roll, 100 Hz) se envía a opentrack (UDP 4242), así que puedes mirar alrededor.

- **¿Qué necesito para ejecutarlo?** Windows 10/11 de 64 bits y unas DJI Goggles 3 con un cable USB-C. Nada más: sin DJI Assistant 2, sin tarjeta gráfica específica. El programa configura el controlador USB de Windows por sí solo en la primera ejecución (una confirmación de Windows).

- **¿Funciona con las DJI Goggles Integra o Goggles 2?** Integra: sí, desde la 1.6.1 (solo imagen, sin seguimiento de cabeza). Abre primero *More > DJI Virtual Flight* en las gafas; también hace falta el controlador USB de DJI, que viene con DJI Assistant 2. Goggles 2: solo como experimento. Detalles en el [README en inglés](../../README.md#goggles-integra-and-goggles-2-new-in-150-integra-supported-since-161).

- **¿Por qué mi PC no detecta las DJI Goggles 3 por USB?** Generalmente las gafas están apagadas o en suspensión, o se encendieron antes de conectar el cable. Consulta [La ventana dice "Esperando las gafas"](#la-ventana-dice-esperando-las-gafas) más abajo.

## Lo que hace

Las gafas DJI no tienen entrada HDMI, así que normalmente no puedes mostrar un monitor de computadora en ellas. Shramko Goggles Link convierte las gafas en una **pantalla USB para tu PC**: captura la pantalla, la codifica a H.264 en tu GPU NVIDIA (NVENC), la envía a través del cable USB a las gafas, donde un decodificador de hardware la muestra en los lentes. El resultado es suficiente para volar un simulador: 1080p a 50 o 100 fotogramas por segundo, con el seguimiento de cabeza de las gafas enviado de vuelta al PC. El retraso que medimos, y qué significa cada número, está en [docs/STATUS.md](../../docs/STATUS.md).

- **Un lanzador, sin pasos manuales.** Detecta el modelo de gafas por USB y ejecuta el camino correcto para ti.

- **DJI Goggles 3 (verificado en vivo):** un receptor se ejecuta en las gafas mediante USB-debug (ADB) root; un emisor de Windows (`eyepiece-pc`) transmite H.264 con NVENC y el protocolo Eyepiece. El root y el proceso inyectado duran hasta que las gafas se apagan; SELinux vuelve a ponerse en enforcing cuando el programa se detiene (o imprime los pasos de recuperación); los archivos en `/vendor/natartos/` y `/data/local/tmp/` permanecen hasta `--uninstall`. Nunca escribe en `/system`.

- **DJI Goggles Integra (compatibles desde la 1.6.1) y Goggles 2 (experimentales):** a través de la pantalla incorporada *DJI Virtual Flight* de las gafas; sin seguimiento de cabeza.

- **Seguimiento de cabeza:** la orientación de las gafas (100 Hz) se reenvía a opentrack (UDP 4242) para que puedas mirar alrededor en un simulador.

- **Compañero de nuestro simulador FPV** — vuela [ShramkoGSFPV](https://github.com/AndriiShramko/ShramkoGSFPV) en tus gafas.

## Requisitos

| Requisito | Necesario | Notas |
| --- | --- | --- |
| Windows 10/11, 64 bits | Sí | |
| Tarjeta gráfica | Cualquiera | probado en orden: NVIDIA (`h264_nvenc`), AMD (`h264_amf`), Intel (`h264_qsv`), y luego el procesador (`libx264`, 60 fps). Probado en vivo: NVIDIA y solo procesador; AMD e Intel aún no probados en hardware real |
| DJI Assistant 2 | No | funciona con su controlador antiguo (`libusb0_dji`), el nuevo (`libusb0_device`, Assistant de agosto de 2023 en adelante) y sin él: entonces el controlador WinUSB de Windows se vincula a las gafas en la primera ejecución. Ciérralo antes de empezar: mantiene las gafas ocupadas. En la versión posterior a la 1.7.0, el programa no toca las gafas mientras está abierto: pregunta antes de cerrarlo y nunca cierra a la fuerza una ventana abierta de Assistant. **Las versiones hasta la 1.7.0 incluida lo cierran a la fuerza: no las inicies mientras Assistant esté actualizando el firmware de las gafas** |
| **DJI Goggles 3** | **Verificado** | las únicas gafas probadas funcionando en vivo hoy |
| DJI Goggles Integra | Compatibles (1.6.1) | solo imagen, sin seguimiento de cabeza; abre primero *More > DJI Virtual Flight* en las gafas; se vio el firmware 01.09.00.00 |
| DJI Goggles 2 | Experimental | el mismo camino, no comprobado por nosotros; se vio el firmware 01.13.00.00, sin afirmación para otros |
| Android NDK r26+ | Solo compilación | solo si compilas el receptor de las gafas desde el código fuente (ver Inicio rápido) |

## Inicio rápido

La forma más fácil es el **instalador de un clic** desde la [página de descarga](https://drony-bydgoszcz.flyreelstudio.eu/en/dji-goggles/), no necesitas herramientas de compilación. No está publicado como release de GitHub; está en el sitio.

Para compilar y ejecutar desde el código fuente:

```
# 1. Clonar
git clone https://github.com/AndriiShramko/shramko-goggles-link
cd shramko-goggles-link

# 2. Compilar el receptor de las gafas desde el código fuente (necesita Android NDK r26+)
#    (primero obtener las fuentes upstream fijadas: scripts/fetch_upstreams.ps1)
bash goggles-mods/build.sh

# 3. Conecta tus DJI Goggles 3 por USB y ejecuta el lanzador
python shramko_goggles_link.py
```

El lanzador detecta las gafas, habilita el camino USB-debug, instala el receptor y comienza a transmitir. Recorrido completo para agentes/desarrolladores: [AGENT_SETUP.md](../../AGENT_SETUP.md). Puedes probar el emisor de Windows por sí solo, sin gafas, con `python eyepiece-pc/selftest.py`.

**Botones de las gafas** (1.3.1, experimental, apagado por defecto): por defecto el receptor deja los botones de las gafas en paz, como en la versión 1.3.0, así que déjalos sin tocar durante la imagen (el menú oculto de DJI aún recibe las pulsaciones) y detén con la ventana en el PC. Si se inicia con `--goggles-buttons`, el receptor toma los botones de las gafas durante la imagen (el 5D no hace nada) y Atrás en las gafas termina la imagen; la pantalla propia de las gafas vuelve en unos 15 segundos; ejecuta el programa de nuevo para mostrar la pantalla. Esto se probó desde el PC con pulsaciones simuladas; un dedo en los botones y el botón de energía durante la imagen aún no se ha probado. Si lo pruebas, por favor cuéntanos cómo te fue en los [issues](https://github.com/AndriiShramko/shramko-goggles-link/issues). Ejecuta una ventana por PC. Si usaste la versión 1.2.0 o 1.3.0, las pulsaciones durante la imagen podrían haber cambiado la configuración de DJI; consulta [docs/FAQ.md](../../docs/FAQ.md).

**Reinicio:** apaga y enciende las gafas para terminar la sesión root; cierra el programa y luego ejecuta `python shramko_goggles_link.py --uninstall` para eliminar los archivos que el programa puso en las gafas. Detalles y orden de recuperación: [docs/warnings.md](../../docs/warnings.md#what-stays-and-how-to-remove-it) y [SECURITY.md](../../SECURITY.md).

## La ventana dice "Esperando las gafas"

Entonces Windows no detecta las gafas por USB y ningún programa puede cambiar eso desde el PC. Después de 12 segundos, la ventana dice lo que ve (un dispositivo DJI que no son gafas, un dispositivo que Windows no pudo identificar, si estas gafas funcionaron antes en este PC) y qué hacer. Las causas que encontramos en DJI Goggles 3 reales, de la más frecuente a la menos:

| Qué pasó | Lo que el PC ve | Qué hacer |
| --- | --- | --- |
| Las gafas están apagadas o en suspensión. Si se las deja solas se suspenden, y después de 10 minutos en suspensión se apagan | nada | ponlas; si la pantalla se queda oscura, enciéndelas: presiona el botón de energía una vez, luego presiónalo de nuevo y mantenlo 2 segundos |
| Las gafas se encendieron **antes** de conectar el cable. Su puerto USB-C se queda en el modo pensado para un teléfono | nada, aunque las gafas están encendidas y el cable está bien | apaga y enciende las gafas de nuevo con el cable conectado |
| Las gafas están apagadas pero cargando desde el PC | las gafas aparecen listadas, pero no responden nada | enciéndelas; la ventana continúa por sí sola |
| Solo cable de carga, un hub, un conector flojo | nada, o "Unknown USB Device" | usa el cable USB-C de la caja de las gafas, un puerto en el PC mismo |

No tienes que iniciar las cosas en ningún orden: la ventana espera y continúa por sí sola cuando aparecen las gafas. También recupera la imagen por sí sola después de desconectar el cable o reiniciar las gafas. Puedes leer estos mensajes sin hardware: `python scripts/simulate_waiting.py`.
