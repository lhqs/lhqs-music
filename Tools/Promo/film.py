"""30-second product film. Coordinates are in 1920x1080 pixels."""
import glob
import math
import subprocess
import sys
from functools import lru_cache
from pathlib import Path
import numpy as np
import cv2
from PIL import Image, ImageDraw, ImageFont

cv2.setNumThreads(5)
out=Path('../../output/promo')
out.mkdir(parents=True,exist_ok=True)
W,H=1920,1080
fps=30
zh=glob.glob('/System/Library/AssetsV2/*Font*/*/*/PingFang.ttc')[0]
latin='/System/Library/Fonts/HelveticaNeue.ttc'
cream=(248,244,234)
copper=(255,192,138)

def ease(a,b,t):
    v=min(1,max(0,(t-a)/(b-a)))
    return v*v*(3-2*v)

def blend(a,b,t):
    return cv2.addWeighted(a,1-t,b,t,0)

@lru_cache(None)
def plate(name):
    return cv2.imread('.build/'+name+'.png')

@lru_cache(None)
def typeface(s,size,index,color):
    f=ImageFont.truetype(zh if index>=0 else latin,size,index if index>=0 else 0)
    x0,y0,x1,y1=f.getbbox(s)
    im=Image.new('RGBA',(x1-x0+10,y1-y0+10))
    ImageDraw.Draw(im).text((5-x0,5-y0),s,font=f,fill=color+(255,))
    return cv2.cvtColor(np.asarray(im),cv2.COLOR_RGBA2BGRA)

def overlay(frame,im,x,y,a=1):
    if a<=0:return
    h,w=im.shape[:2]
    x,y=int(round(x-w/2)),int(round(y-h/2))
    dest=frame[y:y+h,x:x+w]
    mask=im[:,:,3:]*np.float32(a/255)
    dest[:]=dest*(1-mask)+im[:,:,:3]*mask

def title(frame,s,x,y,size,alpha=1,index=7,color=cream):
    if alpha>0:overlay(frame,typeface(s,size,index,color),x,y+22*(1-alpha),alpha)

def crop(im,x,y,scale,dx=960,dy=540):
    return cv2.warpAffine(im,np.array([[scale,0,dx-scale*x],[0,scale,dy-scale*y]]),(W,H),borderMode=cv2.BORDER_REPLICATE)

def card(bg,im,x,y,w,r=24,aspect=None):
    # Clip a floating window or a cropped detail to the camera frame.
    h=w*(aspect if aspect else im.shape[0]/im.shape[1])
    l,b=round(x-w/2),round(y-h/2)
    w,h=round(w),round(h)
    x0,y0=max(0,l),max(0,b)
    x1,y1=min(W,l+w),min(H,b+h)
    if x1<=x0 or y1<=y0:return
    scale=w/im.shape[1]
    m=np.array([[scale,0,l-x0],[0,scale,b-y0]])
    tile=cv2.warpAffine(im,m,(x1-x0,y1-y0),borderMode=cv2.BORDER_REPLICATE)
    dest=bg[y0:y1,x0:x1]
    if r:
        for xx in (0,w-r):
            for yy in (0,h-r):
                i,j=xx+l-x0,yy+b-y0
                if i<0 or j<0 or i+r>tile.shape[1] or j+r>tile.shape[0]:continue
                v,u=np.mgrid[:r,:r]
                mask=np.clip(r+.5-np.hypot(u-(0 if xx else r-1),v-(0 if yy else r-1)),0,1)[:,:,None]
                sl=np.s_[j:j+r,i:i+r]
                tile[sl]=tile[sl]*mask+dest[sl]*(1-mask)
    dest[:]=tile

sea=plate('sea')
rng=np.random.default_rng(124)
Y,X=np.mgrid[:270,:480].astype('f')
bg=np.exp(-((X-280)/161)**2-((Y-122)/103)**2)[:,:,None]*[22,39,75]+[16,13,12]
bg=cv2.resize(bg.astype('uint8'),(W,H),interpolation=cv2.INTER_CUBIC)
bg=cv2.add(bg,rng.normal(0,1.15,bg.shape).astype('int16'),dtype=cv2.CV_8U)
icon=cv2.resize(cv2.imread('.build/icon.png',-1),(238,238),interpolation=cv2.INTER_AREA)
waves=rng.random((166,160)).astype('f')*6.28
dust=rng.random((110,4))
album=plate('albums')
disc=plate('stage6')
# Match the spindle on the layer-backed turntable.
cx,cy=1280,524
dy,dx=np.mgrid[-162:163,-162:163]
mask=np.clip(159-np.hypot(dx,dy),0,1)
mask[(dx>118)&(dy<-22)&(dy>-80) & (abs(dx+dy-95)<19)]=0
mask=mask.astype('f')[:,:,None]

def tide(t):
    frame=sea.copy()
    water=frame[1134:,604:1444]
    shimmer=cv2.resize(np.sin(waves+t*4.6),(840,len(water)))
    water[:]=np.clip(water.astype('f')*(1+.16*shimmer[:,:,None]),0,255)
    return frame

def collection(t):
    q=ease(2.65,5.15,t)
    small=.583+.008*(t-5)
    z=math.exp(math.log(6.75-.14*t)*(1-q)+math.log(small)*q)
    centerx=960+q*600*small
    centery=540+q*(38-77*small)
    frame=bg.copy()
    if q>.01:
        card(frame,album,centerx-600*z,centery+77*z,2400*z,22)
    if q<1:
        size=320*z
        card(frame,tide(t),centerx,centery,size,int(19*z))
    a=ease(.16,.85,t)*(1-ease(2.37,2.92,t))
    if t<3:
        opacity=1-.62*(1-ease(2.34,3,t))*np.linspace(0,1,460,dtype='f')
        frame[620:]=(frame[620:]*opacity[:,None,None]).astype('uint8')
    title(frame,'那首歌，还在。',960,798,82,a)
    title(frame,'lhqs-music',960,910,36,a,-1)
    title(frame,'散落各处的歌，收进一个曲库。',960,89,52,ease(4.67,5.27,t))
    return frame

