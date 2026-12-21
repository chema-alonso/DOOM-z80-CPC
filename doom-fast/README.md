# DOOM-FAST V1 para Amstrad CPC 6128 en ensamblador Z80

[Ver el vídeo de la prueba](doom-fast-prueba.mp4)

<video src="doom-fast-prueba.mp4" controls width="640"></video>

> El vídeo y el resto de binarios (DSK, BIN, capturas) van en el paquete ZIP; súbelos a esta carpeta para que el vídeo se muestre incrustado.


Versión rápida de DOOM para CPC: raycaster DDA tipo Wolfenstein con
estética, armas, enemigos y HUD de DOOM, en **Z80 puro** (el único
BASIC es el cargador de 3 líneas del DSK). Ventana de **80×104 con
40 rayos** (columnas de 2 píxeles en modo 0), texturas 16×16 con
variante clara/oscura, puertas correderas, zombieman e imp con IA
por estados, barriles explosivos, pistola, escopeta y
ametralladora, HUD con cara que se degrada y **música AY en juego**
(riff en Mi menor + bajo + batería de ruido + efectos).

Es la versión FAST de las dos previstas: prioriza velocidad sobre
tamaño de ventana. La versión HQ (ventana grande, scalers compilados
en bancos) va después.

## Ficheros

| Fichero | Qué es |
|---|---|
| `doom.asm` | Fuente Z80 comentado en español |
| `gen_assets.py` | Genera `tables.inc` y `assets.inc` (tablas, texturas, sprites, nivel, riff) |
| `DOOM.BIN` | Binario con cabecera AMSDOS, carga y ejecución en `&4000` |
| `doom-raw.bin` | El mismo binario sin cabecera |
| `doom-fast-v1.dsk` | Imagen de disco (V1, versión visible en el menú) con `DOOM.BIN` y el cargador `DOOM.BAS` |
| `test_harness.py` | Arnés de verificación: CPU Z80 en Python con conteo de ciclos T, firmware/PPI/AY simulados y bot de teclado |
| `make_dsk.py` | Constructor de la imagen DSK (formato datos AMSDOS, extensiones de 16K) |
| `make_video.py` | Vídeo de la prueba en el arnés con audio sintetizado desde las escrituras AY |
| `build.sh` | Recompila todo (pasmo en el PATH o en `../tetris-cpc/tools/`) |
| `shot-*.png` / `caprice-*.png` | Capturas del arnés y de Caprice32 |
| `doom-fast-prueba.mp4` | Vídeo de la prueba (arnés propio, no CPCBOX) |

## Cómo cargarlo

En el emulador (CPCBOX, Caprice32, Arnold…), monta
`doom-fast-v1.dsk` en la unidad A y escribe:

```
RUN"DOOM.BAS"
```

o directamente, sin cargador:

```
MEMORY &3FFF: LOAD"DOOM.BIN",&4000: CALL &4000
```

El juego vive en `&4000`–`&A3BF` aprox., pila propia en `&A668`
(bajo HIMEM), VRAM en `&C000`. ESC en el menú sale a BASIC con RET
limpio (PPI restaurado a `&82`, `KM_FLUSH` antes de volver).

## Controles

| Tecla | Acción |
|---|---|
| Flechas arriba/abajo o W/S | Avanzar / retroceder |
| Flechas izquierda/derecha | Girar |
| A/D o Q | Desplazamiento lateral (strafe) |
| CTRL, ESPACIO o Z (o disparo joystick) | Fuego |
| E o RETURN | Usar: abrir puerta / salida |
| 1 / 2 / 3 | Pistola / escopeta / ametralladora |
| P | Pausa |
| M | Silenciar/activar música y efectos |
| ESC | En juego: al menú. En menú: salir a BASIC |

Objetivo del nivel: consigue la **llave roja** (sala noreste),
abre la puerta con llave de la cámara norte y pulsa E frente a la
salida. La escopeta está en la sala noroeste y la ametralladora en
la sureste. Hay 8 enemigos (zombiemen e imps) y barriles que
explotan en cadena.

## Rendimiento medido (honesto)

- **Caprice32** (CPC6128, 4 MHz, compilado desde fuente): contador
  de frames del HUD `F0164` tras ~33,6 s emulados de partida
  quieto frente a una pared → **≈4,9 fps** reales de render.
- **Arnés Z80 propio** (conteo de ciclos T sin wait-states del Gate
  Array ni coste real del firmware): **6,25 fps** frente a la
  pared inicial y **4,92 fps** en la sala mirando al este. Es una
  cota optimista; la cifra que manda es la de Caprice.
