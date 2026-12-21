; =====================================================================
;  DOOM-FOCA HQ V1 - Raycaster tipo DOOM para Amstrad CPC 6128
;  Ensamblador Z80 puro (el unico BASIC es el cargador de 3 lineas).
;  Ventana grande 108x136 (54 rayos, columnas de 2px en modo 0),
;  texturas 16x16 clara/oscura (ladrillo, tech, piedra, puerta,
;  puerta con llave, salida e infierno), puertas correderas,
;  zombieman + imp + demonio cuerpo a cuerpo con IA por estados,
;  barriles explosivos, pistola y escopeta (sin ametralladora),
;  HUD estilo DOOM con cara y solo efectos AY en juego (sin musica).
;  Portada de carga original inspirada en la clasica al arrancar.
;
;  Lecciones Tetris/Street/DOOM-FAST aplicadas: cargador AMSDOS
;  ASCII &16, MEMORY &3FFF, ORG &4000, flyback con flanco, portada
;  y menu sin tocar el AY, teclas antes que efectos, PPI restaurado
;  a &82, guardas de flanco >=5 frames, KM_FLUSH antes de RET,
;  inicializacion explicita y nunca leer VRAM.
;
;  Cargar: RUN"DOOM.BAS" o MEMORY &3FFF: LOAD"DOOM.BIN",&4000:
;  CALL &4000. ESC en el menu sale a BASIC con RET limpio.
; --- Firmware (jumpblock, verificado en CPCWiki / Tetris / Street) --
KM_TEST_KEY     equ &BB1E   ; A=nº tecla; NZ si pulsada
TXT_OUTPUT      equ &BB5A   ; A=caracter
TXT_SET_CURSOR  equ &BB75   ; H=columna, L=fila (desde 1)
TXT_CUR_DISABLE equ &BB7E
TXT_CUR_ENABLE  equ &BB7B
TXT_SET_PEN     equ &BB90   ; A=tinta de texto
TXT_SET_PAPER   equ &BB96   ; A=tinta de fondo de texto
SCR_SET_MODE    equ &BC0E   ; A=modo (0,1,2)
SCR_SET_INK     equ &BC32   ; A=pen, B=tinta, C=tinta
SCR_SET_BORDER  equ &BC38   ; B=tinta, C=tinta
MC_WAIT_FLYBACK equ &BD19   ; espera al retrazo vertical
KM_FLUSH        equ &BD3D   ; vacia el buffer de teclado

; --- Numeros de tecla (matriz CPC: linea*8+bit, CPCWiki) ---
KEY_CURUP       equ 0
KEY_CURRIGHT    equ 1
KEY_CURDOWN     equ 2
KEY_ENTER       equ 6
KEY_CURLEFT     equ 8
KEY_RETURN      equ 18
KEY_CTRL        equ 23
KEY_P           equ 27
KEY_M           equ 38
KEY_SPACE       equ 47
KEY_E           equ 58
KEY_W           equ 59
KEY_S           equ 60
KEY_D           equ 61
KEY_1           equ 64
KEY_2           equ 65
KEY_ESC         equ 66
KEY_Q           equ 67
KEY_A           equ 69
KEY_Z           equ 71
KEY_JOYUP       equ 72
KEY_JOYDOWN     equ 73
KEY_JOYLEFT     equ 74
KEY_JOYRIGHT    equ 75
KEY_JOYFIRE     equ 76

; --- Geometria de la ventana de juego ---
VIEW_X          equ 13      ; columna de byte inicial
VIEW_W          equ 54      ; rayos = columnas de 2px = 108px
VIEW_Y          equ 6      ; fila inicial
VIEW_H          equ 136     ; filas de ventana
HORIZON         equ 74      ; VIEW_Y + VIEW_H/2
MAP_W           equ 24
MAP_H           equ 16
MAXENT          equ 24
ENT_SIZE        equ 12
MAXDOOR         equ 6
DOOR_SIZE       equ 6

; --- Tipos de entidad ---
ET_ZOMBIE       equ 1
ET_IMP          equ 2
ET_BARREL       equ 3
ET_HEALTH       equ 4
ET_BULLETS      equ 5
ET_SHELLS       equ 6
ET_SHOTGUN      equ 7
ET_KEY          equ 9
ET_ARMOR        equ 10
ET_FIREBALL     equ 11
ET_DEMON        equ 12      ; pinky cuerpo a cuerpo

; --- Estados de entidad ---
ES_DORMANT      equ 0       ; dormido / objeto en el suelo
ES_CHASE        equ 1
ES_ATTACK       equ 2
ES_PAIN         equ 3
ES_DYING        equ 4
ES_GONE         equ 5       ; muerto del todo / recogido
ES_CORPSE       equ 6       ; cadaver visible

; --- Indices de guarda de flanco ---
G_ESC           equ 0
G_START         equ 1
G_USE           equ 2
G_W1            equ 3
G_W2            equ 4
G_PAUSE         equ 6
G_MUTE          equ 7
G_START_RET     equ 8
G_USE_RET       equ 9

        org &4000

start:
        ei
        ; Inicializacion explicita de TODAS las variables (Tetris
        ; error 11): no fiarse de la RAM ni de sesiones anteriores.
        ld hl,oldSP
        ld de,oldSP+1
        ld bc,endVars-oldSP-1
        ld (hl),0
        ldir
        ld hl,&ACE1
        ld (rngState),hl
        ld (oldSP),sp
        ld sp,&A668             ; pila propia, bajo HIMEM (&A67B)
        call initScreen
        call seedRng
        call coverLoop          ; portada de carga (sin tocar el AY)
menuLoop:
        call drawMenu
        ld a,50                 ; 1 s de gracia: el RETURN del
        ld (menuTimer),a        ; RUN puede llegar tarde
menuWait:
        call waitFrame
        call readKeys
        call updateGuards
        ; El menu NO toca el AY (Tetris errores 13/14).
        ld a,(edgeGuard+G_ESC)
        or a
        jr nz,exitGame
        ld a,(menuTimer)
        or a
        jr z,menuArmed
        dec a
        ld (menuTimer),a
        jr menuWait
menuArmed:
        ld a,(edgeGuard+G_START)
        ld b,a
        ld a,(edgeGuard+G_START_RET)
        or b
        jr z,menuWait
        ; Primera partida: ahora si, efectos AY (tras leer teclas)
        ld a,(ayOn)
        or a
        jr nz,menuPlay
        call sfxInit
        ld a,1
        ld (ayOn),a
menuPlay:
        call newGame
        call gameLoop           ; A: 0=ESC,1=muerto,2=salida
        ld (endReason),a
        call sfxSilence         ; al menu en silencio, sin AY
        ld a,(endReason)
        or a
        jr z,menuLoop
        call endScreen          ; muerte o victoria + estadisticas
        jr menuLoop
exitGame:
        ld a,(ayOn)
        or a
        jr z,exitNoAy           ; ni salir del menu toca el AY
        call sfxSilence
        ld a,7                  ; mezclador: tonos/ruido apagados,
        ld c,&3F                ; puerto A del AY como entrada
        call ayWrite
exitNoAy:
        ; PPI al estado que espera el firmware: control &82
        ; (puerto A salida; &92 solo mientras escanea el).
        ld bc,&F600
        xor a
        out (c),a
        ld bc,&F700
        ld a,&82
        out (c),a
        ei
        call KM_FLUSH           ; ningun caracter fantasma a BASIC
        ld a,1
        call SCR_SET_MODE
        ld hl,defaultInks
        xor a
exitInkLoop:
        push af
        push hl
        ld b,(hl)
        ld c,b
        call SCR_SET_INK
        pop hl
        pop af
        inc hl
        inc a
        cp 4
        jr nz,exitInkLoop
        ld bc,&0101
        call SCR_SET_BORDER
        call TXT_CUR_ENABLE
        ld sp,(oldSP)
        ret


; =====================================================================
; Portada de carga: se muestra al arrancar, NO toca el AY, sale con
; ESPACIO/RETURN/ESC con guarda de flanco >=5 frames y 1 s de gracia
; (el RETURN del RUN puede llegar tarde). Luego, el menu.
; =====================================================================
coverLoop:
        call drawCover
        ld a,50
        ld (menuTimer),a
coverWait:
        call waitFrame
        call readKeys
        call updateGuards
        ld a,(menuTimer)
        or a
        jr z,coverArmed
        dec a
        ld (menuTimer),a
        jr coverWait
coverArmed:
        ld a,(edgeGuard+G_ESC)
        or a
        ret nz
        ld a,(edgeGuard+G_START)
        ld b,a
        ld a,(edgeGuard+G_START_RET)
        or b
        jr z,coverWait
        ret

; =====================================================================
; Pantalla: modo 0 y paleta
; Pens: 0 negro, 1 gris, 2 rojo oscuro, 3 rojo, 4 naranja,
; 5 amarillo, 6 oliva, 7 verde oscuro, 8 verde, 9 azul oscuro,
; 10 azul cielo, 11 blanco, 12 piel, 13 rosa, 14 magenta oscuro
; (sombra), 15 morado.
; =====================================================================
initScreen:
        ld a,0
        call SCR_SET_MODE
        ld hl,palette
        xor a
initPalLoop:
        push af
        push hl
        ld b,(hl)
        ld c,b
        call SCR_SET_INK
        pop hl
        inc hl
        pop af
        inc a
        cp 16
        jr nz,initPalLoop
        ld bc,&0000             ; borde negro
        call SCR_SET_BORDER
        call TXT_CUR_DISABLE
        ret
palette:
        db 0,13,3,6,15,24,12,9,18,1,11,26,25,16,4,7
defaultInks:
        db 1,24,20,6

; scrAddr: A=byteCol, B=y -> HL direccion VRAM (tabla mul80)
scrAddr:
        ld c,a
        ld a,b
        and 7
        add a,a
        add a,a
        add a,a
        add a,&C0
        ld h,a
        ld l,c
        ld a,b
        rrca
        rrca
        rrca
        and &1F
        add a,a
        ld e,a
        ld d,0
        push hl
        ld hl,mul80Tab
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        pop hl
        add hl,de
        ret

; nextLine: HL avanza una linea de pantalla (salto de bloque de 8).
; Solo escribe: nunca se lee VRAM.
nextLine:
        push de
        ld de,&0800
        add hl,de
        jr nc,nextLineOk
        ld de,&C050
        add hl,de
nextLineOk:
        pop de
        ret

; solidByte: A=pen -> A=byte modo 0 con los dos pixeles de ese pen
solidByte:
        push hl
        push de
        ld hl,solidTable
        ld d,0
        ld e,a
        add hl,de
        ld a,(hl)
        pop de
        pop hl
        ret
solidTable:
        db &00,&C0,&0C,&CC,&30,&F0,&3C,&FC
        db &03,&C3,&0F,&CF,&33,&F3,&3F,&FF

; fillRect: rectangulo solido en VRAM.
; Variables frX,frY,frW,frH,frPen. Solo escritura.
fillRect:
        ld a,(frPen)
        call solidByte
        ld (frByte),a
        ld a,(frY)
        ld b,a
        ld a,(frX)
        call scrAddr
        ld a,(frH)
        ld (frRows),a
fillRectRow:
        push hl
        ld a,(frW)
        ld b,a
        ld a,(frByte)
fillRectByte:
        ld (hl),a
        inc hl
        djnz fillRectByte
        pop hl
        call nextLine
        ld a,(frRows)
        dec a
        ld (frRows),a
        jr nz,fillRectRow
        ret

; setRect: A=x,B=y,C=w,D=h,E=pen -> fillRect
setRect:
        ld (frX),a
        ld a,b
        ld (frY),a
        ld a,c
        ld (frW),a
        ld a,d
        ld (frH),a
        ld a,e
        ld (frPen),a
        jp fillRect

; =====================================================================
; Texto por firmware (modo 0: 20 columnas x 25 filas)
; printAt: HL=cadena acabada en 0, D=columna, E=fila, B=pen.
; El fondo lo pone printPaper (variable).
; =====================================================================
printAt:
        ld (printPtr),hl
        push de
        ld a,b
        call TXT_SET_PEN
        ld a,(printPaper)
        call TXT_SET_PAPER
        pop de
        ld h,d
        ld l,e
        call TXT_SET_CURSOR
        ld hl,(printPtr)
printAtLoop:
        ld a,(hl)
        or a
        ret z
        push hl
        call TXT_OUTPUT
        pop hl
        inc hl
        jr printAtLoop

; printNum2: A=0..99, D=columna, E=fila, B=pen (siempre 2 digitos)
printNum2:
        ld (printVal),a
        push de
        push bc
        ld a,b
        call TXT_SET_PEN
        ld a,(printPaper)
        call TXT_SET_PAPER
        pop bc
        pop de
        ld h,d
        ld l,e
        call TXT_SET_CURSOR
        ld a,(printVal)
        ld b,0
printNum2Div:
        cp 10
        jr c,printNum2Out
        sub 10
        inc b
        jr printNum2Div
printNum2Out:
        ld (printVal),a
        ld a,b
        add a,'0'
        call TXT_OUTPUT
        ld a,(printVal)
        add a,'0'
        jp TXT_OUTPUT

; printNum3: A=0..255 (tope 999 visual), D=col, E=fila, B=pen.
; Imprime 3 digitos con ceros.
printNum3:
        ld (printVal),a
        push de
        push bc
        ld a,b
        call TXT_SET_PEN
        ld a,(printPaper)
        call TXT_SET_PAPER
        pop bc
        pop de
        ld h,d
        ld l,e
        call TXT_SET_CURSOR
        ld a,(printVal)
        ld b,0
printNum3Div:
        cp 100
        jr c,printNum3Out
        sub 100
        inc b
        jr printNum3Div
printNum3Out:
        ld (printVal),a
        ld a,b
        add a,'0'
        call TXT_OUTPUT
        ld a,(printVal)
        ld b,0
printNum3Div2:
        cp 10
        jr c,printNum3Out2
        sub 10
        inc b
        jr printNum3Div2
printNum3Out2:
        ld (printVal),a
        ld a,b
        add a,'0'
        call TXT_OUTPUT
        ld a,(printVal)
        add a,'0'
        jp TXT_OUTPUT

; printNum4: HL=0..9999, D=col, E=fila, B=pen (contador de frames)
printNum4:
        ld (printVal16),hl
        push de
        push bc
        ld a,b
        call TXT_SET_PEN
        ld a,(printPaper)
        call TXT_SET_PAPER
        pop bc
        pop de
        ld h,d
        ld l,e
        call TXT_SET_CURSOR
        ld de,1000
        call printDigit16
        ld de,100
        call printDigit16
        ld de,10
        call printDigit16
        ld hl,(printVal16)
        ld a,l
        add a,'0'
        jp TXT_OUTPUT
printDigit16:
        ld b,0
        ld hl,(printVal16)
printDigitLoop:
        or a
        sbc hl,de
        jr c,printDigitDone
        inc b
        jr printDigitLoop
printDigitDone:
        add hl,de
        ld (printVal16),hl
        ld a,b
        add a,'0'
        jp TXT_OUTPUT

; =====================================================================
; Matematicas de punto fijo (8.8 celdas, angulos de 1 byte)
; =====================================================================
; umul16x8: DE * A -> A:HL (24 bits, sin signo, desenrollado)
umul16x8:
        ld c,a
        ld hl,0
        xor a
        sla c
        jr nc,umul1
        add hl,de
        adc a,0
umul1:
        add hl,hl
        adc a,a
        sla c
        jr nc,umul2
        add hl,de
        adc a,0
umul2:
        add hl,hl
        adc a,a
        sla c
        jr nc,umul3
        add hl,de
        adc a,0
umul3:
        add hl,hl
        adc a,a
        sla c
        jr nc,umul4
        add hl,de
        adc a,0
umul4:
        add hl,hl
        adc a,a
        sla c
        jr nc,umul5
        add hl,de
        adc a,0
umul5:
        add hl,hl
        adc a,a
        sla c
        jr nc,umul6
        add hl,de
        adc a,0
umul6:
        add hl,hl
        adc a,a
        sla c
        jr nc,umul7
        add hl,de
        adc a,0
umul7:
        add hl,hl
        adc a,a
        sla c
        ret nc
        add hl,de
        adc a,0
        ret

; mulShr8: HL * A >> 8 -> HL (sin signo; A=0..255)
mulShr8:
        ex de,hl
        call umul16x8           ; A:HL = producto
        ld l,h
        ld h,a
        ret

; mulShr7: HL * A >> 7 -> HL (sin signo; A=0..127)
mulShr7:
        ex de,hl
        call umul16x8
        add hl,hl
        adc a,a
        ld l,h
        ld h,a
        ret

; smulShr7: HL (con signo) * A (con signo) >> 7 -> HL.
; Es el producto por seno/coseno (escala 127) de todo el motor.
smulShr7:
        ld (smulSign),a
        bit 7,a
        jr z,smulAPos
        neg
smulAPos:
        ld (smulAbs),a
        bit 7,h
        jr z,smulHPos
        ; negar HL y marcar signo
        ld a,(smulSign)
        xor &80
        ld (smulSign),a
        xor a
        sub l
        ld l,a
        ld a,0
        sbc a,h
        ld h,a
smulHPos:
        ld a,(smulAbs)
        call mulShr7
        ld a,(smulSign)
        bit 7,a
        ret z
        xor a
        sub l
        ld l,a
        ld a,0
        sbc a,h
        ld h,a
        ret

; negHL: HL = -HL
negHL:
        xor a
        sub l
        ld l,a
        ld a,0
        sbc a,h
        ld h,a
        ret

; absHL: HL = |HL|
absHL:
        bit 7,h
        ret z
        jp negHL

; udiv16: HL / DE -> HL cociente, DE resto (sin signo, DE>0)
udiv16:
        ld a,h
        ld c,l
        ld hl,0
        ld b,16
udivLoop:
        sla c
        rla
        adc hl,hl
        or a
        sbc hl,de
        jr nc,udivSub
        add hl,de               ; bit 0 ya es 0 (lo dejo sla)
        jr udivNext
udivSub:
        inc c                   ; bit 0 = 1
udivNext:
        djnz udivLoop
        ex de,hl                ; DE=resto
        ld h,a
        ld l,c
        ret

; sdiv16: HL / DE -> HL (con signo)
sdiv16:
        ld a,h
        xor d
        ld (sdivSign),a
        call absHL
        ex de,hl
        call absHL
        ex de,hl
        call udiv16
        ld a,(sdivSign)
        bit 7,a
        ret z
        jp negHL

; sinCos: A=angulo -> dirSinA = sin, dirCosA = cos (con signo, x127)
sinCos:
        ld (tmpAngle),a
        ld hl,sinTab
        ld d,0
        ld e,a
        add hl,de
        ld a,(hl)
        ld (dirSinA),a
        ld a,(tmpAngle)
        add a,64
        ld hl,sinTab
        ld e,a
        ld d,0
        add hl,de
        ld a,(hl)
        ld (dirCosA),a
        ret

; =====================================================================
; Teclado, guardas anti-fantasma y temporizacion
; =====================================================================
testKey:
        jp KM_TEST_KEY

