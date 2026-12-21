#!/usr/bin/env python3
"""Harness de verificacion para DOOM-FOCA HQ CPC.

No es un emulador CPC completo: es un nucleo Z80 (subconjunto usado por
el juego) + stubs del firmware (teclado, texto, modo, tintas, flyback)
+ registro de escrituras al AY via PPI + render de la VRAM en modo 0.
Sirve para comprobar que el binario arranca, dibuja, responde a las
teclas, fija piezas, limpia lineas y programa la musica. La prueba en
un emulador CPC real (CPCBOX/Caprice) sigue siendo recomendable.
"""
import re
import sys
from PIL import Image, ImageDraw, ImageFont

# Tintas CPC -> RGB aproximado
INKS = [
    (0,0,0),(0,0,128),(0,0,255),(128,0,0),(128,0,128),(128,0,255),
    (255,0,0),(128,0,255),(255,0,255),(0,128,0),(0,128,128),(0,128,255),
    (128,128,0),(128,128,128),(128,128,255),(255,128,0),(255,128,128),
    (255,128,255),(0,255,0),(0,255,128),(0,255,255),(128,255,0),
    (128,255,128),(128,255,255),(255,255,0),(255,255,128),(255,255,255),
]
# paleta por defecto modo 0 (se sobrescribe con SCR_SET_INK)
DEFAULT_PENS = [1,24,20,6,26,0,2,8,10,12,14,16,18,22,25,14]


# Ciclos T aproximados por opcode principal (sin wait-states del
# Gate Array: la medida de fps del arnes es optimista; Caprice manda).
CYC=[4]*256
for _op,_c in [(0x01,10),(0x11,10),(0x21,10),(0x31,10),(0x02,7),(0x12,7),
 (0x0A,7),(0x1A,7),(0x22,16),(0x2A,16),(0x32,13),(0x3A,13),(0x10,11),
 (0x18,12),(0x20,10),(0x28,10),(0x30,10),(0x38,10),(0xC3,10),(0xCD,17),
 (0xC9,10),(0xD3,11),(0xDB,11),(0xE3,19),(0xE9,4),(0xF9,6),(0x36,10),
 (0x34,11),(0x35,11)]:
    CYC[_op]=_c
for _op in range(256):
    if _op&0xCF in (0x03,0x0B): CYC[_op]=6
    elif _op&0xC7 in (0x04,0x05) and _op not in (0x34,0x35): CYC[_op]=4
    elif _op&0xC7==0x06 and _op!=0x36: CYC[_op]=7
    elif _op&0xCF==0x09: CYC[_op]=11
    elif 0x40<=_op<=0x7F: CYC[_op]=7 if (_op&7)==6 or ((_op>>3)&7)==6 else 4
    elif 0x80<=_op<=0xBF: CYC[_op]=7 if (_op&7)==6 else 4
    elif _op&0xC7==0xC6: CYC[_op]=7
    elif _op&0xC7==0xC0: CYC[_op]=8
    elif _op&0xCF==0xC1: CYC[_op]=10
    elif _op&0xC7==0xC2: CYC[_op]=10
    elif _op&0xC7==0xC4: CYC[_op]=14
    elif _op&0xCF==0xC5: CYC[_op]=11
    elif _op&0xC7==0xC7: CYC[_op]=11
CYC[0x76]=4

