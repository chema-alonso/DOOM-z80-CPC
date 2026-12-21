#!/usr/bin/env python3
"""Genera tables.inc y assets.inc para DOOM-FOCA HQ CPC.

Todo el arte es original y procedural/ASCII: texturas 16x16 (clara y
oscura), sprites de enemigos/objetos 16x16, armas, cara del HUD, mapa
del nivel, entidades iniciales y tablas matematicas del raycaster.

Pens (modo 0): 0 negro, 1 gris, 2 rojo oscuro, 3 rojo, 4 naranja,
5 amarillo, 6 oliva, 7 verde oscuro, 8 verde, 9 azul oscuro,
10 azul cielo, 11 blanco, 12 piel, 13 rosa, 14 magenta oscuro
(sombra), 15 morado.
"""
import math

# Byte modo 0 con los dos pixeles del mismo pen (bits 7/3/5/1 izq,
# 6/2/4/0 der; verificado en Tetris/Street CPC).
PIX = [0x00, 0x40, 0x04, 0x44, 0x10, 0x50, 0x14, 0x54,
       0x01, 0x41, 0x05, 0x45, 0x11, 0x51, 0x15, 0x55]
def solid(pen):
    return (PIX[pen] << 1) | PIX[pen]

# Pen -> pen oscuro (paredes orientadas en Y: sombreado gratis)
DARK = [0, 14, 0, 2, 2, 4, 7, 0, 7, 0, 9, 1, 4, 3, 0, 9]

def db(vals, per=16):
    out = []
    for i in range(0, len(vals), per):
        out.append("        db " + ",".join(
            ("&%02X" % v) if v > 9 else str(v) for v in vals[i:i+per]))
    return "\n".join(out)

def dw(vals, per=8):
    out = []
    for i in range(0, len(vals), per):
        out.append("        dw " + ",".join("&%04X" % v for v in vals[i:i+per]))
    return "\n".join(out)

# ---------------------------------------------------------------- tablas
def gen_tables():
    # seno extendido: cosTab = sinTab+64 (ahorra 192 bytes)
    sin = [int(round(math.sin(a * 2 * math.pi / 256) * 127)) & 0xFF
           for a in range(256)]
    # deltaDist (8.8 celdas) = 32768/|componente| ; indice 0..128
    inv = [32767] + [min(32767, round(32768 / i)) for i in range(1, 129)]
    # altura pared: indice = perp>>2 (1/64 celda), h = 108/perp celdas
    height = [170] + [min(170, round(3328 / i)) for i in range(1, 256)]
    # Degradado techo/suelo por bandas (filas, byte) para 136 filas:
    # techo azul oscuro -> morado -> negro; suelo negro -> rojo.
    view_bands = [(10, solid(9)), (20, solid(2)), (62, 0),
                  (24, solid(2)), (20, solid(3)), (0, 0)]
    # paso de escalado 16 texels en H filas, formato 8.8: 4096/H
    step = [0] + [round(4096 / h) for h in range(1, 171)]
    mul80 = [i * 80 for i in range(25)]
    s = ["; Generado por gen_assets.py - no editar a mano",
         "mul80Tab:", dw(mul80),
         "sinTab:", db(sin),
         "invTab:", dw(inv), "heightTab:", db(height),
         "stepTab:", dw(step),
         "viewBands:", db([v for pair in view_bands for v in pair])]
    return "\n".join(s) + "\n"

# ---------------------------------------------------------------- texturas
# Cada textura: 16 cadenas de 16 caracteres -> pen por caracter.
CHARPEN = {'.': 0, 'g': 1, 'r': 2, 'R': 3, 'o': 4, 'y': 5, 'v': 6,
            'V': 7, 'G': 8, 'b': 9, 'c': 10, 'w': 11, 's': 12, 'p': 13,
            'm': 14, 'u': 15}