; readKeys: keyMask bits: 0 izq(giro),1 der(giro),2 atras,3 adelante,
; 4 strafe izq,5 strafe der,6 fuego,7 ESC crudo.
; Se lee ANTES de cualquier escritura AY del frame (error 13).
readKeys:
        xor a
        ld (keyMask),a
        ld a,KEY_CURLEFT
        call testKey
        jr nz,rkLeft
        ld a,KEY_JOYLEFT
        call testKey
        jr z,rkNoLeft
rkLeft:
        ld a,(keyMask)
        or &01
        ld (keyMask),a
rkNoLeft:
        ld a,KEY_CURRIGHT
        call testKey
        jr nz,rkRight
        ld a,KEY_JOYRIGHT
        call testKey
        jr z,rkNoRight
rkRight:
        ld a,(keyMask)
        or &02
        ld (keyMask),a
rkNoRight:
        ld a,KEY_CURDOWN
        call testKey
        jr nz,rkDown
        ld a,KEY_S
        call testKey
        jr nz,rkDown
        ld a,KEY_JOYDOWN
        call testKey
        jr z,rkNoDown
rkDown:
        ld a,(keyMask)
        or &04
        ld (keyMask),a
rkNoDown:
        ld a,KEY_CURUP
        call testKey
        jr nz,rkUp
        ld a,KEY_W
        call testKey
        jr nz,rkUp
        ld a,KEY_JOYUP
        call testKey
        jr z,rkNoUp
rkUp:
        ld a,(keyMask)
        or &08
        ld (keyMask),a
rkNoUp:
        ld a,KEY_A
        call testKey
        jr nz,rkStrafeL
        ld a,KEY_Q
        call testKey
        jr z,rkNoStrafeL
rkStrafeL:
        ld a,(keyMask)
        or &10
        ld (keyMask),a
rkNoStrafeL:
        ld a,KEY_D
        call testKey
        jr z,rkNoStrafeR
        ld a,(keyMask)
        or &20
        ld (keyMask),a
rkNoStrafeR:
        ld a,KEY_CTRL
        call testKey
        jr nz,rkFire
        ld a,KEY_SPACE
        call testKey
        jr nz,rkFire
        ld a,KEY_Z
        call testKey
        jr nz,rkFire
        ld a,KEY_JOYFIRE
        call testKey
        jr z,rkNoFire
rkFire:
        ld a,(keyMask)
        or &40
        ld (keyMask),a
rkNoFire:
        ld a,KEY_ESC
        call testKey
        ret z
        ld a,(keyMask)
        or &80
        ld (keyMask),a
        ret

; guardStep: A=pulsada(0/1), HL=&prev, DE=&free, BC=&edge.
; edge=1 solo si estuvo soltada >=5 frames seguidos antes de pulsar:
; fantasma permanente o parpadeante nunca dispara (errores 13/14).
guardStep:
        ld (gPressed),a
        ld (gPrevPtr),hl
        ld (gFreePtr),de
        ld (gEdgePtr),bc
        ld hl,(gEdgePtr)
        ld (hl),0
        ld a,(gPressed)
        or a
        jr nz,guardPressed
        ld hl,(gPrevPtr)
        ld (hl),0
        ld hl,(gFreePtr)
        ld a,(hl)
        cp 5
        ret nc
        inc a
        ld (hl),a
        ret
guardPressed:
        ld hl,(gPrevPtr)
        ld a,(hl)
        or a
        jr nz,guardHeld
        ld hl,(gFreePtr)
        ld a,(hl)
        cp 5
        jr c,guardHeld
        ld hl,(gEdgePtr)
        ld (hl),1
guardHeld:
        ld hl,(gPrevPtr)
        ld (hl),1
        ld hl,(gFreePtr)
        ld (hl),0
        ret

; guardOne: A=nº tecla, B=indice de guarda. Lee la tecla y aplica
; la guarda sobre prevGuard/freeGuard/edgeGuard[indice].
guardOne:
        ld (gIndex),a
        ld a,b
        ld (gWhich),a
        ld a,(gIndex)
        call testKey
        ld a,0
        jr z,guardOneGo
        inc a
guardOneGo:
        ld (gPressed2),a
        ld a,(gWhich)
        ld d,0
        ld e,a
        ld hl,prevGuard
        add hl,de
        push hl
        ld hl,freeGuard
        add hl,de
        push hl
        ld hl,edgeGuard
        add hl,de
        ld b,h
        ld c,l
        pop de
        pop hl
        ld a,(gPressed2)
        jp guardStep

; updateGuards: ESC, arranque (ESPACIO y RETURN/ENTER en canales
; separados: un ESPACIO fantasma no bloquea RETURN), usar (E y
; RETURN separados), armas 1/2/3, pausa P, silencio M. El fuego
; tambien va por canales: ESPACIO y CTRL/Z se arman por separado
; tras 5 frames soltados, y solo dispara el canal armado.
updateGuards:
        ld a,KEY_ESC
        ld b,G_ESC
        call guardOne
        ld a,KEY_SPACE
        ld b,G_START
        call guardOne
        call readReturnKey
        ld a,0
        jr z,ugStartRetGo
        inc a
ugStartRetGo:
        ld hl,prevGuard+G_START_RET
        ld de,freeGuard+G_START_RET
        ld bc,edgeGuard+G_START_RET
        call guardStep
        ld a,KEY_E
        ld b,G_USE
        call guardOne
        call readReturnKey
        ld a,0
        jr z,ugUseRetGo
        inc a
ugUseRetGo:
        ld hl,prevGuard+G_USE_RET
        ld de,freeGuard+G_USE_RET
        ld bc,edgeGuard+G_USE_RET
        call guardStep
        ld a,KEY_1
        ld b,G_W1
        call guardOne
        ld a,KEY_2
        ld b,G_W2
        call guardOne
        ld a,KEY_P
        ld b,G_PAUSE
        call guardOne
        ld a,KEY_M
        ld b,G_MUTE
        call guardOne
        ; canal de fuego ESPACIO (KM_TEST_KEY no devuelve 0/1 en A:
        ; hay que guardar el estado explicitamente)
        ld a,KEY_SPACE
        call testKey
        jr nz,ugFireSpaceHeld
        xor a
        ld (fireSpaceHeld),a
        ld a,(fireFreeSpace)
        cp 5
        jr nc,ugFireSpaceArm
        inc a
        ld (fireFreeSpace),a
        cp 5
        jr c,ugFireCtrl
ugFireSpaceArm:
        ld a,1
        ld (fireArmedSpace),a
        jr ugFireCtrl
ugFireSpaceHeld:
        ld a,1
        ld (fireSpaceHeld),a
        xor a
        ld (fireFreeSpace),a
ugFireCtrl:
        ld a,KEY_CTRL
        call testKey
        jr nz,ugFireCtrlHeld
        ld a,KEY_Z
        call testKey
        jr nz,ugFireCtrlHeld
        ld a,KEY_JOYFIRE
        call testKey
        jr nz,ugFireCtrlHeld
        xor a
        ld (fireCtrlHeld),a
        ld a,(fireFreeCtrl)
        cp 5
        jr nc,ugFireCtrlArm
        inc a
        ld (fireFreeCtrl),a
        cp 5
        jr c,ugFireEffective
ugFireCtrlArm:
        ld a,1
        ld (fireArmedCtrl),a
        jr ugFireEffective
ugFireCtrlHeld:
        ld a,1
        ld (fireCtrlHeld),a
        xor a
        ld (fireFreeCtrl),a
ugFireEffective:
        xor a
        ld (fireEffective),a
        ld a,(fireSpaceHeld)
        or a
        jr z,ugFireEffCtrl
        ld a,(fireArmedSpace)
        or a
        jr z,ugFireEffCtrl
        ld a,1
        ld (fireEffective),a
        ret
ugFireEffCtrl:
        ld a,(fireCtrlHeld)
        or a
        ret z
        ld a,(fireArmedCtrl)
        or a
        ret z
        ld a,1
        ld (fireEffective),a
        ret

readReturnKey:
        ld a,KEY_RETURN
        call testKey
        ret nz
        ld a,KEY_ENTER
        jp testKey

; waitFrame: flanco completo de VSYNC sin eventos de firmware
; (Tetris errores 9/10/12): esperar a que el pulso termine y luego
; MC_WAIT_FLYBACK para el siguiente. Timeout acotado por si acaso.
waitFrame:
        ei
        ld de,0
waitPulseOff:
        ld bc,&F500
        in a,(c)
        and 1
        jr z,waitNextPulse
        dec de
        ld a,d
        or e
        jr nz,waitPulseOff
waitNextPulse:
        call MC_WAIT_FLYBACK
        ld a,(frameCount)
        inc a
        ld (frameCount),a
        ret

; --- Aleatorios (LFSR 16 bits) ---
seedRng:
        ld a,r
        ld (rngState),a
        ld a,r
        xor &A5
        ld (rngState+1),a
        ret
rngNext:
        ld hl,(rngState)
        ld a,h
        rra
        ld a,l
        rra
        xor h
        rra
        ld a,l
        rra
        xor l
        rra
        rr h
        rr l
        ld (rngState),hl
        ret
; rngMod: A=modulo -> A=aleatorio 0..modulo-1 (modulo pequeno)
rngMod:
        ld (rngModVal),a
        call rngNext
        ld a,(rngState)
        ld b,a
        ld a,(rngModVal)
        ld c,a
        ld a,b
rngModLoop:
        cp c
        ret c
        sub c
        jr rngModLoop

; =====================================================================
; Mapa y colisiones
; =====================================================================
; mapCell: A=celdaX, B=celdaY -> A=valor (fuera del mapa = 1 pared)
mapCell:
        cp MAP_W
        jr nc,mapCellWall
        ld a,b
        cp MAP_H
        jr nc,mapCellWall
        ; HL = mapRam + B*24 + A
        ld a,b
        add a,a
        add a,a
        add a,a               ; *8
        ld l,a
        ld h,0
        add hl,hl             ; *16
        ld d,0
        ld e,a
        add hl,de             ; *24 (aun en A el *8)
        ld de,mapRam
        add hl,de
        ld a,(mapCellX)
        ld e,a
        ld d,0
        add hl,de
        ld a,(hl)
        ret
mapCellWall:
        ld a,1
        ret
; mapCellXY: guarda X y llama a mapCell (A=x,B=y)
mapCellXY:
        ld (mapCellX),a
        jp mapCell

; doorAt: A=celdaX, B=celdaY -> HL=puntero puerta o 0 si no hay
doorAt:
        ld (doorFindX),a
        ld a,b
        ld (doorFindY),a
        ld hl,doors
        ld b,MAXDOOR
doorAtLoop:
        ld a,(hl)
        ld c,a
        ld a,(doorFindX)
        cp c
        jr nz,doorAtNext
        inc hl
        ld a,(hl)
        dec hl
        ld c,a
        ld a,(doorFindY)
        cp c
        ret z
doorAtNext:
        ld de,DOOR_SIZE
        add hl,de
        djnz doorAtLoop
        ld hl,0
        ret

; cellSolid: A=celdaX, B=celdaY -> Z si libre, NZ si solido.
; Puerta con apertura >=12 deja pasar.
cellSolid:
        ld (cellSolidX),a
        ld a,b
        ld (cellSolidY),a
        ld a,(cellSolidX)
        call mapCellXY
        or a
        ret z
        cp 4
        jr z,cellSolidDoor
        cp 5
        jr z,cellSolidDoor
        or a                  ; NZ: pared
        ret
cellSolidDoor:
        ld a,(cellSolidY)
        ld b,a
        ld a,(cellSolidX)
        call doorAt
        ld a,h
        or l
        jr z,cellSolidYes
        ld de,3               ; offset open
        add hl,de
        ld a,(hl)
        cp 12
        jr nc,cellSolidFree
cellSolidYes:
        or 1                  ; NZ
        ret
cellSolidFree:
        xor a                 ; Z
        ret

; =====================================================================
; Nueva partida y bucle principal
; =====================================================================
newGame:
        ; mapa a RAM (las puertas viven aparte, pero el mapa se copia
        ; para poder tocarlo en el futuro sin pisar el binario)
        ld hl,mapData
        ld de,mapRam
        ld b,MAP_W*MAP_H/2
newGameMapLoop:
        ld a,(hl)
        inc hl
        ld c,a
        and &0F
        ld (de),a
        inc de
        ld a,c
        rrca
        rrca
        rrca
        rrca
        and &0F
        ld (de),a
        inc de
        djnz newGameMapLoop
        ; entidades: limpiar y cargar las iniciales
        ld hl,entities
        ld de,entities+1
        ld bc,MAXENT*ENT_SIZE-1
        ld (hl),0
        ldir
        ld hl,entInit
        ld de,entities
        ld a,ENT_INIT_COUNT
        ld (entLoadCount),a
        xor a
        ld (totalEnemies),a
newGameEntLoop:
        ld a,(hl)             ; tipo
        ld (de),a
        ld (entTypeTmp),a
        inc hl
        inc de
        xor a
        ld (de),a             ; estado dormido
        inc de
        ld a,&80
        ld (de),a             ; xLo (centro de celda)
        inc de
        ld a,(hl)             ; celda x
        inc hl
        ld (de),a             ; xHi
        inc de
        ld a,&80
        ld (de),a             ; yLo
        inc de
        ld a,(hl)             ; celda y
        inc hl
        ld (de),a             ; yHi
        inc de
        ld a,(entTypeTmp)
        cp ET_ZOMBIE
        jr z,newGameHpZombie
        cp ET_IMP
        jr z,newGameHpImp
        cp ET_DEMON
        jr z,newGameHpDemon
        cp ET_BARREL
        jr z,newGameHpBarrel
        xor a
        jr newGameHpSet
newGameHpZombie:
        ld a,30
        jr newGameHpCount
newGameHpImp:
        ld a,45
        jr newGameHpCount
newGameHpDemon:
        ld a,90
newGameHpCount:
        push af
        ld a,(totalEnemies)
        inc a
        ld (totalEnemies),a
        pop af
        jr newGameHpSet
newGameHpBarrel:
        ld a,20
newGameHpSet:
        ld (de),a             ; hp
        inc de
        xor a
        ld (de),a             ; timer
        inc de
        ld (de),a             ; cooldown
        inc de
        ld (de),a             ; anim
        inc de
        ld (de),a             ; aux
        inc de
        ld (de),a             ; aux2
        inc de
        ld a,(entLoadCount)
        dec a
        ld (entLoadCount),a
        jp nz,newGameEntLoop
        ; puertas
        ld hl,doors
        ld de,doors+1
        ld bc,MAXDOOR*DOOR_SIZE-1
        ld (hl),0
        ldir
        ld hl,doorInit
        ld de,doors
        ld b,DOOR_COUNT
newGameDoorLoop:
        ld a,(hl)
        ld (de),a
        inc hl
        inc de
        ld a,(hl)
        ld (de),a
        inc hl
        inc de
        ld a,(hl)
        ld (de),a
        inc hl
        inc de
        xor a
        ld (de),a             ; open=0
        inc de
        ld (de),a             ; state=0
        inc de
        ld (de),a             ; timer
        inc de
        djnz newGameDoorLoop
        ; jugador
        ld hl,PLAYER_START_X*256+128
        ld (posX),hl
        ld hl,PLAYER_START_Y*256+128
        ld (posY),hl
        ld a,192              ; mirando al norte
        ld (angle),a
        ld a,100
        ld (health),a
        xor a
        ld (armor),a
        ld (hasKey),a
        ld (kills),a
        ld (paused),a
        ld (fireCool),a
        ld (muzzleTimer),a
        ld (hurtFlash),a
        ld (noiseTimer),a
        ld (msgTimer),a
        ld (bobPhase),a
        ld (fireArmedSpace),a
        ld (fireArmedCtrl),a
        ld (fireFreeSpace),a
        ld (fireFreeCtrl),a
        ld (fireEffective),a
        ld hl,0
        ld (renderCount),hl
        ld a,50
        ld (bullets),a
        xor a
        ld (shells),a
        ld a,1                ; solo pistola al empezar
        ld (weaponsOwned),a
        ld (curWeapon),a
        ld a,1
        ld (hudDirty),a
        call drawGameFrame    ; marco, margenes y HUD estatico
        ld hl,strObjective
        jp showMsg

; gameLoop: devuelve A=0 ESC, 1 muerto, 2 salida alcanzada.
; Orden por iteracion: teclas, guardas, logica, render, efectos
; (despues de teclas, error 13), HUD. Sin espera de flyback: el
; render HQ dura varios frames y la espera solo anadia latencia.
gameLoop:
        call readKeys
        call updateGuards
        ld a,(edgeGuard+G_ESC)
        or a
        jr z,gameNoEsc
        xor a
        ret
gameNoEsc:
        ld a,(edgeGuard+G_PAUSE)
        or a
        jr z,gameNoPause
        ld a,(paused)
        xor 1
        ld (paused),a
        ld a,(paused)
        or a
        jr z,gameNoPause
        ld hl,strPaused
        call showMsg
gameNoPause:
        ld a,(edgeGuard+G_MUTE)
        or a
        jr z,gameNoMute
        ld a,(muted)
        xor 1
        ld (muted),a
        call sfxSilence
gameNoMute:
        ld a,(paused)
        or a
        jr z,gamePlay
        ld a,(msgDirty)
        or a
        jr z,gamePauseWait
        call updateMsg        ; dibujar PAUSA una vez
        ld a,14
        ld (msgTimer),a       ; y que no expire en pausa
gamePauseWait:
        call waitFrame        ; en pausa: ni logica ni efectos
        jp gameLoop
gamePlay:
        call updatePlayer
        call updateDoors
        call updateEntities
        call transformAll
        call updateWeapon
        ld a,(winFlag)
        or a
        jr z,gameNoWin
        xor a
        ld (winFlag),a
        ld a,2
        ret
gameNoWin:
        ld a,(health)
        or a
        jr nz,gameAlive
        ld a,1
        ret
gameAlive:
        call renderFrame
        ld hl,(renderCount)
        inc hl
        ld (renderCount),hl
        call sfxTick          ; despues de leer teclas
        call updateHud
        call updateMsg
        jp gameLoop

; showMsg: HL=cadena; se muestra en la franja de mensajes ~3 s
showMsg:
        ld (msgPtr),hl
        ld a,14
        ld (msgTimer),a
        ld a,1
        ld (msgDirty),a
        ret
updateMsg:
        ld a,(msgDirty)
        or a
        jr z,updateMsgTick
        xor a
        ld (msgDirty),a
        ld a,0
        ld (printPaper),a
        ; limpiar franja (fila 19, bajo la ventana) y escribir
        ld hl,strBlank20
        ld d,1
        ld e,19
        ld b,5
        call printAt
        ld hl,(msgPtr)
        ld d,1
        ld e,19
        ld b,5
        call printAt
updateMsgTick:
        ld a,(msgTimer)
        or a
        ret z
        dec a
        ld (msgTimer),a
        ret nz
        ld a,0
        ld (printPaper),a
        ld hl,strBlank20
        ld d,1
        ld e,19
        ld b,5
        jp printAt
strBlank20: db "                    ",0
strPaused:  db "PAUSA",0

; =====================================================================
; Jugador: giro, avance y strafe con colision por ejes
; =====================================================================
updatePlayer:
        ; giro: 8 unidades de angulo por iteracion
        ld a,(keyMask)
        bit 0,a
        jr z,upNoLeft
        ld a,(angle)
        sub 8
        ld (angle),a
upNoLeft:
        ld a,(keyMask)
        bit 1,a
        jr z,upNoRight
        ld a,(angle)
        add a,8
        ld (angle),a
