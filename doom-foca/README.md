# DOOM-FOCA HQ V1 para Amstrad CPC 6128 en ensamblador Z80

[Ver el vídeo de la prueba](doom-foca-prueba.mp4)

<video src="doom-foca-prueba.mp4" controls width="640"></video>

> El vídeo y el resto de binarios (DSK, BIN, capturas) van en el paquete ZIP; súbelos a esta carpeta para que el vídeo se muestre incrustado.


Versión HQ de DOOM para CPC: raycaster DDA tipo Wolfenstein con
estética, armas, enemigos y HUD de DOOM, en **Z80 puro** (el único
BASIC es el cargador de 3 líneas del DSK). Ventana grande de
**108×136 con 54 rayos** (columnas de 2 píxeles en modo 0),
texturas 16×16 con variante clara/oscura, puertas correderas,
zombieman, imp y **demonio (pinky) cuerpo a cuerpo** con IA por
estados, barriles explosivos, pistola y escopeta (**sin
ametralladora**), HUD con cara que se degrada y **solo efectos AY
en juego (sin música)**. Al arrancar muestra una **portada de
carga** original inspirada en la clásica de Doom.

Es la versión HQ de las dos previstas (la otra es DOOM-FAST,
80×104): prioriza tamaño de ventana y detalle sobre velocidad.

## Portada de carga

Pantalla de título en modo 0 evocando la portada clásica: el
marine de espaldas en primer plano disparando (con fogonazo)
frente a un portal infernal, un demonio rosa a la izquierda, un
imp a la derecha, un zombieman al fondo, barril y bolas de fuego,
cielo y suelo infernales rojos con brasas y grietas de lava, y el
logo **DOOM** grande en degradado amarillo→rojo con sombra, con
**FOCA** debajo y «V1 HQ CPC6128» visible. Todo dibujado por
código: rectángulos generados por `gen_assets.py`, sprites
grandes escalados y una fuente 5×7 propia para el logo. Es una
recreación original inspirada en la composición clásica, sin
assets con copyright de id Software.

Se muestra al arrancar, **no toca el AY**, sale con
ESPACIO/RETURN/ESC con guarda de flanco de ≥5 frames y 1 s de
gracia, y luego va al menú.

## Ficheros

| Fichero | Qué es |
|---|---|
| `doom.asm` | Fuente Z80 comentado en español (6.470 líneas) |
| `gen_assets.py` | Genera `tables.inc` y `assets.inc` (tablas, texturas, sprites, armas, nivel, portada, logo) |
| `DOOM.BIN` | Binario con cabecera AMSDOS, carga y ejecución en `&4000` |
| `doom-raw.bin` | El mismo binario sin cabecera |
| `doom-foca-v1.dsk` | Imagen de disco (V1, versión visible en portada y menú) con `DOOM.BIN` y el cargador `DOOM.BAS` |
| `test_harness.py` | Arnés de verificación: CPU Z80 en Python con conteo de ciclos T, firmware/PPI/AY simulados y bot de teclado |
| `make_dsk.py` | Constructor de la imagen DSK (formato datos AMSDOS, extensiones de 16K) |
| `make_video.py` | Vídeo de la prueba en el arnés con audio de efectos sintetizado desde las escrituras AY |
| `build.sh` | Recompila todo (pasmo en el PATH o en `../tetris-cpc/tools/`) |
| `shot-*.png` / `caprice-*.png` | Capturas del arnés y de Caprice32 (incluida la portada) |
| `doom-foca-prueba.mp4` | Vídeo de la prueba (arnés propio, no CPCBOX) |

## Cómo cargarlo

En el emulador (CPCBOX, Caprice32, Arnold…), monta
`doom-foca-v1.dsk` en la unidad A y escribe:

```
RUN"DOOM.BAS"
```

o directamente, sin cargador:

```
MEMORY &3FFF: LOAD"DOOM.BIN",&4000: CALL &4000
```

El juego vive en `&4000`–`&A3FE` aprox., pila propia en `&A668`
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
| 1 / 2 | Pistola / escopeta |
| P | Pausa |
| M | Silenciar/activar efectos |
| ESC | En portada: al menú. En juego: al menú. En menú: salir a BASIC |

