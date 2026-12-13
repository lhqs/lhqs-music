"""Tide, 12 bars in D major at 96 BPM."""
import numpy as np
from scipy.signal import butter, sosfilt, fftconvolve
from scipy.io.wavfile import write

sr = 48000
rng = np.random.default_rng(24)
mix = np.zeros((sr*30,2))
beat = .625
tau = 2*np.pi

def time(length):
    return np.arange(int(length*sr))/sr

def add(at,sig,pan=0):
    start=round(at*sr)
    n=min(len(sig),len(mix)-start)
    mix[start:start+n]+=sig[:n,None]*np.sqrt([1-pan,1+pan])

def note(at,midi,amp,pan=0,pad=False):
    f=440*2**((midi-69)/12)
    t=time(4.6 if pad else 3.6)
    phase=tau*t*f
    if pad:
        s=np.sin(phase*.998)+np.sin(phase*1.002)+.23*np.sin(phase*2)
        env=np.minimum(t/.65,1)*np.exp(-.34*t)*np.minimum(1,(4.6-t)/2.4)
    else:
        s=np.sin(phase+.52*np.exp(-5*t)*np.sin(2*phase))
        s+=.35*np.sin(phase*2.001)*np.exp(-2*t)+.13*np.cos(phase*3.009)*np.exp(-4*t)
        env=(1-np.exp(-t*240))*np.exp(-t*1.85)*np.minimum(1,(3.6-t)*6)
    add(at,s*amp*env,pan)

def noise(t,low,high):
    return sosfilt(butter(2,[low,high],fs=sr,btype='bandpass',output='sos'),rng.normal(size=len(t)))

chords=[[35,54,57,62,64],[31,50,54,59,62],[38,52,54,57,61],[33,52,57,59,61],
        [35,54,57,62,66],[31,50,54,57,62],[38,54,57,61,64],[33,52,57,59,61],
        [31,50,54,59,62],[33,52,57,61,64],[38,50,54,57,64],[38,54,57,62,66]]
melody=[[74,None,69,66],[71,None,69,None],[66,69,None,76],[73,None,71,69],
        [66,None,69,74],[71,69,None,66],[78,None,76,74],[73,69,71,None],
        [74,None,71,69],[76,73,71,69],[74,None,69,None],[62,None,None,None]]
for bar,ch in enumerate(chords):
    at=bar*2.5
    for j,m in enumerate(ch):
        note(at+.035*j,m,.082 if j==0 else .024,(j%3-1)*.43 if j else 0,True)
    for j,m in enumerate(melody[bar]):
        if m: note(at+j*beat,m,.165 if not j else .095,(-1)**j*.19)
    if 2<=bar<10:
        for j in range(8):
            start=at+beat*j/2
            if j%2: note(start,ch[[1,3,2,4][j//2]]+12,.042,(-1)**(j//2)*.57)
            t=time(.21)
            add(start,noise(t,6000,12500)*np.exp(-t*37)*(.033 if j%2 else .014),.3)
            if j in [0,4] or (j==7 and bar in [5,8]):
                t=time(.53)
                add(start,.36*np.sin(tau*(52*t+2.6*(1-np.exp(-38*t))))*np.exp(-9*t)*np.minimum(1,t*800))
            if j in [2,6]:
                add(start,.081*noise(t,900,6300)*np.exp(-24*t)+.04*np.sin(tau*206*t)*np.exp(-32*t),-.22)
for side in range(2):
    t=time(2.8)
    impulse=noise(t,250,6800)*np.exp(-2.4*t)*np.minimum(1,t*25)
    wet=fftconvolve(mix[:,side],impulse/np.linalg.norm(impulse))[:len(mix)]
    mix[:,side]+=.32*wet
    t=time(30)
    mix[:,side]+=.028*noise(t,300,3100)*(.18+.82*np.cos(t*.58-.63)**8)
for at in [3.3,9.2,12.5,15,17.5,20,22.5,25]:
    t=time(1.35)
    add(at-.89,.079*noise(t,130,1650)*np.exp(-((t-.81)/.26)**2))
for at in [10,10.18,10.39,10.56,10.78,10.96,12.49]:
    t=time(.1)
    add(at,.14*noise(t,400,4000)*np.exp(-110*t))
t=time(30)
mix*=np.clip(t*10,0,1)[:,None]*np.clip((30-t)/2,0,1)[:,None]
mix=np.tanh(mix*1.95)
write('.build/music.wav',sr,(mix/abs(mix).max()*27200).astype('int16'))
