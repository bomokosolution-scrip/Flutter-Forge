#!/usr/bin/env python3
"""Génère icône (PNG+SVG), animations Lottie et icônes de notification. Usage : python3 tool/gen_assets.py"""
import json
from pathlib import Path
from PIL import Image, ImageDraw

R = Path(__file__).resolve().parent.parent
ANVIL = [(130,480),(300,440),(820,440),(820,540),(690,565),(645,625),(645,725),(765,785),(765,835),(259,835),(259,785),(379,725),(379,625),(335,565),(260,545)]
FL = [([(14.3,0),(2.3,12),(6,15.7),(21.7,0)],'#00BCD4'),
      ([(14.3,11.0),(21.7,11.0),(14.3,18.4)],'#4DD0E1'),
      ([(9.7,19.4),(14.3,24),(21.7,24),(14.3,19.4)],'#00ACC1')]
OFF, SC = (420, 95), 14

def hexrgb(h): return tuple(int(h[i:i+2], 16) for i in (1, 3, 5))

# ---------- SVG ----------
polys = ''.join(f'<polygon points="{" ".join(f"{x},{y}" for x,y in pts)}" fill="{c}"/>' for pts, c in FL)
svg = f'''<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024">
<defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#1565C0"/><stop offset="1" stop-color="#0D47A1"/></linearGradient></defs>
<rect width="1024" height="1024" rx="224" fill="url(#g)"/>
<polygon points="{" ".join(f"{x},{y}" for x,y in ANVIL)}" fill="#FFFFFF"/>
<g transform="translate({OFF[0]} {OFF[1]}) scale({SC})">{polys}</g></svg>'''
(R/'assets/images/logo.svg').write_text(svg)
(R/'assets/images/whatsapp.svg').write_text('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24"><circle cx="12" cy="12" r="12" fill="#25D366"/><g transform="translate(4.2 4.2) scale(0.65)"><path fill="#fff" d="M6.62 10.79c1.44 2.83 3.76 5.14 6.59 6.59l2.2-2.2c.27-.27.67-.36 1.02-.24 1.12.37 2.33.57 3.57.57.55 0 1 .45 1 1V20c0 .55-.45 1-1 1-9.39 0-17-7.61-17-17 0-.55.45-1 1-1h3.5c.55 0 1 .45 1 1 0 1.25.2 2.45.57 3.57.11.35.03.74-.25 1.02l-2.2 2.2z"/></g></svg>')