Objetivo del nivel: consigue la **llave roja** (sala noreste),
abre la puerta con llave de la cámara norte y pulsa E frente a la
salida. La escopeta está en la sala noroeste. Hay 11 enemigos:
5 zombiemen, 3 imps y 3 demonios (uno en la sala central, uno en
la cámara de salida y uno en la sala sureste), y barriles que
explotan en cadena. El demonio no dispara: corre hacia ti y
muerde fuerte de cerca; aguanta 90 puntos de daño y rara vez se
interrumpe por dolor.

## Rendimiento medido (honesto)

- **Caprice32** (CPC6128, 4 MHz, compilado desde fuente):
  contador de frames del HUD de `F0060` a `F0136` en 20,16 s
  emulados quieto frente a la puerta inicial → **≈3,8 fps**
  reales de render en esa escena (el contador se actualiza cada
  4 renders, así que hay ±0,2 fps de error de lectura).
- **Arnés Z80 propio** (conteo de ciclos T sin wait-states del
  Gate Array ni coste real del firmware): **4,92 fps** frente a
  la pared inicial, **3,42 fps** en la sala mirando al este y
  **2,83 fps** con un demonio pegado a la cámara. Es una cota
  optimista; la cifra que manda es la de Caprice.
- Comparación: DOOM-FAST (80×104) medía ≈4,9 fps en Caprice en
  la escena inicial. La ventana HQ tiene un 77 % más de píxeles
  y va a ≈3,8 fps: el coste por píxel ha bajado gracias a las
  optimizaciones de abajo, pero la HQ es más lenta en absoluto.
  El movimiento se temporiza por iteración de render con pasos
  mayores que en FAST, así que la velocidad de juego en celdas/s
  se mantiene parecida aunque la imagen vaya a menos fps.

### ¿Y los scalers compilados en bancos extra?

No están, y es una decisión consciente, no un olvido. En el
6128 los bancos extra se mapean en la ventana `&4000`–`&7FFF`,
que es exactamente donde vive casi todo el código caliente de
este motor (render, DDA, columnas, sprites) y las texturas.
Usarlos de verdad exigiría reestructurar el binario (código
caliente, variables y pila por encima de `&8000`, copias de
texturas dentro de cada banco, trampolines) y validar la
conmutación de bancos en CPCBOX, que es donde Chema prueba.
Con el riesgo de romper la compatibilidad por ganar quizá un
30–50 % en la columna, se ha compensado optimizando en RAM base:

- Columnas de pared y sprite desenrolladas en segmentos
  completos de 8 filas (sin `djnz` por fila, paso fraccionario
  en registro).
- Columnas de sprite con recorte vertical, puntero base,
  dirección VRAM y paso precalculados una vez por sprite en vez
  de por columna.
- Arma dibujada con `LDIR` por runs opacos precalculados.
- Prefill de techo/suelo por bandas de degradado con el truco
  de la pila (27 push por fila).
- DDA sin chequeo de bordes (mapa cerrado, con contador de
  seguridad), tablas recortadas y mapa empaquetado a nibbles.
- Sin espera de flyback en partida (el render dura varios
  frames; esperar solo añadía latencia). Portada, menú, pausa y
  fin sí esperan flyback con flanco.
- Corregido un bug heredado de FAST: el índice de la tabla de
  pasos de escalado desbordaba un byte para alturas >127 y las
  paredes/sprites muy cercanos repetían la textura.

## Motor

- DDA en ASM con ángulos de 1 byte, tablas de seno, inversas
  para `deltaDist`, alturas de columna y pasos de escalado;
  corrección de ojo de pez por coseno de la diferencia.
- Columnas de 2 píxeles (1 byte de VRAM) dibujadas por segmentos
  de bloque de 8 filas; techo y suelo planos con degradado por
  bandas, prerrellenados por fila con el truco de la pila.
- Texturas 16×16 (ladrillo, tech, piedra, puerta, puerta con
  llave, salida e infierno) con sombreado claro/oscuro según
  orientación. Puertas correderas dentro del raycaster: el rayo
  pasa por la parte abierta.
