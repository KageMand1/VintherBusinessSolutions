"""raw/*.png -> png/*.png (outline, sparkles), atlas.png, sheet.png"""
import os, math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageChops
HERE = os.path.dirname(os.path.abspath(__file__))
NAMES = ['coin','gem','soldiers','damage','firerate','income','chest','calendar','tower','skull','check','cross','star','trophy','lock',
         'gun1','gun2','gun3','gun4','gun5','gun6','arrow']
NAVY = (30, 34, 66)
S = 2                       # work at 400 px
SIZE, FILL, LINE = 200*S, 184*S, 7*S

# 4-point sparkles: (x, y, radius) in 200 px icon coordinates
SPARK = {'coin': [(55, 55, 25), (149, 143, 12)], 'gem': [(52, 58, 26), (148, 98, 14)],
         'chest': [(54, 94, 17), (141, 90, 21), (101, 65, 11)], 'star': [(72, 72, 15)], 'trophy': [(70, 38, 17)],
         'income': [(48, 62, 13)], 'calendar': [(122, 100, 10)], 'gun6': [(164, 40, 17)], 'lock': [(60, 104, 11)]}

def dilate(a, r):
    out = a.copy()
    H, W = a.shape
    p = np.pad(a, r)
    for dy in range(-r, r+1):
        for dx in range(-r, r+1):
            d = math.hypot(dx, dy)
            if d > r+0.5: continue
            w = min(1.0, r+0.5-d)
            out = np.maximum(out, p[r+dy:r+dy+H, r+dx:r+dx+W]*w)
    return out

def sparkle(img, x, y, r):
    k = 4
    big = Image.new('L', (img.width*k, img.height*k), 0)
    d = ImageDraw.Draw(big)
    cx, cy, R = x*S*k, y*S*k, r*S*k
    pts = []
    for i in range(8):
        a = math.pi/4*i
        rr = R if i % 2 == 0 else R*0.17
        pts.append((cx+rr*math.cos(a), cy+rr*math.sin(a)))
    d.polygon(pts, fill=255)
    d.ellipse([cx-R*.2, cy-R*.2, cx+R*.2, cy+R*.2], fill=255)
    m = big.resize(img.size, Image.LANCZOS)
    glow = Image.new('L', img.size, 0)
    ImageDraw.Draw(glow).ellipse([(x-r*.55)*S, (y-r*.55)*S, (x+r*.55)*S, (y+r*.55)*S], fill=120)
    glow = glow.filter(ImageFilter.GaussianBlur(r*S*0.22))
    white = Image.new('RGBA', img.size, (255, 255, 255, 0))
    white.putalpha(ImageChops.lighter(m, glow))
    return Image.alpha_composite(img, white)

def glow_inside(img, x, y, rx, ry, col, strength):
    """soft additive glow, kept inside the silhouette"""
    a = np.asarray(img).astype(np.float32)
    yy, xx = np.mgrid[0:img.height, 0:img.width]
    g = np.exp(-(((xx-x*S)/(rx*S))**2+((yy-y*S)/(ry*S))**2))*strength
    for i in range(3):
        a[..., i] = 255-(255-a[..., i])*(1-g*col[i]/255)
    return Image.fromarray(a.clip(0, 255).astype(np.uint8), 'RGBA')

def make(name):
    im = Image.open(f'{HERE}/raw/{name}.png').convert('RGBA')
    bb = im.getchannel('A').point(lambda v: 255 if v > 20 else 0).getbbox()
    im = im.crop(bb)
    inner = FILL-2*LINE
    f = inner/max(im.size)
    im = im.resize((max(1, round(im.width*f)), max(1, round(im.height*f))), Image.LANCZOS)
    im = im.filter(ImageFilter.UnsharpMask(1.2, 60, 2))
    can = Image.new('RGBA', (SIZE, SIZE), (0, 0, 0, 0))
    can.paste(im, ((SIZE-im.width)//2, (SIZE-im.height)//2))
    if name == 'chest':
        can = glow_inside(can, 100, 90, 52, 22, (255, 232, 90), 0.62)
        can = glow_inside(can, 100, 99, 30, 9, (255, 255, 200), 0.55)
    a = np.asarray(can.getchannel('A')).astype(np.float32)/255
    o = dilate(a, LINE)
    line = Image.new('RGBA', can.size, NAVY+(0,))
    line.putalpha(Image.fromarray((o*255).round().astype(np.uint8)))
    out = Image.alpha_composite(line, can)
    for s in SPARK.get(name, []):
        out = sparkle(out, *s)
    # premultiplied downscale to avoid fringes
    out = out.convert('RGBa').resize((200, 200), Image.LANCZOS).convert('RGBA')
    out.save(f'{HERE}/png/{name}.png')
    return out

def main():
    os.makedirs(f'{HERE}/png', exist_ok=True)
    icons = [make(n) for n in NAMES]
    atlas = Image.new('RGBA', (1024, 1024), (0, 0, 0, 0))
    for i, ic in enumerate(icons):
        atlas.paste(ic, ((i % 5)*204+2, (i//5)*204+2))
    atlas.save(f'{HERE}/atlas.png')
    cols = 8; rows = 3
    sheet = Image.new('RGBA', (cols*110+10, rows*110+rows*42+30), (52, 142, 255, 255))
    for i, ic in enumerate(icons):
        sheet.alpha_composite(ic.resize((100, 100), Image.LANCZOS), (10+(i % cols)*110, 10+(i//cols)*110))
    for i, ic in enumerate(icons):
        sheet.alpha_composite(ic.resize((30, 30), Image.LANCZOS), (10+(i % 22)*39, rows*110+30+(i//22)*40))
    sheet.save(f'{HERE}/sheet.png')

if __name__ == '__main__':
    main()
