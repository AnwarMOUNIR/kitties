from PIL import Image, ImageDraw, ImageFilter
import math, os
# soft radial blob shadow
size = 128
img = Image.new('RGBA', (size, size), (0,0,0,0))
px = img.load()
for y in range(size):
    for x in range(size):
        dx = (x + 0.5) / size * 2 - 1
        dy = (y + 0.5) / size * 2 - 1
        d = math.sqrt(dx*dx + dy*dy)
        a = max(0.0, 1.0 - d)
        a = a * a * (3 - 2 * a)
        px[x, y] = (32, 18, 12, int(150 * a))
img.save('assets/textures/blob_shadow.png')

# sparkle / soft particle texture
s = 64
img = Image.new('RGBA', (s, s), (0,0,0,0))
px = img.load()
for y in range(s):
    for x in range(s):
        dx = (x + 0.5) / s * 2 - 1
        dy = (y + 0.5) / s * 2 - 1
        d = math.sqrt(dx*dx + dy*dy)
        a = max(0.0, 1.0 - d) ** 2.2
        px[x, y] = (255, 255, 255, int(255 * a))
img.save('assets/textures/soft_dot.png')
print('textures ok')