- Sprites con máscara recortados por columna contra un depth
  buffer; nunca se lee VRAM (el texel transparente simplemente
  no se escribe). Ordenados de lejos a cerca.
- IA por estados: dormido (despierta por vista o por ruido de
  disparos), persecución por rejilla con colisión, ataque
  (zombieman dispara con línea de vista; imp araña de cerca y
  lanza bolas de fuego de lejos; demonio solo muerde cuerpo a
  cuerpo), dolor, muerte y cadáver.
- Hitscan por el cono central: pistola al blanco más cercano,
  escopeta a todo el cono con caída por ángulo y distancia. Sin
  atravesar paredes (profundidad del rayo central).
- Efectos AY solo en juego (canal C, tono+ruido): disparos,
  puerta, gruñidos, mordida, dolor, muerte, explosión, bola de
  fuego y recogidas. Sin música. Portada y menú no tocan el AY,
  las teclas se leen antes que los efectos, `ayWrite` deja
  seleccionado el registro 14 y el PPI en `&82`, guardas de
  flanco de ≥5 frames por canal (ESPACIO y RETURN/CTRL
  separados: un fantasma permanente en un canal no bloquea el
  otro ni dispara solo), flyback con flanco sin eventos de
  firmware, inicialización explícita de variables y cargador
  AMSDOS ASCII tipo `&16` con `MEMORY &3FFF`. Todo lo aprendido
  con Tetris/Street/DOOM-FAST.

## Cómo recompilar

```sh
./build.sh
```

Equivale a `python3 gen_assets.py`, pasmo con y sin cabecera
AMSDOS y `python3 make_dsk.py`.

## Verificación realizada (y sus límites)

- **Arnés Z80 propio** (`test_harness.py`, con aserciones):
  portada 10 s y menú 5 s con 0 escrituras AY; ESC de portada al
  menú y de menú a BASIC con PPI `&82` y 0 eventos KL;
  ESPACIO+ESC fantasma permanentes (RETURN×2 arranca, el
  fantasma no sale ni dispara: vida 100, balas 50); bot de
  teclado que completa el nivel (puerta, primera baja, escopeta,
  llave, salida, `endReason=2`, 3/11 bajas) con reposición de
  salud declarada si baja de 35; escopeta que mata a un
  zombieman; barril que explota y daña; imp que lanza bola de
  fuego y daña; demonio que persigue y muerde (vida 100→43) y
  muere a tiros; muerte del jugador; doble ejecución con la
  zona de variables rellena de `&FF` (portada sin AY, partida y
  salida limpia); pausa y reanudación; medición de fps por
  ciclos T. Salida completa en `harness.log`.
- **Caprice32 compilado desde fuente**: portada V1
  (`caprice-portada.png`), menú, partida con contador de frames
  para medir fps, ESC al menú, ESC a BASIC (`Ready` limpio) y
  segundo `RUN` con la portada otra vez (`caprice-*.png`).
- **Vídeo** `doom-foca-prueba.mp4` (60 s): prueba en el arnés
  propio con bot (portada, menú, puerta, combate, escopeta) a
  velocidad real, audio de efectos sintetizado desde las
  escrituras AY registradas. No es CPCBOX.
- Pendiente: la prueba de Chema en CPCBOX real.

## Limitaciones honestas

- ≈3,8 fps en Caprice en la escena inicial y menos en escenas
  cargadas (sala con varios sprites ≈2,6 fps estimados desde el
  arnés, demonio pegado ≈2,2): jugable pero justo, y es el
  precio de la ventana 108×136 sin scalers en bancos. Para
  velocidad está DOOM-FAST.
- Un solo nivel (24×16), 7 texturas, sin alturas variables ni
  suelo texturizado, sin música en juego (decisión de Chema:
  solo efectos).
- El movimiento es por iteración de render (sin temporización a
  50 Hz desacoplada): a menos fps, pasos más grandes y giro más
  brusco. Sin espera de flyback en partida puede verse algo de
  tearing al girar.
- Los enemigos se mueven por octantes y pueden atascarse en
  esquinas; la bola de fuego no tiene gravedad ni rebote; el
  demonio al morir usa el cadáver genérico.
- El récord/bajas no se guardan en disco.