# ---------- PNG (supersampling x2) ----------
def draw(scale_content=1.0, bg=True, size=1024):
    S = size * 2
    img = Image.new('RGBA', (S, S), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    if bg:
        for y in range(S):  # dégradé vertical
            t = y / S
            c = tuple(int(a + (b - a) * t) for a, b in zip(hexrgb('#1565C0'), hexrgb('#0D47A1')))
            d.line([(0, y), (S, y)], fill=c + (255,))
    def T(x, y):
        cx = cy = 512
        x = cx + (x - cx) * scale_content; y = cy + (y - cy) * scale_content
        return (x * S / 1024, y * S / 1024)
    d.polygon([T(*p) for p in ANVIL], fill=(255, 255, 255, 255))
    for pts, col in FL:
        d.polygon([T(OFF[0] + x * SC, OFF[1] + y * SC) for x, y in pts], fill=hexrgb(col) + (255,))
    return img.resize((size, size), Image.LANCZOS)

draw().convert('RGB').save(R/'assets/icons/app_icon.png')
draw(0.62, bg=False).save(R/'assets/icons/app_icon_fg.png')
draw().convert('RGB').resize((256, 256), Image.LANCZOS).save(R/'android_res/drawable-nodpi/ic_large.png')

# ---------- Icônes de notification (monochromes) ----------
ICONS = {
 'ic_stat_build': 'M22.7,19l-9.1,-9.1c0.9,-2.3 0.4,-5 -1.5,-6.9 -2,-2 -5,-2.4 -7.4,-1.3L9,6 6,9 1.6,4.7C0.4,7.1 0.9,10.1 2.9,12.1c1.9,1.9 4.6,2.4 6.9,1.5l9.1,9.1c0.4,0.4 1,0.4 1.4,0l2.3,-2.3c0.5,-0.4 0.5,-1.1 0.1,-1.4z',
 'ic_stat_sync': 'M19.35,10.04C18.67,6.59 15.64,4 12,4 9.11,4 6.6,5.64 5.35,8.04 2.34,8.36 0,10.91 0,14c0,3.31 2.69,6 6,6h13c2.76,0 5,-2.24 5,-5 0,-2.64 -2.05,-4.78 -4.65,-4.96zM14,13v4h-4v-4H7l5,-5 5,5h-3z',
 'ic_stat_info': 'M12,2C6.48,2 2,6.48 2,12s4.48,10 10,10 10,-4.48 10,-10S17.52,2 12,2zM13,17h-2v-6h2v6zM13,9h-2L11,7h2v2z'}
for n, p in ICONS.items():
    (R/f'android_res/drawable/{n}.xml').write_text(f'<vector xmlns:android="http://schemas.android.com/apk/res/android" android:width="24dp" android:height="24dp" android:viewportWidth="24" android:viewportHeight="24"><path android:fillColor="#FFFFFFFF" android:pathData="{p}"/></vector>')

# ---------- Lottie ----------
PRI, ACC, GRN, RED = [0.051,0.278,0.631], [0,0.737,0.831], [0.18,0.49,0.2], [0.78,0.16,0.16]
P = lambda v: {"a": 0, "k": v}
def A(keys):
    ks = []
    for i, (t, v) in enumerate(keys):
        k = {"t": t, "s": v}
        if i < len(keys) - 1:
            n = len(v); k["i"] = {"x": [0.5]*n, "y": [1]*n}; k["o"] = {"x": [0.5]*n, "y": [0]*n}
        ks.append(k)
    return {"a": 1, "k": ks}
tr = lambda: {"ty":"tr","p":P([0,0]),"a":P([0,0]),"s":P([100,100]),"r":P(0),"o":P(100),"nm":"t"}
grp = lambda items: {"ty":"gr","it":items+[tr()],"nm":"g"}
el = lambda d: {"ty":"el","d":1,"s":P([d,d]),"p":P([0,0]),"nm":"e"}
st = lambda c, w: {"ty":"st","c":P(c+[1]),"o":P(100),"w":P(w),"lc":2,"lj":2,"nm":"s"}
fl = lambda c: {"ty":"fl","c":P(c+[1]),"o":P(100),"r":1,"nm":"f"}
tm = lambda e: {"ty":"tm","s":P(0),"e":e,"o":P(0),"m":1,"nm":"tm"}
def sh(v): return {"ty":"sh","ks":P({"c":False,"v":v,"i":[[0,0]]*len(v),"o":[[0,0]]*len(v)}),"nm":"p"}
def layer(shapes, ind=1, op=60, **ks_over):
    ks = {"o":P(100),"r":P(0),"p":P([100,100,0]),"a":P([0,0,0]),"s":P([100,100,100])}; ks.update(ks_over)
    return {"ddd":0,"ind":ind,"ty":4,"nm":f"l{ind}","sr":1,"ks":ks,"ao":0,"shapes":shapes,"ip":0,"op":op,"st":0,"bm":0}
def comp(layers, op=60, name='anim'):
    return {"v":"5.7.0","fr":30,"ip":0,"op":op,"w":200,"h":200,"nm":name,"ddd":0,"assets":[],"layers":layers}
def save(n, c): (R/f'assets/lottie/{n}.json').write_text(json.dumps(c, separators=(',', ':')))

save('loading', comp([
  layer([grp([el(120), st([0.05,0.28,0.63,0.15][:3], 12)])], ind=2),
  layer([grp([el(120), tm(P(70)), st(PRI, 12)]), grp([el(70), tm(P(55)), st(ACC, 8)])], ind=1, r=A([(0,[0]),(60,[360])]))]))
pulse = lambda a, b: A([(0,[a,a,100]),(45,[b,b,100]),(90,[a,a,100])])
save('splash', comp([
  layer([grp([el(150), st(ACC, 6)])], ind=3, op=90, s=pulse(70,100)),
  layer([grp([el(105), st(PRI, 8)])], ind=2, op=90, s=pulse(100,70)),
  layer([grp([el(44), fl(PRI)])], ind=1, op=90, s=pulse(90,115))], op=90))
save('success', comp([
  layer([grp([el(130), tm(A([(0,[0]),(25,[100])])), st(GRN, 10)])], ind=2, r=P(-90)),
  layer([grp([sh([[-30,2],[-8,24],[32,-22]]), tm(A([(0,[0]),(20,[0]),(40,[100])])), st(GRN, 12)])], ind=1)]))
save('error', comp([
  layer([grp([el(130), tm(A([(0,[0]),(25,[100])])), st(RED, 10)])], ind=3, r=P(-90)),
  layer([grp([sh([[-26,-26],[26,26]]), tm(A([(0,[0]),(20,[0]),(35,[100])])), st(RED, 12)])], ind=2),
  layer([grp([sh([[26,-26],[-26,26]]), tm(A([(0,[0]),(30,[0]),(45,[100])])), st(RED, 12)])], ind=1)]))
print('assets OK')
