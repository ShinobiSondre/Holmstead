# A lute, plucked: Karplus-Strong with paired strings (a lute's courses are
# two strings tuned together), pluck-position colouring and a small wooden body.
import numpy as np
from scipy.signal import lfilter
SR=44100
def _string(f, n, g, exc):
    P=SR/f; N=int(np.floor(P-0.6)); d=P-0.5-N; C=(1-d)/(1+d)
    a=np.zeros(N+3); a[0]=1; a[1]=C
    a[N]-=g/2*C; a[N+1]-=g/2*(1+C); a[N+2]-=g/2
    x=np.zeros(n); x[:len(exc)]=exc[:n]
    return lfilter([1,C],a,x)
def biquad_peak(f0,gain_db,q):
    A=10**(gain_db/40); w=2*np.pi*f0/SR; al=np.sin(w)/(2*q)
    b=[1+al*A,-2*np.cos(w),1-al*A]; a=[1+al/A,-2*np.cos(w),1-al/A]
    return np.array(b)/a[0],np.array(a)/a[0]
BODY=[biquad_peak(105,4,1.2),biquad_peak(230,3.5,1.5),biquad_peak(520,2,2.0),biquad_peak(3200,-5,0.7)]
def pluck(midi, vel, dur, rng):
    f=440*2**((midi-69)/12)
    t60=np.interp(midi,[40,60,84],[3.2,2.2,1.1])
    n=int((dur+0.25+0.2)*SR); n=min(n,int((t60+0.3)*SR))
    g=10**(-3/(f*t60))
    P=int(SR/f); L=max(P,8)
    exc=rng.uniform(-1,1,L)
    # brighter for harder plucks
    k=np.interp(vel,[30,110],[0.86,0.66])
    exc=lfilter([1-k],[1,-k],lfilter([1-k],[1,-k],exc))
    exc-=exc.mean(); exc/=max(np.abs(exc).max(),1e-9)
    # pluck near the bridge: comb notch
    pp=max(1,int(L*0.13)); exc=exc-np.concatenate([np.zeros(pp),exc[:-pp]])
    s=_string(f,n,g,exc)+0.8*_string(f*2**(rng.uniform(2,5)/1200),n,g,exc*rng.uniform(.85,1))
    # let go: damp after the note's length
    rel=int(dur*SR)+int(0.06*SR)
    if rel<n:
        env=np.ones(n); m=min(n-rel,int(0.12*SR)); env[rel:rel+m]=np.linspace(1,0,m); env[rel+m:]=0; s*=env
    return s*(vel/127)**1.4
def body(x):
    for b,a in BODY: x=lfilter(b,a,x)
    return x
def reverb(x, seconds=1.9, mix=0.22, rng=None):
    rng=rng or np.random.default_rng(3)
    n=int(seconds*SR); t=np.arange(n)/SR
    irL=rng.standard_normal(n)*np.exp(-6.9*t/seconds); irR=rng.standard_normal(n)*np.exp(-6.9*t/seconds)
    irL=lfilter([0.3],[1,-0.7],irL); irR=lfilter([0.3],[1,-0.7],irR)
    from scipy.signal import fftconvolve
    wl=fftconvolve(x[:,0],irL)[:len(x)]; wr=fftconvolve(x[:,1],irR)[:len(x)]
    w=np.stack([wl,wr],1); w*=np.sqrt((x**2).mean())/max(np.sqrt((w**2).mean()),1e-9)
    return x*(1-mix)+w*mix
