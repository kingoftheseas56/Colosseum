"""Generate a tileable paper grain field at build time. No per-frame noise generation."""
from PIL import Image
import sys
import numpy as np
rng = np.random.default_rng(1878)
def noise(w,h):
    a=rng.integers(0,256,(h,w),dtype=np.uint8)
    tile=Image.fromarray(np.tile(a,(3,3)))
    return np.asarray(tile.resize((3072,3072),Image.Resampling.BICUBIC),dtype=float)[1024:2048,1024:2048]/255-.5
grain=noise(1024,1024)
fibers=.28*noise(200,980)+.22*noise(980,290)+.5*grain
stain=sum(noise(k,k)*weight for k,weight in [(5,.40),(13,.23),(29,.19),(76,.1),(185,.08)])
flecks=(noise(690,620)>.46)*np.maximum(0,noise(29,23))
rgb=np.stack((stain*1.65,fibers,grain*.3+flecks*1.6),axis=2)
if sys.argv[1].endswith(".jpg"):
    # A pre-tinted tile for the synchronized text surface and its QML controls.
    paper = np.array([244, 230, 202]) + (stain*35 + fibers*14 - flecks*28)[:, :, None]
    Image.fromarray(np.clip(paper,0,255).astype(np.uint8)).save(sys.argv[1],quality=84)
else:
    Image.fromarray(np.clip((rgb+.5)*255,0,255).astype(np.uint8)).save(sys.argv[1])