upNoRight:
        ; vector de avance segun teclas (adelante/atras/strafe)
        xor a
        ld (moveFwd),a
        ld (moveStr),a
        ld a,(keyMask)
        bit 3,a
        jr z,upNoFwd
        ld a,48               ; 0.19 celdas/iteracion (HQ, ~3,5 fps)
        ld (moveFwd),a
upNoFwd:
        ld a,(keyMask)
        bit 2,a
        jr z,upNoBack
        ld a,-40
        ld (moveFwd),a
upNoBack:
        ld a,(keyMask)
        bit 4,a
        jr z,upNoStrL
        ld a,-40
        ld (moveStr),a
upNoStrL:
        ld a,(keyMask)
        bit 5,a
        jr z,upNoStrR
        ld a,40
        ld (moveStr),a
upNoStrR:
        ld a,(moveFwd)
        or a
        jr nz,upMoving
        ld a,(moveStr)
        or a
        ret z
upMoving:
        ld a,(bobPhase)
        add a,16
        ld (bobPhase),a
        ld a,(angle)
        call sinCos           ; dirSinA, dirCosA
        ; dx = cos*moveFwd - sin*moveStr  (todo >>7, escala 8.8)
        ld a,(moveFwd)
        ld l,a
        ld h,0
        bit 7,a
        jr z,upFwdPos
        ld h,&FF
upFwdPos:
        ld a,(dirCosA)
        call smulShr7
        ld (moveDX),hl
        ld a,(moveStr)
        ld l,a
        ld h,0
        bit 7,a
        jr z,upStrPos
        ld h,&FF
upStrPos:
        ld a,(dirSinA)
        call smulShr7
        ld de,(moveDX)
        ex de,hl
        or a
        sbc hl,de
        ld (moveDX),hl
        ; dy = sin*moveFwd + cos*moveStr
        ld a,(moveFwd)
        ld l,a
        ld h,0
        bit 7,a
        jr z,upFwdPos2
        ld h,&FF
upFwdPos2:
        ld a,(dirSinA)
        call smulShr7
        ld (moveDY),hl
        ld a,(moveStr)
        ld l,a
        ld h,0
        bit 7,a
        jr z,upStrPos2
        ld h,&FF
upStrPos2:
        ld a,(dirCosA)
        call smulShr7
        ld de,(moveDY)
        add hl,de
        ld (moveDY),hl
        ; aplicar X con colision (radio 0.2 = 51)
        ld hl,(posX)
        ld de,(moveDX)
        add hl,de
        ld (tryX),hl
        ld hl,(posY)
        ld (tryY),hl
        call posFree
        jr nz,upTryY
        ld hl,(tryX)
        ld (posX),hl
upTryY:
        ld hl,(posX)
        ld (tryX),hl
        ld hl,(posY)
        ld de,(moveDY)
        add hl,de
        ld (tryY),hl
        call posFree
        ret nz
        ld hl,(tryY)
        ld (posY),hl
        ret

; posFree: tryX/tryY con radio 51 -> Z libre, NZ choca.
; Comprueba las 4 esquinas.
posFree:
        ld hl,(tryX)
        ld de,-51
        add hl,de
        ld a,h
        ld (pfX0),a
        ld hl,(tryX)
        ld de,51
        add hl,de
        ld a,h
        ld (pfX1),a
        ld hl,(tryY)
        ld de,-51
        add hl,de
        ld a,h
        ld (pfY0),a
        ld hl,(tryY)
        ld de,51
        add hl,de
        ld a,h
        ld (pfY1),a
        ld a,(pfY0)
        ld b,a
        ld a,(pfX0)
        call cellSolid
        ret nz
        ld a,(pfY0)
        ld b,a
        ld a,(pfX1)
        call cellSolid
        ret nz
        ld a,(pfY1)
        ld b,a
        ld a,(pfX0)
        call cellSolid
        ret nz
        ld a,(pfY1)
        ld b,a
        ld a,(pfX1)
        jp cellSolid

; =====================================================================
; Puertas y tecla de uso / salida
; =====================================================================
updateDoors:
        ld hl,doors
        ld (doorPtr),hl
        ld a,MAXDOOR
        ld (doorCount2),a
updateDoorsLoop:
        ld hl,(doorPtr)
        ld de,4
        add hl,de
        ld a,(hl)             ; state
        or a
        jr z,updateDoorsNext
        cp 1
        jr z,doorOpening
        cp 2
        jr z,doorOpenWait
        ; cerrando
        ld hl,(doorPtr)
        ld de,3
        add hl,de
        ld a,(hl)
        sub 3
        jr nc,doorClosingSet
        xor a
doorClosingSet:
        ld (hl),a
        or a
        jr nz,updateDoorsNext
        ld hl,(doorPtr)
        ld de,4
        add hl,de
        ld (hl),0
        jr updateDoorsNext
doorOpening:
        ld hl,(doorPtr)
        ld de,3
        add hl,de
        ld a,(hl)
        add a,3
        cp 16
        jr c,doorOpeningSet
        ld a,16
        ld (hl),a
        ld hl,(doorPtr)
        ld de,4
        add hl,de
        ld (hl),2
        inc hl
        ld (hl),28            ; abierta unos segundos
        jr updateDoorsNext
doorOpeningSet:
        ld (hl),a
        jr updateDoorsNext
doorOpenWait:
        ; si el jugador esta en la celda de la puerta, no cerrar
        ld hl,(doorPtr)
        ld a,(hl)
        ld b,a
        ld a,(posX+1)
        cp b
        jr nz,doorOpenTick
        inc hl
        ld a,(hl)
        ld b,a
        ld a,(posY+1)
        cp b
        jr z,updateDoorsNext
doorOpenTick:
        ld hl,(doorPtr)
        ld de,5
        add hl,de
        ld a,(hl)
        dec a
        ld (hl),a
        jr nz,updateDoorsNext
        ld hl,(doorPtr)
        ld de,4
        add hl,de
        ld (hl),3             ; a cerrar
updateDoorsNext:
        ld hl,(doorPtr)
        ld de,DOOR_SIZE
        add hl,de
        ld (doorPtr),hl
        ld a,(doorCount2)
        dec a
        ld (doorCount2),a
        jp nz,updateDoorsLoop
        ; tecla de uso
        ld a,(edgeGuard+G_USE)
        ld b,a
        ld a,(edgeGuard+G_USE_RET)
        or b
        ret z
        jp useAction

; useAction: celda 1.1 por delante del jugador
useAction:
        ld a,(angle)
        call sinCos
        ld hl,282             ; 1.1 celdas en 8.8
        ld a,(dirCosA)
        call smulShr7
        ld de,(posX)
        add hl,de
        ld a,h
        ld (useX),a
        ld hl,282
        ld a,(dirSinA)
        call smulShr7
        ld de,(posY)
        add hl,de
        ld a,h
        ld (useY),a
        ld b,a
        ld a,(useX)
        call mapCellXY
        cp 6                  ; salida
        jr z,useExit
        cp 4
        jr z,useDoor
        cp 5
        ret nz
useDoor:
        ld a,(useY)
        ld b,a
        ld a,(useX)
        call doorAt
        ld a,h
        or l
        ret z
        ld (doorPtr),hl
        inc hl
        inc hl
        ld a,(hl)             ; locked
        or a
        jr z,useDoorOpen
        ld a,(hasKey)
        or a
        jr nz,useDoorOpen
        ld hl,strNeedKey
        call showMsg
        ld a,6                ; sfx denegado
        jp sfxPlay
useDoorOpen:
        ld hl,(doorPtr)
        ld de,4
        add hl,de
        ld a,(hl)
        or a
        jr nz,useDoorAlready
        ld (hl),1
        ld a,5                ; sfx puerta
        jp sfxPlay
useDoorAlready:
        cp 3
        ret nz
        ld (hl),1
        ld a,5
        jp sfxPlay
useExit:
        ld a,1
        ld (winFlag),a
        ret
strNeedKey: db "NECESITAS LA LLAVE ROJA",0

; =====================================================================
; Entidades: IA por estados, dano, recogidas, bola de fuego
; Estructura 12 bytes: 0 tipo,1 estado,2 x(8.8),4 y(8.8),6 hp,
; 7 timer,8 cooldown,9 anim,10 aux,11 aux2.
; =====================================================================
; entDXDY: entPtr -> entDX,entDY (jugador - entidad, 8.8 con signo)
; y dist16 = distancia aprox en 1/16 de celda (max + min/2)
entDXDY:
        ld hl,(entPtr)
        ld de,2
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld hl,(posX)
        or a
        sbc hl,de
        ld (entDX),hl
        ld hl,(entPtr)
        ld de,4
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld hl,(posY)
        or a
        sbc hl,de
        ld (entDY),hl
        jp distApprox
; distApprox: entDX,entDY -> dist16 (A y variable)
distApprox:
        ld hl,(entDX)
        call absHL
        ld (distAX),hl
        ld hl,(entDY)
        call absHL
        ld (distAY),hl
        ld hl,(distAX)
        ld de,(distAY)
        or a
        sbc hl,de
        jr nc,distXBig
        ld hl,(distAY)
        ld (distMax),hl
        ld hl,(distAX)
        ld (distMin),hl
        jr distCalc
distXBig:
        ld hl,(distAX)
        ld (distMax),hl
        ld hl,(distAY)
        ld (distMin),hl
distCalc:
        ld hl,(distMin)
        srl h
        rr l
        ld de,(distMax)
        add hl,de             ; 8.8 aprox
        srl h
        rr l
        srl h
        rr l
        srl h
        rr l
        srl h
        rr l                  ; /16 -> 1/16 celda en L
        ld a,h
        or a
        jr z,distSmall
        ld a,255
        ld (dist16),a
        ret
distSmall:
        ld a,l
        ld (dist16),a
        ret

; losToPlayer: entPtr -> Z si hay linea de vista (muestreo 1/8 celda)
losToPlayer:
        call entDXDY
        ld hl,(entDX)
        call absHL
        ld (losAX),hl
        ld hl,(entDY)
        call absHL
        ld de,(losAX)
        or a
        sbc hl,de
        jr c,losStepsX
        ld hl,(entDY)
        call absHL
        jr losSteps
losStepsX:
        ld hl,(losAX)
losSteps:
        ; pasos = max(|dx|,|dy|) >> 5 (1/8 celda), minimo 1, max 64
        srl h
        rr l
        srl h
        rr l
        srl h
        rr l
        srl h
        rr l
        srl h
        rr l
        ld a,l
        or a
        jr nz,losStepsOk
        inc a
losStepsOk:
        cp 65
        jr c,losStepsSet
        ld a,64
losStepsSet:
        ld (losCount),a
        ld d,0
        ld e,a
        ld hl,(entDX)
        call sdiv16
        ld (losIncX),hl
        ld a,(losCount)
        ld d,0
        ld e,a
        ld hl,(entDY)
        call sdiv16
        ld (losIncY),hl
        ld hl,(entPtr)
        ld de,2
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (losX),de
        ld hl,(entPtr)
        ld de,4
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (losY),de
losLoop:
        ld hl,(losX)
        ld de,(losIncX)
        add hl,de
        ld (losX),hl
        ld a,h
        ld (losCellX),a
        ld hl,(losY)
        ld de,(losIncY)
        add hl,de
        ld (losY),hl
        ld a,h
        ld b,a
        ld a,(losCellX)
        call cellSolid
        ret nz                ; NZ: bloqueado
        ld a,(losCount)
        dec a
        ld (losCount),a
        jr nz,losLoop
        xor a                 ; Z: vista libre
        ret

; damagePlayer: A=dano. La armadura absorbe un tercio.
damagePlayer:
        ld (dmgTmp),a
        ld a,(armor)
        or a
        jr z,dmgPlayerHealth
        ld a,(dmgTmp)
        ld b,0
dmgArmorDiv:
        cp 3
        jr c,dmgArmorDone
        sub 3
        inc b
        jr dmgArmorDiv
dmgArmorDone:
        ld a,(armor)
        sub b
        jr nc,dmgArmorSet
        xor a
dmgArmorSet:
        ld (armor),a
        ld a,(dmgTmp)
        sub b
        ld (dmgTmp),a
dmgPlayerHealth:
        ld a,(health)
        ld b,a
        ld a,(dmgTmp)
        ld c,a
        ld a,b
        sub c
        jr nc,dmgHealthSet
        xor a
dmgHealthSet:
        ld (health),a
        ld a,3
        ld (hurtFlash),a
        ld a,1
        ld (hudDirty),a
        ld a,(hurtSfxCool)
        or a
        ret nz
        ld a,8
        ld (hurtSfxCool),a
        ld a,7                ; sfx dolor jugador
        jp sfxPlay

; damageEnt: entPtr, A=dano
damageEnt:
        ld (dmgTmp),a
        ld hl,(entPtr)
        ld de,6
        add hl,de
        ld a,(hl)
        ld b,a
        ld a,(dmgTmp)
        ld c,a
        ld a,b
        sub c
        jr c,damageEntDead
        jr z,damageEntDead
        ld (hl),a
        ; dolor: despertar y a veces interrumpir
        ld hl,(entPtr)
        ld a,(hl)
        cp ET_BARREL
        ret z
        inc hl
        ld a,(hl)
        cp ES_DORMANT
        jr z,damageEntWake
        cp ES_CHASE
        ret nz
        ld hl,(entPtr)
        ld a,(hl)
        cp ET_DEMON
        ld a,3
        jr nz,damageEntPainRoll
        ld a,5
damageEntPainRoll:
        call rngMod
        or a
        ret z                 ; 1/3 de las veces aguanta
        ld hl,(entPtr)
        inc hl
        ld (hl),ES_PAIN
        ld de,6
        add hl,de
        ld (hl),3
        ld a,8                ; sfx dolor enemigo
        jp sfxPlay
damageEntWake:
        ld (hl),ES_CHASE
        ret
damageEntDead:
        ld (hl),0
        ld hl,(entPtr)
        ld a,(hl)
        cp ET_BARREL
        jr z,damageBarrelDead
        inc hl
        ld (hl),ES_DYING
        ld de,6
        add hl,de
        ld (hl),6
        ld a,(kills)
        inc a
        ld (kills),a
        ld a,1
        ld (hudDirty),a
        ld a,9                ; sfx muerte enemigo
        jp sfxPlay
damageBarrelDead:
        inc hl
        ld (hl),ES_DYING
        ld de,6
        add hl,de
        ld (hl),3
        ret

updateEntities:
        ld a,(noiseTimer)
        or a
        jr z,updEntNoiseDone
        dec a
        ld (noiseTimer),a
updEntNoiseDone:
        ld a,(hurtSfxCool)
        or a
        jr z,updEntHurtDone
        dec a
        ld (hurtSfxCool),a
updEntHurtDone:
        ld hl,entities
        ld (entPtr),hl
        xor a
        ld (entIdx),a
updEntLoop:
        ld hl,(entPtr)
        ld a,(hl)
        or a
        jp z,updEntNext
        ld (entTypeTmp),a
        inc hl
        ld a,(hl)
        ld (entStateTmp),a
        cp ES_GONE
        jp z,updEntNext
        cp ES_CORPSE
        jp z,updEntNext
        ld a,(entTypeTmp)
        cp ET_FIREBALL
        jp z,updFireball
        cp ET_BARREL
        jp z,updBarrel
        cp ET_ZOMBIE
        jp z,updEnemy
        cp ET_IMP
        jp z,updEnemy
        cp ET_DEMON
        jp z,updEnemy
        jp updPickup
updEntNext:
        ld hl,(entPtr)
        ld de,ENT_SIZE
        add hl,de
        ld (entPtr),hl
        ld a,(entIdx)
        inc a
        ld (entIdx),a
        cp MAXENT
        jp nz,updEntLoop
        ret

; --- enemigo (zombieman / imp) ---
updEnemy:
        ld a,(entStateTmp)
        cp ES_DYING
        jp z,updEnemyDying
        cp ES_PAIN
        jp z,updEnemyPain
        cp ES_ATTACK
        jp z,updEnemyAttack
        cp ES_DORMANT
        jp z,updEnemyDormant
        ; persecucion
        call entDXDY
        ld a,(dist16)
        cp 12
        jr c,updEnemyAttackCheck
        ld a,(entTypeTmp)
        cp ET_DEMON
        ld a,38
        jr z,updEnemyMove
        cp ET_IMP
        ld a,34
        jr z,updEnemyMove
        ld a,26
updEnemyMove:
        call moveEntToward
updEnemyAttackCheck:
        ld hl,(entPtr)
        ld de,8
        add hl,de
        ld a,(hl)
        or a
        jr z,updEnemyTryAttack
        dec a
        ld (hl),a
        jp updEntNext
updEnemyTryAttack:
        call entDXDY
        ld a,(entTypeTmp)
        cp ET_DEMON
        jr z,updDemonTry
        cp ET_IMP
        jr z,updImpTry
        ; zombieman: disparo si hay vista y distancia < 7
        ld a,(dist16)
        cp 112
        jp nc,updEntNext
        cp 10
        jp c,updEntNext
        call losToPlayer
        jp nz,updEntNext
        ld hl,(entPtr)
        inc hl
        ld (hl),ES_ATTACK
        ld de,6
        add hl,de
        ld (hl),4
        jp updEntNext
updDemonTry:
        ld a,(dist16)
        cp 24                 ; 1,5 celdas: a morder
        jp nc,updEntNext
        ld hl,(entPtr)
        inc hl
        ld (hl),ES_ATTACK
        ld de,6
        add hl,de
        ld (hl),3
        jp updEntNext
updImpTry:
        ld a,(dist16)
        cp 20
        jr c,updImpMelee
        cp 96
        jp nc,updEntNext
        call losToPlayer
        jp nz,updEntNext
        ld hl,(entPtr)
        inc hl
        ld (hl),ES_ATTACK
        ld de,6
        add hl,de
        ld (hl),5
        ld de,3
        add hl,de
        ld (hl),1             ; aux=1 bola de fuego
        jp updEntNext
updImpMelee:
        ld hl,(entPtr)
        inc hl
        ld (hl),ES_ATTACK
        ld de,6
        add hl,de
        ld (hl),3
        ld de,3
        add hl,de
        ld (hl),0             ; aux=0 aranazo
        jp updEntNext
updEnemyDormant:
        ; vista escalonada: cada enemigo comprueba 1 de cada 4
        ld a,(entIdx)
        ld b,a
        ld a,(renderCount)
        add a,b
        and 3
        jp nz,updEntNext
        call entDXDY
        ld a,(dist16)
        cp 80
        jr c,updEnemyWakeCheck
        ld a,(noiseTimer)
        or a
        jp z,updEntNext
        ld a,(dist16)
        cp 112
        jp nc,updEntNext
        jr updEnemyWake
updEnemyWakeCheck:
        call losToPlayer
        jp nz,updEntNext
updEnemyWake:
        ld hl,(entPtr)
        inc hl
        ld (hl),ES_CHASE
        ld a,10               ; sfx grunido
        call sfxPlay
        jp updEntNext
updEnemyPain:
        ld hl,(entPtr)
        ld de,7
        add hl,de
        ld a,(hl)
        dec a
        ld (hl),a
        jp nz,updEntNext
        ld hl,(entPtr)
        inc hl
        ld (hl),ES_CHASE
        jp updEntNext