- La ventana empezó en 108×136 (54 rayos, ~3,8 fps en Caprice) y
  bajó a 96×128 y luego a 80×104 buscando velocidad: es la palanca
  que el diseño preveía para la versión FAST. El movimiento se
  temporiza por iteración de render, así que la velocidad de juego
  varía con los fps de la escena.

## Motor

- DDA en ASM con ángulos de 1 byte, tablas de seno/coseno,
  inversas para `deltaDist`, alturas de columna y pasos de
  escalado; corrección de ojo de pez por coseno de la diferencia.
- Columnas de 2 píxeles (1 byte de VRAM) dibujadas por segmentos
  de bloque de 8 filas; techo y suelo planos con degradado,
  prerrellenados por fila con el truco de la pila (push).
- Texturas 16×16 (ladrillo, tech, piedra, puerta, puerta con
  llave, salida) con sombreado claro/oscuro según orientación.
  Puertas correderas dentro del raycaster: el rayo pasa por la
  parte abierta.
- Sprites con máscara recortados por columna contra un depth
  buffer; nunca se lee VRAM (el texel transparente simplemente no
  se escribe). Ordenados de lejos a cerca.
- IA por estados: dormido (despierta por vista o por ruido de
  disparos), persecución por rejilla con colisión, ataque
  (zombieman dispara con línea de vista; imp araña de cerca y
  lanza bolas de fuego de lejos), dolor, muerte y cadáver.
- Hitscan por el cono central: pistola y ametralladora al blanco
  más cercano, escopeta a todo el cono con caída por ángulo y
  distancia. Sin atravesar paredes (profundidad del rayo central).
- Música AY solo en juego: el menú no toca el AY, las teclas se
  leen antes que la música, `ayWrite` deja seleccionado el
  registro 14 y el PPI en `&82`, guardas de flanco de ≥5 frames
  por canal (ESPACIO y RETURN/CTRL separados: un fantasma
  permanente en un canal no bloquea el otro ni dispara solo),
  flyback con flanco sin eventos de firmware, inicialización
  explícita de variables y cargador AMSDOS ASCII tipo `&16` con
  `MEMORY &3FFF`. Todo lo aprendido con Tetris/Street CPC.

## Cómo recompilar

```sh
./build.sh
```

Equivale a `python3 gen_assets.py`, pasmo con y sin cabecera
AMSDOS y `python3 make_dsk.py`.

## Verificación realizada (y sus límites)

- **Arnés Z80 propio** (`test_harness.py`): menú estable 10 s con
  0 escrituras AY; ESC a BASIC con PPI `&82` y 0 eventos KL;
  ESPACIO+ESC fantasma permanentes (RETURN arranca, el fantasma
  no sale ni dispara); bot de teclado que juega el nivel
  (puerta, escopeta, llave, salida) con reposición de salud
  declarada si baja de 35; ametralladora recogida y zombieman
  abatido a tiros; barril que explota; imp que lanza bola de
  fuego y daña; muerte del jugador; doble ejecución con la zona
  de variables rellena de `&FF`; medición de fps por ciclos T.
  Salida completa en `harness.log`.
- **Caprice32 compilado desde fuente**: menú V1, partida con
  contador de frames para medir fps, ESC al menú, ESC a BASIC
  (`Ready` limpio) y segundo `RUN` jugando otra vez
  (`caprice-*.png`).
- **Vídeo** `doom-fast-prueba.mp4`: prueba en el arnés propio con
  bot (menú, puerta, combate, escopeta) a velocidad real, audio
  sintetizado desde las escrituras AY registradas. No es CPCBOX.
- Pendiente: la prueba de Chema en CPCBOX real.

## Limitaciones honestas

- ~4,9 fps en Caprice: jugable pero justo; escenas con muchos
  sprites grandes cerca bajan más. La HQ con scalers compilados
  en bancos debería mejorar la columna, no esta versión.
- Un solo nivel (24×16), 6 texturas, 2 enemigos, sin demonio
  (decisión FAST), sin alturas variables ni suelo texturizado.
- La música avanza un paso por iteración de render: si los fps
  bajan, el riff se ralentiza.
- El movimiento es por iteración de render (sin temporización a
  50 Hz desacoplada): a menos fps, pasos más grandes.
- Los enemigos se mueven por octantes y pueden atascarse en
  esquinas; la bola de fuego no tiene gravedad ni rebote.
- El récord/bajas no se guardan en disco.
