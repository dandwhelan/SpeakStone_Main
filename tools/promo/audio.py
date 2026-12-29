# Soundtrack: synthesised music (original), voices from the add-on, whooshes and callout ticks.
import numpy as np,wave
from scipy.signal import butter,sosfilt,fftconvolve
from build_scenes import V,CL,pcm
sr=48000; rng=np.random.default_rng(4)
def lp(x,f,t='low'): return sosfilt(butter(2,f,t,fs=sr,output='sos'),x)
hz=lambda m:440*2**((m-69)/12)
def pluck(m,d=2.2,v=1):
    N=int(sr*d);T=sr/hz(m);t=np.arange(N)/sr;x=np.zeros(N)
    for k in range(1,9): x+=np.sin(2*np.pi*hz(m)*k*(1+.0002*k*k)*t+rng.random()*6)/k**1.3*np.exp(-t*(1.7+k*.9))*abs(np.sin(np.pi*k*.21))
    return x*np.minimum(1,t/.003)*v
def pad(ms,d):
    N=int(sr*(d+1.2));t=np.arange(N)/sr;x=np.zeros(N)
    for m in ms:
        for dt in(-.06,.05): 
            f=hz(m+dt)
            for k in range(1,7): x+=np.sin(2*np.pi*f*k*t+rng.random()*6)/k**1.7
    return lp(x,900)*np.minimum(1,t/.9)*np.clip((d+1.2-t)/1.2,0,1)
def drum(v=1):
    t=np.arange(int(sr*.9))/sr;return v*(np.sin(2*np.pi*(52*t+3.2*(1-np.exp(-t*28))))*np.exp(-t*6)+.12*lp(rng.normal(size=len(t)),700)*np.exp(-t*30))
def whoosh():
    t=np.arange(int(sr*.8))/sr;return lp(lp(rng.normal(size=len(t)),2600),350,'high')*np.sin(np.pi*t/.8)**3
def add(b,x,t,g):
    i=int(t*sr)
    if i<0:x=x[-i:];i=0
    n=min(len(x),len(b)-i)
    if n>0:b[i:i+n]+=x[:n]*g
CH=[(50,[62,65,69]),(46,[62,65,70]),(41,[60,65,69]),(48,[60,64,67]),(50,[62,65,69]),(43,[62,67,70]),(46,[62,65,70]),(45,[61,64,69])]
for name,v in V.items():
    L=sum(s['dur'] for s in v['scenes']);N=int(L*sr);mus=np.zeros(N);sfx=np.zeros(N);vo=np.zeros(N);bar=3.0;nb=int(np.ceil(L/bar))
    for b in range(nb):
        r,c=CH[b%8] if b<nb-1 else CH[0];t=b*bar;add(mus,pad([r,r+12]+c,bar),t,.05)
        for j,m in enumerate([c[0],c[1],c[2],c[0]+12,c[2],c[1]+12,c[2],c[1]]): add(mus,pluck(m+(12 if b%4==3 else 0),v=.8+.2*(j%2==0)),t+j*bar/8+rng.normal()*.006,.16)
        if b>0: add(mus,drum(),t,.42);add(mus,drum(.6),t+1.5,.36);add(mus,drum(.35),t+2.625,.3)
    t0=0
    for i,s in enumerate(v['scenes']):
        if i: add(sfx,whoosh(),t0-.4,.5)
        if s['type']=='hook':
            for l in s['lines'][1:]: add(sfx,whoosh(),t0+l[0]-.4,.4)
        for it in s.get('items',[]): add(sfx,pluck(86,.8),t0+it['t'],.13)
        if s['type']=='end': add(sfx,drum(),t0+.05,.6);[add(sfx,pluck(m,3),t0+.1+k*.06,.18) for k,m in enumerate([62,69,74,78,81])]
        if 'clip' in s:
            x=pcm(CL[s['clip']])[int(s['vin']*sr):int(s['vend']*sr)].astype(float);f=int(.03*sr);x[:f]*=np.linspace(0,1,f);x[-f:]*=np.linspace(1,0,f)
            a=x[np.abs(x)>.02];x*=.13/np.sqrt((a**2).mean());add(vo,x,t0+s['vat'],1)
        t0+=s['dur']
    e=fftconvolve((np.abs(vo)>.004).astype(float),np.hanning(int(.7*sr)),'same')
    duck=1-.68*np.clip(e/(.25*e.max()+1e-9),0,1)
    ir=rng.normal(size=(2,int(1.8*sr)))*np.exp(-np.arange(int(1.8*sr))/sr*3.2);ir/=np.sqrt((ir**2).sum(1,keepdims=True))
    out=[]
    for ch in ir:
        wet=lp(fftconvolve(mus,ch)[:N],3500);m=(mus*.8+wet*.45)*duck;out.append(m*.55+sfx*.35+fftconvolve(sfx,ch)[:N]*.12+vo+fftconvolve(vo,ch)[:N]*.035)
    o=np.array(out);f=int(1.2*sr);o[:,-f:]*=np.linspace(1,0,f);o=np.tanh(o*1.1)*.9
    w=wave.open(f'{name}.wav','wb');w.setnchannels(2);w.setsampwidth(2);w.setframerate(sr);w.writeframes((o.T*32000).astype('<i2').tobytes());w.close();print(name,L)