def brick():
    rows = []
    for y in range(16):
        if y % 4 == 3:
            rows.append("gggggggggggggggg")
        else:
            off = 4 if (y // 4) % 2 else 0
            row = list("rrrrrrrrrrrrrrrr")
            for x in range(16):
                if (x + off) % 8 == 7:
                    row[x] = 'g'
                elif (x + y) % 5 == 0:
                    row[x] = 'R'
            rows.append("".join(row))
    return rows

def tech():
    rows = []
    for y in range(16):
        row = list("wwwwwwwwwwwwwwww")
        if y in (0, 15):
            row = list("................")
        elif y in (2, 3):
            row = list("gbbccbbccbbccbbg")
        elif y in (11, 12):
            row = list("g..y....y....y.g")
        else:
            row[0] = row[15] = '.'
            if y == 7:
                row = list("................")
        rows.append("".join(row))
    return rows

def stone():
    rows = []
    for y in range(16):
        row = []
        for x in range(16):
            if y % 5 == 4 or (x + (y // 5) * 3) % 6 == 5:
                row.append('.')
            elif (x * 7 + y * 3) % 11 == 0:
                row.append('g')
            else:
                row.append('w')
        rows.append("".join(row))
    return rows

def door_tex(locked=False):
    rows = []
    for y in range(16):
        row = list("wwwwwwwwwwwwwwww")
        row[0] = row[15] = '.'
        if y in (0, 15):
            row = list("................")
        elif y in (4, 11):
            row = list("gyyyyyyyyyyyyyyg")
        elif 6 <= y <= 9:
            row[7] = row[8] = 'R' if locked else 'G'
            row[6] = row[9] = '.'
        rows.append("".join(row))
    return rows

def exit_tex():
    rows = []
    for y in range(16):
        row = list("VVVVVVVVVVVVVVVV")
        if y in (0, 15):
            row = list("................")
        elif 2 <= y <= 5:
            # letrero EXIT simplificado: bloques claros
            row = list("Vww.w.w..w.ww..V") if y in (2, 5) else list("Vw..w.w.w..w....V")
            row = (row + list("V" * 16))[:16]
        elif y == 8:
            row = list("VyyyyyyyyyyyyyyV")
        elif y > 9:
            row[7] = row[8] = '.'
        rows.append("".join(row))
    return rows

def hell():
    rows = []
    for y in range(16):
        row = []
        for x in range(16):
            v = (x * 5 + y * 7 + ((x ^ y) * 3)) % 13
            row.append('R' if v < 5 else 'r' if v < 9 else 'o' if v < 11 else 'y')
        if y > 12:
            row = ['o' if (x + y) % 3 else 'y' for x in range(16)]
        rows.append("".join(row))
    return rows

def metal():
    rows = []
    for y in range(16):
        row = list("wwwwwwwwwwwwwwww")
        if y % 8 == 7:
            row = list("................")
        row[0] = row[8] = 'm'
        if y in (1, 9):
            row[1] = row[9] = 'w'
        if y in (6, 14):
            row[7] = row[15] = 'm'
        rows.append("".join(row))
    return rows

def marble():
    rows = []
    for y in range(16):
        row = []
        for x in range(16):
            if (x + y * 2) % 9 == 0 or (x - y) % 13 == 0:
                row.append('G')
            elif y % 8 == 7:
                row.append('.')
            else:
                row.append('w' if (x + y) % 4 else 'g')
        rows.append("".join(row))
    return rows

# id de textura en el mapa: 1 ladrillo,2 tech,3 piedra,4 puerta,
# 5 puerta llave,6 salida,7 infierno,8 metal,9 marmol
TEXTURES = [brick(), tech(), stone(), door_tex(False), door_tex(True),
            exit_tex(), hell()]

def gen_textures():
    out = ["; Texturas [tex][lado][texX][texY] bytes solidos modo 0",
           "texData:"]
    for tex in TEXTURES:
        for side in (0, 1):
            for tx in range(16):
                col = []
                for ty in range(16):
                    pen = CHARPEN[tex[ty][tx]]
                    if side:
                        pen = DARK[pen]
                    col.append(solid(pen))
                out.append(db(col))
    return "\n".join(out) + "\n"

# ---------------------------------------------------------------- sprites
# 16x16, ' ' transparente. Se guarda byte solido; 0 = transparente
# (el arte evita el pen 0; contornos en pen 14).
def spr(rows):
    assert len(rows) == 16, len(rows)
    assert all(len(r) <= 16 for r in rows), rows
    data = []
    for tx in range(16):            # por columnas, como las texturas
        for ty in range(16):
            ch = rows[ty].ljust(16)[tx]
            data.append(0 if ch == ' ' else solid(CHARPEN[ch]))
    return data

ZOMBIE_A = [
"     mmmmmm     ",
"    mssssssm    ",
"    msmsmsmm    ",
"    mssssssm    ",
"    mmssssmm    ",
"   mmvvvvvvmm   ",
"  mvvvRvvvvvrm  ",
"  mvvmvvvvvvm   ",
"  mssmvvvvvmm   ",
"   mmvvvvvv     ",
"     mvvvv      ",
"    mmv mvm     ",
"    mvm mvm     ",
"    mvm  mvm    ",
"   mmm    mmm   ",
"                ",
]
ZOMBIE_B = [
"     mmmmmm     ",
"    mssssssm    ",
"    msmsmsmm    ",
"    mssssssm    ",
"    mmssssmm    ",
"   mmvvvvvvmm   ",
"  mvvvRvvvvvrm  ",
"   mmvvvvvvm    ",
"    mvvvssm     ",
"     vvvvv      ",
"    mvvvv       ",
"    mvm mvm     ",
"   mvm   mvm    ",
"   mvm    mvm   ",
"  mmm      mmm  ",
"                ",
]
ZOMBIE_ATK = [
"     mmmmmm     ",
"    mssssssm    ",
"    msmsmsmm    ",
"    mssssssm    ",
"    mmssssmm    ",
"   mmvvvvvvmm   ",
"  mvvvRvvvvvssy ",
"  mvvmvvvvvmm   ",
"  mssmvvvvv     ",
"   mmvvvvvv     ",
"     mvvvv      ",
"    mmv mvm     ",
"    mvm mvm     ",
"    mvm  mvm    ",
"   mmm    mmm   ",
"                ",
]
ZOMBIE_PAIN = [
"     mmmmmm     ",
"    mssssssm    ",
"    mRmRRRmm    ",
"    mssRRssm    ",
"     mmmmm      ",
"   mmvvvvvvmm   ",
"  mvvvRRRRRvrm  ",
"  mvvmvRRvvvm   ",
"  mssmvvvvvmm   ",
"   mmvvvvvv     ",
"     mvvvv      ",
"    mmv mvm     ",
"    mvm mvm     ",
"    mvm  mvm    ",
"   mmm    mmm   ",
"                ",
]
ZOMBIE_DIE = [
"                ",
"                ",
"     mmmmmm     ",
"    mssssssm    ",
"    mRRRRRRm    ",
"   mmvvvvvvmm   ",
"  mvvvRRRRRvrm  ",
"  mssmvvvvvmm   ",
"   mmvvvvvv     ",
"     mvvvv      ",
"    mmvvvvmm    ",
"   mvm    mvm   ",
"  mvm      mvm  ",
" mmm        mmm ",
"                ",
"                ",
]
CORPSE = [
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"   mmvvvvvvmm   ",
"  mssmRRRRRvvrm ",
" mmmmmmmmmmmmmm ",
"                ",
]
IMP_A = [
"   mm      mm   ",
"    mm    mm    ",
"     mmmmmmm    ",
"    mpppppppm   ",
"    mpmppmpm    ",
"    mppRRppm    ",
"    mmppppmm    ",
"   mmrrrrrrmm   ",
"  mrrmrrrrmrrm  ",
"  mppmrrrrmppm  ",
"   mmrrrrrrmm   ",
"     mrrrr      ",
"    mrm  mrm    ",
"    mrm  mrm    ",
"   mmm    mmm   ",
"                ",
]
IMP_B = [
"   mm      mm   ",
"    mm    mm    ",
"     mmmmmmm    ",
"    mpppppppm   ",
"    mpmppmpm    ",
"    mppRRppm    ",
"    mmppppmm    ",
"   mmrrrrrrmm   ",
"   mrrrrrrrrm   ",
"    mrrmppmm    ",
"     rrrrrr     ",
"    mrrrr       ",
"    mrm mrm     ",
"   mrm   mrm    ",
"  mmm     mmm   ",
"                ",
]
IMP_ATK = [
"   mm      mm   ",
"    mm    mm    ",
"     mmmmmmm    ",
"    mpppppppm   ",
"    mpmppmpm    ",
"    mppRRppm    ",
"    mmppppmm    ",
"   mmrrrrrrmm   ",
"  mrrmrrrrmooy  ",
"  mppmrrrrmm    ",
"   mmrrrrrrmm   ",
"     mrrrr      ",
"    mrm  mrm    ",
"    mrm  mrm    ",
"   mmm    mmm   ",
"                ",
]
IMP_PAIN = [
"   mm      mm   ",
"    mm    mm    ",
"     mmmmmmm    ",
"    mpppppppm   ",
"    mRmRRRRm    ",
"    mppRRppm    ",
"     mmmmm      ",
"   mmrrRRrrmm   ",
"  mrrmRRRRmrrm  ",
"  mppmrrrrmppm  ",
"   mmrrrrrrmm   ",
"     mrrrr      ",
"    mrm  mrm    ",
"    mrm  mrm    ",
"   mmm    mmm   ",
"                ",
]
IMP_DIE = [
"                ",
"                ",
"   mm      mm   ",
"    mmmmmmmm    ",
"    mpppppppm   ",
"    mRRRRRRRm   ",
"   mmrrrrrrmm   ",
"  mrrmRRRRmrrm  ",
"  mppmrrrrmppm  ",
"   mmrrrrrrmm   ",
"     mrrrr      ",
"    mmrrrrmm    ",
"   mrm    mrm   ",
"  mmm      mmm  ",
"                ",
"                ",
]
BARREL = [
"                ",
"                ",
"                ",
"                ",
"     mmmmmm     ",
"    mVVVVVVm    ",
"    mVGGGGVm    ",
"    mmmmmmmm    ",
"    mVVVVVVm    ",
"    mVyyyyVm    ",
"    mmmmmmmm    ",
"    mVVVVVVm    ",
"    mVVVVVVm    ",
"    mmmmmmmm    ",
"                ",
"                ",
]
BARREL_BOOM = [
"   y  o    y    ",
"  ooyyoooyyoo   ",
"   yRRRRRRy     ",
"  oRyyyyyyRo    ",
"  yRyooyoyRy    ",
" oRyyyyyyyyRo   ",
"  yRyooyoyRy    ",
"  oRyyyyyyRo    ",
"   yRRRRRRy     ",
"  ooyyoooyyoo   ",
"   y  o    y    ",
"                ",
"                ",
"                ",
"                ",
"                ",
]
HEALTH = [
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"    mmmmmmmm    ",
"    mwwRRwwm    ",
"    mwRRRRwm    ",
"    mwwRRwwm    ",
"    mmmmmmmm    ",
"                ",
"                ",
"                ",
]
BULLETS = [
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"    mmmmmmmm    ",
"    myyyyyym    ",
"    mmmmmmmm    ",
"                ",
"                ",
"                ",
"                ",
]
SHELLS = [
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"    mmmmmmmm    ",
"    mRRRRRRm    ",
"    mmmmmmmm    ",
"                ",
"                ",
"                ",
"                ",
]
SHOTGUN_PK = [
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"   mmmmmmmmmmm  ",
"  mrrmmmmmmmgm  ",
"   mmmmmmmmmmm  ",
"                ",
"                ",
"                ",
"                ",
]
CHAINGUN_PK = [
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"   mmmmmmmmmmm  ",
"  mgmgmgmgmgmm  ",
"   mmmmmmmmmmm  ",
"                ",
"                ",
"                ",
"                ",
]
KEYCARD = [
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"     mmmmmm     ",
"     mRRRRm     ",
"     mRwwRm     ",
"     mRRRRm     ",
"     mmmmmm     ",
"                ",
"                ",
"                ",
]
ARMOR_PK = [
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"                ",
"    mmmmmmmm    ",
"    mVVGGVVm    ",
"    mVGGGGVm    ",
"     mVVVVm     ",
"      mmm       ",
"                ",
"                ",
"                ",
]
FIREBALL = [
"                ",
"                ",
"                ",
"                ",
"                ",
"      ooy       ",
"     oyyyoo     ",
"    oywwwwyo    ",
"    oywyywyo    ",
"     oyyyoo     ",
"      ooy       ",
"                ",
"                ",
"                ",
"                ",
"                ",
]


# Demonio (pinky) cuerpo a cuerpo: rosa, cuernos, boca enorme.
DEMON_A = [
"  mm        mm  ",
" mwwm      mwwm ",
"  mmmmmmmmmmmm  ",
" mppppppppppppm ",
" mpmmppppppmm pm".replace(" ",""),
" mppRRRRRRRRppm ",
" mpRwRwRwRwRppm ",
"  mppppppppppm  ",
" mmppppppppppmm ",
"mppmpprrrrrppmpp",
"mssmpprrrrrpmssm",
" mmppppppppppmm ",
"    mpp    ppm  ",
"    mpp    ppm  ",
"   mmmm    mmmm ",
"                ",
]
DEMON_B = [
"  mm        mm  ",
" mwwm      mwwm ",
"  mmmmmmmmmmmm  ",
" mppppppppppppm ",
" mpmmppppppmm pm".replace(" ",""),
" mppRRRRRRRRppm ",
" mpRwRwRwRwRppm ",
"  mppppppppppm  ",
" mmppppppppppmm ",
"mppmpprrrrrppmpp",
"mssmpprrrrrpmssm",
" mmppppppppppmm ",
"   mpp      ppm ",
"  mpp        ppm",
" mmmm        mmm",
"                ",
]
DEMON_ATK = [
"  mm        mm  ",
" mwwm      mwwm ",
"  mmmmmmmmmmmm  ",
" mppppppppppppm ",
" mpRRppppppRRpm ",
" mppRRRRRRRRppm ",
" mpRwRwRRRwRwpm ",
" mpRRRRRRRRRRpm ",
" mmppRwRwRwppmm ",
"mppmpprrrrrppmpp",
"mssmpprrrrrpmssm",
" mmppppppppppmm ",
"    mpp    ppm  ",
"    mpp    ppm  ",
"   mmmm    mmmm ",
"                ",
]
# Marine de espaldas para la portada (recreacion original).
MARINE = [
"     mmmmmm     ",
"    mVVVVVVm    ",
"    mVmmmmVm    ",
"    mVVVVVVm    ",
"     mssssm     ",
"  mmmVVVVVVmmm  ",
" mVVVmrrrrmVVVm ",
"mVVVmrroorrmVVVm",
"mssVmrrrrrrmVssm",
"mss mrooorrm mss",
" mm mrrrrrrm mm ",
"    mmmmmmmm    ",
"    mVVVVVVm    ",
"    mVV  VVm    ",
"    mVV  VVm    ",
"   mmmm  mmmm   ",
]

# Orden de sprites (indice = id en el ASM)
SPRITES = [ZOMBIE_A, ZOMBIE_B, ZOMBIE_ATK, ZOMBIE_PAIN, ZOMBIE_DIE,
           IMP_A, IMP_B, IMP_ATK, IMP_PAIN, IMP_DIE, CORPSE, BARREL,
           BARREL_BOOM, HEALTH, BULLETS, SHELLS, SHOTGUN_PK,
           KEYCARD, ARMOR_PK, FIREBALL,
           DEMON_A, DEMON_B, DEMON_ATK, MARINE]
SPR_NAMES = ["zombieA", "zombieB", "zombieAtk", "zombiePain", "zombieDie",
             "impA", "impB", "impAtk", "impPain", "impDie", "corpse",
             "barrel", "barrelBoom", "healthPk", "bulletsPk", "shellsPk",
             "shotgunPk", "keyPk", "armorPk", "fireball",
             "demonA", "demonB", "demonAtk", "marine"]

def gen_sprites():
    out = ["; Sprites 16x16 por columnas, 0=transparente", "sprData:"]
    for name, rows in zip(SPR_NAMES, SPRITES):
        out.append("; " + name)
        out.append(db(spr(rows)))
    return "\n".join(out) + "\n"

# ---------------------------------------------------------------- armas/cara
# Armas 20x18 (fila a fila), se dibujan con escala vertical x2.
PISTOL = [
"       mmmmmm       ",
"      mggggggm      ",
"      mgmmmmgm      ",
"      mggggggm      ",
"      mmmmmmmm      ",
"     mmggggggmm     ",
"    mmggggggggmm    ",
"    mggggggggggm    ",
"    mmmmmmmmmmmm    ",
"   mmggggggggggmm   ",
"   mggggggggggggm   ",
"   mmmmmmmmmmmmmm   ",
"    mmssssssssmm    ",
"   mmssssssssssmm   ",
"   mssssssssssssm   ",
"   mssssssssssssm   ",
"  mmssssssssssssmm  ",
"  mmmmmmmmmmmmmmmm  ",
]
SHOTGUN = [
"       mmmmmm       ",
"      mggggggm      ",
"      mgmmmmgm      ",
"      mmmmmmmm      ",
"     mmrrrrrrmm     ",
"    mmrrrrrrrrmm    ",
"    mrrmrrrrmrrm    ",
"    mmmmmmmmmmmm    ",
"   mmggggggggggmm   ",
"   mggggggggggggm   ",
"   mmmmmmmmmmmmmm   ",
"    mmrrrrrrrrmm    ",
"   mmssssssssssmm   ",
"   mssssssssssssm   ",
"   mssssssssssssm   ",
"   mssssssssssssm   ",
"  mmssssssssssssmm  ",
"  mmmmmmmmmmmmmmmm  ",
]
FLASH = [
"  y    yyyyyy    y  ",
"   y  yooooooy  y   ",
"     oyoyyyyoyo     ",
"      yooooooy      ",
"       yyyyyy       ",
"                    ",
]
WEAPONS = [PISTOL, SHOTGUN]
WEAPON_W, WEAPON_H = 20, 18

def gen_weapons():
    out = ["; Armas 20x18 por filas, 0=transparente", "weaponData:"]
    for rows in WEAPONS:
        data = []
        for ty in range(WEAPON_H):
            for tx in range(WEAPON_W):
                ch = rows[ty].ljust(WEAPON_W)[tx]
                data.append(0 if ch == ' ' else solid(CHARPEN[ch]))
        out.append(db(data, per=20))
    out.append("; Fogonazo 20x6 por filas, 0=transparente")
    out.append("flashData:")
    data = []
    for ty in range(6):
        for tx in range(20):
            ch = FLASH[ty].ljust(20)[tx]
            data.append(0 if ch == ' ' else solid(CHARPEN[ch]))
    out.append(db(data, per=20))
    # runs opacos por fila (inicio,longitud) para dibujar con LDIR
    def runs(rows):
        out_r = []
        for row in rows:
            idx = [i for i,c in enumerate(row.ljust(20)) if c != ' ']
            out_r += [idx[0], idx[-1]-idx[0]+1] if idx else [0,0]
        return out_r
    out.append("; Runs de arma: pistola 18 filas, escopeta 18 filas")
    out.append("weaponMeta:")
    out.append(db(runs(PISTOL) + runs(SHOTGUN), per=20))
    out.append("flashMeta:")
    out.append(db(runs(FLASH), per=20))
    return "\n".join(out) + "\n"

FACE = [
"   mmmmmmmm   ",
"  mrrrrrrrrm  ",
"  mrssssssrm  ",
"  mssssssssm  ",
"  msmmssmmsm  ",
"  mswmssmwsm  ",
"  mssssssssm  ",
"   mssmmssm   ",
"   mssssssm   ",
"   msmmmmmsm  ",
"    mssssm    ",
"     mmmm     ",
]
def face_variant(blood_rows):
    rows = [list(r) for r in FACE]
    for y, xs in blood_rows:
        for x in xs:
            if rows[y][x] == 's':
                rows[y][x] = 'R'
    return ["".join(r) for r in rows]

FACES = [FACE,
         face_variant([(3, [3, 4]), (4, [3]), (7, [8, 9])]),
         face_variant([(3, [3, 4, 9, 10]), (4, [3, 10]), (5, [4, 9]),
                       (7, [5, 8, 9]), (8, [6, 7])])]
FACE_W, FACE_H = 14, 12

def gen_faces():
    out = ["; Cara HUD 14x12 por filas x3 estados", "faceData:"]
    for rows in FACES:
        data = []
        for ty in range(FACE_H):
            for tx in range(FACE_W):
                ch = rows[ty].ljust(FACE_W)[tx]
                data.append(0 if ch == ' ' else solid(CHARPEN[ch]))
        out.append(db(data, per=14))
    return "\n".join(out) + "\n"

# ---------------------------------------------------------------- nivel
# 24x16. T tech, S piedra, # ladrillo, H infierno, M metal, W marmol,
# D puerta, L puerta con llave, X salida, P jugador, z zombie, i imp,
# b barril, h salud, a balas, s cartuchos, g escopeta, c ametralladora,
# k llave roja, r armadura.
MAP = [
"HHHHHHHHHHXXXXHHHHHHHHHH",
"H......H...i.d.H.......H",
"H..g...H.......H...k...H",
"H......H...b...H...i...H",
"H..a...H.......H.......H",
"SSSDSSSSSSSSSLSSSSSSDSSS",
"T.....d................T",
"T..z...HH....z....HH...T",
"T......HH....b....HH.z.T",
"T..b................h..T",
"T....z......i......z...T",
"SSSDSSSSSSSSSDSSSSSSDSSS",
"T......S...........S...T",
"T..P...S...a...s...S.d.T",
"T..h...S.....r.....S...T",
"TTTTTTTTTTTTTTTTTTTTTTTT",
]
MAP_W, MAP_H = 24, 16
WALL_ID = {'#': 1, 'T': 2, 'S': 3, 'D': 4, 'L': 5, 'X': 6, 'H': 7}
# tipos de entidad
ENT = {'z': 1, 'i': 2, 'b': 3, 'h': 4, 'a': 5, 's': 6, 'g': 7,
       'k': 9, 'r': 10, 'd': 12}
ENT_HP = {1: 30, 2: 45, 3: 20, 12: 90}

def gen_level():
    assert len(MAP) == MAP_H
    assert all(c in WALL_ID for c in MAP[0]+MAP[-1])
    assert all(r[0] in WALL_ID and r[-1] in WALL_ID for r in MAP)
    cells, ents, doors = [], [], []
    player = None
    for y, row in enumerate(MAP):
        assert len(row) == MAP_W, (y, len(row), row)
        for x, ch in enumerate(row):
            if ch in WALL_ID:
                cells.append(WALL_ID[ch])
                if ch in 'DL':
                    doors.append((x, y, 1 if ch == 'L' else 0))
            else:
                cells.append(0)
                if ch == 'P':
                    player = (x, y)
                elif ch in ENT:
                    ents.append((ENT[ch], x, y))
                elif ch != '.':
                    raise ValueError(ch)
    packed = [cells[i] | (cells[i+1] << 4) for i in range(0, len(cells), 2)]
    out = ["; Mapa 24x16 empaquetado a nibbles (bajo = primera celda)",
           "mapData:", db(packed, per=24),
           "; Entidades iniciales: tipo, x, y (celdas)",
           "entInit:"]
    for t, x, y in ents:
        out.append("        db %d,%d,%d" % (t, x, y))
    out.append("ENT_INIT_COUNT equ %d" % len(ents))
    out.append("; Puertas: x, y, con llave (0/1)")
    out.append("doorInit:")
    for x, y, locked in doors:
        out.append("        db %d,%d,%d" % (x, y, locked))
    out.append("DOOR_COUNT equ %d" % len(doors))
    out.append("PLAYER_START_X equ %d" % player[0])
    out.append("PLAYER_START_Y equ %d" % player[1])
    print("nivel: %d entidades, %d puertas, jugador %s" %
          (len(ents), len(doors), player))
    return "\n".join(out) + "\n"

# ---------------------------------------------------------------- portada
# Portada de carga original inspirada en la clasica: cielo infernal,
# siluetas, portal, suelo con lava. Se emite como lista de rectangulos
# (x,y,w,h,pen en columnas de byte/filas) que dibuja el ASM, mas la
# fuente 5x7 del logo DOOM-FOCA. Sin assets de id Software.
def cover_rects():
    r = []
    # cielo infernal oscuro con resplandor en el horizonte
    for y, h, pen in [(0,20,0),(20,16,2),(36,14,0),(50,12,2),
                      (62,10,3),(72,10,4),(82,8,3),(90,14,2),
                      (104,16,0)]:
        r.append((0,y,80,h,pen))
    # brasas en el cielo
    for i in range(10):
        x = (i*37+11) % 78
        y = (i*23+5) % 58
        r.append((x,y,1,2,5 if i%3 else 4))
    # siluetas de montanas/edificios
    sil = [(0,74,7,46),(5,64,5,56),(9,80,6,40),(14,70,4,50),
           (62,68,5,52),(66,78,6,42),(71,62,5,58),(75,76,5,44),
           (18,86,5,34),(57,88,5,32)]
    for x,y,w,h in sil:
        r.append((x,y,w,h,0))
        r.append((x,y,w,2,2))
    # portal infernal tras el marine
    r += [(31,52,18,68,2),(33,54,14,66,9),(36,58,8,62,10),
          (31,52,18,3,3),(31,117,18,3,3)]
    # suelo oscuro
    for y,h,pen in [(120,16,3),(136,20,2),(156,44,0)]:
        r.append((0,y,80,h,pen))
    # grietas de lava y rocas
    for i in range(8):
        x=(i*29+3)%74; y=124+(i*17)%46
        r.append((x,y,3+(i%4),2,4 if i%2 else 5))
    for i in range(5):
        x=(i*41+7)%76; y=126+(i*31)%42
        r.append((x,y,2,3,1))
    # llamas laterales
    for bx in (3,74):
        for i in range(5):
            r.append((bx+(i%2),132-i*7,2,8,3 if i%2 else 4))
            r.append((bx,136-i*7,1,5,5))
    return r

LOGO_FONT = {
 'D': ["#### ","#   #","#   #","#   #","#   #","#   #","#### "],
 'O': [" ### ","#   #","#   #","#   #","#   #","#   #"," ### "],
 'M': ["#   #","## ##","# # #","# # #","#   #","#   #","#   #"],
 'F': ["#####","#    ","#    ","#### ","#    ","#    ","#    "],
 'C': [" ####","#    ","#    ","#    ","#    ","#    "," ####"],
 'A': [" ### ","#   #","#   #","#####","#   #","#   #","#   #"],
}
LOGO_ORDER = "DOMFCA"

def gen_cover():
    out = ["; Portada: rectangulos x,y,w,h,pen (255 = fin)", "coverRects:"]
    data = []
    for x,y,w,h,pen in cover_rects():
        data += [x,y,w,h,pen]
    data.append(255)
    out.append(db(data, per=20))
    out.append("; Fuente logo 5x7, orden " + LOGO_ORDER + " (bit4 = izquierda)")
    out.append("logoFont:")
    for ch in LOGO_ORDER:
        rows = []
        for row in LOGO_FONT[ch]:
            v = 0
            for i,c in enumerate(row.ljust(5)):
                if c == '#':
                    v |= 1 << (4-i)
            rows.append(v)
        out.append(db(rows, per=7))
    # indices de letras: D=0 O=1 M=2 F=3 C=4 A=5
    out.append("logoDoom: db 0,1,1,2,255")
    out.append("logoFoca: db 3,1,4,5,255")
    return "\n".join(out) + "\n"

if __name__ == '__main__':
    open('tables.inc', 'w').write(gen_tables())
    open('assets.inc', 'w').write(
        "; Generado por gen_assets.py - no editar a mano\n" +
        gen_textures() + gen_sprites() + gen_weapons() + gen_faces() +
        gen_level() + gen_cover())
    print("tables.inc y assets.inc generados")
