# Re-cuts the mascot from the original pictures (flat navy background) and writes
# every picture the app and the widgets use, framed exactly like the old ones.
import sys, os, glob, numpy as np, cv2
from PIL import Image
src='D:/Vivekanand/designs/devi/'; repo='D:/jarvis/'; out=sys.argv[1]
raw_of={'Calm':1,'Happy':2,'Think':3,'Oops':5,'Sleep':4}

def matte(rgb):
    f=rgb.astype(np.float32)
    border=np.concatenate([f[:40].reshape(-1,3),f[:, :40].reshape(-1,3),f[:300,-40:].reshape(-1,3)])
    bg=np.median(border,0)
    # The background is not perfectly flat: follow it with a heavy blur of the keyed area.
    d=np.sqrt(((f-bg)**2).sum(-1))
    near=(d<26).astype(np.uint8)
    n,lab=cv2.connectedComponents(near,connectivity=4)
    edge=np.unique(np.concatenate([lab[0],lab[-1],lab[:,0],lab[:,-1]]))
    # Pockets of background shut in by a stray hair count too: flat navy, not hair.
    flat_px=np.bincount(lab[d<10],minlength=n)
    pockets=np.nonzero(flat_px>=60)[0]
    back=np.isin(lab,np.union1d(edge[edge>0],pockets[pockets>0]))
    # Local background colour, spread inwards from the keyed area.
    sure=(back&(d<9)).astype(np.float32)
    w=cv2.blur(sure,(121,121))
    local=np.stack([cv2.blur(f[...,c]*sure,(121,121)) for c in range(3)],-1)/np.maximum(w,1e-3)[...,None]
    local=np.where(w[...,None]>0.02,local,bg)
    d=np.sqrt(((f-local)**2).sum(-1))
    # Soft only in a thin band beside the background; solid everywhere else, so hair
    # lit blue by the rim light is never mistaken for background.
    band=cv2.dilate(back.astype(np.uint8),cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(13,13)))>0
    alpha=np.ones(d.shape,np.float32)
    ramp=np.clip((d-20)/(58-20),0,1)
    alpha[band]=ramp[band]
    alpha[back]=0
    # Drop anything not joined to the figure (the generator's sparkle mark).
    solid=(alpha>0.5).astype(np.uint8)
    n,lab,stats,_=cv2.connectedComponentsWithStats(solid,connectivity=8)
    main=1+np.argmax(stats[1:,cv2.CC_STAT_AREA])
    keep=cv2.dilate((lab==main).astype(np.uint8),cv2.getStructuringElement(cv2.MORPH_ELLIPSE,(41,41)))>0
    alpha[~keep]=0
    # Take the background's colour out of the soft edge.
    a=alpha[...,None]
    fg=np.where(a>0.02,(f-(1-a)*local)/np.maximum(a,0.02),f)
    fg=np.clip(fg,0,255)
    return fg,alpha,bg

def flat(im,bg):
    a=np.array(im.convert('RGBA')).astype(np.float32); al=a[...,3:]/255
    return (a[...,:3]*al+bg*(1-al)).astype(np.uint8)
def gray(x): return cv2.cvtColor(x,cv2.COLOR_RGB2GRAY).astype(np.float32)

def locate(old,rgb,bg):
    """Scale and offset that place the old picture inside the original."""
    t=gray(flat(old,bg)); h,w=t.shape; m=int(w*0.15); tc=t[m:h-m,m:w-m]
    def score(s):
        r=gray(cv2.resize(rgb,None,fx=s,fy=s,interpolation=cv2.INTER_AREA))
        if r.shape[0]<tc.shape[0] or r.shape[1]<tc.shape[1]: return (-1,None)
        res=cv2.matchTemplate(r,tc,cv2.TM_CCOEFF_NORMED); _,v,_,loc=cv2.minMaxLoc(res); return (v,loc)
    full=w/rgb.shape[1]
    cands=list(np.geomspace(full*0.95,full*2.6,70))
    best=max(((score(s),s) for s in cands),key=lambda x:x[0][0])
    s0=best[1]
    best=max(((score(s),s) for s in np.linspace(s0*0.97,s0*1.03,31)),key=lambda x:x[0][0])
    (v,loc),s=best
    return s,loc[0]-m,loc[1]-m,v

def render(fg,alpha,s,ox,oy,size):
    pm=np.dstack([fg*alpha[...,None],alpha*255])
    small=cv2.resize(pm,None,fx=s,fy=s,interpolation=cv2.INTER_AREA)
    canvas=np.zeros((size,size,4),np.float32)
    H,W=small.shape[:2]
    x0,y0=max(ox,0),max(oy,0); x1,y1=min(ox+size,W),min(oy+size,H)
    canvas[y0-oy:y1-oy,x0-ox:x1-ox]=small[y0:y1,x0:x1]
    a=canvas[...,3:]/255
    rgb=np.where(a>0.004,canvas[...,:3]/np.maximum(a,0.004),0)
    return Image.fromarray(np.dstack([np.clip(rgb,0,255),canvas[...,3]]).round().astype(np.uint8),'RGBA')

mattes={}
def get(mood):
    if mood not in mattes:
        rgb=np.array(Image.open(src+f'raw-{raw_of[mood]}.png').convert('RGB'))
        mattes[mood]=(rgb,)+matte(rgb)
    return mattes[mood]

files=sorted(glob.glob(repo+'live/Assets.xcassets/*/*.png'))+sorted(glob.glob(repo+'app/Assets.xcassets/Mascot*/*.png'))
frames={}
for path in files:
    name=os.path.basename(path)[:-4]
    family=next(f for f in ('Mascot','Bust','Face','Tiny') if name.startswith(f)); mood=name[len(family):]
    rgb,fg,alpha,bg=get(mood)
    old=Image.open(path)
    s,ox,oy,v=locate(old,rgb,bg)
    frames.setdefault(family,{})[mood]=(s,ox,oy)
    print(f'{name:12} size {old.size[0]:4} scale {s:.4f} offset {ox:5} {oy:5} match {v:.3f}')
for path in files:
    name=os.path.basename(path)[:-4]
    family=next(f for f in ('Mascot','Bust','Face','Tiny') if name.startswith(f)); mood=name[len(family):]
    rgb,fg,alpha,bg=get(mood)
    s,ox,oy=frames[family].get('Calm',frames[family][mood])   # one framing a family, so moods do not jump
    size=Image.open(path).size[0]
    render(fg,alpha,s,ox,oy,size).save(f'{out}/{name}.png',optimize=True)
print('done')