updEnemyDying:
        ld hl,(entPtr)
        ld de,7
        add hl,de
        ld a,(hl)
        dec a
        ld (hl),a
        jp nz,updEntNext
        ld hl,(entPtr)
        inc hl
        ld (hl),ES_CORPSE
        jp updEntNext
updEnemyAttack:
        ld hl,(entPtr)
        ld de,7
        add hl,de
        ld a,(hl)
        dec a
        ld (hl),a
        jp nz,updEntNext
        ; el ataque aterriza ahora
        ld hl,(entPtr)
        inc hl
        ld (hl),ES_CHASE
        ld a,(entTypeTmp)
        cp ET_DEMON
        jr z,updDemonAttackHit
        cp ET_IMP
        jr z,updImpAttackHit
        ; disparo zombieman
        ld hl,(entPtr)
        ld de,8
        add hl,de
        ld (hl),8
        call losToPlayer
        jp nz,updEntNext
        ld a,6
        call rngMod
        add a,3
        call damagePlayer
        ld a,0                ; sfx disparo enemigo
        call sfxPlay
        jp updEntNext
updDemonAttackHit:
        ld hl,(entPtr)
        ld de,8
        add hl,de
        ld (hl),10            ; cooldown de mordida
        call entDXDY
        ld a,(dist16)
        cp 28                 ; si te has alejado, muerde el aire
        jp nc,updEntNext
        ld a,10
        call rngMod
        add a,10              ; 10..19 de dano
        call damagePlayer
        ld a,15               ; sfx mordida
        call sfxPlay
        jp updEntNext
updImpAttackHit:
        ld hl,(entPtr)
        ld de,10
        add hl,de
        ld a,(hl)
        or a
        jr nz,updImpFireball
        ld hl,(entPtr)
        ld de,8
        add hl,de
        ld (hl),7
        call entDXDY
        ld a,(dist16)
        cp 24
        jp nc,updEntNext
        ld a,8
        call rngMod
        add a,6
        call damagePlayer
        jp updEntNext
updImpFireball:
        ld hl,(entPtr)
        ld de,8
        add hl,de
        ld (hl),12
        call spawnFireball
        jp updEntNext

; moveEntToward: A=velocidad (1/256 celda/iteracion), hacia el jugador
moveEntToward:
        ld (entSpeed),a
        call entDXDY
        ; componentes por octante
        ld hl,(entDX)
        call absHL
        ld (distAX),hl
        ld hl,(entDY)
        call absHL
        ld (distAY),hl
        xor a
        ld (entStepX),a
        ld (entStepY),a
        ; ¿domina X? |dx| > |dy|*2
        ld hl,(distAY)
        add hl,hl
        ld de,(distAX)
        or a
        sbc hl,de
        jr c,moveDomX
        ld hl,(distAX)
        add hl,hl
        ld de,(distAY)
        or a
        sbc hl,de
        jr c,moveDomY
        ; diagonal: componente = velocidad*3/4
        ld a,(entSpeed)
        ld b,a
        srl a
        srl a
        ld c,a
        ld a,b
        sub c
        ld (entComp),a
        jr moveSigns
moveDomX:
        ld a,(entSpeed)
        ld (entComp),a
        ld a,1
        ld (entStepX),a
        jr moveApply
moveDomY:
        ld a,(entSpeed)
        ld (entComp),a
        ld a,1
        ld (entStepY),a
        jr moveApply
moveSigns:
        ld a,1
        ld (entStepX),a
        ld (entStepY),a
moveApply:
        ; paso X con signo
        xor a
        ld (entMoveX),a
        ld (entMoveX+1),a
        ld (entMoveY),a
        ld (entMoveY+1),a
        ld a,(entStepX)
        or a
        jr z,moveApplyY
        ld a,(entComp)
        ld l,a
        ld h,0
        ld a,(entDX+1)
        bit 7,a
        jr z,moveXPos
        call negHL
moveXPos:
        ld (entMoveX),hl
moveApplyY:
        ld a,(entStepY)
        or a
        jr z,moveDo
        ld a,(entComp)
        ld l,a
        ld h,0
        ld a,(entDY+1)
        bit 7,a
        jr z,moveYPos
        call negHL
moveYPos:
        ld (entMoveY),hl
moveDo:
        ; animacion de caminar
        ld hl,(entPtr)
        ld de,9
        add hl,de
        ld a,(hl)
        inc a
        ld (hl),a
        ; aplicar X
        ld hl,(entPtr)
        ld de,2
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (entCurX),de
        ld hl,(entPtr)
        ld de,4
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (entCurY),de
        ld hl,(entCurX)
        ld de,(entMoveX)
        add hl,de
        ld (tryX),hl
        ld hl,(entCurY)
        ld (tryY),hl
        call posFree
        jr nz,moveTryY
        ld hl,(entPtr)
        ld de,2
        add hl,de
        ld a,(tryX)
        ld (hl),a
        inc hl
        ld a,(tryX+1)
        ld (hl),a
        ld hl,(tryX)
        ld (entCurX),hl
moveTryY:
        ld hl,(entCurX)
        ld (tryX),hl
        ld hl,(entCurY)
        ld de,(entMoveY)
        add hl,de
        ld (tryY),hl
        call posFree
        ret nz
        ld hl,(entPtr)
        ld de,4
        add hl,de
        ld a,(tryY)
        ld (hl),a
        inc hl
        ld a,(tryY+1)
        ld (hl),a
        ret

; --- barril ---
updBarrel:
        ld a,(entStateTmp)
        cp ES_DYING
        jp nz,updEntNext
        ld hl,(entPtr)
        ld de,7
        add hl,de
        ld a,(hl)
        dec a
        ld (hl),a
        jp nz,updEntNext
        ld hl,(entPtr)
        inc hl
        ld (hl),ES_GONE
        call explodeBarrel
        jp updEntNext

; explodeBarrel: entPtr = barril que explota
explodeBarrel:
        ld a,11               ; sfx explosion
        call sfxPlay
        ld hl,(entPtr)
        ld de,2
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (boomX),de
        ld hl,(entPtr)
        ld de,4
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (boomY),de
        ; dano al jugador
        ld hl,(posX)
        ld de,(boomX)
        or a
        sbc hl,de
        ld (entDX),hl
        ld hl,(posY)
        ld de,(boomY)
        or a
        sbc hl,de
        ld (entDY),hl
        call distApprox
        ld a,(dist16)
        cp 27
        jr nc,explodeEnts
        ld a,30
        call damagePlayer
explodeEnts:
        ; dano a entidades (y cadena de barriles); se guarda el
        ; contexto del bucle principal de entidades
        ld hl,(entPtr)
        ld (boomSavePtr),hl
        ld a,(entIdx)
        ld (boomSaveIdx),a
        ld hl,entities
        ld (entPtr),hl
        xor a
        ld (entIdx),a
explodeLoop:
        ld hl,(entPtr)
        ld a,(hl)
        or a
        jr z,explodeNext
        cp ET_DEMON
        jr z,explodeValid
        cp ET_HEALTH
        jr nc,explodeNext     ; solo zombie/imp/barril/demonio
explodeValid:
        inc hl
        ld a,(hl)
        cp ES_GONE
        jr z,explodeNext
        cp ES_CORPSE
        jr z,explodeNext
        cp ES_DYING
        jr z,explodeNext
        ; distancia entidad-explosion
        ld hl,(entPtr)
        ld de,2
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld hl,(boomX)
        or a
        sbc hl,de
        ld (entDX),hl
        ld hl,(entPtr)
        ld de,4
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld hl,(boomY)
        or a
        sbc hl,de
        ld (entDY),hl
        call distApprox
        ld a,(dist16)
        cp 27
        jr nc,explodeNext
        ld a,60
        call damageEnt
explodeNext:
        ld hl,(entPtr)
        ld de,ENT_SIZE
        add hl,de
        ld (entPtr),hl
        ld a,(entIdx)
        inc a
        ld (entIdx),a
        cp MAXENT
        jr nz,explodeLoop
        ld hl,(boomSavePtr)
        ld (entPtr),hl
        ld a,(boomSaveIdx)
        ld (entIdx),a
        ret

; --- bola de fuego ---
spawnFireball:
        ; buscar hueco libre
        ld hl,entities
        ld (fbPtr),hl
        ld a,MAXENT
        ld (fbCount),a
spawnFbLoop:
        ld a,(hl)
        or a
        jr z,spawnFbFound
        inc hl
        ld a,(hl)
        dec hl
        cp ES_GONE
        jr z,spawnFbFound
        ld de,ENT_SIZE
        add hl,de
        ld (fbPtr),hl
        ld a,(fbCount)
        dec a
        ld (fbCount),a
        jr nz,spawnFbLoop
        ret
spawnFbFound:
        ld (fbPtr),hl
        ; velocidad hacia el jugador: dx,dy normalizados a 60/256
        call entDXDY          ; entPtr sigue siendo el imp
        ld hl,(entDX)
        ld (fbDX),hl
        ld hl,(entDY)
        ld (fbDY),hl
        ld a,(dist16)
        or a
        ret z
        ; vx = dx * 60 / (dist16*16) ; dist en 8.8 = dist16<<4
        ld a,(dist16)
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        ld (fbDist),hl
        ld hl,(fbDX)
        ld de,46
        ; dx*46: dx<<5 + dx<<3 + dx<<2 + dx<<1
        push hl
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        ld (fbTmp),hl
        pop hl
        push hl
        add hl,hl
        add hl,hl
        add hl,hl
        ld de,(fbTmp)
        add hl,de
        ld (fbTmp),hl
        pop hl
        push hl
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        ld de,(fbTmp)
        add hl,de
        ld (fbTmp),hl
        pop hl
        add hl,hl
        add hl,hl
        ld de,(fbTmp)
        add hl,de
        ld de,(fbDist)
        call sdiv16
        ld a,l
        ld (fbVX),a
        ld hl,(fbDY)
        push hl
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        ld (fbTmp),hl
        pop hl
        push hl
        add hl,hl
        add hl,hl
        add hl,hl
        ld de,(fbTmp)
        add hl,de
        ld (fbTmp),hl
        pop hl
        push hl
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        ld de,(fbTmp)
        add hl,de
        ld (fbTmp),hl
        pop hl
        add hl,hl
        add hl,hl
        ld de,(fbTmp)
        add hl,de
        ld de,(fbDist)
        call sdiv16
        ld a,l
        ld (fbVY),a
        ; rellenar la entidad bola
        ld hl,(fbPtr)
        ld (hl),ET_FIREBALL
        inc hl
        ld (hl),ES_CHASE
        inc hl
        ld de,(entPtr)
        inc de
        inc de
        ld a,(de)
        ld (hl),a
        inc hl
        inc de
        ld a,(de)
        ld (hl),a
        inc hl
        inc de
        ld a,(de)
        ld (hl),a
        inc hl
        inc de
        ld a,(de)
        ld (hl),a
        inc hl
        ld (hl),1             ; hp
        inc hl
        ld (hl),32            ; vida
        inc hl
        ld (hl),0
        inc hl
        ld (hl),0
        inc hl
        ld a,(fbVX)
        ld (hl),a
        inc hl
        ld a,(fbVY)
        ld (hl),a
        ld a,12               ; sfx bola
        jp sfxPlay

updFireball:
        ld hl,(entPtr)
        ld de,7
        add hl,de
        ld a,(hl)
        dec a
        ld (hl),a
        jp z,fireballGone
        ; mover
        ld hl,(entPtr)
        ld de,10
        add hl,de
        ld a,(hl)
        ld l,a
        ld h,0
        bit 7,a
        jr z,fbVxPos
        ld h,&FF
fbVxPos:
        ld (fbMoveX),hl
        ld hl,(entPtr)
        ld de,11
        add hl,de
        ld a,(hl)
        ld l,a
        ld h,0
        bit 7,a
        jr z,fbVyPos
        ld h,&FF
fbVyPos:
        ld (fbMoveY),hl
        ld hl,(entPtr)
        ld de,2
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld hl,(fbMoveX)
        add hl,de
        ld (fbNewX),hl
        ld hl,(entPtr)
        ld de,4
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld hl,(fbMoveY)
        add hl,de
        ld (fbNewY),hl
        ld a,h
        ld b,a
        ld a,(fbNewX+1)
        call cellSolid
        jr nz,fireballGone
        ld hl,(entPtr)
        ld de,2
        add hl,de
        ld a,(fbNewX)
        ld (hl),a
        inc hl
        ld a,(fbNewX+1)
        ld (hl),a
        inc hl
        ld a,(fbNewY)
        ld (hl),a
        inc hl
        ld a,(fbNewY+1)
        ld (hl),a
        call entDXDY
        ld a,(dist16)
        cp 7
        jp nc,updEntNext
        ld a,7
        call rngMod
        add a,8
        call damagePlayer
fireballGone:
        ld hl,(entPtr)
        inc hl
        ld (hl),ES_GONE
        jp updEntNext

; --- recogidas ---
updPickup:
        call entDXDY
        ld a,(dist16)
        cp 9
        jp nc,updEntNext
        ld a,(entTypeTmp)
        cp ET_HEALTH
        jr z,pickHealth
        cp ET_BULLETS
        jr z,pickBullets
        cp ET_SHELLS
        jr z,pickShells
        cp ET_SHOTGUN
        jr z,pickShotgun
        cp ET_KEY
        jp z,pickKey
        ; armadura
        ld a,(armor)
        cp 100
        jp z,updEntNext
        ld a,100
        ld (armor),a
        ld hl,strArmor
        jp pickDone
pickHealth:
        ld a,(health)
        cp 100
        jp nc,updEntNext
        add a,25
        cp 101
        jr c,pickHealthSet
        ld a,100
pickHealthSet:
        ld (health),a
        ld hl,strHealth
        jr pickDone
pickBullets:
        ld a,(bullets)
        add a,20
        cp 201
        jr c,pickBulletsSet
        ld a,200
pickBulletsSet:
        ld (bullets),a
        ld hl,strBullets
        jr pickDone
pickShells:
        ld a,(shells)
        add a,8
        cp 101
        jr c,pickShellsSet
        ld a,100
pickShellsSet:
        ld (shells),a
        ld hl,strShells
        jr pickDone
pickShotgun:
        ld a,(weaponsOwned)
        or 2
        ld (weaponsOwned),a
        ld a,2
        ld (curWeapon),a
        ld a,(shells)
        add a,8
        ld (shells),a
        ld hl,strShotgun
        jr pickDone
pickKey:
        ld a,1
        ld (hasKey),a
        ld hl,strKey
pickDone:
        call showMsg
        ld hl,(entPtr)
        inc hl
        ld (hl),ES_GONE
        ld a,1
        ld (hudDirty),a
        ld a,13               ; sfx recogida
        call sfxPlay
        jp updEntNext
strHealth:  db "BOTIQUIN +25",0
strBullets: db "BALAS +20",0
strShells:  db "CARTUCHOS +8",0
strShotgun: db "ESCOPETA! TECLA 2",0
strKey:     db "LLAVE ROJA",0
strArmor:   db "ARMADURA",0

; =====================================================================
; Transformacion a espacio de camara y armas del jugador
; =====================================================================
; transformAll: entFwd[i], entRight[i] (8.8 con signo) para cada
; entidad; entVis[i]=1 si esta delante (fwd > 0.25 celdas)
transformAll:
        ld a,(angle)
        call sinCos
        ld a,(dirSinA)
        ld (camSin),a
        ld a,(dirCosA)
        ld (camCos),a
        ld hl,entities
        ld (entPtr),hl
        xor a
        ld (entIdx),a
transformLoop:
        ld hl,(entPtr)
        ld a,(hl)
        or a
        jp z,transformSkip
        inc hl
        ld a,(hl)
        cp ES_GONE
        jp z,transformSkip
        ; dx = entX - posX, dy = entY - posY
        ld hl,(entPtr)
        ld de,2
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ex de,hl
        ld de,(posX)
        or a
        sbc hl,de
        ld (trDX),hl
        ld hl,(entPtr)
        ld de,4
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ex de,hl
        ld de,(posY)
        or a
        sbc hl,de
        ld (trDY),hl
        ld hl,(trDX)
        call absHL
        ld de,2304
        or a
        sbc hl,de
        jp nc,transformSkip
        ld hl,(trDY)
        call absHL
        ld de,2304
        or a
        sbc hl,de
        jp nc,transformSkip
        ; fwd = dx*cos + dy*sin
        ld hl,(trDX)
        ld a,(camCos)
        call smulShr7
        ld (trFwd),hl
        ld hl,(trDY)
        ld a,(camSin)
        call smulShr7
        ld de,(trFwd)
        add hl,de
        ld (trFwd),hl
        ; right = -dx*sin + dy*cos
        ld hl,(trDY)
        ld a,(camCos)
        call smulShr7
        ld (trRight),hl
        ld hl,(trDX)
        ld a,(camSin)
        call smulShr7
        ld de,(trRight)
        ex de,hl
        or a
        sbc hl,de
        ld (trRight),hl
        ; guardar en arrays
        ld a,(entIdx)
        add a,a
        ld d,0
        ld e,a
        ld hl,entFwd
        add hl,de
        ld a,(trFwd)
        ld (hl),a
        inc hl
        ld a,(trFwd+1)
        ld (hl),a
        ld a,(entIdx)
        add a,a
        ld e,a
        ld hl,entRight
        add hl,de
        ld a,(trRight)
        ld (hl),a
        inc hl
        ld a,(trRight+1)
        ld (hl),a
        ; visible si 64 < fwd < 2048 y |right| < fwd*1.5
        ld hl,(trFwd)
        ld de,64
        or a
        sbc hl,de
        jr c,transformSkip
        jr z,transformSkip
        ld hl,(trFwd)
        ld de,2048
        or a
        sbc hl,de
        jr nc,transformSkip
        ld hl,(trRight)
        call absHL
        ld (trRightAbs),hl
        ld hl,(trFwd)
        srl h
        rr l
        ld de,(trFwd)
        add hl,de
        ld de,(trRightAbs)
        or a
        sbc hl,de
        jr c,transformSkip
        ld a,(entIdx)
        ld d,0
        ld e,a
        ld hl,entVis
        add hl,de
        ld (hl),1
        jr transformNext
transformSkip:
        ld a,(entIdx)
        ld d,0
        ld e,a
        ld hl,entVis
        add hl,de
        ld (hl),0
transformNext:
        ld hl,(entPtr)
        ld de,ENT_SIZE
        add hl,de
        ld (entPtr),hl
        ld a,(entIdx)
        inc a
        ld (entIdx),a
        cp MAXENT
        jp nz,transformLoop
        ret

; updateWeapon: seleccion 1/2, cadencia y disparo hitscan
updateWeapon:
        ld a,(edgeGuard+G_W1)
        or a
        jr z,uwNoW1
        ld a,1
        ld (curWeapon),a
        ld a,1
        ld (hudDirty),a
uwNoW1:
        ld a,(edgeGuard+G_W2)
        or a
        jr z,uwNoW2
        ld a,(weaponsOwned)
        bit 1,a
        jr z,uwNoW2
        ld a,2
        ld (curWeapon),a
        ld a,1
        ld (hudDirty),a
uwNoW2:
        ld a,(fireCool)
        or a
        jr z,uwCoolDone
        dec a
        ld (fireCool),a
