import numpy as np, zlib, struct, sys
def png(path, n):
    y, x = np.mgrid[0:n, 0:n].astype(np.float32)
    t = (x + y) / (2.0 * (n - 1))          # 0 in alto a sinistra, 1 in basso a destra
    a = np.array([0x03, 0x0c, 0x1a], np.float32); b = np.array([0x0b, 0x3d, 0x6b], np.float32)
    img = a + (b - a) * t[..., None]
    bayer = np.array([[0,8,2,10],[12,4,14,6],[3,11,1,9],[15,7,13,5]], np.float32)/16.0 - 0.5 + 1/32
    th = np.tile(bayer, (n//4 + 1, n//4 + 1))[:n, :n]
    img = np.clip(np.floor(img + 0.5 + th[..., None]), 0, 255).astype(np.uint8)
    raw = b''.join(b'\x00' + img[r].tobytes() for r in range(n))
    def ch(t, d): c = struct.pack('>I', len(d)) + t + d; return c + struct.pack('>I', zlib.crc32(t + d) & 0xffffffff)
    open(path, 'wb').write(b'\x89PNG\r\n\x1a\n' + ch(b'IHDR', struct.pack('>IIBBBBB', n, n, 8, 2, 0, 0, 0)) + ch(b'IDAT', zlib.compress(raw, 9)) + ch(b'IEND', b''))
d = sys.argv[1]
png(d + '/electric_blue.png', 2560); png(d + '/electric_blue_small.png', 320)
