# DOOM para Amstrad CPC en ensamblador Z80

Dos versiones de DOOM para **Amstrad CPC 6128** escritas en **Z80
puro** (el único BASIC es el cargador de 3 líneas de cada DSK):
raycaster DDA tipo Wolfenstein con estética, armas, enemigos y HUD
de DOOM. Experimento de retro vibe-coding con Muse (diciembre de
2026), pensado y depurado para funcionar en **CPCBOX**.

## Las dos versiones

| | [DOOM-FAST](doom-fast/) | [DOOM-FOCA](doom-foca/) |
|---|---|---|
| Ventana | 80×104, 40 rayos | 108×136, 54 rayos (HQ) |
| Música | Sí, AY en juego | No, solo efectos AY |
| Demonio (pinky) | No | Sí, cuerpo a cuerpo |
| Ametralladora | Sí | No |
| Portada de carga | No | Sí, inspirada en la clásica |
| FPS medidos (Caprice32) | ~4,9 fps | ~3,8 fps |

Ambas comparten motor: texturas 16×16 clara/oscura, puertas
correderas, zombieman e imp con IA por estados, barriles
explosivos, llave roja, pistola y escopeta, HUD con cara que se
degrada y nivel completo con salida.

## Vídeos de la prueba

- [DOOM-FAST](doom-fast/doom-fast-prueba.mp4)
- [DOOM-FOCA](doom-foca/doom-foca-prueba.mp4)

> Los vídeos y el resto de binarios (DSK, BIN, capturas) van en el
> paquete ZIP; súbelos a cada carpeta para que se muestren
> incrustados en su README.

## Cómo cargarlo

Monta el DSK de la versión que quieras en la unidad A del emulador
(CPCBOX, Caprice32, Arnold…) y escribe:

```
RUN"DOOM.BAS"
```

Controles y detalle completo en el README de cada versión:
[doom-fast/README.md](doom-fast/README.md) y
[doom-foca/README.md](doom-foca/README.md).

## Recompilar

Cada carpeta trae su `build.sh` (necesita pasmo en el PATH),
`gen_assets.py` para regenerar tablas y assets, el arnés de
verificación `test_harness.py` y `make_dsk.py` para construir la
imagen de disco desde el fuente.
