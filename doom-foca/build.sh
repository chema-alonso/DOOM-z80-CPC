#!/bin/sh
# Recompila DOOM-FOCA HQ: assets, binario AMSDOS, binario crudo y DSK.
set -e
cd "$(dirname "$0")"
python3 gen_assets.py
if command -v pasmo >/dev/null 2>&1; then
  PASMO=pasmo
elif [ -x ../tetris-cpc/tools/pasmo-install/bin/pasmo ]; then
  PASMO=../tetris-cpc/tools/pasmo-install/bin/pasmo
else
  echo "Falta pasmo" >&2
  exit 1
fi
# pasmo devuelve error tambien con avisos de simbolos sin usar:
# se comprueba que el binario se haya generado.
rm -f DOOM.BIN doom-raw.bin
"$PASMO" --amsdos doom.asm DOOM.BIN doom.sym || test -f DOOM.BIN
"$PASMO" doom.asm doom-raw.bin doom.sym || test -f doom-raw.bin
python3 make_dsk.py
ls -l DOOM.BIN doom-raw.bin doom-foca-v1.dsk
