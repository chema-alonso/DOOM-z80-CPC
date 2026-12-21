#!/usr/bin/env python3
"""Genera un vídeo de la prueba de DOOM-FOCA HQ en el arnés Z80 propio.

Ejecuta doom-raw.bin en la CPU Z80 de test_harness.py (firmware, PPI y
AY simulados; NO es CPCBOX ni Caprice), captura un fotograma cada 2 frames
del juego (50 Hz -> vídeo a 25 fps, velocidad real), sintetiza el audio
de efectos desde las escrituras AY registradas y muxa todo con ffmpeg.

Guion: portada de carga, menú y partida con un bot de teclado
(puerta corredera, escopeta, combate en la sala). Sin música:
solo efectos AY, como en el juego.
"""
import subprocess, sys, wave
import numpy as np
from PIL import Image, ImageDraw, ImageFont
from test_harness import CPC, INKS, load_syms

W, H, FOOTER = 960, 600, 58
FPS = 25                 # vídeo; el juego corre a 50 frames/s en el arnés
SR = 44100
SPACE, LEFT, RIGHT, UP, DOWN, P, ESC = 47, 8, 1, 0, 2, 27, 66
HONEST = "Prueba en arnés Z80 propio (firmware/PPI/AY simulados), no en CPCBOX"

# --- render rápido de VRAM modo 0 ---
PIXBITS = [0x00,0x40,0x04,0x44,0x10,0x50,0x14,0x54,0x01,0x41,0x05,0x45,0x11,0x51,0x15,0x55]
LEFT_PEN = np.zeros(256, dtype=np.uint8)
RIGHT_PEN = np.zeros(256, dtype=np.uint8)
for b in range(256):
    for p in range(16):
        if PIXBITS[p] == ((b >> 1) & 0x55): LEFT_PEN[b] = p
        if PIXBITS[p] == (b & 0x55): RIGHT_PEN[b] = p
ADDR = np.array([[0xC000 + (y & 7) * 0x800 + (y >> 3) * 80 + bx
                  for bx in range(80)] for y in range(200)])
try:
    FONT = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf", 20)
    FOOT_FONT = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 17)
except Exception:
    FONT = FOOT_FONT = ImageFont.load_default()

def render(cpc, min_text_frame, caption):
    mem = np.frombuffer(bytes(cpc.mem), dtype=np.uint8)
    vram = mem[ADDR]                                   # 200x80 bytes
    pens = np.empty((200, 160), dtype=np.uint8)
    pens[:, 0::2] = LEFT_PEN[vram]
    pens[:, 1::2] = RIGHT_PEN[vram]
    palette = np.array([INKS[cpc.pens[p]] for p in range(16)], dtype=np.uint8)
    img = Image.fromarray(palette[pens]).resize((W, H), Image.NEAREST)
    d = ImageDraw.Draw(img)
    for (col, row), (ch, pen, paper, fr) in cpc.text.items():
        if fr < min_text_frame:
            continue
        x, y = (col - 1) * 48, (row - 1) * 24
        d.rectangle([x, y, x + 47, y + 23], fill=INKS[cpc.pens[paper]])
        d.text((x + 14, y + 1), ch, fill=INKS[cpc.pens[pen]], font=FONT)
    canvas = Image.new('RGB', (W, H + FOOTER), (10, 10, 18))
    canvas.paste(img, (0, 0))
    d = ImageDraw.Draw(canvas)
    d.text((14, H + 6), HONEST, fill=(255, 230, 120), font=FOOT_FONT)
    d.text((14, H + 32), caption, fill=(160, 220, 255), font=FOOT_FONT)
    return canvas

# --- síntesis AY desde las escrituras registradas ---
def synth_ay(writes, total_frames):
    regs = [0] * 16
    by_frame = {}
    for fr, reg, val in writes:
        by_frame.setdefault(fr, []).append((reg, val))
    spf = SR // 50                                     # muestras por frame
    out = np.zeros(total_frames * spf, dtype=np.float64)
    phase = [0.0, 0.0, 0.0]
    noise_phase, lfsr, noise_bit = 0.0, 0x1FFFF, 1
    voltab = np.array([0.0] + [0.75 ** (15 - v) for v in range(1, 16)])
    for fr in range(total_frames):
        for reg, val in by_frame.get(fr, []):
            regs[reg] = val
        seg = np.zeros(spf)
        mixer = regs[7]
        # ruido (LFSR AY de 17 bits)
        nper = max(regs[6] & 0x1F, 1)
        nfreq = 1_000_000 / (16 * nper)
        noise = np.empty(spf)
        for i in range(spf):
            noise_phase += nfreq / SR
            while noise_phase >= 1.0:
                noise_phase -= 1.0
                bit = ((lfsr ^ (lfsr >> 3)) & 1)
                lfsr = (lfsr >> 1) | (bit << 16)
                noise_bit = lfsr & 1
            noise[i] = noise_bit
        for ch in range(3):
            period = regs[2 * ch] | ((regs[2 * ch + 1] & 0x0F) << 8)
            vol = regs[8 + ch] & 0x0F
            if vol == 0 or period == 0:
                continue
            freq = 1_000_000 / (16 * period)
            ph = phase[ch] + freq * np.arange(1, spf + 1) / SR
            tone = (ph % 1.0 < 0.5).astype(np.float64)
            phase[ch] = ph[-1] % 1.0
            sig = np.ones(spf)
            if not (mixer >> ch) & 1:                  # tono habilitado
                sig = sig * tone
            if not (mixer >> (3 + ch)) & 1:            # ruido habilitado
                sig = sig * noise
            seg += (sig - 0.5) * voltab[vol] * (0.55 if ch == 0 else 0.4)
        out[fr * spf:(fr + 1) * spf] = seg
    out = np.clip(out, -1, 1)
    return (out * 30000).astype(np.int16)

