import numpy as np, json, sys
from PIL import Image
N=512
Y,X=np.mgrid[0:N,0:N]/N
import os.path
OUT=os.path.join(os.path.dirname(os.path.abspath(__file__)),'png')
import os; os.makedirs(OUT,exist_ok=True)
def noise(octaves=4, base=2, seed=0, ax=1.0, ay=1.0):
    r=np.random.default_rng(seed); v=np.zeros((N,N))
    for o in range(octaves):
        f=base*2**o
        for _ in range(3):
            fx=int(r.integers(-f,f+1)*ax); fy=int(r.integers(-f,f+1)*ay); ph=r.uniform(0,6.283)
            v+=np.sin(2*np.pi*(fx*X+fy*Y)+ph)/(2**o)
    return (v-v.min())/(v.max()-v.min()+1e-9)
def cellsP(pts):
    d=np.full((N,N),9.0); d2=np.full((N,N),9.0); idx=np.zeros((N,N),int)
    for i,(px,py) in enumerate(pts):
        dx=np.abs(X-px); dx=np.minimum(dx,1-dx); dy=np.abs(Y-py); dy=np.minimum(dy,1-dy)
        dd=np.sqrt(dx*dx+dy*dy)
        m=dd<d; d2=np.where(m,d,np.minimum(d2,dd)); d[m]=dd[m]; idx[m]=i
    return d,d2,idx
def cells(k,seed): return cellsP(np.random.default_rng(seed).random((k,2)))
def edges(idx,w):
    e=(idx!=np.roll(idx,1,0))|(idx!=np.roll(idx,1,1))
    for _ in range(w): e=e|np.roll(e,1,0)|np.roll(e,1,1)|np.roll(e,-1,0)|np.roll(e,-1,1)
    return e.astype(float)
