"""Original 144 BPM score. The dry eight-bar excerpt doubles as an input fixture."""
import numpy as np, wave, os
os.makedirs('.build/film',exist_ok=True)
sr=48000; beat=20000; pi=np.pi
rng=np.random.default_rng(955)
def score(movie,live=False):
    bars=12 if movie else 8
    x=np.zeros((bars*4*beat,2))
    def put(at,w,pan=0):
        start=int(at*beat);n=min(len(w),len(x)-start)
        if n<=0:return
        x[start:start+n]+=w[:n,None]*np.sqrt([1-pan,1+pan])
    def time(sec):return np.arange(int(sr*sec))/sr
    def hz(i):return 46.2493*2**(i/12)
    for bar in range(bars):
        base=bar*4
        root=[0,0,3,-2,0,7,3,-2,0,0,-5,0][bar]
        # Bell reflections
        for at,n in [(0,36),(1.5,43),(2.75,39),(3.5,50)]:
            if movie and bar==11:continue
            t=time(1.27);p=2*pi*hz(n+root)*t
            y=(np.sin(p)+.42*np.sin(p*2.001)+.18*np.sin(p*3.99))*np.exp(-5*t)*np.minimum(1,t*260)
            for j in range(4):put(base+at+j*.75,y*.092*.42**j,(-1)**j*(.24+at*.074))
        if movie and bar in (0,11):continue
        for at,dur,up in ([(0,1.42,0),(1.75,.47,0),(2.75,.93,1)] if bar%2 else [(0,1.86,0),(2.5,.55,0),(3.25,.75,-1)]):
            t=time(dur*beat/sr);f=hz(root)*(1+up*.4*np.clip(t/t[-1]*3-2,0,1))
            p=2*pi*(np.cumsum(f)/sr+1.32*(1-np.exp(-83*t)))
            e=np.minimum(1,t*550)*np.minimum(1,(t[-1]-t)*32)
            side=([-0.94,0.93,-0.74][[0,1.75,2.75].index(at)] if bar%2 else [.92,-.9,.84][[0,2.5,3.25].index(at)]) if live and 1<=bar<4 else 0
            put(base+at,.61*e*np.tanh(1.75*np.sin(p)+.25*np.sin(2*p))*np.exp(-2.94*t),side)
            put(base+at,.27*np.sin(2*pi*100*t)*np.exp(-52*t))
        for at in [2,3.75] if bar%2 else [2]:
            t=time(.18);snap=rng.normal(size=len(t));snap=np.diff(snap,prepend=0)
            put(base+at,(.079*snap*np.exp(-t*22)+.26*np.sin(2*pi*196*t)*np.exp(-t*33))*(1 if at==2 else .33))
        for at in [0,.5,1,1.25,1.5,2,2.5,3,3.5,3.667,3.833]:
            t=time(.068);h=np.diff(rng.normal(size=len(t)),prepend=0)
            put(base+at,h*np.exp(-t*94)*(.031 if at%1==0 else .018),rng.uniform(-.52,.52))
    if movie:
        for at in [4,10,14,19,23,27,31,34,42]:
            t=time(.52);n=rng.normal(size=len(t))
            a=np.sin(pi*t/t[-1])**3
            w=(np.convolve(n,np.ones(19)/19,'same')*.19+np.sin(2*pi*(97*t+369*t*t))*.034)*a
            put(at-1,w,-.41);put(at-.94,w*.6,.47)
        # vinyl stutter, then a rising pitch contour and final sub impact
        i=23*beat
        for j in range(0 if live else 6):x[i+j*5000:i+(j+1)*5000]=x[i-5000:i]*np.hanning(5000)[:,None]**.3
        t=time(1.39);put(42,.57*np.sin(2*pi*(44*t+2*(1-np.exp(-30*t))))*np.exp(-3*t))
        x[-sr:]*=np.linspace(1,0,sr)[:,None]
    y=np.tanh(x*1.62)*.86
    y[:480]*=np.linspace(0,1,480)[:,None];y[-480:]*=np.linspace(1,0,480)[:,None]
    if live:return y
    with wave.open('.build/film/music.wav' if movie else 'media/Beat.wav','wb') as f:
        f.setparams((2,2,sr,0,'NONE',''));f.writeframes((y*32767).astype('<i2').tobytes())
if __name__=='__main__':score(True);score(False)