uwCoolDone:
        ld a,(muzzleTimer)
        or a
        jr z,uwMuzzleDone
        dec a
        ld (muzzleTimer),a
uwMuzzleDone:
        ld a,(fireEffective)
        or a
        ret z
        ld a,(fireCool)
        or a
        ret nz
        ; municion segun arma
        ld a,(curWeapon)
        cp 2
        jr z,uwShells
        ld a,(bullets)
        or a
        jr z,uwNoAmmo
        dec a
        ld (bullets),a
        jr uwFire
uwShells:
        ld a,(shells)
        or a
        jr z,uwNoAmmo
        dec a
        ld (shells),a
uwFire:
        ld a,1
        ld (hudDirty),a
        ld a,24
        ld (noiseTimer),a     ; el ruido despierta enemigos
        ld a,(curWeapon)
        cp 2
        jr z,uwShotgun
uwPistol:
        ld a,3
        ld (fireCool),a
        ld a,2
        ld (muzzleTimer),a
        ld a,0                ; sfx pistola
        call sfxPlay
        ld a,15
        ld (shotDmg),a
        ld hl,90
        ld (shotWidth),hl
        jp hitscanSingle
uwShotgun:
        ld a,7
        ld (fireCool),a
        ld a,2
        ld (muzzleTimer),a
        ld a,1                ; sfx escopeta
        call sfxPlay
        jp hitscanShotgun
uwNoAmmo:
        ld a,6
        ld (fireCool),a
        ld a,14               ; sfx clic
        jp sfxPlay

; shotTargetOk: entIdx/entPtr -> Z si es blanco valido en el cono.
; Usa shotWidth; deja shotFwd y shotRightAbs.
shotTargetOk:
        ld hl,(entPtr)
        ld a,(hl)
        or a
        jr z,shotNo
        cp ET_DEMON
        jr z,shotTypeOk
        cp ET_HEALTH
        jr nc,shotNo          ; solo zombie/imp/barril/demonio
shotTypeOk:
        inc hl
        ld a,(hl)
        cp ES_GONE
        jr z,shotNo
        cp ES_CORPSE
        jr z,shotNo
        cp ES_DYING
        jr z,shotNo
        ld a,(entIdx)
        add a,a
        ld d,0
        ld e,a
        ld hl,entFwd
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (shotFwd),de
        ld hl,70
        ex de,hl
        or a
        sbc hl,de
        jr c,shotNo
        jr z,shotNo
        ; fwd < centerDepth + 128 (no atravesar paredes)
        ld hl,(centerDepth)
        ld de,128
        add hl,de
        ld de,(shotFwd)
        or a
        sbc hl,de
        jr c,shotNo
        ld a,(entIdx)
        add a,a
        ld d,0
        ld e,a
        ld hl,entRight
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ex de,hl
        call absHL
        ld (shotRightAbs),hl
        ld de,(shotWidth)
        or a
        sbc hl,de
        jr nc,shotNo
        xor a
        ret
shotNo:
        or 1
        ret

; hitscanSingle: blanco mas cercano en el cono (pistola)
hitscanSingle:
        ld hl,&7FFF
        ld (bestFwd),hl
        ld a,&FF
        ld (bestIdx),a
        ld hl,entities
        ld (entPtr),hl
        xor a
        ld (entIdx),a
hitscanLoop:
        call shotTargetOk
        jr nz,hitscanNext
        ld hl,(bestFwd)
        ld de,(shotFwd)
        or a
        sbc hl,de
        jr c,hitscanNext
        ld hl,(shotFwd)
        ld (bestFwd),hl
        ld a,(entIdx)
        ld (bestIdx),a
hitscanNext:
        ld hl,(entPtr)
        ld de,ENT_SIZE
        add hl,de
        ld (entPtr),hl
        ld a,(entIdx)
        inc a
        ld (entIdx),a
        cp MAXENT
        jr nz,hitscanLoop
        ld a,(bestIdx)
        cp &FF
        ret z
        ; entPtr = entities + bestIdx*12
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        ld d,h
        ld e,l
        add hl,hl
        add hl,de
        ld de,entities
        add hl,de
        ld (entPtr),hl
        ld a,(shotDmg)
        ld (dmgTmp),a
        ld hl,(bestFwd)
        ld de,1024
        or a
        sbc hl,de
        jr c,hitscanDmg
        ld a,(dmgTmp)
        srl a
        ld (dmgTmp),a
hitscanDmg:
        ld a,(dmgTmp)
        jp damageEnt

; hitscanShotgun: dano a todo lo que haya en el cono ancho
hitscanShotgun:
        ld hl,235
        ld (shotWidth),hl
        ld hl,entities
        ld (entPtr),hl
        xor a
        ld (entIdx),a
shotgunLoop:
        call shotTargetOk
        jr nz,shotgunNext
        ; dano = 36 - |right|/8, mitad si fwd > 3 celdas
        ld hl,(shotRightAbs)
        srl h
        rr l
        srl h
        rr l
        srl h
        rr l
        ld a,36
        sub l
        ld (dmgTmp),a
        ld hl,(shotFwd)
        ld de,768
        or a
        sbc hl,de
        jr c,shotgunDmg
        ld a,(dmgTmp)
        srl a
        ld (dmgTmp),a
shotgunDmg:
        ld a,(dmgTmp)
        call damageEnt
shotgunNext:
        ld hl,(entPtr)
        ld de,ENT_SIZE
        add hl,de
        ld (entPtr),hl
        ld a,(entIdx)
        inc a
        ld (entIdx),a
        cp MAXENT
        jr nz,shotgunLoop
        ret

; =====================================================================
; Render: prefill techo/suelo, DDA por columna, sprites, arma
; =====================================================================
renderFrame:
        call prefillViewport
        ld a,(angle)
        sub 40
        ld h,a
        ld l,0
        ld (rayAngleAcc),hl
        xor a
        ld (rayCol),a
renderColLoop:
        ld a,(rayAngleAcc+1)
        ld (rayAngle),a
        call castColumn
        call drawWallColumn
        ld hl,(rayAngleAcc)
        ld de,379             ; 80 grados / 54 rayos en 8.8
        add hl,de
        ld (rayAngleAcc),hl
        ld a,(rayCol)
        inc a
        ld (rayCol),a
        cp VIEW_W
        jr nz,renderColLoop
        call drawSprites
        call drawCrosshair
        call drawWeapon
        ; borde rojo al recibir dano
        ld a,(hurtFlash)
        or a
        jr z,renderBorderOk
        dec a
        ld (hurtFlash),a
        ld bc,&0606
        call SCR_SET_BORDER
        ret
renderBorderOk:
        ld bc,&0000
        jp SCR_SET_BORDER

; prefillViewport: techo/suelo por bandas con truco de pila
prefillViewport:
        ld a,VIEW_Y
        ld b,a
        ld a,VIEW_X
        call scrAddr
        ld de,viewBands
prefillBand:
        ld a,(de)
        or a
        ret z
        ld (pfRows),a
        inc de
        ld a,(de)
        inc de
        ld (pfByte),a
        ld (pfBandPtr),de
prefillRow:
        ld a,(pfByte)
        ld b,a
        ld c,a
        push hl
        ld de,VIEW_W
        add hl,de
        di
        ld (pfSaveSP),sp
        ld sp,hl
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        push bc
        ld sp,(pfSaveSP)
        ei
        pop hl
        ld a,h
        add a,8
        ld h,a
        jr nc,prefillNextOk
        ld a,l
        add a,80
        ld l,a
        ld a,h
        adc a,&C0
        ld h,a
prefillNextOk:
        ld a,(pfRows)
        dec a
        ld (pfRows),a
        jr nz,prefillRow
        ld de,(pfBandPtr)
        jr prefillBand

; castColumn: rayAngle -> perpDist, hitTex, hitSide, texX,
; colHeight, depthBuf[rayCol]. DDA clasico con tablas.
castColumn:
        ld a,(rayAngle)
        call sinCos
        ld a,(dirSinA)
        ld (rayDirY),a
        ld a,(dirCosA)
        ld (rayDirX),a
        ld a,(posX+1)
        ld (cellX),a
        ld a,(posY+1)
        ld (cellY),a
        ; mapPtr = mapRam + cellY*24 + cellX (incremental en el DDA)
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        ld d,h
        ld e,l
        add hl,hl
        add hl,de
        ld a,(cellX)
        ld e,a
        ld d,0
        add hl,de
        ld de,mapRam
        add hl,de
        ld (mapPtr),hl
        ; deltaX = invTab[|dirX|]
        ld a,(rayDirX)
        bit 7,a
        jr z,castAbsX
        neg
castAbsX:
        add a,a
        ld d,0
        ld e,a
        ld hl,invTab
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (deltaX),de
        ld a,(rayDirY)
        bit 7,a
        jr z,castAbsY
        neg
castAbsY:
        add a,a
        ld d,0
        ld e,a
        ld hl,invTab
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (deltaY),de
        ; paso y distancia al primer borde X
        ld a,(rayDirX)
        bit 7,a
        jr nz,castStepXNeg
        ld a,1
        ld (stepX),a
        ld hl,1
        ld (stepXDelta),hl
        ld a,(posX)
        or a
        jr z,castFracXFull
        ld b,a
        xor a
        sub b
        ld (fracDist),a
        jr castSideX
castFracXFull:
        ld hl,(deltaX)
        ld (sideX),hl
        jr castStepY
castStepXNeg:
        ld a,&FF
        ld (stepX),a
        ld hl,-1
        ld (stepXDelta),hl
        ld a,(posX)
        ld (fracDist),a
        or a
        jr nz,castSideX
        ld hl,0
        ld (sideX),hl
        jr castStepY
castSideX:
        ld hl,(deltaX)
        ld a,(fracDist)
        call mulShr8
        ld (sideX),hl
castStepY:
        ld a,(rayDirY)
        bit 7,a
        jr nz,castStepYNeg
        ld a,1
        ld (stepY),a
        ld hl,MAP_W
        ld (stepYDelta),hl
        ld a,(posY)
        or a
        jr z,castFracYFull
        ld b,a
        xor a
        sub b
        ld (fracDist),a
        jr castSideY
castFracYFull:
        ld hl,(deltaY)
        ld (sideY),hl
        jr castDDA
castStepYNeg:
        ld a,&FF
        ld (stepY),a
        ld hl,-MAP_W
        ld (stepYDelta),hl
        ld a,(posY)
        ld (fracDist),a
        or a
        jr nz,castSideY
        ld hl,0
        ld (sideY),hl
        jr castDDA
castSideY:
        ld hl,(deltaY)
        ld a,(fracDist)
        call mulShr8
        ld (sideY),hl
castDDA:
        ld a,40
        ld (ddaCount),a
        xor a
        ld (fracDone),a
        ld ix,(mapPtr)
        ld hl,(sideX)
        ld de,(sideY)
castDDALoop:
        ; HL=sideX, DE=sideY, IX=mapPtr durante todo el DDA
        ld a,h
        cp d
        jr c,castStepXCell
        jr nz,castStepYCell
        ld a,l
        cp e
        jr c,castStepXCell
castStepYCell:
        push hl
        ld hl,(deltaY)
        add hl,de
        ex de,hl
        pop hl
        ld a,(cellY)
        ld b,a
        ld a,(stepY)
        add a,b
        ld (cellY),a
        ld bc,(stepYDelta)
        add ix,bc
        ld a,1
        ld (hitSide),a
        jr castCheckCell
castStepXCell:
        push de
        ld de,(deltaX)
        add hl,de
        pop de
        ld a,(cellX)
        ld b,a
        ld a,(stepX)
        add a,b
        ld (cellX),a
        ld bc,(stepXDelta)
        add ix,bc
        xor a
        ld (hitSide),a
castCheckCell:
        ; mapa cerrado por paredes: el DDA nunca sale (y hay
        ; contador de seguridad de 40 pasos)
        ld a,(ix+0)
        or a
        jr z,castNextStep
        cp 4
        jr z,castDoor
        cp 5
        jr z,castDoor
        ld (hitTex),a
        jr castStoreSides
castDoor:
        ld (hitTex),a
        ld (sideX),hl
        ld (sideY),de
        call castDistFrac     ; distTmp, texX crudo
        ld a,(cellY)
        ld b,a
        ld a,(cellX)
        call doorAt
        ld a,h
        or l
        jr z,castHitFracDone
        ld de,3
        add hl,de
        ld a,(hl)             ; open 0..16
        ld b,a
        ld a,(texX)
        cp b
        jr c,castDoorPass     ; el rayo pasa por la parte abierta
        sub b
        ld (texX),a
        ld a,1
        ld (fracDone),a
        jr castHit
castDoorPass:
        ld hl,(sideX)
        ld de,(sideY)
        jr castNextStep
castHitFracDone:
        ld a,1
        ld (fracDone),a
        jr castHit
castNextStep:
        ld a,(ddaCount)
        dec a
        ld (ddaCount),a
        jp nz,castDDALoop
        ld a,1
        ld (hitTex),a
castStoreSides:
        ld (sideX),hl
        ld (sideY),de
castHit:
        ld a,(fracDone)
        or a
        jr nz,castPerp
        call castDistFrac
        ; espejo de textura segun orientacion
        ld a,(hitSide)
        or a
        jr nz,castMirrorY
        ld a,(rayDirX)
        bit 7,a
        jr nz,castPerp
        jr castMirror
castMirrorY:
        ld a,(rayDirY)
        bit 7,a
        jr z,castPerp
castMirror:
        ld a,15
        ld b,a
        ld a,(texX)
        ld c,a
        ld a,b
        sub c
        ld (texX),a
castPerp:
        ; perp = dist * cos(rayAngle-angle) >> 7 (ojo de pez)
        ld a,(rayAngle)
        ld b,a
        ld a,(angle)
        ld c,a
        ld a,b
        sub c
        add a,64
        ld d,0
        ld e,a
        ld hl,sinTab
        add hl,de
        ld a,(hl)
        ld hl,(distTmp)
        call mulShr7
        ld (perpDist),hl
        ld a,(rayCol)
        cp 27
        jr nz,castHeight
        ld (centerDepth),hl
castHeight:
        ld hl,(perpDist)
        srl h
        rr l
        srl h
        rr l
        ld a,h
        or a
        jr z,castHeightIdx
        ld l,255
castHeightIdx:
        ld a,l
        ld (depthIdx),a
        ld d,0
        ld e,a
        ld hl,depthBuf
        ld a,(rayCol)
        ld e,a
        add hl,de
        ld a,(depthIdx)
        ld (hl),a
        ; altura: heightTab[min(perp>>3,255)]
        ld hl,(perpDist)
        srl h
        rr l
        srl h
        rr l
        srl h
        rr l
        ld a,h
        or a
        jr z,castHeightIdx2
        ld l,255
castHeightIdx2:
        ld h,0
        ld de,heightTab
        add hl,de
        ld a,(hl)
        ld (colHeight),a
        ret

; castDistFrac: distTmp = side-delta del eje golpeado;
; texX = fraccion del punto de impacto >> 4 (sin espejo)
castDistFrac:
        ld a,(hitSide)
        or a
        jr nz,castDistY
        ld hl,(sideX)
        ld de,(deltaX)
        or a
        sbc hl,de
        ld (distTmp),hl
        ld a,(rayDirY)
        call smulShr7
        ld de,(posY)
        add hl,de
        ld a,l
        jr castFracDone
castDistY:
        ld hl,(sideY)
        ld de,(deltaY)
        or a
        sbc hl,de
        ld (distTmp),hl
        ld a,(rayDirX)
        call smulShr7
        ld de,(posX)
        add hl,de
        ld a,l
castFracDone:
        rrca
        rrca
        rrca
        rrca
        and &0F
        ld (texX),a
        ret

; drawWallColumn: columna de pared texturizada de la columna actual
drawWallColumn:
        ld a,(rayCol)
        add a,VIEW_X
        ld (dcX),a
        ld a,(colHeight)
        ld (dcHeight),a
        ; puntero de textura
        ld a,(hitTex)
        dec a
        add a,a
        ld d,a
        ld a,(hitSide)
        add a,d
        ld d,a
        ld a,(texX)
        add a,a
        add a,a
        add a,a
        add a,a
        ld e,a
        ld hl,texData
        add hl,de
        ld (dcTexPtr),hl
        ; paso de escalado (indice de 16 bits: altura hasta 170)
        ld a,(dcHeight)
        ld l,a
        ld h,0
        add hl,hl
        ld de,stepTab
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld a,e
        ld (dcStepFrac),a
        ld a,d
        ld (dcStepInt),a
        xor a
        ld (dcAcc),a
        ; top = HORIZON - height/2; si height > VIEW_H hay recorte
        ; simetrico (top seria negativo: no comparar como byte)
        ld a,(dcHeight)
        cp VIEW_H+1
        jr c,drawWallNoClip
        sub VIEW_H
        srl a
        ld (dcSkip),a
        ld a,VIEW_Y
        ld (dcTop),a
        ld a,VIEW_H
        ld (dcRows),a
        call dcSkipTexels
        jr drawWallGo
drawWallNoClip:
        ld a,(dcHeight)
        srl a
        ld b,a
        ld a,HORIZON
        sub b
        ld (dcTop),a
        ld a,(dcHeight)
        ld (dcRows),a
drawWallGo:
        jp drawColOpaque

; dcSkipTexels: avanza dcTexPtr/dcAcc segun dcSkip filas saltadas
dcSkipTexels:
        ld a,(dcStepInt)
        ld d,a
        ld a,(dcStepFrac)
        ld e,a
        ld a,(dcSkip)
        call umul16x8         ; A:HL = skip * paso(8.8)
        ld (dcSkipTmp),hl
        ld a,l
        ld (dcAcc),a
        ld a,(dcSkipTmp+1)
        ld e,a
        ld d,0
        ld hl,(dcTexPtr)
        add hl,de
        ld (dcTexPtr),hl
        ret

; drawColOpaque / drawColTransp: columna vertical escalada.
; Entrada por variables dcX,dcTop,dcRows,dcTexPtr,dcStepFrac,
; dcStepInt,dcAcc. Bucle caliente con paso fraccionario en C y
; nextLine en linea. Nunca lee VRAM.
; drawColOpaque / drawColTransp: columna vertical escalada.
; Entrada por variables dcX,dcTop,dcRows,dcTexPtr,dcStepFrac,
; dcStepInt,dcAcc. Se dibuja por segmentos dentro de cada bloque
; de 8 filas de VRAM (HL+=&800 sin chequeo) y se ajusta una vez
; por segmento. Nunca lee VRAM.
drawColOpaque:
        ld a,(dcStepFrac)
        ld (dcFracImm1+1),a
        ld (dcFracImm2+1),a
        ld a,(dcStepInt)
        ld (dcIntImm1+1),a
        ld a,(dcTop)
        ld b,a
        ld (dcCurY),a
        ld a,(dcX)
        call scrAddr
        ld de,(dcTexPtr)
        ld a,(dcAcc)
        ld c,a
        ld a,(dcRows)
        ld (dcRowsLeft),a
        ld a,(dcStepInt)
        or a
        jp nz,dcOpaqueSlowSeg
dcOpaqueFastSeg:
        ld a,(dcCurY)
        and 7
        ld b,a
        ld a,8
        sub b
        ld b,a
        ld a,(dcRowsLeft)
        cp b
        jr nc,dcOpaqueFastSegGo
        ld b,a
