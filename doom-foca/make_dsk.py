#!/usr/bin/env python3
"""Crea una imagen DSK de Amstrad CPC (formato datos AMSDOS).

40 pistas, 1 cara, 9 sectores de 512 bytes por pista (IDs &C1..&C9).
Directorio en los bloques 0-1 (pista 0, sectores C1-C4); los ficheros
se asignan en bloques de 1K a partir del bloque 2, como hace AMSDOS.
Incluye DOOM.BIN (con cabecera AMSDOS) y DOOM.BAS (cargador ASCII).
"""
import struct

TRACKS, SECTORS, SECSIZE = 40, 9, 512
TRACK_SIZE = 256 + SECTORS * SECSIZE  # bloque Track-Info + datos

def amsdos_header(name, ext, ftype, load, length, exec_addr):
    h = bytearray(128)
    h[0] = 0
    h[1:9] = name.encode().ljust(8)[:8]
    h[9:12] = ext.encode().ljust(3)[:3]
    h[18] = ftype
    struct.pack_into('<H', h, 21, load)
    struct.pack_into('<H', h, 24, length)
    struct.pack_into('<H', h, 26, exec_addr)
    struct.pack_into('<H', h, 64, length)
    struct.pack_into('<H', h, 67, sum(h[:67]) & 0xFFFF)
    return bytes(h)

def build(files, out_path):
    """files: lista de (nombre, ext, datos_con_cabecera)"""
    # asignacion de bloques de 1K
    next_block = 2
    entries = []
    blocks = {}  # bloque -> datos (1024 bytes)
    for name, ext, data in files:
        nblocks = (len(data) + 1023) // 1024
        alloc = list(range(next_block, next_block + nblocks))
        next_block += nblocks
        for i, blk in enumerate(alloc):
            chunk = data[i*1024:(i+1)*1024]
            blocks[blk] = chunk.ljust(1024, b'\xE5')
        # entradas de directorio (32 bytes), una por extension de
        # 16K (16 bloques): DOOM.BIN pasa de 16K y necesita dos.
        ext_no = 0
        remaining = len(data)
        while remaining > 0 or ext_no == 0:
            chunk = min(remaining, 16384)
            e = bytearray(32)
            e[0] = 0  # usuario
            e[1:9] = name.encode().ljust(8)[:8]
            e[9:12] = ext.encode().ljust(3)[:3]
            e[12] = ext_no  # extension
            records = (chunk + 127) // 128
            e[15] = records & 0xFF
            for i, blk in enumerate(alloc[ext_no*16:(ext_no+1)*16]):
                e[16+i] = blk
            entries.append(bytes(e))
            remaining -= chunk
            ext_no += 1
            if remaining <= 0:
                break
    # directorio: 64 entradas de 32 bytes en los bloques 0 y 1
    directory = bytearray(b'\xE5' * 2048)
    for i, e in enumerate(entries):
        directory[i*32:(i+1)*32] = e
    blocks[0] = bytes(directory[:1024])
    blocks[1] = bytes(directory[1024:])
    # sectores: bloque b = pista b//... en formato datos cada pista
    # tiene 9 sectores = 4,5 bloques; AMSDOS mapea bloques linealmente
    # sobre los sectores C1..C9 de cada pista en orden.
    def block_sector(block, half):
        """Devuelve (pista, indice_sector) de la mitad 0/1 del bloque."""
        sector_index = block * 2 + half
        return sector_index // SECTORS, sector_index % SECTORS
    disk = bytearray()
    header = bytearray(256)
    header[0:34] = b'MV - CPCEMU Disk-File\r\nDisk-Info\r\n'
    header[34:48] = b'Muse DOOM-FOCA'[:14]
    header[48] = TRACKS
    header[49] = 1
    struct.pack_into('<H', header, 50, TRACK_SIZE)
    disk += header
    sector_data = {}
    for blk, data in blocks.items():
        for half in (0, 1):
            t, s = block_sector(blk, half)
            sector_data[(t, s)] = data[half*512:(half+1)*512]
    for track in range(TRACKS):
        ti = bytearray(256)
        ti[0:12] = b'Track-Info\r\n'
        ti[16] = track
        ti[17] = 0
        ti[20] = 2          # tamano sector: 512
        ti[21] = SECTORS
        ti[22] = 0x4E       # GAP#3
        ti[23] = 0xE5       # byte de relleno
        for s in range(SECTORS):
            base = 24 + s * 8
            ti[base+0] = track
            ti[base+1] = 0
            ti[base+2] = 0xC1 + s
            ti[base+3] = 2
            struct.pack_into('<H', ti, base+6, SECSIZE)
        disk += ti
        for s in range(SECTORS):
            disk += sector_data.get((track, s), b'\xE5' * SECSIZE)
    open(out_path, 'wb').write(disk)
    return len(disk)

if __name__ == '__main__':
    bin_data = open('DOOM.BIN', 'rb').read()
    loader = (b'10 MEMORY &3FFF\r\n'
              b'20 LOAD"DOOM.BIN",&4000\r\n'
              b'30 CALL &4000\r\n')
    # Cargador ASCII: tipo AMSDOS &16 (bits1-3=3 ASCII, version 1).
    # OJO: tipo 3 seria binario protegido (bits1-3=1, bit0=1) y RUN
    # lo cargaria en la direccion de cabecera (&0000) y saltaria ahi.
    bas_data = amsdos_header('DOOM', 'BAS', 0x16, 0, len(loader), 0) + loader
    # Nombre con version: CPCBOX/navegador pueden cachear el DSK
    # anterior si el fichero se llama igual en cada entrega.
    size = build([('DOOM', 'BIN', bin_data),
                  ('DOOM', 'BAS', bas_data)], 'doom-foca-v1.dsk')
    print(f'doom-foca-v1.dsk: {size} bytes')