def blocks(a,b):
    bx=(X*N//b).astype(int); by=(Y*N//b).astype(int)
    return a[np.clip(by*b+b//2,0,N-1), np.clip(bx*b+b//2,0,N-1)]
def tones(layers):
    out=np.zeros((N,N))
    for mask,t in layers: out=np.where(mask,t,out)
    return out
P={}
def add(group,name,alpha):
    key=name.replace(' ','')
    a=(np.clip(alpha,0,1)*255).astype(np.uint8)
    img=np.zeros((N,N,4),np.uint8); img[...,:3]=255; img[...,3]=a
    Image.fromarray(img,'RGBA').save(f'{OUT}/Pattern_{key}.png')
    P[key]={'name':name,'group':group}
# ---------- basic ----------
add('basic','Stripes',((X*6)%1<0.33))
add('basic','Checker',(((X*8).astype(int)+(Y*8).astype(int))%2))
# ---------- 15 animal ----------
w=noise(3,2,1)
add('animal','Zebra',np.sin(2*np.pi*(6*X+1.2*(w-0.5)))>0.15)
s=np.sin(2*np.pi*(8*X+1.6*(noise(4,2,2)-0.5)))
add('animal','Tiger',(s>0.55)*(noise(3,3,9)>0.3))
d,_,_=cells(60,3); n=noise(3,4,4)
add('animal','Leopard',(d>0.022+0.01*n)&(d<0.045+0.01*n))
d,_,_=cells(110,5)
add('animal','Cheetah',d<0.018+0.008*noise(3,4,6))
d,_,_=cells(40,7); n=noise(3,4,8)
add('animal','Jaguar',((d>0.03+0.01*n)&(d<0.055+0.01*n))|(d<0.01))
_,_,idx=cells(45,10)
add('animal','Giraffe',1-edges(idx,4))
add('animal','Snake',(np.abs(np.sin(np.pi*(8*X+8*Y)))+np.abs(np.sin(np.pi*(8*X-8*Y))))<0.6)
d,d2,_=cells(25,11); n=noise(3,3,12)
add('animal','Python',tones([((d2-d)<0.012+0.01*n,1.0),(d<0.03+0.02*n,0.6)]))
gx=(X*8)%1; gy=(Y*6+0.5*((X*8).astype(int)%2))%1
add('animal','Crocodile',(gx<0.08)|(gy<0.1))
d,_,_=cells(22,13)
add('animal','Dalmatian',d<0.03+0.015*noise(3,3,14))
add('animal','Cow',noise(3,1,15)>0.62)
# fish scales: rows of circles, upper arc edges
pts=[]
for r in range(16):
    for c in range(8):
        pts.append(((c+0.5*(r%2))/8%1, r/16))
d,_,idx=cellsP(pts)
add('animal','Fish Scales',(d>0.055)&(d<0.068))
# turtle shell: hex lattice outlines
pts=[]
for r in range(6):
    for c in range(4):
        pts.append(((c+0.5*(r%2))/4%1, r/6))
_,_,idx=cellsP(pts)
add('animal','Turtle Shell',tones([(edges(idx,5)>0,1.0),(noise(3,4,16)>0.7,0.35)]))
d,_,_=cells(70,17)
add('animal','Hyena',np.clip(1-(d/0.03),0,1)**0.7)
add('animal','Okapi',np.sin(2*np.pi*(14*Y+0.8*(noise(3,2,18,ay=0.3)-0.5)))>0.3)
# ---------- 35 camo ----------
def woodland(seed,t1=0.62,t2=0.6,base=2,oc=4):
    n1=noise(oc,base,seed); n2=noise(oc,base,seed+1); n3=noise(oc,base,seed+2)
    return tones([(n3>0.7,0.3),(n2>t2,0.6),(n1>t1,1.0)])
add('camo','Woodland',woodland(100))
add('camo','Woodland Dense',woodland(110,0.55,0.52))
add('camo','Woodland Light',woodland(120,0.7,0.68))
add('camo','Jungle',woodland(130,0.6,0.58,3,5))
add('camo','Forest Blob',woodland(140,0.6,0.6,1,3))
def multicam(seed,k=1.0):
    a=noise(5,3,seed); b=noise(5,3,seed+1); c=noise(5,4,seed+2)
    return tones([(c>0.6,0.4*k),(b>0.63,0.7*k),(a>0.66,1.0)])
add('camo','Multicam',multicam(200))
add('camo','Multicam Soft',multicam(210,0.6))
add('camo','Multicam Bold',tones([(noise(4,2,221)>0.55,0.5),(noise(4,2,222)>0.6,1.0)]))
def digital(seed,b,t=0.6):
    return blocks(woodland(seed,t,t-0.02),b)
add('camo','Digital',digital(300,16))
add('camo','Digital Fine',digital(310,8))
add('camo','Digital Bold',digital(320,32))
add('camo','Digital Arctic',blocks(tones([(noise(3,2,331)>0.68,0.5),(noise(3,2,332)>0.72,1.0)]),12))
_,_,idx=cellsP([(((c+0.5*(r%2))/16)%1, r/16) for r in range(16) for c in range(16)])
hx=woodland(340)
cent=np.array([hx[int(r/16*N)%N, int(((c+0.5*(r%2))/16)%1*N)%N] for r in range(16) for c in range(16)])
add('camo','Hex Digital',cent[idx])
add('camo','Tiger Stripe Camo',tones([(np.sin(2*np.pi*(10*Y+2*(noise(4,2,350)-0.5)))>0.5,1.0),(noise(3,2,351)>0.6,0.5)]))
add('camo','Tiger Stripe Bold',tones([(np.sin(2*np.pi*(6*Y+2*(noise(4,2,360)-0.5)))>0.3,1.0)]))
def splinter(seed,k=6):
    r=np.random.default_rng(seed); v=np.zeros((N,N),int)
    for i in range(k):
        a,b=r.integers(-3,4,2); 
        if a==0 and b==0: a=1
        v+=(np.sin(2*np.pi*(a*X+b*Y)+r.uniform(0,6.3))>0).astype(int)
    return v
v=splinter(400); add('camo','Splinter',tones([(v%3==1,0.5),(v%3==2,1.0)]))
v=splinter(410,9); add('camo','Splinter Shards',tones([(v%4==1,0.35),(v%4==2,0.7),(v%4==3,1.0)]))
add('camo','Brushstroke',tones([(noise(4,2,420,ax=0.3,ay=1.5)>0.62,1.0),(noise(4,2,421,ax=0.3,ay=1.5)>0.62,0.55)]))
add('camo','Brushstroke Wide',tones([(noise(3,1,430,ax=0.5,ay=2)>0.58,1.0),(noise(3,1,431,ax=0.5,ay=2)>0.6,0.5)]))
add('camo','Lizard',tones([(noise(3,2,440,ax=0.2,ay=3)>0.66,1.0),(noise(3,2,441)>0.6,0.35)]))
add('camo','Lizard Wide',tones([(noise(3,2,450,ax=0.25,ay=2)>0.6,1.0),(noise(3,2,451)>0.62,0.4)]))
def fleck(seed,k,r0):
    d1,_,_=cells(k,seed); d2,_,_=cells(k,seed+1); d3,_,_=cells(k,seed+2)
    return tones([(d3<r0,0.3),(d2<r0,0.6),(d1<r0,1.0)])
add('camo','Flecktarn',fleck(460,160,0.02))
add('camo','Flecktarn Dense',fleck(470,260,0.02))
rain=((X*48)%1<0.3)&(noise(3,3,480,ax=1,ay=0.5)>0.5)&((Y*12+(X*48).astype(int)*0.37)%1<0.55)
add('camo','Rain',tones([(noise(3,2,481)>0.62,0.4),(rain,1.0)]))
rain=((X*64)%1<0.35)&(noise(3,3,490)>0.4)&((Y*16+(X*64).astype(int)*0.37)%1<0.6)
add('camo','Rain Dense',tones([(noise(3,2,491)>0.6,0.4),(rain,1.0)]))
d,_,_=cells(90,500); d2,_,_=cells(140,501)
add('camo','Chocolate Chip',tones([(noise(3,1,502)>0.55,0.35),(d<0.016,1.0),(d2<0.009,0.6)]))
add('camo','Desert Storm',tones([(noise(3,1,510)>0.6,0.35),(noise(4,2,511)>0.64,0.7)]))
bxs=blocks(noise(2,2,520),48); bys=blocks(noise(2,2,521),24)
add('camo','Urban Blocks',tones([(bxs>0.55,0.5),(bys>0.6,1.0)]))
v=splinter(530,5); add('camo','Urban Shatter',tones([(v%3==0,0.25),(v%3==1,0.6),(v%3==2,1.0)]))
add('camo','Arctic',tones([(noise(4,2,540)>0.72,0.45),(noise(4,2,541)>0.78,0.8)]))
d,_,_=cells(200,550)
add('camo','Arctic Speckle',tones([(noise(3,2,552)>0.7,0.3),(d<0.008,0.8)]))
add('camo','Swamp',woodland(560,0.58,0.55,2,3)*0.9+0.1*(noise(5,6,563)>0.7))
_,_,idx=cells(70,570)
add('camo','Puzzle',np.array([0,0.4,0.75,1.0])[idx%4])
add('camo','Cloud',noise(4,1,580)**1.6)
_,_,idx=cells(14,590)
ang=np.random.default_rng(591).integers(-4,5,(14,2))
st=np.zeros((N,N))
for i in range(14):
    a,b=ang[i]; 
    if a==0 and b==0: a=2
    m=idx==i; st[m]=(np.sin(2*np.pi*(a*2*X+b*2*Y))>0)[m]
add('camo','Dazzle',st)
add('camo','Zigzag',(np.sin(2*np.pi*(10*Y+np.abs(((X*8)%1)-0.5)*1.2)))>0)
add('camo','Stealth Grid',tones([(((X*16)%1<0.08)|((Y*16)%1<0.08),0.6),(noise(3,2,600)>0.62,1.0)]))
add('camo','Night Ops',tones([(noise(4,2,610)>0.5,0.5),(noise(4,3,611)>0.62,1.0)]))
#g={'basic':0,'animal':0,'camo':0}
#for k,v in P.items(): g[v['group']]+=1
#print(g)
json.dump(P,open('/tmp/patgen/list.json','w'),indent=0)
_,_,idx=cells(30,700)
add('basic','Cel Shade',tones([(np.array([0,0.35,0,0.2])[idx%4]>0,np.array([0,0.35,0,0.2])[idx%4]),(edges(idx,2)>0,1.0)]))
json.dump(P,open('/tmp/patgen/list.json','w'),indent=0)