dcOpaqueFastSegGo:
        ld a,b
        ld (dcSegRows),a
        cp 8
        jr nz,dcOpaqueFast
        ld a,(dcStepFrac)
        ld b,a                ; B = paso fraccionario
        ld a,(de)
        ld (hl),a
        ld a,c
        add a,b
        ld c,a
        jr nc,dcOpU0
        inc de
dcOpU0:
        ld a,h
        add a,8
        ld h,a
        ld a,(de)
        ld (hl),a
        ld a,c
        add a,b
        ld c,a
        jr nc,dcOpU1
        inc de
dcOpU1:
        ld a,h
        add a,8
        ld h,a
        ld a,(de)
        ld (hl),a
        ld a,c
        add a,b
        ld c,a
        jr nc,dcOpU2
        inc de
dcOpU2:
        ld a,h
        add a,8
        ld h,a
        ld a,(de)
        ld (hl),a
        ld a,c
        add a,b
        ld c,a
        jr nc,dcOpU3
        inc de
dcOpU3:
        ld a,h
        add a,8
        ld h,a
        ld a,(de)
        ld (hl),a
        ld a,c
        add a,b
        ld c,a
        jr nc,dcOpU4
        inc de
dcOpU4:
        ld a,h
        add a,8
        ld h,a
        ld a,(de)
        ld (hl),a
        ld a,c
        add a,b
        ld c,a
        jr nc,dcOpU5
        inc de
dcOpU5:
        ld a,h
        add a,8
        ld h,a
        ld a,(de)
        ld (hl),a
        ld a,c
        add a,b
        ld c,a
        jr nc,dcOpU6
        inc de
dcOpU6:
        ld a,h
        add a,8
        ld h,a
        ld a,(de)
        ld (hl),a
        ld a,c
        add a,b
        ld c,a
        jr nc,dcOpU7
        inc de
dcOpU7:
        ld a,h
        add a,8
        ld h,a
        jr dcOpaqueFastSegEnd
dcOpaqueFast:
        ld a,(de)
        ld (hl),a
        ld a,c
dcFracImm1:
        add a,0
        ld c,a
        jr nc,dcOpaqueFastNext
        inc de
dcOpaqueFastNext:
        ld a,h
        add a,8
        ld h,a
        djnz dcOpaqueFast
dcOpaqueFastSegEnd:
        ld a,(dcSegRows)
        ld b,a
        ld a,(dcRowsLeft)
        sub b
        ret z
        ld (dcRowsLeft),a
        ld a,(dcCurY)
        add a,b
        ld (dcCurY),a
        ld a,l
        add a,&50
        ld l,a
        ld a,h
        adc a,&C0
        ld h,a
        jp dcOpaqueFastSeg
dcOpaqueSlowSeg:
        ld a,(dcCurY)
        and 7
        ld b,a
        ld a,8
        sub b
        ld b,a
        ld a,(dcRowsLeft)
        cp b
        jr nc,dcOpaqueSlowSegGo
        ld b,a
dcOpaqueSlowSegGo:
        ld a,b
        ld (dcSegRows),a
dcOpaqueSlow:
        ld a,(de)
        ld (hl),a
        ld a,c
dcFracImm2:
        add a,0
        ld c,a
        jr nc,dcOpaqueSlowInt
        inc de
dcOpaqueSlowInt:
        ld a,e
dcIntImm1:
        add a,0
        ld e,a
        jr nc,dcOpaqueSlowNext
        inc d
dcOpaqueSlowNext:
        ld a,h
        add a,8
        ld h,a
        djnz dcOpaqueSlow
        ld a,(dcSegRows)
        ld b,a
        ld a,(dcRowsLeft)
        sub b
        ret z
        ld (dcRowsLeft),a
        ld a,(dcCurY)
        add a,b
        ld (dcCurY),a
        ld a,l
        add a,&50
        ld l,a
        ld a,h
        adc a,&C0
        ld h,a
        jr dcOpaqueSlowSeg

drawColTransp:
        ld a,(dcStepFrac)
        ld (dcFracImm3+1),a
        ld (dcFracImm4+1),a
        ld a,(dcStepInt)
        ld (dcIntImm2+1),a
        ld a,(dcTop)
        ld b,a
        ld (dcCurY),a
        ld a,(dcX)
        call scrAddr
        ld de,(dcTexPtr)
        ld a,(dcAcc)
        ld c,a
        ld a,(dcRows)
        ld (dcRowsLeft),a
dcTranspGo:
        ; entrada con HL=VRAM, DE=texels, C=acumulador,
        ; dcRowsLeft/dcCurY/dcStepFrac/dcStepInt ya fijados
        ld a,(dcStepInt)
        or a
        jp nz,dcTranspSlowSeg
dcTranspFastSeg:
        ld a,(dcCurY)
        and 7
        ld b,a
        ld a,8
        sub b
        ld b,a
        ld a,(dcRowsLeft)
        cp b
        jr nc,dcTranspFastSegGo
        ld b,a
dcTranspFastSegGo:
        ld a,b
        ld (dcSegRows),a
        cp 8
        jr nz,dcTranspFast
        ld a,(dcStepFrac)
        ld b,a
        ld a,(de)
        or a
        jr z,dcTrUS0
        ld (hl),a
dcTrUS0:
        ld a,c
        add a,b
        ld c,a
        jr nc,dcTrU0
        inc de
dcTrU0:
        ld a,h
        add a,8
        ld h,a
        ld a,(de)
        or a
        jr z,dcTrUS1
        ld (hl),a
dcTrUS1:
        ld a,c
        add a,b
        ld c,a
        jr nc,dcTrU1
        inc de
dcTrU1:
        ld a,h
        add a,8
        ld h,a
        ld a,(de)
        or a
        jr z,dcTrUS2
        ld (hl),a
dcTrUS2:
        ld a,c
        add a,b
        ld c,a
        jr nc,dcTrU2
        inc de
dcTrU2:
        ld a,h
        add a,8
        ld h,a
        ld a,(de)
        or a
        jr z,dcTrUS3
        ld (hl),a
dcTrUS3:
        ld a,c
        add a,b
        ld c,a
        jr nc,dcTrU3
        inc de
dcTrU3:
        ld a,h
        add a,8
        ld h,a
        ld a,(de)
        or a
        jr z,dcTrUS4
        ld (hl),a
dcTrUS4:
        ld a,c
        add a,b
        ld c,a
        jr nc,dcTrU4
        inc de
dcTrU4:
        ld a,h
        add a,8
        ld h,a
        ld a,(de)
        or a
        jr z,dcTrUS5
        ld (hl),a
dcTrUS5:
        ld a,c
        add a,b
        ld c,a
        jr nc,dcTrU5
        inc de
dcTrU5:
        ld a,h
        add a,8
        ld h,a
        ld a,(de)
        or a
        jr z,dcTrUS6
        ld (hl),a
dcTrUS6:
        ld a,c
        add a,b
        ld c,a
        jr nc,dcTrU6
        inc de
dcTrU6:
        ld a,h
        add a,8
        ld h,a
        ld a,(de)
        or a
        jr z,dcTrUS7
        ld (hl),a
dcTrUS7:
        ld a,c
        add a,b
        ld c,a
        jr nc,dcTrU7
        inc de
dcTrU7:
        ld a,h
        add a,8
        ld h,a
        jr dcTranspFastSegEnd
dcTranspFast:
        ld a,(de)
        or a
        jr z,dcTranspFastSkip
        ld (hl),a
dcTranspFastSkip:
        ld a,c
dcFracImm3:
        add a,0
        ld c,a
        jr nc,dcTranspFastNext
        inc de
dcTranspFastNext:
        ld a,h
        add a,8
        ld h,a
        djnz dcTranspFast
dcTranspFastSegEnd:
        ld a,(dcSegRows)
        ld b,a
        ld a,(dcRowsLeft)
        sub b
        ret z
        ld (dcRowsLeft),a
        ld a,(dcCurY)
        add a,b
        ld (dcCurY),a
        ld a,l
        add a,&50
        ld l,a
        ld a,h
        adc a,&C0
        ld h,a
        jp dcTranspFastSeg
dcTranspSlowSeg:
        ld a,(dcCurY)
        and 7
        ld b,a
        ld a,8
        sub b
        ld b,a
        ld a,(dcRowsLeft)
        cp b
        jr nc,dcTranspSlowSegGo
        ld b,a
dcTranspSlowSegGo:
        ld a,b
        ld (dcSegRows),a
dcTranspSlow:
        ld a,(de)
        or a
        jr z,dcTranspSlowSkip
        ld (hl),a
dcTranspSlowSkip:
        ld a,c
dcFracImm4:
        add a,0
        ld c,a
        jr nc,dcTranspSlowInt
        inc de
dcTranspSlowInt:
        ld a,e
dcIntImm2:
        add a,0
        ld e,a
        jr nc,dcTranspSlowNext
        inc d
dcTranspSlowNext:
        ld a,h
        add a,8
        ld h,a
        djnz dcTranspSlow
        ld a,(dcSegRows)
        ld b,a
        ld a,(dcRowsLeft)
        sub b
        ret z
        ld (dcRowsLeft),a
        ld a,(dcCurY)
        add a,b
        ld (dcCurY),a
        ld a,l
        add a,&50
        ld l,a
        ld a,h
        adc a,&C0
        ld h,a
        jr dcTranspSlowSeg
; drawSprites: ordena de lejos a cerca y dibuja con recorte
; por columna contra depthBuf (solo escribe texels opacos)
drawSprites:
        xor a
        ld (sprCount),a
        ld (entIdx),a
drawSprCollect:
        ld a,(entIdx)
        ld d,0
        ld e,a
        ld hl,entVis
        add hl,de
        ld a,(hl)
        or a
        jr z,drawSprCollectNext
        ld a,(sprCount)
        ld d,0
        ld e,a
        ld hl,sprOrder
        add hl,de
        ld a,(entIdx)
        ld (hl),a
        ; fwd en lista paralela para ordenar barato
        ld a,(entIdx)
        add a,a
        ld e,a
        ld hl,entFwd
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld a,(sprCount)
        add a,a
        ld l,a
        ld h,0
        push de
        ld de,sprFwdList
        add hl,de
        pop de
        ld (hl),e
        inc hl
        ld (hl),d
        ld a,(sprCount)
        inc a
        ld (sprCount),a
drawSprCollectNext:
        ld a,(entIdx)
        inc a
        ld (entIdx),a
        cp MAXENT
        jr nz,drawSprCollect
        ld a,(sprCount)
        cp 2
        jr c,drawSprGo
        ; burbuja: fwd descendente (lejos a cerca)
        xor a
        ld (sprI),a
drawSprSortI:
        xor a
        ld (sprJ),a
drawSprSortJ:
        ld a,(sprJ)
        add a,a
        ld d,0
        ld e,a
        ld hl,sprFwdList
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        inc hl
        ld c,(hl)
        inc hl
        ld b,(hl)
        ld (sprFwdA),de
        ex de,hl
        or a
        sbc hl,bc
        jr nc,drawSprNoSwap
        ; intercambiar fwd[j],fwd[j+1] y order[j],order[j+1]
        ld a,(sprJ)
        add a,a
        ld d,0
        ld e,a
        ld hl,sprFwdList
        add hl,de
        ld (hl),c
        inc hl
        ld (hl),b
        inc hl
        ld a,(sprFwdA)
        ld (hl),a
        inc hl
        ld a,(sprFwdA+1)
        ld (hl),a
        ld a,(sprJ)
        ld e,a
        ld hl,sprOrder
        add hl,de
        ld a,(hl)
        inc hl
        ld b,(hl)
        ld (hl),a
        dec hl
        ld (hl),b
drawSprNoSwap:
        ld a,(sprJ)
        inc a
        ld (sprJ),a
        ld b,a
        ld a,(sprCount)
        dec a
        cp b
        jr nz,drawSprSortJ
        ld a,(sprI)
        inc a
        ld (sprI),a
        ld b,a
        ld a,(sprCount)
        dec a
        cp b
        jr nz,drawSprSortI
drawSprGo:
        xor a
        ld (sprI),a
drawSprLoop:
        ld a,(sprI)
        ld b,a
        ld a,(sprCount)
        cp b
        ret z
        ld a,(sprI)
        ld d,0
        ld e,a
        ld hl,sprOrder
        add hl,de
        ld a,(hl)
        ld (entIdx),a
        ; entPtr = entities + idx*12
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        ld d,h
        ld e,l
        add hl,hl
        add hl,de
        ld de,entities
        add hl,de
        ld (entPtr),hl
        call drawOneSprite
        ld a,(sprI)
        inc a
        ld (sprI),a
        jr drawSprLoop

; drawOneSprite: entIdx/entPtr ya fijados
drawOneSprite:
        ; sprite y escala segun tipo/estado
        ld hl,(entPtr)
        ld a,(hl)
        ld (entTypeTmp),a
        inc hl
        ld a,(hl)
        ld (entStateTmp),a
        ld a,15
        ld (sprScale),a
        ld a,(entTypeTmp)
        cp ET_ZOMBIE
        jr z,sprZombie
        cp ET_IMP
        jr z,sprImp
        cp ET_BARREL
        jp z,sprBarrel
        cp ET_FIREBALL
        jp z,sprFireball
        cp ET_DEMON
        jp z,sprDemon
        ; recogidas: sprite 13+(tipo-4) (llave/armadura -1: no hay
        ; sprite de ametralladora), escala 6
        ld b,a
        sub ET_HEALTH
        add a,13
        ld c,a
        ld a,b
        cp ET_KEY
        ld a,c
        jr c,sprPickupId
        dec a
sprPickupId:
        ld (sprId),a
        ld a,6
        ld (sprScale),a
        jp sprGeom
sprZombie:
        ld a,(entStateTmp)
        cp ES_ATTACK
        ld a,2
        jp z,sprSetId
        ld a,(entStateTmp)
        cp ES_PAIN
        ld a,3
        jp z,sprSetId
        ld a,(entStateTmp)
        cp ES_DYING
        ld a,4
        jp z,sprSetId
        ld a,(entStateTmp)
        cp ES_CORPSE
        ld a,10
        jp z,sprSetId
        ld hl,(entPtr)
        ld de,9
        add hl,de
        ld a,(hl)
        and 4
        rrca
        rrca
        jp sprSetId
sprImp:
        ld a,(entStateTmp)
        cp ES_ATTACK
        ld a,7
        jp z,sprSetId
        ld a,(entStateTmp)
        cp ES_PAIN
        ld a,8
        jp z,sprSetId
        ld a,(entStateTmp)
        cp ES_DYING
        ld a,9
        jp z,sprSetId
        ld a,(entStateTmp)
        cp ES_CORPSE
        ld a,10
        jp z,sprSetId
        ld hl,(entPtr)
        ld de,9
        add hl,de
        ld a,(hl)
        and 4
        rrca
        rrca
        add a,5
        jp sprSetId
sprDemon:
        ld a,17               ; mas grande que zombie/imp
        ld (sprScale),a
        ld a,(entStateTmp)
        cp ES_ATTACK
        ld a,22
        jp z,sprSetId
        ld a,(entStateTmp)
        cp ES_PAIN
        ld a,22               ; dolor = boca abierta
        jp z,sprSetId
        ld a,(entStateTmp)
        cp ES_DYING
        ld a,10
        jp z,sprSetId
        ld a,(entStateTmp)
        cp ES_CORPSE
        ld a,10
        jp z,sprSetId
        ld hl,(entPtr)
        ld de,9
        add hl,de
        ld a,(hl)
        and 4
        rrca
        rrca
        add a,20
        jp sprSetId
sprBarrel:
        ld a,8
        ld (sprScale),a
        ld a,(entStateTmp)
        cp ES_DYING
        ld a,12
        jp z,sprSetId
        ld a,11
        jp sprSetId
sprFireball:
        ld a,4
        ld (sprScale),a
        ld a,19
sprSetId:
        ld (sprId),a
sprGeom:
        ; fwd y right
        ld a,(entIdx)
        add a,a
        ld d,0
        ld e,a
        ld hl,entFwd
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (sprFwd),de
        ld a,(entIdx)
        add a,a
        ld e,a
        ld hl,entRight
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (sprRight),de
        ; fuera de pantalla si |right| > fwd + fwd/2
        ld hl,(sprRight)
        call absHL
        ld (sprRightAbs),hl
        ld hl,(sprFwd)
        srl h
        rr l
        ld de,(sprFwd)
        add hl,de
        ld de,(sprRightAbs)
        or a
        sbc hl,de
        ret c
        ; altura de pared a esa distancia y altura del sprite
        ld hl,(sprFwd)
        srl h
        rr l
        srl h
        rr l
        ld a,h
        or a
        jr z,sprFwdIdxOk
        ld l,255
sprFwdIdxOk:
        ld a,l
        ld (sprDepthIdx),a
        srl a
        ld d,0
        ld e,a
        ld hl,heightTab
        add hl,de
        ld a,(hl)
        ld (sprWallH),a
        ld e,a
        ld d,0
        ld a,(sprScale)
        call umul16x8         ; A:HL = wallH*escala
        ld a,h
        add a,a
        add a,a
        add a,a
        add a,a
        ld b,a
        ld a,l
        rrca
        rrca
        rrca
        rrca
        and &0F
        or b
        ld (sprH),a
        cp 3
        ret c
        cp 171
        jr c,sprHOk
        ld a,170
        ld (sprH),a
sprHOk:
        srl a
        cp 2
        jr nc,sprWOk
        ld a,2
sprWOk:
        cp VIEW_W+1
        jr c,sprWSet
        ld a,VIEW_W
sprWSet:
        ld (sprW),a
        ; centro: 27 + right*32/fwd = 27 + (right*4)/(fwd/8)
        ld hl,(sprRight)
        add hl,hl
        add hl,hl
        ld (sprTmp),hl
        ld hl,(sprFwd)
        srl h
        rr l
        srl h
        rr l
        srl h
        rr l
        ld a,h
        or l
        jr nz,sprCenterDiv
        ld hl,1
sprCenterDiv:
        ex de,hl
        ld hl,(sprTmp)
        call sdiv16
        ld a,l
        add a,27
        ld (sprCenter),a
        ld a,(sprW)
        srl a
        ld b,a
        ld a,(sprCenter)
        sub b
        ld (sprX0),a
        ; base y: suelo = HORIZON + wallH/2; recogidas flotan
        ld a,(sprWallH)
        srl a
        add a,HORIZON
        ld (sprYBot),a
        ld a,(entTypeTmp)
        cp ET_HEALTH
        jr c,sprYTopCalc
        ld a,(sprWallH)
        rrca
        rrca
        rrca
        and &1F
        ld b,a
        ld a,(sprYBot)
        sub b
        ld (sprYBot),a
sprYTopCalc:
        ld a,(sprH)
        ld b,a
        ld a,(sprYBot)
        sub b
        ld (sprYTop),a
        ; paso texX por columna y paso texY por fila
        ld a,(sprW)
        add a,a
        ld d,0
        ld e,a
        ld hl,stepTab
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (sprStepCol),de
        ld a,(sprH)
        ld l,a
        ld h,0
        add hl,hl
        ld de,stepTab
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld a,e
        ld (dcStepFrac),a
        ld a,d
        ld (dcStepInt),a
        ; recorte vertical una sola vez por sprite
        ld a,(sprYBot)
        sub VIEW_Y
        ld b,a
        ld a,(sprH)
        cp b
        jr c,sprNoTopClip
        jr z,sprNoTopClip
        sub b
        ld (dcSkip),a
        ld a,VIEW_Y
        ld (dcTop),a
        ld a,b
        ld (dcRows),a
        jr sprClipBot