def find(t):
    frame=bg.copy()
    a=ease(7.5,8.12,t)
    title(frame,'只记得读音？',960,182,76,a)
    title(frame,'用拼音，找回那首歌。',960,290,43,ease(8.1,8.6,t),3,copper)
    query=['','c','ch','cha','chao','chaoxi'][sum(t>=v for v in (10,10.18,10.39,10.56,10.78))]
    im=plate('lib'+query)
    if 10.78<=t<10.96:
        im=im.copy()
        im[20:60,169:187]=im[20:60,201:219]
        query='chaox'
    w=1530+80*(t-7.5)/5
    # Move from the full list to the native search field and first result.
    zoom=ease(8.66,9.92,t)
    src=im[:,:round(2400-1460*zoom)]
    cy=660+150*(1-a)
    card(frame,src,960,cy,w,26,510/w)
    if query and t<12.4:
        x=round(960-w/2+[0,116,131,145,161,173,179][len(query)]*w/940)
        if (t<11.1 or int(t*3)%2==1):
            cv2.line(frame,(x,452),(x,499),(230,173,94),3,cv2.LINE_AA)
    return frame

def stage(t):
    if t<15:
        f=plate('stage3')
        u=ease(12.5,14.98,t)
        frame=crop(f,1280-34*u,720,.75+.024*u)
    elif t<17.5:
        frame=crop(plate('stage4'),1280,808-24*(t-15),1.38-.092*(t-15))
    elif t<20:
        frame=crop(plate('stage5'),1280,740,1.22-.08*(t-17.5))
    else:
        f=disc.copy()
        patch=f[cy-162:cy+163,cx-162:cx+163]
        rot=cv2.warpAffine(patch,cv2.getRotationMatrix2D((162,162),-27*(t-20),1),(325,325))
        patch[:]=patch*(1-mask)+rot*mask
        u=ease(20,22.6,t)
        scale=1.85*(1-u)+.77*u
        frame=crop(f,1280,524+194*u,scale,960+420*u,540)
        a=ease(21.6,22.35,t)
        title(frame,'4 种布局',490,459,80,a)
        title(frame,'12 种舞台风格',490,573,68,a)
        title(frame,'沉浸播放',490,329,37,a,7,copper)
    if t<15 or t>=20:
        for x,y,r,k in dust:
            yy=int((y*H-15*t*k)%H)
            xx=int((x*W+18*math.sin(t*k))%W)
            if 170<xx<1750:continue
            cv2.circle(frame,(xx,yy),1+int(2*r),(65,103,139),-1,cv2.LINE_AA)
    return frame

def close(t):
    frame=bg.copy()
    a=ease(24.83,25.6,t)
    overlay(frame,icon,960,349+45*(1-a),a)
    title(frame,'lhqs-music',960,566,124,ease(25,25.7,t),-1)
    title(frame,'你的 Mac，你的本地音乐库。',960,729,45,ease(25.54,26.3,t),3)
    for j in range(53):
        p=j-26
        length=2+int(34*math.exp(-(p/14)**2)*abs(math.sin(p*.4+t*3))*ease(25.6,26.6,t)*(1-ease(28,29.8,t)))
        x=960+p*8
        if a>0:cv2.line(frame,(x,880-length),(x,880+length),tuple(int(c*a) for c in (113,174,222)),3,cv2.LINE_AA)
    return frame

def render(t):
    if t<7.36:frame=collection(t)
    elif t<7.68:frame=blend(collection(t),find(t),ease(7.36,7.68,t))
    elif t<12.5:frame=find(t)
    elif t<24.65:frame=stage(t)
    elif t<25.22:frame=blend(stage(t),close(t),ease(24.65,25.22,t))
    else:frame=close(t)
    if t<.32 or t>29.4:
        frame=cv2.convertScaleAbs(frame,alpha=(.38+.62*ease(0,.32,t))*(1-ease(29.4,30,t)))
    return frame

if __name__=='__main__':
    if '--proof' in sys.argv:
        times=[1.6,3.76,6,8.4,10.25,11.9,13,16,18.6,20.1,23.8,27]
        shots=[cv2.resize(render(t),(560,315),interpolation=cv2.INTER_AREA) for t in times]
        cv2.imwrite('.build/proof.jpg',np.vstack([np.hstack(shots[i:i+3]) for i in range(0,12,3)]))
    else:
        ff=['ffmpeg','-v','error','-y','-f','rawvideo','-pix_fmt','bgr24','-s','1920x1080','-r',str(fps),'-i','-',
            '-i','.build/music.wav','-vf','scale=out_color_matrix=bt709,format=yuv420p','-colorspace','bt709',
            '-color_primaries','bt709','-color_trc','bt709','-c:v','libx264','-preset','veryfast','-crf','15',
            '-c:a','aac','-b:a','256k','-movflags','+faststart','-metadata','title=那首歌，还在。 | lhqs-music',str(out/'lhqs-music.mp4')]
        with subprocess.Popen(ff,stdin=subprocess.PIPE) as encoder:
            for i in range(fps*30):
                frame=render(i/fps)
                if i%150==0: print(i,flush=True)
                encoder.stdin.write(frame)
            encoder.stdin.close()
            if encoder.wait(): raise RuntimeError('Encoding failed')
        cv2.imwrite(str(out/'poster.jpg'),render(1.5),[cv2.IMWRITE_JPEG_QUALITY,97])

