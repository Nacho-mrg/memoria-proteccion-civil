# Crea windows/icono.ico a partir del logotipo: ficha blanca con el logo entero en grande y solo el emblema en los tamaños pequeños.
#   python3 windows/icono.py      (necesita Pillow)
import os
from PIL import Image, ImageDraw, ImageFilter
AQUI = os.path.dirname(os.path.abspath(__file__)); LOGO = Image.open(os.path.join(AQUI, '../recursos/logo-app.png')).convert('RGBA'); LOGO = LOGO.crop(LOGO.getbbox())
AZUL, NARANJA, X = (26, 63, 148, 255), (247, 144, 30, 255), 8
def ficha(n):
    N = 1024; im = Image.new('RGBA', (N, N)); m = 44; caja = (m, m - 12, N - m, N - m - 12); r = 190
    s = Image.new('RGBA', (N, N)); ImageDraw.Draw(s).rounded_rectangle((m, m, N - m, N - m), r, fill=(16, 30, 66, 105)); im.alpha_composite(s.filter(ImageFilter.GaussianBlur(14)))
    ImageDraw.Draw(im).rounded_rectangle(caja, r, fill=(255, 255, 255, 255), outline=(214, 220, 231, 255), width=5)
    w = 830; l = LOGO.resize((w, round(LOGO.height * w / LOGO.width)), Image.LANCZOS); im.alpha_composite(l, ((N - w) // 2, (N - 24 - l.height) // 2 + 4)); return im.resize((n, n), Image.LANCZOS)
def emblema(n):
    N = n * X; im = Image.new('RGBA', (N, N)); d = ImageDraw.Draw(im); c = N / 2; R = c - X * .25
    def disco(r, f): d.ellipse((c - r, c - r, c + r, c + r), fill=f)
    disco(R, (255, 255, 255, 255)); disco(R - N * .018, AZUL); disco(R * .70, NARANJA); t = R * .56
    d.polygon([(c, c - t), (c - t * .90, c + t * .54), (c + t * .90, c + t * .54)], fill=AZUL); return im.resize((n, n), Image.LANCZOS)
if __name__ == '__main__':
    T = [16, 20, 24, 32, 40, 48, 64, 96, 128, 256]; I = [emblema(n) if n < 48 else ficha(n) for n in T]
    I[-1].save(os.path.join(AQUI, 'icono.ico'), sizes=[(n, n) for n in T], append_images=I[:-1]); ficha(512).save(os.path.join(AQUI, 'icono.png'))