sprNoTopClip:
        ld a,(sprYTop)
        ld (dcTop),a
        ld a,(sprH)
        ld (dcRows),a
        xor a
        ld (dcSkip),a
sprClipBot:
        ld a,(sprYBot)
        cp VIEW_Y+VIEW_H
        jr c,sprClipDone
        sub VIEW_Y+VIEW_H
        ld b,a
        ld a,(dcRows)
        sub b
        ld (dcRows),a
sprClipDone:
        ld a,(dcRows)
        or a
        ret z
        ; puntero base del sprite y salto de texels del recorte
        ld a,(sprId)
        ld d,a
        ld e,0
        ld hl,sprData
        add hl,de
        ld (dcTexPtr),hl
        xor a
        ld (dcAcc),a
        ld a,(dcSkip)
        or a
        jr z,sprBaseDone
        call dcSkipTexels
sprBaseDone:
        ld hl,(dcTexPtr)
        ld (sprBasePtr),hl
        ld a,(dcAcc)
        ld (sprAcc0),a
        ld a,(dcTop)
        ld b,a
        ld a,VIEW_X
        call scrAddr
        ld (sprScrBase),hl
        ld a,(dcStepFrac)
        ld (dcFracImm3+1),a
        ld (dcFracImm4+1),a
        ld a,(dcStepInt)
        ld (dcIntImm2+1),a
        ld hl,0
        ld (sprColAcc),hl
        xor a
        ld (sprCol),a
sprColLoop:
        ld a,(sprCol)
        ld b,a
        ld a,(sprW)
        cp b
        ret z
        ld a,(sprX0)
        add a,b
        ld (sprScreenCol),a
        ld a,(sprColAcc+1)
        cp 16
        jr c,sprTexXOk
        ld a,15
sprTexXOk:
        ld (sprTexX),a
        ld hl,(sprColAcc)
        ld de,(sprStepCol)
        add hl,de
        ld (sprColAcc),hl
        ld a,(sprScreenCol)
        cp VIEW_W
        jp nc,sprColNext      ; fuera (incluye negativos)
        ld d,0
        ld e,a
        ld hl,depthBuf
        add hl,de
        ld a,(hl)
        ld b,a
        ld a,(sprDepthIdx)
        cp b
        jr nc,sprColNext      ; pared mas cerca o igual
        ld a,(sprTexX)
        add a,a
        add a,a
        add a,a
        add a,a
        ld e,a
        ld d,0
        ld hl,(sprBasePtr)
        add hl,de
        ex de,hl              ; DE = texels de la columna
        ld a,(sprScreenCol)
        ld l,a
        ld h,0
        ld bc,(sprScrBase)
        add hl,bc             ; HL = VRAM de la columna
        ld a,(dcRows)
        ld (dcRowsLeft),a
        ld a,(dcTop)
        ld (dcCurY),a
        ld a,(sprAcc0)
        ld c,a
        call dcTranspGo
sprColNext:
        ld a,(sprCol)
        inc a
        ld (sprCol),a
        jp sprColLoop

drawCrosshair:
        ld a,11
        call solidByte
        ld (crossByte),a
        ld b,HORIZON-1
        ld a,VIEW_X+27
        call scrAddr
        ld a,(crossByte)
        ld (hl),a
        call nextLine
        ld a,(crossByte)
        ld (hl),a
        dec hl
        ld (hl),a
        inc hl
        inc hl
        ld (hl),a
        dec hl
        call nextLine
        ld a,(crossByte)
        ld (hl),a
        ret

; drawWeapon: sprite 20x18 con escala vertical x2, balanceo y retroceso
drawWeapon:
        ld a,(curWeapon)
        dec a
        ; puntero = weaponData + indice*360
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl             ; *8
        ld d,h
        ld e,l
        add hl,hl
        add hl,hl             ; *32
        add hl,de             ; *40
        add hl,hl
        add hl,hl
        add hl,hl             ; *320
        ld d,h
        ld e,l
        srl d
        rr e
        srl d
        rr e
        srl d
        rr e                  ; *40
        add hl,de             ; *360
        ld de,weaponData
        add hl,de
        ld (weaponPtr),hl
        ld a,(curWeapon)
        dec a
        add a,a
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl             ; *36 (18 filas x 2)
        ld de,weaponMeta
        add hl,de
        ld (weaponMetaPtr),hl
        ; y inicial: 144-32 + balanceo + retroceso
        ld a,(bobPhase)
        ld d,0
        ld e,a
        ld hl,sinTab
        add hl,de
        ld a,(hl)
        bit 7,a
        jr z,weaponBobPos
        neg
weaponBobPos:
        rrca
        rrca
        rrca
        rrca
        rrca
        and 3
        add a,100
        ld (weaponY),a
        ld a,(muzzleTimer)
        or a
        jr z,weaponDraw
        ld a,(weaponY)
        add a,2
        ld (weaponY),a
weaponDraw:
        call weaponDrawRows
        ld a,(muzzleTimer)
        or a
        ret z
        ; fogonazo sobre el cano
        ld hl,flashData
        ld (weaponPtr),hl
        ld hl,flashMeta
        ld (weaponMetaPtr),hl
        ld a,(weaponY)
        sub 12
        ld (weaponY),a
        ld a,6
        ld (weaponRows),a
        jr weaponDrawRows2
weaponDrawRows:
        ld a,18
        ld (weaponRows),a
weaponDrawRows2:
        xor a
        ld (weaponRow),a
weaponRowLoop:
        ld a,(weaponRow)
        ld b,a
        ld a,(weaponRows)
        cp b
        ret z
        ld a,b
        add a,a
        ld b,a
        ld a,(weaponY)
        add a,b
        ld b,a
        ld a,VIEW_X+17
        call scrAddr
        ld (weaponScr),hl
        call weaponDrawLine
        ld hl,(weaponScr)
        call nextLine
        ld (weaponScr),hl
        call weaponDrawLine
        ; avanzar puntero una fila de texels (20 bytes)
        ld hl,(weaponPtr)
        ld de,20
        add hl,de
        ld (weaponPtr),hl
        ld a,(weaponRow)
        inc a
        ld (weaponRow),a
        jr weaponRowLoop
weaponDrawLine:
        ld a,(weaponRow)
        add a,a
        ld e,a
        ld d,0
        ld hl,(weaponMetaPtr)
        add hl,de
        ld a,(hl)
        ld (weaponRunStart),a
        inc hl
        ld c,(hl)
        ld a,c
        or a
        ret z
        ld b,0
        ld a,(weaponRunStart)
        ld e,a
        ld d,0
        ld hl,(weaponPtr)
        add hl,de
        push hl
        ld hl,(weaponScr)
        add hl,de
        ex de,hl
        pop hl
        ldir
        ret

; =====================================================================
; Marco de juego, HUD, menu y pantallas de fin
; =====================================================================
drawGameFrame:
        ; fondo negro total
        ld a,0
        ld b,0
        ld c,80
        ld d,200
        ld e,0
        call setRect
        ; margenes laterales (ventana 108x136 centrada: x13..66)
        ld a,0
        ld b,0
        ld c,11
        ld d,144
        ld e,9
        call setRect
        ld a,69
        ld b,0
        ld c,11
        ld d,144
        ld e,9
        call setRect
        ld a,2
        ld b,0
        ld c,1
        ld d,144
        ld e,2
        call setRect
        ld a,8
        ld b,0
        ld c,1
        ld d,144
        ld e,2
        call setRect
        ld a,71
        ld b,0
        ld c,1
        ld d,144
        ld e,2
        call setRect
        ld a,77
        ld b,0
        ld c,1
        ld d,144
        ld e,2
        call setRect
        ; marco de la ventana
        ld a,11
        ld b,4
        ld c,58
        ld d,2
        ld e,4
        call setRect
        ld a,11
        ld b,142
        ld c,58
        ld d,2
        ld e,4
        call setRect
        ld a,11
        ld b,4
        ld c,2
        ld d,140
        ld e,4
        call setRect
        ld a,67
        ld b,4
        ld c,2
        ld d,140
        ld e,4
        call setRect
        ; decoracion: demonio e imp en los margenes
        ld hl,frameBigList
        call drawBigList
        ; panel HUD
        ld a,0
        ld b,152
        ld c,80
        ld d,48
        ld e,2
        call setRect
        ld a,0
        ld b,152
        ld c,80
        ld d,2
        ld e,4
        call setRect
        ; etiquetas
        ld a,2
        ld (printPaper),a
        ld hl,strHudAmmo
        ld d,1
        ld e,21
        ld b,11
        call printAt
        ld hl,strHudHealth
        ld d,5
        ld e,21
        ld b,11
        call printAt
        ld hl,strHudArmor
        ld d,13
        ld e,21
        ld b,11
        call printAt
        ld hl,strHudKills
        ld d,16
        ld e,21
        ld b,11
        call printAt
        ld hl,strHudArms
        ld d,1
        ld e,25
        ld b,11
        call printAt
        ld a,1
        ld (hudDirty),a
        jp updateHud
strObjective: db "BUSCA LA LLAVE ROJA",0
strHudAmmo:   db "MUN",0
strHudHealth: db "VIDA",0
strHudArmor:  db "ARM",0
strHudKills:  db "KILL",0
strHudArms:   db "ARMAS",0

; printCharAt: A=caracter, D=col, E=fila, B=pen
printCharAt:
        ld (printVal),a
        push de
        push bc
        ld a,b
        call TXT_SET_PEN
        ld a,(printPaper)
        call TXT_SET_PAPER
        pop bc
        pop de
        ld h,d
        ld l,e
        call TXT_SET_CURSOR
        ld a,(printVal)
        jp TXT_OUTPUT

updateHud:
        ; contador de frames renderizados (medicion de fps)
        ld a,(renderCount)
        and 3
        jr nz,updateHudDirty
        ld a,2
        ld (printPaper),a
        ld a,'F'
        ld d,15
        ld e,25
        ld b,11
        call printCharAt
        ld hl,(renderCount)
        ld d,16
        ld e,25
        ld b,11
        call printNum4
updateHudDirty:
        ld a,(hudDirty)
        or a
        ret z
        xor a
        ld (hudDirty),a
        ld a,2
        ld (printPaper),a
        ; municion del arma actual
        ld a,(curWeapon)
        cp 2
        jr z,hudShells
        ld a,(bullets)
        jr hudAmmoPrint
hudShells:
        ld a,(shells)
hudAmmoPrint:
        ld d,1
        ld e,23
        ld b,5
        call printNum3
        ; vida
        ld a,(health)
        cp 30
        ld b,5
        jr nc,hudHealthPen
        ld b,3
hudHealthPen:
        ld a,(health)
        ld d,5
        ld e,23
        call printNum3
        ld a,'%'
        ld d,8
        ld e,23
        ld b,5
        call printCharAt
        ; armadura
        ld a,(armor)
        ld d,13
        ld e,23
        ld b,10
        call printNum3
        ; bajas
        ld a,(kills)
        ld d,16
        ld e,23
        ld b,11
        call printNum2
        ld a,'/'
        ld d,18
        ld e,23
        ld b,11
        call printCharAt
        ld a,(totalEnemies)
        ld d,19
        ld e,23
        ld b,11
        call printNum2
        ; armas 1 2: amarillo si la tienes, rojo la actual
        ld a,1
        ld (hudWeaponIdx),a
hudArmsLoop:
        ld a,(hudWeaponIdx)
        add a,'0'
        ld (hudDigit),a
        ld a,(hudWeaponIdx)
        dec a
        ld b,a
        ld a,1
hudArmsBit:
        ld c,a
        ld a,b
        or a
        jr z,hudArmsBitDone
        ld a,c
        add a,a
        dec b
        jr hudArmsBit
hudArmsBitDone:
        ld a,c
        ld b,a
        ld a,(weaponsOwned)
        and b
        ld b,14
        jr z,hudArmsPen
        ld b,5
        ld a,(hudWeaponIdx)
        ld c,a
        ld a,(curWeapon)
        cp c
        jr nz,hudArmsPen
        ld b,3
hudArmsPen:
        ld a,(hudWeaponIdx)
        add a,a
        add a,5
        ld d,a
        ld e,25
        ld a,(hudDigit)
        call printCharAt
        ld a,(hudWeaponIdx)
        inc a
        ld (hudWeaponIdx),a
        cp 3
        jr nz,hudArmsLoop
        ; llave
        ld a,(hasKey)
        or a
        ld a,'-'
        ld b,14
        jr z,hudKeyPrint
        ld a,'K'
        ld b,3
hudKeyPrint:
        ld d,13
        ld e,25
        call printCharAt
        jp drawFace

; drawFace: cara segun vida, 14x12 con escala vertical x2 en el HUD
drawFace:
        ld a,(health)
        cp 61
        jr nc,faceIdx0
        cp 31
        jr nc,faceIdx1
        ld a,2
        jr faceIdxSet
faceIdx0:
        xor a
        jr faceIdxSet
faceIdx1:
        ld a,1
faceIdxSet:
        ld (faceIdxTmp),a
        ; puntero = faceData + indice*168
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl             ; *8
        ld d,h
        ld e,l
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl             ; *128
        add hl,de             ; *136
        ld d,h
        ld e,l
        ; falta *32: se suma desde el indice guardado en faceIdxTmp
        ld a,(faceIdxTmp)
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl
        add hl,hl             ; *32
        add hl,de             ; *168
        ld de,faceData
        add hl,de
        ld (facePtr),hl
        ; fondo de la cara
        ld a,33
        ld b,156
        ld c,14
        ld d,24
        ld e,2
        call setRect
        xor a
        ld (faceRow),a
faceRowLoop:
        ld a,(faceRow)
        cp 12
        ret z
        add a,a
        ld b,a
        ld a,156
        add a,b
        ld b,a
        ld a,33
        call scrAddr
        ld (faceScr),hl
        call faceDrawLine
        ld hl,(faceScr)
        call nextLine
        ld (faceScr),hl
        call faceDrawLine
        ld hl,(facePtr)
        ld de,14
        add hl,de
        ld (facePtr),hl
        ld a,(faceRow)
        inc a
        ld (faceRow),a
        jr faceRowLoop
faceDrawLine:
        ld hl,(faceScr)
        ld de,(facePtr)
        ld b,14
faceLineLoop:
        ld a,(de)
        or a
        jr z,faceLineSkip
        ld (hl),a
faceLineSkip:
        inc hl
        inc de
        djnz faceLineLoop
        ret

; drawBigList: HL = tabla id,x,y,w,h ... 255
drawBigList:
        ld a,(hl)
        cp 255
        ret z
        ld (bigSprId),a
        inc hl
        ld a,(hl)
        ld (bigX),a
        inc hl
        ld a,(hl)
        ld (bigY),a
        inc hl
        ld a,(hl)
        ld (bigW),a
        inc hl
        ld a,(hl)
        ld (bigH),a
        inc hl
        push hl
        call drawBigSprite
        pop hl
        jr drawBigList

menuBigList:
        db 20,28,44,24,80
        db 5,6,60,16,64
        db 0,58,60,16,64
        db 255
coverBigList:
        db 20,1,70,22,74
        db 5,57,64,22,74
        db 0,19,82,12,46
        db 11,66,126,11,34
        db 19,21,58,7,16
        db 19,52,48,7,16
        db 23,27,86,26,80
        db 19,36,66,8,18
        db 255
frameBigList:
        db 20,0,30,11,62
        db 5,69,30,11,62
        db 11,1,104,9,32
        db 19,70,104,9,32
        db 255
; drawBigSprite: bigSprId, bigX, bigY, bigW, bigH (menu / fin)
drawBigSprite:
        ld a,(bigW)
        add a,a
        ld d,0
        ld e,a
        ld hl,stepTab
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld (sprStepCol),de
        ld a,(bigH)
        cp 201
        jr c,bigStepRow
        ld a,200
bigStepRow:
        add a,a
        ld d,0
        ld e,a
        ld hl,stepTab
        add hl,de
        ld e,(hl)
        inc hl
        ld d,(hl)
        ld a,e
        ld (dcStepFrac),a
        ld a,d
        ld (dcStepInt),a
        ld hl,0
        ld (sprColAcc),hl
        xor a
        ld (sprCol),a
bigColLoop:
        ld a,(sprCol)
        ld b,a
        ld a,(bigW)
        cp b
        ret z
        ld a,(sprColAcc+1)
        cp 16
        jr c,bigTexXOk
        ld a,15
bigTexXOk:
        ld (sprTexX),a
        ld hl,(sprColAcc)
        ld de,(sprStepCol)
        add hl,de
        ld (sprColAcc),hl
        ld a,(bigSprId)
        ld d,a
        ld a,(sprTexX)
        add a,a
        add a,a
        add a,a
        add a,a
        ld e,a
        ld hl,sprData
        add hl,de
        ld (dcTexPtr),hl
        xor a
        ld (dcAcc),a
        ld a,(bigX)
        ld b,a
        ld a,(sprCol)
        add a,b
        ld (dcX),a
        ld a,(bigY)
        ld (dcTop),a
        ld a,(bigH)
        ld (dcRows),a
        call drawColTransp
        ld a,(sprCol)
        inc a
        ld (sprCol),a
        jr bigColLoop

; drawCover: portada de carga original inspirada en la clasica de
; Doom (marine de espaldas disparando a demonios, logo grande,
; ambiente infernal rojo), dibujada por codigo: rectangulos de
; gen_assets.py, sprites grandes y logo con fuente 5x7 escalada.
; Sin assets con copyright. No toca el AY.
drawCover:
        ld hl,coverRects
drawCoverRectLoop:
        ld a,(hl)
        cp 255
        jr z,drawCoverSprites
        ld (frX),a
        inc hl
        ld a,(hl)
        ld (frY),a
        inc hl
        ld a,(hl)
        ld (frW),a
        inc hl
        ld a,(hl)
        ld (frH),a
        inc hl
        ld a,(hl)
        ld (frPen),a
        inc hl
        push hl
        call fillRect
        pop hl
        jr drawCoverRectLoop
drawCoverSprites:
        ; demonio, imp, zombieman, barril, bolas de fuego,
        ; marine de espaldas en primer plano y fogonazo
        ld hl,coverBigList
        call drawBigList
        ; logo DOOM grande con degradado y sombra, FOCA debajo
        ld hl,logoDoom
        ld (logoPtr),hl
        ld a,7
        ld (logoX),a
        ld a,6
        ld (logoY),a
        ld a,3
        ld (logoSX),a
        ld a,5
        ld (logoSY),a
        call drawLogo
        ld hl,logoFoca
        ld (logoPtr),hl
        ld a,19
        ld (logoX),a
        ld a,44
        ld (logoY),a
        ld a,2
        ld (logoSX),a
        ld a,3
        ld (logoSY),a
        call drawLogo
        ; textos y version visible
        xor a
        ld (printPaper),a
        ld hl,strCoverPlay
        ld d,4
        ld e,23
        ld b,5
        call printAt
        ld hl,strCoverVer
        ld d,4
        ld e,25
        ld b,11
        jp printAt