def main():
    from test_harness import make_bot, mem16
    raw = open('doom-raw.bin', 'rb').read()
    syms = load_syms('doom.sym')
    cpc = CPC(raw)
    frames = []
    tmp = open('prueba-frames.raw', 'wb')
    steps = 0
    route = [(3.5,12.0),(3.5,11.0,'use'),(3.5,9.0),(3.5,6.5),
             (3.5,5.0,'use'),(3.5,2.5),(3.5,5.0,'use'),(3.5,9.5),(8.5,9.5),(13.5,9.5)]
    hook = None
    state = None
    started = False
    while cpc.frame < 3000 and steps < 200_000_000:
        if cpc.cpu.pc == 0x0000:
            break
        before = cpc.frame
        if 0xBB00 <= cpc.cpu.pc <= 0xBDFF:
            cpc.firmware()
        else:
            cpc.cpu.step(cpc)
        steps += 1
        # el frame del arnes solo avanza en advance_frame (flyback):
        # llamarlo al cruzar cada limite de 80000 ciclos para capturar
        # a velocidad real y fechar bien las escrituras AY
        if cpc.cpu.cycles // 80000 != before:
            cpc.advance_frame()
        if cpc.frame == before:
            continue
        f = cpc.frame
        if f < 180:
            caption = "Portada de carga (sin tocar el AY)"
            min_text = 0
            cpc.keys = {47} if 120 <= f < 128 else set()
        elif f < 360:
            caption = "Menú (sin tocar el AY)"
            min_text = 180
            cpc.keys = {47} if 300 <= f < 308 else set()
        else:
            if not started:
                started = True
                hook, state = make_bot(cpc, syms, route)
                cpc.advance_frame = hook
            min_text = 320
            ms = state['milestones']
            if 'escopeta' in ms and f - ms['escopeta'] < 250:
                caption = "Escopeta recogida (tecla 2)"
            elif 'primera_baja' in ms and f - ms['primera_baja'] < 250:
                caption = "Primera baja"
            elif 'puerta' in ms:
                caption = "Puerta corredera y combate (bot de teclado)"
            else:
                caption = "Al pasillo: E para abrir la puerta"
            if cpc.mem[syms['health']] < 35:
                cpc.mem[syms['health']] = 90  # trampa del bot, declarada
            if state['done'] and f > 400:
                # unos segundos mas de sala y fin
                if getattr(main, 'done_frame', None) is None:
                    main.done_frame = f
                if f - main.done_frame > 150:
                    break
        if f % 2 == 0:
            # capturar solo renders completos: si no, el fotograma
            # pilla la ventana a medio dibujar (columnas sin pintar)
            rc = cpc.mem[syms['renderCount']] | \
                (cpc.mem[syms['renderCount'] + 1] << 8)
            if not started or rc != getattr(main, 'last_rc', -1):
                main.last_rc = rc
                main.last_img = render(cpc, min_text, caption).tobytes()
            tmp.write(main.last_img)
            frames.append(f)
    tmp.close()
    total = cpc.frame
    audio = synth_ay(cpc.ay_writes, total)
    with wave.open('prueba-audio.wav', 'wb') as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes(audio.tobytes())
    subprocess.run(
        ['ffmpeg', '-y', '-loglevel', 'error',
         '-f', 'rawvideo', '-pix_fmt', 'rgb24', '-s', f'{W}x{H + FOOTER}',
         '-r', str(FPS), '-i', 'prueba-frames.raw',
         '-i', 'prueba-audio.wav',
         '-c:v', 'libx264', '-pix_fmt', 'yuv420p', '-crf', '18',
         '-c:a', 'aac', '-b:a', '160k', '-shortest',
         'doom-foca-prueba.mp4'], check=True)
    print(f"frames juego={total} capturados={len(frames)} "
          f"duración vídeo={len(frames)/FPS:.1f}s escrituras AY={len(cpc.ay_writes)}")
    print("hitos:", state['milestones'] if state else None,
          "bajas=", cpc.mem[syms['kills']],
          "vida=", cpc.mem[syms['health']])

if __name__ == '__main__':
    main()
