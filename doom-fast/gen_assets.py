#!/usr/bin/env python3
"""Genera tables.inc y assets.inc para DOOM-FAST CPC.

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
           for a in range(320)]
    # deltaDist (8.8 celdas) = 32768/|componente| ; indice 0..128
    inv = [32767] + [min(32767, round(32768 / i)) for i in range(1, 129)]
    # altura pared: indice = perp>>2 (1/64 celda), h = 108/perp celdas
    height = [200] + [min(200, round(5120 / i)) for i in range(1, 512)]
    # Degradado techo/suelo por fila de la ventana (136 filas):
    # techo azul oscuro -> negro cerca del horizonte; suelo al reves.
    ceil_rows, floor_rows = [], []
    for r in range(104):
        if r < 52:
            ceil_rows.append(solid(9) if r < 8 else solid(14) if r < 22 else solid(0))
            floor_rows.append(0)
        else:
            ceil_rows.append(0)
            floor_rows.append(solid(0) if r < 78 else solid(14) if r < 94 else solid(2))
    # paso de escalado 16 texels en H filas, formato 8.8: 4096/H
    step = [0] + [round(4096 / h) for h in range(1, 201)]
    mul80 = [i * 80 for i in range(25)]
    s = ["; Generado por gen_assets.py - no editar a mano",
         "mul80Tab:", dw(mul80),
         "sinTab:", db(sin), "cosTab equ sinTab+64",
         "invTab:", dw(inv), "heightTab:", db(height),
         "stepTab:", dw(step),
         "viewRowByte:", db([c | f for c, f in zip(ceil_rows, floor_rows)])]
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
            row = list("mmmmmmmmmmmmmmmm")
        elif y in (2, 3):
            row = list("gbbccbbccbbccbbg")
        elif y in (11, 12):
            row = list("g..y....y....y.g")
        else:
            row[0] = row[15] = 'm'
            if y == 7:
                row = list("mmmmmmmmmmmmmmmm")
        rows.append("".join(row))
    return rows

def stone():
    rows = []
    for y in range(16):
        row = []
        for x in range(16):
            if y % 5 == 4 or (x + (y // 5) * 3) % 6 == 5:
                row.append('m')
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
        row[0] = row[15] = 'm'
        if y in (0, 15):
            row = list("mmmmmmmmmmmmmmmm")
        elif y in (4, 11):
            row = list("gyyyyyyyyyyyyyyg")
        elif 6 <= y <= 9:
            row[7] = row[8] = 'R' if locked else 'G'
            row[6] = row[9] = 'm'
        rows.append("".join(row))
    return rows

def exit_tex():
    rows = []
    for y in range(16):
        row = list("VVVVVVVVVVVVVVVV")
        if y in (0, 15):
            row = list("mmmmmmmmmmmmmmmm")
        elif 2 <= y <= 5:
            # letrero EXIT simplificado: bloques claros
            row = list("Vww.w.w..w.ww..V") if y in (2, 5) else list("Vw..w.w.w..w....V")
            row = (row + list("V" * 16))[:16]
        elif y == 8:
            row = list("VyyyyyyyyyyyyyyV")
        elif y > 9:
            row[7] = row[8] = 'm'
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
            row = list("mmmmmmmmmmmmmmmm")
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
                row.append('m')
            else:
                row.append('w' if (x + y) % 4 else 'g')
        rows.append("".join(row))
    return rows

# id de textura en el mapa: 1 ladrillo,2 tech,3 piedra,4 puerta,
# 5 puerta llave,6 salida,7 infierno,8 metal,9 marmol
TEXTURES = [brick(), tech(), stone(), door_tex(False), door_tex(True),
            exit_tex()]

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

# Orden de sprites (indice = id en el ASM)
SPRITES = [ZOMBIE_A, ZOMBIE_B, ZOMBIE_ATK, ZOMBIE_PAIN, ZOMBIE_DIE,
           IMP_A, IMP_B, IMP_ATK, IMP_PAIN, IMP_DIE, CORPSE, BARREL,
           BARREL_BOOM, HEALTH, BULLETS, SHELLS, SHOTGUN_PK,
           CHAINGUN_PK, KEYCARD, ARMOR_PK, FIREBALL]
SPR_NAMES = ["zombieA", "zombieB", "zombieAtk", "zombiePain", "zombieDie",
             "impA", "impB", "impAtk", "impPain", "impDie", "corpse",
             "barrel", "barrelBoom", "healthPk", "bulletsPk", "shellsPk",
             "shotgunPk", "chaingunPk", "keyPk", "armorPk", "fireball"]

def gen_sprites():
    out = ["; Sprites 16x16 por columnas, 0=transparente", "sprData:"]
    for name, rows in zip(SPR_NAMES, SPRITES):
        out.append("; " + name)
        out.append(db(spr(rows)))
    return "\n".join(out) + "\n"

# ---------------------------------------------------------------- armas/cara
# Armas 20x16 (fila a fila), se dibujan con escala vertical x2.
PISTOL = [
"      mmmmmm      ",
"     mggggggm     ",
"     mggggggm     ",
"     mmmmmmmm     ",
"    mmggggggmm    ",
"    mggggggggm    ",
"    mmmmmmmmmm    ",
"   mmggggggggmm   ",
"   mggggggggggm   ",
"   mmmmmmmmmmmm   ",
"    mmssssssmm    ",
"    mssssssssm    ",
"    mssssssssm    ",
"   mmssssssssmm   ",
"   mmmmmmmmmmmm   ",
"                  ",
]
PISTOL_FIRE = [
"   y  yyyyyy  y   ",
"    yoyoooooy     ",
"     mggggggm     ",
"     mmmmmmmm     ",
"    mmggggggmm    ",
"    mggggggggm    ",
"    mmmmmmmmmm    ",
"   mmggggggggmm   ",
"   mggggggggggm   ",
"   mmmmmmmmmmmm   ",
"    mmssssssmm    ",
"    mssssssssm    ",
"    mssssssssm    ",
"   mmssssssssmm   ",
"   mmmmmmmmmmmm   ",
"                  ",
]
SHOTGUN = [
"       mmmm       ",
"      mggggm      ",
"      mggggm      ",
"      mmmmm       ",
"     mmrrrrmm     ",
"     mrrrrrrm     ",
"     mmmmmmmm     ",
"    mmggggggmm    ",
"    mggggggggm    ",
"    mmmmmmmmmm    ",
"     mmssssmm     ",
"     mssssssm     ",
"     mssssssm     ",
"    mmssssssmm    ",
"    mmmmmmmmmm    ",
"                  ",
]
SHOTGUN_FIRE = [
"   y  yyyyyy  y   ",
"    yoyoooooy     ",
"     yyoooo yy    ",
"      mmmmm       ",
"     mmrrrrmm     ",
"     mrrrrrrm     ",
"     mmmmmmmm     ",
"    mmggggggmm    ",
"    mggggggggm    ",
"    mmmmmmmmmm    ",
"     mmssssmm     ",
"     mssssssm     ",
"     mssssssm     ",
"    mmssssssmm    ",
"    mmmmmmmmmm    ",
"                  ",
]
CHAINGUN = [
"    mm  mm  mm    ",
"   mggm mggm mggm ",
"   mggm mggm mggm ",
"    mm  mm  mm    ",
"     mmmmmmmm     ",
"    mggggggggm    ",
"    mgmmmmmmgm    ",
"    mggggggggm    ",
"   mmggggggggmm   ",
"   mmmmmmmmmmmm   ",
"    mmssssssmm    ",
"    mssssssssm    ",
"    mssssssssm    ",
"   mmssssssssmm   ",
"   mmmmmmmmmmmm   ",
"                  ",
]
CHAINGUN_FIRE = [
"  y  y  y  y  y   ",
"   yoy yoy yoy    ",
"    mggm mggm     ",
"    mm  mm  mm    ",
"     mmmmmmmm     ",
"    mggggggggm    ",
"    mgmmmmmmgm    ",
"    mggggggggm    ",
"   mmggggggggmm   ",
"   mmmmmmmmmmmm   ",
"    mmssssssmm    ",
"    mssssssssm    ",
"    mssssssssm    ",
"   mmssssssssmm   ",
"   mmmmmmmmmmmm   ",
"                  ",
]
WEAPONS = [PISTOL, PISTOL_FIRE, SHOTGUN, SHOTGUN_FIRE, CHAINGUN, CHAINGUN_FIRE]
WEAPON_W, WEAPON_H = 18, 16

def gen_weapons():
    out = ["; Armas 18x16 por filas, 0=transparente", "weaponData:"]
    for rows in WEAPONS:
        data = []
        for ty in range(WEAPON_H):
            for tx in range(WEAPON_W):
                ch = rows[ty].ljust(WEAPON_W)[tx]
                data.append(0 if ch == ' ' else solid(CHARPEN[ch]))
        out.append(db(data, per=18))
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
"TTTTTTTTTTXXXXTTTTTTTTTT",
"T......T...i...T.......T",
"T..g...T.......T...k...T",
"T......T...b...T...i...T",
"T..a...T.......T.......T",
"SSSDSSSSSSSSSLSSSSSSDSSS",
"T......................T",
"T..z...##....z....##...T",
"T......##....b....##.z.T",
"T..b................h..T",
"T....z......i......z...T",
"SSSDSSSSSSSSSDSSSSSSDSSS",
"T......T...........T...T",
"T..P...T...a...s...T.c.T",
"T..h...T.....r.....T...T",
"TTTTTTTTTTTTTTTTTTTTTTTT",
]
MAP_W, MAP_H = 24, 16
WALL_ID = {'#': 1, 'T': 2, 'S': 3, 'D': 4, 'L': 5, 'X': 6}
# tipos de entidad
ENT = {'z': 1, 'i': 2, 'b': 3, 'h': 4, 'a': 5, 's': 6, 'g': 7, 'c': 8,
       'k': 9, 'r': 10}
ENT_HP = {1: 30, 2: 45, 3: 20}

def gen_level():
    assert len(MAP) == MAP_H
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
    out = ["; Mapa 24x16 (0 vacio, 1-9 pared/puerta/salida)", "mapData:",
           db(cells, per=24),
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

# ---------------------------------------------------------------- musica
# Riff original en Mi menor estilo E1M1: 32 pasos (semicorchea por
# iteracion de render). Periodos AY (1 MHz): E2=759 Eb2=803 D2=851
# G2=638 A2=568 Bb2=536 B2=506 E3=379. Lead una octava arriba.
def period(freq):
    return round(1_000_000 / (16 * freq))
NOTE = {'E2': 82.41, 'Eb2': 77.78, 'D2': 73.42, 'G2': 98.0, 'A2': 110.0,
        'Bb2': 116.54, 'B2': 123.47, 'C3': 130.81, 'E3': 164.81}
RIFF = ['E2','E2','Eb2','E2','E2','D2','Eb2','E2',
        'E2','E2','Eb2','E2','E2','D2','Eb2','E2',
        'E2','E2','Eb2','E2','E2','D2','Eb2','E2',
        'G2','G2','A2','Bb2','B2','Bb2','A2','G2']

def gen_music():
    lead = [period(NOTE[n] * 2) for n in RIFF]
    bass = [period(NOTE[n]) for n in RIFF]
    out = ["; Riff: periodos AY lead (canal A) y bajo (canal B), 32 pasos",
           "riffLead:", dw(lead), "riffBass:", dw(bass)]
    return "\n".join(out) + "\n"

if __name__ == '__main__':
    open('tables.inc', 'w').write(gen_tables())
    open('assets.inc', 'w').write(
        "; Generado por gen_assets.py - no editar a mano\n" +
        gen_textures() + gen_sprites() + gen_weapons() + gen_faces() +
        gen_level() + gen_music())
    print("tables.inc y assets.inc generados")