strCoverPlay: db "PULSA ESPACIO",0
strCoverVer:  db "V1 HQ CPC6128",0

; drawLogo: logoPtr = indices de letra (255 fin), logoX/logoY en
; columnas de byte/filas, logoSX/logoSY escala de cada pixel 5x7.
; Dos pasadas: sombra negra desplazada y degradado amarillo->rojo.
drawLogo:
        ld a,1
        ld (logoPass),a
drawLogoPass:
        ld hl,(logoPtr)
        ld (logoCur),hl
        ld a,(logoX)
        ld (logoCX),a
drawLogoLetter:
        ld hl,(logoCur)
        ld a,(hl)
        cp 255
        jp z,drawLogoNextPass
        ; puntero a la letra: logoFont + indice*7
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        add hl,hl             ; *8
        ld d,h
        ld e,l
        ld hl,(logoCur)
        ld a,(hl)
        ld l,a
        ld h,0
        ex de,hl
        or a
        sbc hl,de             ; *7
        ld de,logoFont
        add hl,de
        ld (logoFontPtr),hl
        xor a
        ld (logoRow),a
drawLogoRow:
        ld hl,(logoFontPtr)
        ld a,(logoRow)
        ld d,0
        ld e,a
        add hl,de
        ld a,(hl)
        ld (logoBits),a
        xor a
        ld (logoCol),a
drawLogoCol:
        ld a,(logoBits)
        bit 4,a
        jr z,drawLogoColNext
        ; rectangulo del pixel
        ld a,(logoCol)
        ld b,a
        ld a,(logoSX)
        call mulByteSmall     ; A = col*SX
        ld b,a
        ld a,(logoCX)
        add a,b
        ld (frX),a
        ld a,(logoRow)
        ld b,a
        ld a,(logoSY)
        call mulByteSmall
        ld b,a
        ld a,(logoY)
        add a,b
        ld (frY),a
        ld a,(logoSX)
        ld (frW),a
        ld a,(logoSY)
        ld (frH),a
        ld a,(logoPass)
        or a
        jr z,drawLogoPenGrad
        xor a                 ; sombra negra
        ld (frPen),a
        ld a,(frX)
        inc a
        ld (frX),a
        ld a,(frY)
        add a,2
        ld (frY),a
        jr drawLogoRect
drawLogoPenGrad:
        ld a,(logoRow)
        ld d,0
        ld e,a
        ld hl,logoPens
        add hl,de
        ld a,(hl)
        ld (frPen),a
drawLogoRect:
        call fillRect
drawLogoColNext:
        ld a,(logoBits)
        add a,a
        ld (logoBits),a
        ld a,(logoCol)
        inc a
        ld (logoCol),a
        cp 5
        jr nz,drawLogoCol
        ld a,(logoRow)
        inc a
        ld (logoRow),a
        cp 7
        jp nz,drawLogoRow
        ; siguiente letra: CX += 5*SX + SX
        ld a,(logoSX)
        ld b,a
        add a,a
        add a,a
        add a,b
        add a,b
        ld b,a
        ld a,(logoCX)
        add a,b
        ld (logoCX),a
        ld hl,(logoCur)
        inc hl
        ld (logoCur),hl
        jp drawLogoLetter
drawLogoNextPass:
        ld a,(logoPass)
        or a
        ret z
        xor a
        ld (logoPass),a
        jp drawLogoPass
logoPens: db 5,5,4,4,3,3,2

; mulByteSmall: A=escala, B=valor -> A = escala*valor (valores < 8)
mulByteSmall:
        ld c,a
        xor a
        ld d,b
        ld a,d
        or a
        ret z
        xor a
mulByteLoop:
        add a,c
        dec d
        jr nz,mulByteLoop
        ret

drawMenu:
        ld a,0
        ld b,0
        ld c,80
        ld d,200
        ld e,0
        call setRect
        ; banda de ladrillo tras el titulo
        ld a,0
        ld b,0
        ld c,80
        ld d,40
        ld e,2
        call setRect
        ld a,2
        ld (printPaper),a
        ld hl,strTitle
        ld d,6
        ld e,2
        ld b,5
        call printAt
        ld hl,strSubtitle
        ld d,4
        ld e,4
        ld b,11
        call printAt
        xor a
        ld (printPaper),a
        ; demonio grande en el centro, imp y zombieman a los lados
        ld hl,menuBigList
        call drawBigList
        ld hl,strPlay
        ld d,5
        ld e,16
        ld b,5
        call printAt
        ld hl,strKeys1
        ld d,2
        ld e,18
        ld b,11
        call printAt
        ld hl,strKeys2
        ld d,2
        ld e,20
        ld b,11
        call printAt
        ld hl,strKeys3
        ld d,2
        ld e,22
        ld b,11
        call printAt
        ld hl,strKeys4
        ld d,2
        ld e,24
        ld b,11
        call printAt
        ld hl,strVersion
        ld d,18
        ld e,25
        ld b,3
        jp printAt
strTitle:    db "DOOM-FOCA",0
strSubtitle: db "V1 HQ 108X136",0
strPlay:     db "ESPACIO: JUGAR",0
strKeys1:    db "FLECHAS/WASD MOVER",0
strKeys2:    db "CTRL/ESPACIO FUEGO",0
strKeys3:    db "E USAR  1/2 ARMAS",0
strKeys4:    db "P PAUSA M EFECTOS",0
strVersion:  db "V1",0

; endScreen: muerte (endReason=1) o victoria (2). Sin AY.
endScreen:
        ld a,0
        ld b,0
        ld c,80
        ld d,200
        ld e,14
        call setRect
        xor a
        ld (printPaper),a
        ld a,(endReason)
        cp 2
        jr z,endWin
        ld hl,strDead
        ld d,6
        ld e,4
        ld b,3
        call printAt
        ld a,4
        ld (bigSprId),a
        jr endStats
endWin:
        ld hl,strWin
        ld d,2
        ld e,4
        ld b,8
        call printAt
        ld a,17
        ld (bigSprId),a
endStats:
        ld a,32
        ld (bigX),a
        ld a,48
        ld (bigY),a
        ld a,16
        ld (bigW),a
        ld a,64
        ld (bigH),a
        call drawBigSprite
        ld a,14
        ld (printPaper),a
        ld hl,strStatsKills
        ld d,5
        ld e,16
        ld b,11
        call printAt
        ld a,(kills)
        ld d,12
        ld e,16
        ld b,5
        call printNum2
        ld hl,strStatsFrames
        ld d,5
        ld e,18
        ld b,11
        call printAt
        ld hl,(renderCount)
        ld d,12
        ld e,18
        ld b,5
        call printNum4
        ld hl,strBackMenu
        ld d,5
        ld e,21
        ld b,5
        call printAt
        ld a,50
        ld (menuTimer),a
endWait:
        call waitFrame
        call readKeys
        call updateGuards
        ld a,(menuTimer)
        or a
        jr z,endArmed
        dec a
        ld (menuTimer),a
        jr endWait
endArmed:
        ld a,(edgeGuard+G_START)
        ld b,a
        ld a,(edgeGuard+G_START_RET)
        or b
        jr nz,endDone
        ld a,(edgeGuard+G_ESC)
        or a
        jr z,endWait
endDone:
        ret
strDead:       db "HAS MUERTO",0
strWin:        db "NIVEL COMPLETADO",0
strStatsKills: db "BAJAS:",0
strStatsFrames: db "FRAMES:",0
strBackMenu:   db "ESPACIO: MENU",0

; =====================================================================
; Efectos AY-3-8912 via PPI (solo en juego, tras teclas; sin musica)
; =====================================================================
; ayWrite: A=registro, C=valor. Deja registro 14 seleccionado y el
; PPI en &82, como espera el firmware (Tetris errores 13/14).
ayWrite:
        di
        push bc
        push af
        ld bc,&F700
        ld a,&82
        out (c),a
        pop af
        ld bc,&F400
        out (c),a
        ld bc,&F600
        ld a,&C0
        out (c),a
        xor a
        out (c),a
        pop bc
        ld a,c
        ld bc,&F400
        out (c),a
        ld bc,&F600
        ld a,&80
        out (c),a
        xor a
        out (c),a
        ld bc,&F400
        ld a,14
        out (c),a
        ld bc,&F600
        ld a,&C0
        out (c),a
        xor a
        out (c),a
        ld bc,&F700
        ld a,&82
        out (c),a
        ei
        ret

sfxInit:
        ld a,7
        ld c,&1B                ; solo tono+ruido del canal C
        call ayWrite
        ld a,6
        ld c,10
        call ayWrite
        xor a
        ld (sfxTimer),a
        ld c,0
        ld a,8
        call ayWrite
        ld c,0
        ld a,9
        call ayWrite
        ld c,0
        ld a,10
        jp ayWrite

sfxSilence:
        xor a
        ld (sfxTimer),a
        ld c,0
        ld a,8
        call ayWrite
        ld c,0
        ld a,9
        call ayWrite
        ld c,0
        ld a,10
        jp ayWrite

; sfxPlay: A=id de efecto (canal C). Tabla: dur,vol,ruido,tonoLo,tonoHi
; La duracion va en iteraciones de render HQ.
sfxPlay:
        ld (sfxIdTmp),a
        ld a,(muted)
        or a
        ret nz
        ld a,(ayOn)
        or a
        ret z
        ld a,(sfxIdTmp)
        ld l,a
        ld h,0
        add hl,hl
        add hl,hl
        ld d,h
        ld e,l
        ld a,(sfxIdTmp)
        ld l,a
        ld h,0
        add hl,de               ; *5
        ld de,sfxData
        add hl,de
        ld a,(hl)
        ld (sfxTimer),a
        inc hl
        ld a,(hl)
        ld (sfxVol),a
        inc hl
        ld a,(hl)
        ld (sfxNoise),a
        inc hl
        ld a,(hl)
        ld (sfxToneLo),a
        inc hl
        ld a,(hl)
        ld (sfxToneHi),a
        ret
;      dur vol ruido tono
sfxData:
        db 2,13,12, &20,&03     ; 0 pistola
        db 4,15,20, &60,&04     ; 1 escopeta
        db 1,0,1, 0,0           ; 2 - (sin ametralladora)
        db 1,0,1, 0,0           ; 3 -
        db 1,0,1, 0,0           ; 4 -
        db 5,8,4, &90,&01       ; 5 puerta
        db 3,10,2, &C8,&00      ; 6 denegado
        db 3,12,6, &2C,&01      ; 7 dolor jugador
        db 2,10,3, &F4,&00      ; 8 dolor enemigo
        db 5,12,8, &58,&02      ; 9 muerte enemigo
        db 5,9,5, &BC,&02       ; 10 grunido
        db 8,15,28, &20,&05     ; 11 explosion
        db 4,10,3, &90,&01      ; 12 bola de fuego
        db 3,10,1, &7E,&00      ; 13 recogida
        db 1,8,2, &E8,&03       ; 14 clic sin municion
        db 4,14,7, &40,&02      ; 15 mordida de demonio
        db 6,13,9, &30,&03      ; 16 muerte de demonio

; sfxTick: una vez por iteracion de render, DESPUES de leer teclas.
; Solo escribe el AY mientras dura un efecto.
sfxTick:
        ld a,(muted)
        or a
        ret nz
        ld a,(sfxTimer)
        or a
        ret z
        dec a
        ld (sfxTimer),a
        jr nz,sfxTickPlay
        ld c,0
        ld a,10
        jp ayWrite
sfxTickPlay:
        ld a,(sfxNoise)
        ld c,a
        ld a,6
        call ayWrite
        ld a,(sfxToneLo)
        ld c,a
        ld a,4
        call ayWrite
        ld a,(sfxToneHi)
        ld c,a
        ld a,5
        call ayWrite
        ld a,(sfxTimer)
        cp 2
        jr nc,sfxTickVolFull
        ld a,(sfxVol)
        srl a
        jr sfxTickVolSet
sfxTickVolFull:
        ld a,(sfxVol)
sfxTickVolSet:
        ld c,a
        ld a,10
        jp ayWrite

; =====================================================================
; Datos generados (tablas, texturas, sprites, nivel, portada)
; =====================================================================
        include "tables.inc"
        include "assets.inc"

; =====================================================================
; Variables (se ponen a cero en start: oldSP..endVars)
; =====================================================================
oldSP:          dw 0
rngState:       dw 0
menuTimer:      db 0
ayOn:           db 0
muted:          db 0
paused:         db 0
endReason:      db 0
frameCount:     db 0
renderCount:    dw 0
printPtr:       dw 0
printPaper:     db 0
printVal:       db 0
printVal16:     dw 0
frX:            db 0
frY:            db 0
frW:            db 0
frH:            db 0
frPen:          db 0
frByte:         db 0
frRows:         db 0
smulSign:       db 0
smulAbs:        db 0
sdivSign:       db 0
tmpAngle:       db 0
dirSinA:        db 0
dirCosA:        db 0
keyMask:        db 0
prevGuard:      ds 10
freeGuard:      ds 10
edgeGuard:      ds 10
gPressed:       db 0
gPressed2:      db 0
gIndex:         db 0
gWhich:         db 0
gPrevPtr:       dw 0
gFreePtr:       dw 0
gEdgePtr:       dw 0
fireFreeSpace:  db 0
fireArmedSpace: db 0
fireFreeCtrl:   db 0
fireArmedCtrl:  db 0
fireSpaceHeld:  db 0
fireCtrlHeld:   db 0
fireEffective:  db 0
rngModVal:      db 0
mapCellX:       db 0
doorFindX:      db 0
doorFindY:      db 0
cellSolidX:     db 0
cellSolidY:     db 0
entLoadCount:   db 0
entTypeTmp:     db 0
entStateTmp:    db 0
totalEnemies:   db 0
posX:           dw 0
posY:           dw 0
angle:          db 0
health:         db 0
armor:          db 0
bullets:        db 0
shells:         db 0
weaponsOwned:   db 0
curWeapon:      db 0
fireCool:       db 0
muzzleTimer:    db 0
hurtFlash:      db 0
hurtSfxCool:    db 0
noiseTimer:     db 0
msgTimer:       db 0
msgDirty:       db 0
msgPtr:         dw 0
bobPhase:       db 0
hudDirty:       db 0
hasKey:         db 0
kills:          db 0
winFlag:        db 0
moveFwd:        db 0
moveStr:        db 0
moveDX:         dw 0
moveDY:         dw 0
tryX:           dw 0
tryY:           dw 0
pfX0:           db 0
pfX1:           db 0
pfY0:           db 0
pfY1:           db 0
doorPtr:        dw 0
doorCount2:     db 0
useX:           db 0
useY:           db 0
entPtr:         dw 0
entIdx:         db 0
entDX:          dw 0
entDY:          dw 0
distAX:         dw 0
distAY:         dw 0
distMax:        dw 0
distMin:        dw 0
dist16:         db 0
losAX:          dw 0
losCount:       db 0
losIncX:        dw 0
losIncY:        dw 0
losX:           dw 0
losY:           dw 0
losCellX:       db 0
dmgTmp:         db 0
entSpeed:       db 0
entStepX:       db 0
entStepY:       db 0
entComp:        db 0
entMoveX:       dw 0
entMoveY:       dw 0
entCurX:        dw 0
entCurY:        dw 0
boomX:          dw 0
boomY:          dw 0
boomSavePtr:    dw 0
boomSaveIdx:    db 0
fbPtr:          dw 0
fbCount:        db 0
fbDX:           dw 0
fbDY:           dw 0
fbDist:         dw 0
fbTmp:          dw 0
fbVX:           db 0
fbVY:           db 0
fbMoveX:        dw 0
fbMoveY:        dw 0
fbNewX:         dw 0
fbNewY:         dw 0
camSin:         db 0
camCos:         db 0
trDX:           dw 0
trDY:           dw 0
trFwd:          dw 0
trRight:        dw 0
trRightAbs:     dw 0
entFwd:         ds MAXENT*2
entRight:       ds MAXENT*2
entVis:         ds MAXENT
shotDmg:        db 0
shotWidth:      dw 0
shotFwd:        dw 0
shotRightAbs:   dw 0
bestFwd:        dw 0
bestIdx:        db 0
rayAngleAcc:    dw 0
rayCol:         db 0
rayAngle:       db 0
rayDirX:        db 0
rayDirY:        db 0
cellX:          db 0
cellY:          db 0
deltaX:         dw 0
deltaY:         dw 0
stepX:          db 0
stepY:          db 0
fracDist:       db 0
sideX:          dw 0
sideY:          dw 0
hitSide:        db 0
hitTex:         db 0
ddaCount:       db 0
fracDone:       db 0
distTmp:        dw 0
perpDist:       dw 0
centerDepth:    dw 0
depthIdx:       db 0
colHeight:      db 0
texX:           db 0
depthBuf:       ds VIEW_W
mapPtr:         dw 0
stepXDelta:     dw 0
stepYDelta:     dw 0
dcX:            db 0
dcTop:          db 0
dcRows:         db 0
dcTexPtr:       dw 0
dcStepFrac:     db 0
dcStepInt:      db 0
dcAcc:          db 0
dcHeight:       db 0
dcSkip:         db 0
dcSkipTmp:      dw 0
dcRowsLeft:     db 0
dcCurY:         db 0
dcSegRows:      db 0
pfBandPtr:      dw 0
pfByte:         db 0
pfRows:         db 0
pfSaveSP:       dw 0
sprCount:       db 0
sprI:           db 0
sprJ:           db 0
sprFwdA:        dw 0
sprOrder:       ds MAXENT
sprFwdList:     ds MAXENT*2
sprScale:       db 0
sprId:          db 0
sprFwd:         dw 0
sprRight:       dw 0
sprRightAbs:    dw 0
sprDepthIdx:    db 0
sprWallH:       db 0
sprH:           db 0
sprW:           db 0
sprTmp:         dw 0
sprCenter:      db 0
sprX0:          db 0
sprYBot:        db 0
sprYTop:        db 0
sprStepCol:     dw 0
sprColAcc:      dw 0
sprCol:         db 0
sprScreenCol:   db 0
sprTexX:        db 0
sprBasePtr:     dw 0
sprScrBase:     dw 0
sprAcc0:        db 0
crossByte:      db 0
weaponPtr:      dw 0
weaponY:        db 0
weaponRow:      db 0
weaponRows:     db 0
weaponMetaPtr:  dw 0
weaponRunStart: db 0
weaponScr:      dw 0
hudWeaponIdx:   db 0
hudDigit:       db 0
facePtr:        dw 0
faceIdxTmp:     db 0
faceRow:        db 0
faceScr:        dw 0
bigSprId:       db 0
bigX:           db 0
bigY:           db 0
bigW:           db 0
bigH:           db 0
sfxTimer:       db 0
logoPtr:        dw 0
logoCur:        dw 0
logoFontPtr:    dw 0
logoX:          db 0
logoY:          db 0
logoCX:         db 0
logoSX:         db 0
logoSY:         db 0
logoPass:       db 0
logoRow:        db 0
logoCol:        db 0
logoBits:       db 0
sfxIdTmp:       db 0
sfxVol:         db 0
sfxNoise:       db 0
sfxToneLo:      db 0
sfxToneHi:      db 0
mapRam:         ds MAP_W*MAP_H
entities:       ds MAXENT*ENT_SIZE
doors:          ds MAXDOOR*DOOR_SIZE
endVars:
