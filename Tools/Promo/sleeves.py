from pathlib import Path
import cv2
import numpy as np
from PIL import Image, ImageDraw, ImageFont

root = Path('.build/art')
root.mkdir(exist_ok=True,parents=True)
rng = np.random.default_rng(123)
cv2.setNumThreads(3)

def grain(h,w,sx,sy):
    return cv2.resize(rng.normal(size=(sy,sx)).astype('f'),(w,h),interpolation=cv2.INTER_CUBIC)

def ocean(n):
    # A low sun, several headlands and a band of specular glints on the waves.
    y,x = np.mgrid[:n,:n].astype('f')/n
    colors = [[12,24,41],[68,87,110],[226,137,107],[255,182,115],[51,62,79],[19,45,64],[6,13,26]]
    stops = [0,.22,.44,.549,.551,.72,1.]
    rgb = np.stack([np.interp(y,stops,c) for c in zip(*colors)],2).astype('f')
    rgb += (grain(n,n,3,34)*4+grain(n,n,9,120)*2)[:,:,None]
    d = np.hypot(x-.5,y-.466)
    rgb += np.exp(-d*9)[:,:,None]*[98,64,15]
    rgb[d<.069]=[255,241,195]
    for i in range(4):
        edge = .56 - (.21+.014*i)*np.maximum(abs(x-.51)*2-.28,0)**(1+i*.45)+.021*i
        edge += (grain(1,n,16,1)*.016+grain(1,n,70,1)*.003+grain(1,n,250,1)*.001)
        rgb[(y>edge)&(y<.551+i*.012)]=[[172,100,83],[105,72,75],[56,55,69],[20,36,49]][i]
    waves = .48*grain(n,n,34,n//2)+.29*grain(n,n,100,n)+.4*grain(n,n,11,122)
    water = y>.55
    glow = np.exp(-((x-.5)/(.035+.28*(y-.55).clip(0)))**2)
    glitter = (np.maximum(0,waves+.14)*glow*2.1).clip(0,1)*np.exp(-3*(y-.55))
    rgb[water]+=waves[water,None]*12+glitter[water,None]*[345,169,65]
    rgb += rng.normal(0,4,(n,n,1))
    return Image.fromarray(rgb.clip(0,255).astype('uint8'))

def sleeve(i):
    if i==8:
        art=ocean(2048)
        art.save('.build/sea.png')
        return art.resize((800,800),Image.Resampling.LANCZOS)
    n=800
    y,x=np.mgrid[:n,:n].astype('f')/n
    a,b,c=[[20,20,25],[245,226,194],[
        [228,88,37],[99,143,164],[242,201,91],[234,84,69],[89,139,121],[60,101,186],[32,137,159],[173,91,68],
        None,[198,59,35],[82,112,100],[163,132,191],[229,160,59],[135,156,69],[74,91,139],[232,188,158]][i]]
    if i%3==1:a,b=b,a
    u,v=x-.5,y-.5
    r=np.hypot(u,v)
    if i%5==0:
        k=(y+.25*np.sin(x*4+i)+.2*grain(n,n,5,4))
        m=(k*8%1)*.42
        f=np.where(k>.45,.95-k*.55,.1)
    elif i%5==1:
        k=(y+.16*np.cos(5*x+i)+.085*grain(n,n,4,4))
        m=(.6-k)*1.6
        f=(k-.52)*3
    elif i%5==2:
        k=np.hypot(u*1.6,v+np.sin(u*6)*.32)
        m=(np.cos(k*135)+1)*.5*(k<.66)
        f=(r<.304)*1.
    elif i%5==3:
        m=(((x-y)*16%1)<.45)*.8*(r<.42)
        f=(np.hypot(u+.12,v-.17)<.2)*1.
    else:
        f=(np.cos((u+v)*5)+1)*.5
        m=(np.sin(x*17+y*11+i)>.14)*.96
    rgb=a+(np.subtract(c,a))*f.clip(0,1)[:,:,None]
    rgb+=(b-rgb)*m.clip(0,1)[:,:,None]
    rgb+=rng.normal(0,7,(n,n,1))
    im=Image.fromarray(rgb.clip(0,255).astype('uint8'))
    draw=ImageDraw.Draw(im)
    name="Afterglow Mist Orbit Radio Coast Stardust Below South Tide Gravity Peaks Prism Wind Gardens Rain Nocturne".split()[i]
    font=ImageFont.truetype('/System/Library/Fonts/Supplemental/Didot.ttc' if i%2 else '/System/Library/Fonts/HelveticaNeue.ttc', [106,86,126,98][i%4])
    draw.text((400,[118,650,400][i%3]),name,anchor='mm',font=font,fill=tuple(b))
    return im

if __name__=='__main__':
    for i in range(16):
        sleeve(i).save(root/f'{i}.jpg',quality=96)

