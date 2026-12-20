"""Bake four volumes into one linear texture for the floating cloud banks.

Run with numpy, scipy and Pillow. R stores transmittance to the sun, G stores
sky exposure, B stores the rim response, and A stores integrated opacity.
Only one sample per pixel is needed in the game.
"""
from pathlib import Path
import numpy as np
from scipy.ndimage import zoom, gaussian_filter
from PIL import Image

D, H, W = 96, 224, 576
rng = np.random.default_rng(1989)
z, y, x = np.ogrid[:D,:H,:W]
z, y, x = [a.astype('f') for a in (z, y, x)]

def bake(variant):
    volume = np.full((D,H,W), -100, dtype='f')
    def lobe(cx,cy,cz,size,stretch):
        xx = ((x-cx)/stretch)**2
        yy = (y-cy)**2
        zz = ((z-cz)*1.88)**2
        delta = size - np.sqrt(xx+yy+zz)
        np.maximum(volume, delta, out=volume)
    for j in range(13):
        u = j/12
        center = 46+u*478
        base = 146 + 7*np.sin(9*u+variant)
        peak = [.33,.64,.47,.53][variant]
        radius = 18 + 20*np.sin(np.pi*u) + [31,43,16,5][variant]*np.exp(-((u-peak)/.14)**2)
        radius *= rng.uniform(.78,1.04)
        top = base - radius*.52
        lobe(center,top,49,radius,1.26)
        for k in range(7):
            angle = rng.uniform(0,2*np.pi)
            scale = rng.uniform(.19,.46)*radius
            lobe(center + np.sin(angle)*radius*.84, top + np.cos(angle)*radius*.65,
                 45+rng.uniform(-21,19), scale,1.14)
    # Rounded erosion with successively finer eddies.
    for cell,amount in [(44,7.3),(22,4.1),(11,2.45),(6,1.34),(3,.67)]:
        grid = rng.standard_normal((D//cell+2,H//cell+2,W//cell+2),dtype='f')
        volume += zoom(grid,np.array(volume.shape)/grid.shape,order=1)*amount
    volume += .12*(135-y)
    density = np.clip((volume+4)/12,0,1)
    density *= np.clip((196-y)/33,0,1)*np.clip((W-x-6)/28,0,1)*np.clip((x-6)/28,0,1)
    density *= np.clip((y-7)/22,0,1)*np.clip(z/7,0,1)*np.clip((D-z-1)/7,0,1)
    # Integrate an oblique light path through the cloud towards its top left.
    optical = np.zeros_like(density)
    for row in range(1,H):
        optical[:,row,2:] = np.roll(optical[:,row-1,:-2],-1,axis=0)+density[:,row,2:]
        optical[-1,row,:] = 0
    sky = np.cumsum(density,axis=1)
    shade = np.exp(-.054*optical)
    exposed = np.exp(-.042*sky)
    alpha = 1-np.exp(-density*.26)
    accum = np.zeros((H,W,4),dtype='f')
    for k in range(D):
        w=alpha[k]*(1-accum[:,:,3])
        accum[:,:,0]+=w*shade[k]
        accum[:,:,1]+=w*exposed[k]
        accum[:,:,2]+=w*shade[k]**5
        accum[:,:,3]+=w
    accum = gaussian_filter(accum,(1.15,1.15,0))
    accum[:,:,:3] /= np.maximum(accum[:,:,3:],.001)
    return (np.clip(accum,0,1)*255+.5).astype('uint8')

if __name__=='__main__':
    atlas=np.concatenate([bake(i) for i in range(4)])
    dest=Path(__file__).parents[1]/'godot/art/cloud_light.png'
    Image.fromarray(atlas).save(dest)
    print(dest)