class CPU:
    def __init__(self, mem):
        self.mem = mem
        self.a=self.b=self.c=self.d=self.e=self.h=self.l=0
        self.f=0  # S Z - H - P/V N C
        self.sp=0xBFF0; self.pc=0x4000; self.r=0; self.ix=0; self.iy=0
        self.halted=False
        self.cycles=0
    # registros
    def get_r(self,i):
        if i==0: return self.b
        if i==1: return self.c
        if i==2: return self.d
        if i==3: return self.e
        if i==4: return self.h
        if i==5: return self.l
        if i==6: return self.mem[(self.h<<8)|self.l]
        return self.a
    def set_r(self,i,v):
        v&=0xFF
        if i==0:self.b=v
        elif i==1:self.c=v
        elif i==2:self.d=v
        elif i==3:self.e=v
        elif i==4:self.h=v
        elif i==5:self.l=v
        elif i==6:self.mem[(self.h<<8)|self.l]=v
        else:self.a=v
    def get_rr(self,i):
        return [(self.b<<8)|self.c,(self.d<<8)|self.e,(self.h<<8)|self.l,self.sp][i]
    def set_rr(self,i,v):
        v&=0xFFFF
        if i==0:self.b,self.c=v>>8,v&0xFF
        elif i==1:self.d,self.e=v>>8,v&0xFF
        elif i==2:self.h,self.l=v>>8,v&0xFF
        else:self.sp=v
    def get_rp(self,i):  # para push/pop (AF en vez de SP)
        return [(self.b<<8)|self.c,(self.d<<8)|self.e,(self.h<<8)|self.l,(self.a<<8)|self.f][i]
    def set_rp(self,i,v):
        if i==3:self.a,self.f=v>>8,v&0xD7
        else:self.set_rr(i,v)
    @property
    def hl(self): return (self.h<<8)|self.l
    @property
    def bc(self): return (self.b<<8)|self.c
    @property
    def de(self): return (self.d<<8)|self.e
    def fetch(self):
        v=self.mem[self.pc]; self.pc=(self.pc+1)&0xFFFF; return v
    def fetch16(self):
        lo=self.fetch(); hi=self.fetch(); return (hi<<8)|lo
    def push(self,v):
        self.sp=(self.sp-1)&0xFFFF; self.mem[self.sp]=v>>8
        self.sp=(self.sp-1)&0xFFFF; self.mem[self.sp]=v&0xFF
    def pop(self):
        lo=self.mem[self.sp]; self.sp=(self.sp+1)&0xFFFF
        hi=self.mem[self.sp]; self.sp=(self.sp+1)&0xFFFF
        return (hi<<8)|lo
    def set_flags(self,s=None,z=None,h=None,pv=None,n=None,c=None):
        f=self.f
        for bit,val in [(0x80,s),(0x40,z),(0x10,h),(0x04,pv),(0x02,n),(0x01,c)]:
            if val is not None:
                f = (f|bit) if val else (f&~bit)
        self.f=f&0xD7
    def cond(self,i):
        return [not(self.f&0x40),bool(self.f&0x40),not(self.f&0x01),bool(self.f&0x01),
                not(self.f&0x04),bool(self.f&0x04),not(self.f&0x80),bool(self.f&0x80)][i]
    def alu(self,op,val):
        a=self.a
        if op==0: res=a+val; self.set_flags(h=(a&15)+(val&15)>15,pv=bool(~(a^val)&(a^res)&0x80),n=0,c=res>255)
        elif op==1: res=a+val+(self.f&1); self.set_flags(h=(a&15)+(val&15)+(self.f&1)>15,pv=bool(~(a^val)&(a^res)&0x80),n=0,c=res>255)
        elif op in (2,7): res=a-val; self.set_flags(h=(a&15)<(val&15),pv=bool((a^val)&(a^res)&0x80),n=1,c=res<0)
        elif op==3: res=a-val-(self.f&1); self.set_flags(h=(a&15)<(val&15)+(self.f&1),pv=bool((a^val)&(a^res)&0x80),n=1,c=res<0)
        elif op==4: res=a&val; self.set_flags(h=1,pv=bin(res&0xFF).count('1')%2==0,n=0,c=0)
        elif op==5: res=a^val; self.set_flags(h=0,pv=bin(res&0xFF).count('1')%2==0,n=0,c=0)
        elif op==6: res=a|val; self.set_flags(h=0,pv=bin(res&0xFF).count('1')%2==0,n=0,c=0)
        res&=0xFF
        self.set_flags(s=bool(res&0x80),z=res==0)
        if op!=7: self.a=res
    def inc8(self,v):
        res=(v+1)&0xFF
        self.set_flags(s=bool(res&0x80),z=res==0,h=(v&15)==15,pv=v==0x7F,n=0)
        return res
    def dec8(self,v):
        res=(v-1)&0xFF
        self.set_flags(s=bool(res&0x80),z=res==0,h=(v&15)==0,pv=v==0x80,n=1)
        return res
    def daa(self):
        a=self.a; corr=0; carry=self.f&1
        if (self.f&0x10) or (a&15)>9: corr|=0x06
        if carry or a>0x99: corr|=0x60; carry=1
        if self.f&0x02:
            res=a-corr
            self.set_flags(h=((a&15)-(corr&15))<0)
        else:
            res=a+corr
            self.set_flags(h=((a&15)+(corr&15))>15)
        self.a=res&0xFF
        self.set_flags(s=bool(self.a&0x80),z=self.a==0,pv=bin(self.a).count('1')%2==0,c=carry)
    def step(self, io):
        self.r=(self.r+1)&0x7F
        op=self.fetch()
        self.cycles+=CYC[op]
        if op==0x00: pass
        elif op==0x76: self.halted=True
        elif op in (0x01,0x11,0x21,0x31): self.set_rr((op>>4)&3,self.fetch16())
        elif op&0xC7==0x06: self.set_r((op>>3)&7,self.fetch())
        elif 0x40<=op<=0x7F: self.set_r((op>>3)&7,self.get_r(op&7))
        elif op in (0x02,0x12): self.mem[self.get_rr((op>>4)&3)]=self.a
        elif op in (0x0A,0x1A): self.a=self.mem[self.get_rr((op>>4)&3)]
        elif op==0x22:
            addr=self.fetch16(); self.mem[addr]=self.l; self.mem[(addr+1)&0xFFFF]=self.h
        elif op==0x2A:
            addr=self.fetch16(); self.l=self.mem[addr]; self.h=self.mem[(addr+1)&0xFFFF]
        elif op==0x32: self.mem[self.fetch16()]=self.a
        elif op==0x3A: self.a=self.mem[self.fetch16()]
        elif op&0xCF==0x03: i=(op>>4)&3; self.set_rr(i,self.get_rr(i)+1)
        elif op&0xCF==0x0B: i=(op>>4)&3; self.set_rr(i,self.get_rr(i)-1)
        elif op&0xC7==0x04: i=(op>>3)&7; self.set_r(i,self.inc8(self.get_r(i)))
        elif op&0xC7==0x05: i=(op>>3)&7; self.set_r(i,self.dec8(self.get_r(i)))
        elif op&0xCF==0x09:
            v=self.get_rr((op>>4)&3); res=self.hl+v
            self.set_flags(h=((self.hl&0xFFF)+(v&0xFFF))>0xFFF,n=0,c=res>0xFFFF)
            self.set_rr(2,res)
        elif 0x80<=op<=0xBF: self.alu((op>>3)&7,self.get_r(op&7))
        elif op&0xC7==0xC6: self.alu((op>>3)&7,self.fetch())
        elif op&0xC7==0xC0:
            if self.cond((op>>3)&7): self.pc=self.pop()
        elif op==0xC9: self.pc=self.pop()
        elif op&0xC7==0xC2:
            addr=self.fetch16()
            if self.cond((op>>3)&7): self.pc=addr
        elif op==0xC3: self.pc=self.fetch16()
        elif op==0xE9: self.pc=self.hl
        elif op&0xC7==0xC4:
            addr=self.fetch16()
            if self.cond((op>>3)&7): self.push(self.pc); self.pc=addr
        elif op==0xCD:
            addr=self.fetch16(); self.push(self.pc); self.pc=addr
        elif op&0xCF==0xC1: self.set_rp((op>>4)&3,self.pop())
        elif op&0xCF==0xC5: self.push(self.get_rp((op>>4)&3))
        elif op==0x10:
            off=self.fetch(); off=off-256 if off>127 else off
            self.b=(self.b-1)&0xFF
            if self.b: self.pc=(self.pc+off)&0xFFFF
        elif op==0x18:
            off=self.fetch(); off=off-256 if off>127 else off
            self.pc=(self.pc+off)&0xFFFF
        elif op&0xE7==0x20:
            off=self.fetch(); off=off-256 if off>127 else off
            if self.cond((op>>3)&3): self.pc=(self.pc+off)&0xFFFF
        elif op==0xCB: self.step_cb()
        elif op in (0xDD,0xFD): self.step_index(op)
        elif op==0xED: self.step_ed(io)
        elif op==0x27: self.daa()
        elif op==0x2F: self.a^=0xFF; self.set_flags(h=1,n=1)
        elif op==0x37: self.set_flags(h=0,n=0,c=1)
        elif op==0x3F: self.set_flags(h=bool(self.f&1),n=0,c=not(self.f&1))
        elif op in (0xF3,0xFB): pass
        elif op==0xEB:
            self.d,self.h=self.h,self.d; self.e,self.l=self.l,self.e
        elif op==0x07:
            c=self.a>>7; self.a=((self.a<<1)|c)&0xFF; self.set_flags(h=0,n=0,c=c)
        elif op==0x0F:
            c=self.a&1; self.a=(self.a>>1)|(c<<7); self.set_flags(h=0,n=0,c=c)
        elif op==0x17:
            c=self.a>>7; self.a=((self.a<<1)|(self.f&1))&0xFF; self.set_flags(h=0,n=0,c=c)
        elif op==0x1F:
            c=self.a&1; self.a=(self.a>>1)|((self.f&1)<<7); self.set_flags(h=0,n=0,c=c)
        elif op==0xD3: io.out((self.a<<8)|self.fetch(),self.a)
        elif op==0xDB: self.fetch(); self.a=0xFF
        elif op==0xE3:
            lo=self.mem[self.sp]; hi=self.mem[(self.sp+1)&0xFFFF]
            self.mem[self.sp]=self.l; self.mem[(self.sp+1)&0xFFFF]=self.h
            self.l,self.h=lo,hi
        elif op==0xF9: self.sp=self.hl
        else: raise RuntimeError(f"opcode no soportado {op:02X} en {self.pc-1:04X}")

    def step_index(self, prefix):
        self.cycles+=8
        # Subconjunto DD/FD usado por el juego: ld ix,nn; ld r,(ix+d);
        # ld (ix+d),r; ld (ix+d),n; inc/dec (ix+d); push/pop ix;
        # ld (ix+d) con bit/res/set no se usa.
        op = self.fetch()
        base = self.ix if prefix == 0xDD else self.iy
        def setbase(v):
            if prefix == 0xDD: self.ix = v & 0xFFFF
            else: self.iy = v & 0xFFFF
        if op == 0x21:  # ld ix,nn
            setbase(self.fetch16())
        elif op == 0x2A:  # ld ix,(nn)
            addr=self.fetch16()
            setbase(self.mem[addr]|(self.mem[(addr+1)&0xFFFF]<<8))
        elif op == 0x22:  # ld (nn),ix
            addr=self.fetch16()
            self.mem[addr]=base&0xFF; self.mem[(addr+1)&0xFFFF]=base>>8
        elif op in (0x09,0x19,0x29,0x39):  # add ix,rr
            v=[self.bc,self.de,base,self.sp][(op>>4)&3]
            res=base+v
            self.set_flags(h=((base&0xFFF)+(v&0xFFF))>0xFFF,n=0,c=res>0xFFFF)
            setbase(res)
        elif op == 0x23: setbase(base+1)
        elif op == 0x2B: setbase(base-1)
        elif op == 0xE9: self.pc=base
        elif op == 0xE5:  # push ix
            self.push(base)
        elif op == 0xE1:  # pop ix
            setbase(self.pop())
        elif op == 0x36:  # ld (ix+d),n
            d = self.fetch(); d = d-256 if d > 127 else d
            self.mem[(base+d) & 0xFFFF] = self.fetch()
        elif op & 0xC7 == 0x46 and op != 0x76:  # ld r,(ix+d) (incl. 0x7E ld a)
            d = self.fetch(); d = d-256 if d > 127 else d
            self.set_r((op >> 3) & 7, self.mem[(base+d) & 0xFFFF])
        elif 0x70 <= op <= 0x77 and op != 0x76:  # ld (ix+d),r
            d = self.fetch(); d = d-256 if d > 127 else d
            self.mem[(base+d) & 0xFFFF] = self.get_r(op & 7)
        elif op == 0x34:  # inc (ix+d)
            d = self.fetch(); d = d-256 if d > 127 else d
            addr = (base+d) & 0xFFFF
            self.mem[addr] = self.inc8(self.mem[addr])
        elif op == 0x35:  # dec (ix+d)
            d = self.fetch(); d = d-256 if d > 127 else d
            addr = (base+d) & 0xFFFF
            self.mem[addr] = self.dec8(self.mem[addr])
        else:
            raise RuntimeError(f"DD/FD {op:02X} no soportado en {self.pc-2:04X}")
    def step_cb(self):
        op=self.fetch(); i=op&7; v=self.get_r(i)
        self.cycles+= 12 if i==6 else 8
        if op<0x40:
            kind=(op>>3)&7
            if kind==0: c=v>>7; res=((v<<1)|c)&0xFF
            elif kind==1: c=v&1; res=(v>>1)|(c<<7)
            elif kind==2: c=v>>7; res=((v<<1)|(self.f&1))&0xFF
            elif kind==3: c=v&1; res=(v>>1)|((self.f&1)<<7)
            elif kind==4: c=v>>7; res=(v<<1)&0xFF
            elif kind==5: c=v&1; res=(v>>1)|(v&0x80)
            elif kind==7: c=v&1; res=v>>1
            else: raise RuntimeError("CB SLL no usado")
            self.set_r(i,res)
            self.set_flags(s=bool(res&0x80),z=res==0,h=0,pv=bin(res).count('1')%2==0,n=0,c=c)
        elif op<0x80:
            bit=(op>>3)&7
            self.set_flags(z=not(v>>bit&1),h=1,n=0,s=(bit==7 and bool(v&0x80)))
        elif op<0xC0:
            self.set_r(i,v&~(1<<((op>>3)&7)))
        else:
            self.set_r(i,v|(1<<((op>>3)&7)))
    def step_ed(self,io):
        op=self.fetch()
        self.cycles+=12
        if op==0xB0:  # LDIR
            self.cycles+=21*self.bc
            while True:
                self.mem[self.de]=self.mem[self.hl]
                self.set_rr(2,self.hl+1); self.set_rr(1,self.de+1)
                self.set_rr(0,self.bc-1)
                if self.bc==0: break
            self.set_flags(h=0,pv=0,n=0)
        elif op==0x44:  # NEG
            res=-self.a
            self.set_flags(s=bool(res&0x80),z=(res&0xFF)==0,h=(self.a&15)!=0,
                           pv=self.a==0x80,n=1,c=self.a!=0)
            self.a=res&0xFF
        elif op==0x79: io.out(self.bc,self.a)
        elif op==0x78: self.a=io.inp(self.bc)
        elif op in (0x57,0x5F): self.a=self.r; self.set_flags(s=bool(self.a&0x80),z=self.a==0,h=0,n=0)
        elif op&0xCF==0x43:
            addr=self.fetch16(); v=self.get_rr((op>>4)&3)
            self.mem[addr]=v&0xFF; self.mem[(addr+1)&0xFFFF]=v>>8
        elif op&0xCF==0x4B:
            addr=self.fetch16()
            self.set_rr((op>>4)&3,self.mem[addr]|(self.mem[(addr+1)&0xFFFF]<<8))
        elif op&0xCF==0x42:
            v=self.get_rr((op>>4)&3); res=self.hl-v-(self.f&1)
            self.set_flags(s=bool(res&0x8000),z=(res&0xFFFF)==0,
                           h=((self.hl&0xFFF)<(v&0xFFF)+(self.f&1)),
                           pv=bool((self.hl^v)&(self.hl^res)&0x8000),n=1,c=res<0)
            self.set_rr(2,res)
        elif op&0xCF==0x4A:
            v=self.get_rr((op>>4)&3); res=self.hl+v+(self.f&1)
            self.set_flags(s=bool(res&0x8000),z=(res&0xFFFF)==0,
                           h=((self.hl&0xFFF)+(v&0xFFF)+(self.f&1))>0xFFF,
                           pv=bool(~(self.hl^v)&(self.hl^res)&0x8000),n=0,c=res>0xFFFF)
            self.set_rr(2,res)
        else: raise RuntimeError(f"ED {op:02X} no soportado")

class CPC:
    def __init__(self, raw):
        self.mem=bytearray(65536)
        self.mem[0x4000:0x4000+len(raw)]=raw
        self.cpu=CPU(self.mem)
        self.cpu.push(0x0000)  # centinela de retorno
        self.pens=list(DEFAULT_PENS)
        self.border=1
        self.mode=1
        self.cursor=(1,1); self.pen=1; self.paper=0
        self.text={}  # (col,row)->(char,pen,paper)
        self.keys=set()
        self.frame=0
        self.ay_writes=[]  # (frame, reg, valor)
        self.ppi_a=0; self.ay_reg=0; self.ppi_ctrl=0x92
        self.schedule={}   # frame -> set de teclas
        self.snapshots={}
        self.vsync_reads=0  # (historico) lecturas PPI B
        self.event_routine=None  # la V5 no debe registrar eventos
        self.event_registrations=0
        self.vsync_pulse_polls=2  # pulso VSYNC activo al arrancar
    # --- E/S: PPI + AY ---
    def out(self,port,val):
        hi=port>>8
        if hi==0xF4: self.ppi_a=val
        elif hi==0xF6:
            if val&0xC0==0xC0: self.ay_reg=self.ppi_a&0x0F
            elif val&0xC0==0x80:
                self.ay_writes.append((self.frame,self.ay_reg,self.ppi_a))
        elif hi==0xF7: self.ppi_ctrl=val
    def advance_frame(self):
        # el frame es el reloj de ciclos / 80000 (un render puede
        # tardar varios flybacks: contar +1 falsearia los fps)
        self.frame=self.cpu.cycles//80000
        for fr in sorted(self.schedule):
            if fr<=self.frame:
                self.keys=set(self.schedule.pop(fr))
        if self.frame in self.snapshots:
            p=self.snapshots[self.frame]
            self.render(p[0],min_text_frame=p[1]) if isinstance(p,tuple) else self.render(p)
    def inp(self,port):
        # PPI puerto B (&F5xx), bit0 = VSYNC: pulso activo los
        # primeros 3200 ciclos T de cada frame de 80000 (4 MHz/50).
        if (port>>8)==0xF5:
            self.vsync_reads+=1
            return 0x01 if (self.cpu.cycles % 80000) < 3200 else 0x00
        return 0xFF
    # --- firmware ---
    def firmware(self):
        cpu=self.cpu; addr=cpu.pc
        cpu.cycles+= 60 if addr==0xBB1E else 250
        if addr==0xBB1E:  # KM_TEST_KEY
            pressed = cpu.a in self.keys
            cpu.set_flags(z=not pressed, c=0)
        elif addr==0xBB5A:  # TXT_OUTPUT
            col,row=self.cursor
            if 32<=cpu.a<127:
                self.text[(col,row)]=(chr(cpu.a),self.pen,self.paper,self.frame)
            col+=1
            if col>20: col=1; row+=1
            self.cursor=(col,row)
        elif addr==0xBB75: self.cursor=(cpu.h,cpu.l)
        elif addr==0xBB90: self.pen=cpu.a&0x0F
        elif addr==0xBB96: self.paper=cpu.a&0x0F
        elif addr==0xBC0E:
            self.mode=cpu.a
            for i in range(0xC000,0x10000): self.mem[i]=0
            self.text.clear(); self.pens=list(DEFAULT_PENS)
        elif addr==0xBC32: self.pens[cpu.a&0x0F]=cpu.b%27
        elif addr==0xBC38: self.border=cpu.b%27
        elif addr==0xBD19:  # MC_WAIT_FLYBACK: hasta el proximo flyback
            self.cpu.cycles=((self.cpu.cycles//80000)+1)*80000
            self.advance_frame()
        elif addr in (0xBCD7,0xBCDD):  # KL frame fly: la V5 no lo usa
            self.event_registrations+=1
            raise RuntimeError("la V5 no debe registrar eventos KL")
        elif addr in (0xBB7B,0xBB7E,0xBB81,0xBB84,0xBD3D):  # + KM_FLUSH
            pass
        else:
            raise RuntimeError(f"llamada firmware no stub {addr:04X}")
        cpu.pc=cpu.pop()
    def step_once(self):
        if 0xBB00<=self.cpu.pc<=0xBDFF:
            self.firmware()
            return
        self.cpu.step(self)
        # el juego HQ no espera flyback en partida: el frame del
        # arnes avanza por ciclos (80000 T = 1/50 s)
        if self.cpu.cycles//80000 != self.frame:
            self.advance_frame()
        if self.cpu.halted:
            # La V5 no usa HALT; si apareciera, un frame por HALT.
            self.cpu.halted=False
            self.advance_frame()
    def run(self, max_frames, max_steps=60_000_000):
        steps=0
        while self.frame<max_frames and steps<max_steps:
            if self.cpu.pc==0x0000:
                return "RET a BASIC"
            self.step_once()
            steps+=1
        return f"frames={self.frame} pasos={steps}"
    def render(self, path, scale=4, min_text_frame=0):
        img=Image.new('RGB',(160,200),INKS[self.border])
        px=img.load()
        right=[0x00,0x40,0x04,0x44,0x10,0x50,0x14,0x54,0x01,0x41,0x05,0x45,0x11,0x51,0x15,0x55]
        def pen_of(byte,left):
            v=byte>>1 if left else byte
            for p in range(16):
                if right[p]==(v&0x55): return p
            return 0
        for y in range(200):
            base=0xC000+(y&7)*0x800+(y>>3)*80
            for bx in range(80):
                byte=self.mem[base+bx]
                px[bx*2,y]=INKS[self.pens[pen_of(byte,True)]]
                px[bx*2+1,y]=INKS[self.pens[pen_of(byte,False)]]
        img=img.resize((160*scale*2,200*scale),Image.NEAREST)  # pixel modo 0: doble ancho
        # texto del firmware (en el CPC real lo dibuja la ROM)
        d=ImageDraw.Draw(img)
        try: font=ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSansMono-Bold.ttf",7*scale//2)
        except Exception: font=ImageFont.load_default()
        for (col,row),(ch,pen,paper,fr) in self.text.items():
            if fr<min_text_frame: continue
            x=(col-1)*16*scale; y=(row-1)*8*scale
            d.rectangle([x,y,x+16*scale-1,y+8*scale-1],fill=INKS[self.pens[paper]])
            d.text((x+4*scale,y),ch,fill=INKS[self.pens[pen]],font=font)
        img.save(path)

def run_until_render(c,syms,max_steps=20_000_000):
    """Avanza hasta que renderCount cambia (render completo) para
    capturar sin pillar la ventana a medio dibujar."""
    rc0=c.mem[syms['renderCount']] | (c.mem[syms['renderCount']+1]<<8)
    steps=0
    while steps<max_steps:
        if c.cpu.pc==0x0000:
            break
        c.step_once(); steps+=1
        rc=c.mem[syms['renderCount']] | (c.mem[syms['renderCount']+1]<<8)
        if rc!=rc0:
            return rc
    return rc0

def load_syms(path):
    syms={}
    for line in open(path):
        m=re.match(r'(\w+)\s+EQU\s+0?([0-9A-F]+)H',line.strip())
        if m: syms[m.group(1)]=int(m.group(2),16)
    return syms


# --- Bot de teclado para el escenario guionizado ---
# Lee el estado del juego de la memoria (posicion, entidades) y
# pulsa teclas como un jugador: gira hacia el waypoint, avanza,
# usa puertas con E y dispara a enemigos en el cono central.
import math
KEY_SPACE,KEY_CTRL,KEY_E=47,23,58
KEY_LEFT,KEY_RIGHT,KEY_UP,KEY_DOWN=8,1,0,2
KEY_1,KEY_2,KEY_3,KEY_ESC,KEY_RETURN=64,65,57,66,18

def mem16(c,addr):
    v=c.mem[addr]|(c.mem[addr+1]<<8)
    return v-65536 if v>32767 else v

def make_bot(c,syms,waypoints,fire=True):
    """waypoints: lista de (x,y) o (x,y,'use'). Devuelve (hook,state)."""
    state={'wp':0,'done':False,'use_timer':0,'weapon_timer':0,
           'milestones':{},'last_pos':None,'last_frame':0,
           'stuck_until':0}
    orig=c.advance_frame
    def hook():
        orig()
        f=c.frame
        px=(c.mem[syms['posX']]|(c.mem[syms['posX']+1]<<8))/256
        py=(c.mem[syms['posY']]|(c.mem[syms['posY']+1]<<8))/256
        ang=c.mem[syms['angle']]
        # hitos
        ms=state['milestones']
        if c.mem[syms['weaponsOwned']]&2 and 'escopeta' not in ms:
            ms['escopeta']=f
        if c.mem[syms['hasKey']] and 'llave' not in ms:
            ms['llave']=f
        if c.mem[syms['kills']] and 'primera_baja' not in ms:
            ms['primera_baja']=f
        doors=syms['doors']
        for i in range(6):
            if c.mem[doors+i*6+3]>0 and 'puerta' not in ms:
                ms['puerta']=f
        if state['wp']>=len(waypoints):
            state['done']=True
            c.keys=set()
            return
        wp=waypoints[state['wp']]
        tx,ty=wp[0],wp[1]
        use=len(wp)>2 and wp[2]=='use'
        dx,dy=tx-px,ty-py
        dist=math.hypot(dx,dy)
        if dist<0.45 and not use:
            state['wp']+=1
            return
        # enemigo en el cono: disparar (y encararlo si esta cerca)
        keys=set()
        center=mem16(c,syms['centerDepth'])
        best=None
        ents=syms['entities']
        for i in range(24):
            t=c.mem[ents+i*12]; st=c.mem[ents+i*12+1]
            if t not in (1,2,3,12) or st in (4,5,6):
                continue
            fwd=mem16(c,syms['entFwd']+i*2)
            right=mem16(c,syms['entRight']+i*2)
            if 90<fwd<center+100 and abs(right)<75:
                if best is None or fwd<best[0]:
                    best=(fwd,right,i)
        desired=math.atan2(dy,dx)*256/(2*math.pi)
        if best and fire:
            # encarar al enemigo: corregir segun right/fwd
            corr=math.atan2(best[1],best[0])*256/(2*math.pi)
            desired=ang+corr
            keys.add(KEY_CTRL)
        diff=((desired-ang+128)%256)-128
        if diff>5: keys.add(KEY_RIGHT)
        elif diff<-5: keys.add(KEY_LEFT)
        if abs(diff)<38 and not (use and dist<0.8):
            keys.add(KEY_UP)
        if use and dist<1.35 and abs(diff)<24:
            state['use_timer']+=1
            if state['use_timer']%36<7:
                keys={KEY_E}
            # avanzar si la puerta del waypoint ya esta abierta
            door_open=False
            for i in range(6):
                if (c.mem[doors+i*6]==int(tx) and
                    c.mem[doors+i*6+1]==int(ty) and
                    c.mem[doors+i*6+3]>=12):
                    door_open=True
            if dist<0.5 or door_open:
                state['wp']+=1
                state['use_timer']=0
        # atasco: si apenas se mueve, usar (puerta cerrada) y apartarse
        if state['last_pos'] is None or f-state['last_frame']>150:
            if state['last_pos'] is not None:
                moved=math.hypot(px-state['last_pos'][0],
                                 py-state['last_pos'][1])
                if moved<0.15:
                    state['stuck_until']=f+120
            state['last_pos']=(px,py)
            state['last_frame']=f
        if f<state['stuck_until']:
            if f%36<7:
                keys={KEY_E}
            elif (f//36)%2:
                keys={KEY_UP,69}   # adelante + strafe izq (A)
            else:
                keys={KEY_UP,61}   # adelante + strafe der (D)
        # cambiar a la mejor arma disponible de vez en cuando
        state['weapon_timer']+=1
        if state['weapon_timer']%50==0:
            owned=c.mem[syms['weaponsOwned']]
            cur=c.mem[syms['curWeapon']]
            if owned&2 and cur!=2: keys={KEY_2}
        c.keys=keys
    return hook,state

if __name__=='__main__':
    raw=open('doom-raw.bin','rb').read()
    syms=load_syms('doom.sym')
    ents=syms['entities']

    def press(c,key=KEY_SPACE,wait=200):
        c.schedule={c.frame+5:{key},c.frame+15:set()}
        return c.run(c.frame+wait)

    def start_game(c):
        # portada -> menu -> partida (esperar a que la guarda arme)
        c.run(c.frame+150)
        press(c,KEY_SPACE,200)
        press(c,KEY_SPACE,200)

    # --- 1: portada 10 s sin AY, luego menu sin AY ---
    c=CPC(raw)
    print("portada 10s:",c.run(500),"escrituras AY en portada =",len(c.ay_writes))
    assert len(c.ay_writes)==0
    c.render('shot-portada.png')
    press(c,KEY_SPACE,250)
    print("menu 5s: frames=%d escrituras AY en menu = %d"%(c.frame,len(c.ay_writes)))
    assert len(c.ay_writes)==0
    c.render('shot-menu.png',min_text_frame=500)

    # --- 2: ESC en portada va al menu; ESC en menu retorna a BASIC ---
    c=CPC(raw); c.run(150)
    press(c,KEY_ESC,200)
    print("ESC portada -> menu: frames=%d AY=%d"%(c.frame,len(c.ay_writes)))
    assert len(c.ay_writes)==0 and c.cpu.pc!=0
    print("ESC menu:",press(c,KEY_ESC,200),"PPI ctrl=%02X"%c.ppi_ctrl,
          "eventos KL:",c.event_registrations)
    assert c.ppi_ctrl==0x82 and c.event_registrations==0

    # --- 3: ESPACIO+ESC fantasma permanentes: RETURN x2 arranca ---
    c=CPC(raw); c.keys={KEY_SPACE,KEY_ESC}
    c.schedule={200:{KEY_SPACE,KEY_ESC,KEY_RETURN},
                215:{KEY_SPACE,KEY_ESC},
                420:{KEY_SPACE,KEY_ESC,KEY_RETURN},
                435:{KEY_SPACE,KEY_ESC}}
    print("fantasma:",c.run(900),
          "renders=",mem16(c,syms['renderCount'])&0xFFFF,
          "vida=",c.mem[syms['health']],
          "balas=",c.mem[syms['bullets']])
    assert (mem16(c,syms['renderCount'])&0xFFFF)>0
    assert c.mem[syms['health']]==100 and c.mem[syms['bullets']]==50

    # --- 4: bot juega el nivel completo ---
    c=CPC(raw); start_game(c)
    route=[(3.5,12.0),(3.5,11.0,'use'),(3.5,9.5),(3.5,6.5),
           (3.5,5.0,'use'),(3.5,2.5),(3.5,5.0,'use'),(3.5,6.5),
           (6.5,9.5),(12.5,9.5),(20.5,9.5),(20.5,6.5),
           (20.5,5.0,'use'),(19.5,2.5),
           (20.5,5.0,'use'),(20.5,6.5),(13.5,6.5),
           (13.5,5.0,'use'),(13.5,2.5),
           (13.5,1.3,'use')]
    hook,state=make_bot(c,syms,route)
    c.advance_frame=hook
    shots={'escopeta':'shot-escopeta.png','llave':'shot-llave.png'}
    taken=set()
    # salud del bot: se repone si baja de 35 (trampa del arnes,
    # declarada: el bot no esquiva; el juego si dana, ver pruebas)
    while c.frame<14000 and c.mem[syms['endReason']]==0:
        c.run(c.frame+50)
        if c.mem[syms['health']]<35:
            c.mem[syms['health']]=90
        for k,path in shots.items():
            if k in state['milestones'] and k not in taken:
                run_until_render(c,syms)
                c.render(path,min_text_frame=400)
                taken.add(k)
        if state['done']:
            break
    print("bot nivel: frame=",c.frame,"waypoint=",state['wp'],
          "hitos=",state['milestones'],
          "bajas=",c.mem[syms['kills']],"/",c.mem[syms['totalEnemies']],
          "endReason=",c.mem[syms['endReason']],
          "renders=",mem16(c,syms['renderCount'])&0xFFFF,
          "AY=",len(c.ay_writes))
    run_until_render(c,syms)
    c.render('shot-final.png',min_text_frame=400)
    assert c.mem[syms['endReason']]==2, "el bot no completo el nivel"

    # --- 5: escopeta contra zombieman ---
    c=CPC(raw); start_game(c)
    c.mem[syms['weaponsOwned']]=3; c.mem[syms['curWeapon']]=2
    c.mem[syms['shells']]=20
    c.mem[syms['posX']]=128; c.mem[syms['posX']+1]=3
    c.mem[syms['posY']]=128; c.mem[syms['posY']+1]=9
    c.mem[syms['angle']]=192
    zombies=[i for i in range(24) if c.mem[ents+i*12]==1]
    z=zombies[0]
    hp0=c.mem[ents+z*12+6]
    c.keys={KEY_CTRL}; c.schedule={}
    c.run(c.frame+600)
    print("escopeta: vida zombie %d->%d estado=%d bajas=%d cartuchos=%d"%
          (hp0,c.mem[ents+z*12+6],c.mem[ents+z*12+1],
           c.mem[syms['kills']],c.mem[syms['shells']]))
    assert c.mem[ents+z*12+6]<hp0
    run_until_render(c,syms)
    c.render('shot-escopeta2.png',min_text_frame=400)

    # --- 6: barril explosivo ---
    c=CPC(raw); start_game(c)
    c.mem[syms['posX']]=128; c.mem[syms['posX']+1]=9
    c.mem[syms['posY']]=128; c.mem[syms['posY']+1]=8
    c.mem[syms['angle']]=0
    c.keys={KEY_CTRL}; c.schedule={}
    barrels=[i for i in range(24) if c.mem[ents+i*12]==3]
    c.run(c.frame+600)
    print("barril: estados=",[c.mem[ents+i*12+1] for i in barrels],
          "vida jugador=",c.mem[syms['health']])
    assert any(c.mem[ents+i*12+1]==5 for i in barrels)

    # --- 7: imp lanza bola de fuego y dana ---
    c=CPC(raw); start_game(c)
    imps=[i for i in range(24) if c.mem[ents+i*12]==2]
    imp=imps[0]
    ix=c.mem[ents+imp*12+3]; iy=c.mem[ents+imp*12+5]
    c.mem[syms['posX']]=128; c.mem[syms['posX']+1]=ix-3
    c.mem[syms['posY']]=128; c.mem[syms['posY']+1]=iy
    c.mem[syms['angle']]=0
    saw_fb=False
    for _ in range(30):
        c.run(c.frame+50)
        if any(c.mem[ents+i*12]==11 and c.mem[ents+i*12+1]!=5
               for i in range(24)):
            saw_fb=True
    print("imp: bola vista=",saw_fb,"vida jugador=",c.mem[syms['health']],
          "estado imp=",c.mem[ents+imp*12+1])
    assert saw_fb and c.mem[syms['health']]<100
    run_until_render(c,syms)
    c.render('shot-imp.png',min_text_frame=400)

    # --- 8: demonio cuerpo a cuerpo persigue y muerde ---
    c=CPC(raw); start_game(c)
    demons=[i for i in range(24) if c.mem[ents+i*12]==12]
    dem=demons[-1]  # el de la sala sureste (21,13)
    c.mem[syms['posX']]=128; c.mem[syms['posX']+1]=20
    c.mem[syms['posY']]=128; c.mem[syms['posY']+1]=12
    c.mem[syms['angle']]=32
    c.run(c.frame+900)
    print("demonio: vida jugador=",c.mem[syms['health']],
          "estado demonio=",c.mem[ents+dem*12+1],
          "hp demonio=",c.mem[ents+dem*12+6])
    assert c.mem[syms['health']]<100, "el demonio no mordio"
    run_until_render(c,syms)
    c.render('shot-demonio.png',min_text_frame=400)
    # y se le puede disparar
    hp0=c.mem[ents+dem*12+6]
    c.mem[syms['health']]=100
    c.keys={KEY_CTRL}; c.schedule={}
    c.run(c.frame+600)
    print("disparo al demonio: hp %d->%d bajas=%d"%
          (hp0,c.mem[ents+dem*12+6],c.mem[syms['kills']]))
    assert c.mem[ents+dem*12+6]<hp0 or c.mem[syms['kills']]>0

    # --- 9: muerte del jugador ---
    c=CPC(raw); start_game(c)
    c.mem[syms['posX']]=128; c.mem[syms['posX']+1]=4
    c.mem[syms['posY']]=128; c.mem[syms['posY']+1]=8
    c.mem[syms['angle']]=0
    c.mem[syms['health']]=3
    c.run(c.frame+2000)
    print("muerte: vida=",c.mem[syms['health']],
          "endReason=",c.mem[syms['endReason']])
    assert c.mem[syms['endReason']]==1
    c.render('shot-muerte.png',min_text_frame=400)

    # --- 10: doble ejecucion con RAM basura &FF en variables ---
    c=CPC(raw); c.run(150)
    press(c,KEY_ESC,200)   # portada -> menu
    print("doble ejecucion 1:",press(c,KEY_ESC,200))
    for a in range(syms['oldSP'],syms['endVars']):
        c.mem[a]=0xFF
    c.cpu.pc=0x4000; c.cpu.sp=0xBFF0; c.cpu.push(0x0000)
    c.keys=set(); c.schedule={}
    ay0=len(c.ay_writes)
    print("doble ejecucion 2 portada:",c.run(c.frame+250),
          "AY en portada=",len(c.ay_writes)-ay0)
    assert len(c.ay_writes)==ay0
    start_game(c)
    print("doble ejecucion 2 juego: renders=",
          mem16(c,syms['renderCount'])&0xFFFF,
          "vida=",c.mem[syms['health']])
    assert c.mem[syms['health']]==100
    press(c,KEY_ESC,250)   # juego -> menu
    print("doble ejecucion 2 salida:",press(c,KEY_ESC,250),
          "PPI ctrl=%02X"%c.ppi_ctrl)
    assert c.ppi_ctrl==0x82

    # --- 11: medicion de fps en el arnes (sin wait-states) ---
    for label,poke in [('inicio, pared cercana',None),
                       ('sala mirando al este',
                        {'posX':(128,2),'posY':(128,8),'angle':0}),
                       ('demonio cerca',
                        {'posX':(128,20),'posY':(128,13),'angle':0})]:
        c=CPC(raw); start_game(c)
        if poke:
            for k,v in poke.items():
                if isinstance(v,tuple):
                    c.mem[syms[k]]=v[0]; c.mem[syms[k]+1]=v[1]
                else:
                    c.mem[syms[k]]=v
            run_until_render(c,syms)
        rc0=mem16(c,syms['renderCount'])&0xFFFF
        c.run(c.frame+600)
        rc=(mem16(c,syms['renderCount'])&0xFFFF)-rc0
        print("fps arnes %s: %d renders en 12 s = %.2f fps"%
              (label,rc,rc/12))
