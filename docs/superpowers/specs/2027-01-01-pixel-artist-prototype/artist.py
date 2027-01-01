"""Throwaway spike: redraw sprites from G-buffers, rule by rule."""
import numpy as np, json, sys, os
OUT=os.environ.get("OUT","outer"); BLACK=os.environ.get("INK")=="black"; GEN="GEN" in os.environ; THICK=int(os.environ.get("THICK","1")); LIT="LIT" in os.environ; CUSTOM=os.environ.get("CUSTOM"); DET=float(os.environ.get("DET","1")); PREC=float(os.environ.get("PREC","1")); LINES=float(os.environ.get("LINES","1")); FR=[int(q) for q in os.environ.get("FRAMES","0,1,2,3,4,5,6,7").split(",")]
from PIL import Image
from scipy import ndimage as nd
K={36:8,64:8,96:8,256:4}
# tones, min region px, texture-relief weight, label vote sigma (cells)
CFG={36:dict(t=2,minr=3,rel=0.0,sig=.55,ao=.25),64:dict(t=3,minr=4,rel=.5,sig=.5,ao=.3),
     96:dict(t=3,minr=5,rel=.9,sig=.5,ao=.35),256:dict(t=5,minr=9,rel=1.6,sig=.55,ao=.4)}
L=np.array([-.55,.62,.56]); L/=np.linalg.norm(L)
def lin(c): return np.where(c<=.04045,c/12.92,((c+.055)/1.055)**2.4)
def gam(c): c=np.clip(c,0,1); return np.where(c<=.0031308,c*12.92,1.055*c**(1/2.4)-.055)
M1=np.array([[.4122214708,.5363325363,.0514459929],[.2119034982,.6806995451,.1073969566],[.0883024619,.2817188376,.6299787005]])
M2=np.array([[.2104542553,.7936177850,-.0040720468],[1.9779984951,-2.4285922050,.4505937099],[.0259040371,.7827717662,-.8086757660]])
def lab(rgb): return np.cbrt(lin(rgb)@M1.T)@M2.T
def unlab(o): return gam(((o@np.linalg.inv(M2).T)**3)@np.linalg.inv(M1).T)
W=np.array([.75,2.2,2.2]) # color distance: hue matters more than lightness
def load(d,n,i,c): return np.asarray(Image.open(f'{d}/{n}_{i:02d}_{c}.png').convert('RGBA')).astype(np.float32)
def zones(d,count=None):
    count=count or int(round(8+12*PREC))
    """Diverse color zones shared by every frame and size (weighted farthest point + k-means)."""
    px=[]
    for i in range(8):
        a=load(d,96,i,'a'); m=a[...,3]>128
        b=np.stack([nd.median_filter(a[...,c],5 if PREC<.3 else 3) for c in range(3)],-1)
        px.append(b[m][::7])
    X=lab(np.concatenate(px)/255)*W
    c=[np.median(X,0)]; rng=np.random.default_rng(1); 
    for _ in range(count-1):
        D=np.min([((X-q)**2).sum(1) for q in c],0)
        th=np.quantile(D,.985); c.append(np.median(X[D>=th][:400],0))
    c=np.array(c)
    for _ in range(25):
        lb=((X[:,None]-c[None])**2).sum(2).argmin(1)
        c=np.array([np.median(X[lb==k],0) if (lb==k).any() else c[k] for k in range(len(c))])
    return c
def cells(x,n,k): return x.reshape(n,k,n,k,*x.shape[2:]).swapaxes(1,2).reshape(n,n,k*k,*x.shape[2:])
def box(x,n,k): return cells(x,n,k).mean(2)
def cleanup(ids,mask,minr,rounds=4,col=None):
    """Merge connected areas smaller than minr into the most common neighbour."""
    ids=ids.copy()
    for _ in range(rounds):
        done=True
        for v in np.unique(ids[mask]):
            cc,c=nd.label((ids==v)&mask)
            if not c: continue
            sz=nd.sum_labels(np.ones_like(cc),cc,range(1,c+1))
            sl=nd.find_objects(cc)
            for j in np.nonzero(sz<minr)[0]:
                y,x=sl[j]; w=(slice(max(y.start-1,0),y.stop+1),slice(max(x.start-1,0),x.stop+1))
                r=cc[w]==j+1; ring=nd.binary_dilation(r)&~r&mask[w]
                if ring.any():
                    u,q=np.unique(ids[w][ring],return_counts=True)
                    if col is not None and DET>0 and sz[j]>=2 and np.linalg.norm(col[v]-col[u[q.argmax()]])>.20-.08*DET: continue
                    ids[w][r]=u[q.argmax()]; done=False
        if done: break
    return ids
def ramp(base,t,skin):
    """Hue shifted ramp, dark to light: cool shadows, warm lights. Entry 0 is the line color."""
    Lb,a,b=base; out=[]
    if Lb<.38: Lb+=.05; a*=.85; b*=.9
    pos=np.linspace(-1,1,t) if t>2 else np.array([-.9,.25])
    for p in pos:
        l=Lb*(1+((.21 if skin else .30) if p<0 else (.10 if skin else .17))*p)+(.02*p)
        s=1+(.12 if p<0 else -.12)*abs(p)
        h=np.array([a,b])*s+(np.array([-.004 if skin else .004,-.016])*-p if p<0 else np.array([0,.012])*p)
        out.append([min(l,.97),*h])
    Lb=max(Lb,.0)
    line=[max(Lb*(.46 if skin else .42),.15),a*.75+(.006 if skin else .004),b*.55-.006]
    return np.array([line]+out)
UNIT=1.9/.9
def draw(d,n,i,zc,bases,marks):
    if GEN and marks: EYES[n]=eye_layout([marks])   # turntable: every view is its own stretch
    k=K[n]; C=dict(CFG[n]); H=n*k
    C['sig']*=1-.45*PREC; C['rel']*=1+.5*DET; C['t']={2:2+(PREC>=1.3),3:3+(PREC>=.5),5:5+2*(PREC>=1)}[C['t']]
    a=load(d,n,i,'a'); N=load(d,n,i,'n'); D=load(d,n,i,'d')
    m=a[...,3]>128
    nrm=(N[...,:3]/255-.625)/.375; nrm/=np.maximum(np.linalg.norm(nrm,axis=2,keepdims=True),1e-6)
    z=(D[...,0]-64+(D[...,1]-64)/191)/191*10; part=np.rint((D[...,2]-64)/8).astype(int); part[~m]=0
    fingers=(part>=12)&(not GEN); hands=fingers|(part==3)|(part==4)
    if n<256: part=np.where(fingers,np.where(part<17,3,4),part)
    o=lab(a[...,:3]/255)
    hz=((o[:,:,None]*W-zc)**2).sum(3).argmin(2); hz[~m]=-1
    head=part==1; skinids=np.nonzero(SKIN)[0]; hc=np.bincount(np.maximum(hz[head],0),minlength=len(zc)); hc[skinids]=0
    if marks:
        up=head&(np.arange(H)[:,None]<min(marks['browA0'][1],marks['browB0'][1],marks['browA1'][1],marks['browB1'][1])*k-k*.5)
        h2=np.bincount(np.maximum(hz[up],0),minlength=len(zc)); h2[skinids]=0; hc=h2 if h2.any() else hc
    hair=hc.argmax()
    dark2=np.linalg.norm(bases-bases[hair],axis=1)<np.min([np.linalg.norm(bases-bases[q],axis=1) for q in skinids],0) if len(skinids) else np.zeros(len(zc),bool)
    if n<256 and (not GEN or marks):
        # dark pixels below the brows belong to the face, not to the hair
        sk=int(skinids[np.bincount(hz[head],minlength=len(zc))[skinids].argmax()])
        hz[head&~np.isin(hz,skinids)&~dark2[np.maximum(hz,0)]]=sk; hz[head&dark2[np.maximum(hz,0)]]=hair
        hz[head&np.isin(hz,skinids)]=sk
    beard=None
    if n==256 and marks:
        sk=int(skinids[np.bincount(hz[head],minlength=len(zc))[skinids].argmax()])
        ey=(marks['eyeA'][1]+marks['eyeB'][1])/2; my=(marks['mouth0'][1]+marks['mouth1'][1])/2
        low=np.arange(H)[:,None]>((ey+my)/2+.5)*k
        face=head&low
        # stubble: face texture clearly darker than skin, below the nose
        st=face&(o[...,0]<bases[sk,0]-(.07-.02*PREC))&(o[...,0]>bases[hair,0]+.03)
        hz[face&(o[...,0]>bases[hair,0]+.03)]=sk
        beard=box(nd.gaussian_filter(st.astype(np.float32),k*.6),n,k)>.42
    # 1. silhouette: smoothed coverage gives clean curves, thin limbs survive with a lower threshold
    cov=box(nd.gaussian_filter(m.astype(np.float32),k*(.42-.16*PREC)),n,k)
    if n==256 and not GEN:   # keep the gaps between fingers open
        hn=box(nd.gaussian_filter(hands.astype(np.float32),k*1.5),n,k)>.15
        cov=np.where(hn,box(m.astype(np.float32),n,k),cov)
    thin=box((np.isin(part,(3,4,5,6))&(not GEN)).astype(np.float32),n,k)
    mask=cov>np.where(thin>.15,.40,.5)
    cc,c=nd.label(mask,np.ones((3,3)))
    if c>1:
        sz=nd.sum_labels(mask,cc,range(1,c+1)); mask&=np.isin(cc,np.nonzero(sz>=6)[0]+1)
    mask=nd.binary_fill_holes(mask) if n<=36 else mask
    # 2. zones: each pixel votes for a part, then for one zone within that part
    def vote(src,vals,w=None):
        v=[box(nd.gaussian_filter((src==q).astype(np.float32)*(1 if w is None else w),k*C['sig']),n,k) for q in vals]
        return np.array(vals)[np.argmax(v,0)]
    groups=[p for p in np.unique(part) if p>0]
    P=vote(part,groups); P=cleanup(P,mask,3 if n==256 else C['minr'])
    Z=np.zeros((n,n),int)
    for p in np.unique(P[mask]):
        q=(part==p); s=P==p
        C['sig'],old=(.32 if p==1 and n==256 else C['sig']),C['sig']
        Z[s]=vote(np.where(q,hz,-1),list(range(len(zc))))[s]; C['sig']=old
    for p in np.unique(P[mask]): 
        s=(P==p)&mask; Z[s]=cleanup(Z,s,2 if p==1 and n==256 else C['minr'],col=bases)[s]
    # 3. light: geometry normals, smoothed per part, plus depth occlusion and a little cloth relief
    sh=nrm@L
    zz=np.where(m,z,np.nan); fill=np.where(m,z,0)
    def blur(x,s,ms): 
        return nd.gaussian_filter(x*ms,s)/np.maximum(nd.gaussian_filter(ms.astype(np.float32),s),1e-3)
    far=blur(fill,n*k*.022,m); occ=np.clip((fill-far)/.10,0,1)
    S=np.zeros((n,n),np.float32)
    rel=o[...,0]-np.where(m,np.take(bases[:,0],np.maximum(hz,0)),0)
    for p in np.unique(P[mask]):
        q=(part==p)&m; s=P==p
        v=blur(sh,k*(.9 if n<256 else 1.3)*(1-.55*PREC),q)-C['ao']*blur(occ,k*.8,q)+C['rel']*(1.7 if p==1 else 1)*blur(np.clip(rel,-.15,.15),k*(.5-.1*DET),q)
        S[s]=box(v,n,k)[s]
    t=C['t']
    th={2:[.33],3:[.18,.72],4:[.05,.38,.76],5:[-.02,.26,.56,.84],7:[-.10,.10,.30,.50,.70,.90]}[t]
    T=np.digitize(S,th)
    for p in np.unique(P[mask]):
        for zid in np.unique(Z[(P==p)&mask]):
            s=(P==p)&(Z==zid)&mask; T[s]=cleanup(T,s,max(2,int(round((C['minr']-1)*(1-.65*DET)))))[s]
    # 4. color
    R=np.array([ramp(b,t,sk) for b,sk in zip(bases,SKIN)])
    out=R[Z,T+1]
    if beard is not None:
        bm=cleanup(beard.astype(int),mask&(P==1),8).astype(bool)&mask&(P==1)
        mix=(bases[sk]*.42+bases[hair]*.58)*np.array([1,.8,.9]); BR=ramp(mix,t,True)
        out[bm]=BR[np.clip(T+1,1,t)][bm]
    if DET>0 and n>=64:
        pal=R.reshape(-1,3); cellc=np.stack([box(nd.gaussian_filter(np.where(m,o[...,c],0),k*.3),n,k)/np.maximum(cov,.3) for c in range(3)],-1)
        shade=(R[Z,T+1][...,0]/np.maximum(bases[Z,0],.05))[...,None]*np.array([1,0,0])+np.array([0,1,1]); near_=pal[(((cellc*shade)[:,:,None]-pal)**2*np.array([1,2,2])).sum(3).argmin(2)]
        oo=np.where(m[...,None],o,0); w=np.maximum(nd.gaussian_filter(m.astype(np.float32),k*.35),1e-3)
        fine=nd.gaussian_filter(oo[...,0],k*.35)/w; w2=np.maximum(nd.gaussian_filter(m.astype(np.float32),k*2.2),1e-3); wide=nd.gaussian_filter(oo[...,0],k*2.2)/w2
        df=box(np.where(m,fine-wide,0),n,k)
        inner=nd.binary_erosion(mask)
        flat=np.abs(nd.gaussian_filter(df,1.2))
        noise=np.sqrt(np.maximum(nd.uniform_filter(df**2,9),0))           # busy cloth raises its own threshold
        th_=np.maximum(.085-.035*DET,noise*(1.9-.5*DET))
        for sign in(-1,1):
            mk_=inner&(sign*df>th_)&~((P==1)&bool(marks))
            # keep only the crest, so a stroke is 1 px wide
            v_=sign*df; h=(v_>=np.roll(v_,1,1))&(v_>=np.roll(v_,-1,1)); vv=(v_>=np.roll(v_,1,0))&(v_>=np.roll(v_,-1,0)); mk_&=h|vv
            lc,c=nd.label(mk_,np.ones((3,3)))
            if not c: continue
            sz=nd.sum_labels(mk_,lc,range(1,c+1)); pk=nd.maximum(v_,lc,range(1,c+1))
            ok=np.nonzero((sz>=3)|(np.array(pk)>.16))[0]+1; mk_&=np.isin(lc,ok)
            strong=mk_&(v_>.15)
            if sign<0:
                T2=np.maximum(T-2,0); dk_=R[Z,T2+1]; pick=np.where((near_[...,:1]<dk_[...,:1]+.03),near_,dk_); out[mk_]=pick[mk_]; out[strong&(near_[...,0]>.45)]=R[Z,0][strong&(near_[...,0]>.45)]
            else:
                T2=np.minimum(T+2,t-1); out[mk_]=R[Z,T2+1][mk_]; top=R[:,t]+np.array([.07,0,0]); top[:,0]=np.minimum(top[:,0],.98); out[strong]=top[Z][strong]
    # 5. inner lines on the far side of real depth steps
    zd=np.array([0.0]); cd=cells(np.where(m,z,np.nan),n,k)
    with np.errstate(all='ignore'):
        import warnings; warnings.simplefilter('ignore'); zd=np.nanmedian(cd,2)
    zd=np.where(np.isnan(zd),99,zd); step=.075 if n>64 else .10
    line=np.zeros((n,n),bool)
    for dy,dx in((0,1),(0,-1),(1,0),(-1,0)):
        nb=np.roll(zd,(dy,dx),(0,1)); nm=np.roll(mask,(dy,dx),(0,1)); np_=np.roll(P,(dy,dx),(0,1)); nz=np.roll(Z,(dy,dx),(0,1))
        line|=mask&nm&(zd-nb>step)&((np_!=P)|(nz!=Z)|(zd-nb>step*1.6))
    if OUT=='full':
        # every shape gets its own line: body parts and color zones, drawn on the farther (or darker) side
        for dy,dx in((0,1),(0,-1),(1,0),(-1,0)):
            nb=np.roll(zd,(dy,dx),(0,1)); nm=np.roll(mask,(dy,dx),(0,1)); nP=np.roll(P,(dy,dx),(0,1)); nZ=np.roll(Z,(dy,dx),(0,1))
            line|=mask&nm&(nP!=P)&(zd-nb>.03)
            if n>=96: line|=mask&nm&(nP==P)&(nZ!=Z)&(P!=1)&(np.abs(bases[Z,0]-bases[nZ,0])>.1+.12*DET)&(bases[Z,0]<bases[nZ,0])
    line&=mask&~((P>=12)&(np.minimum(P,99)>=12)&False)
    fl=np.zeros((n,n),bool)
    if n==256:   # one soft line between neighbouring fingers
        for dy,dx in((0,1),(1,0)):
            nP=np.roll(P,(dy,dx),(0,1)); nm=np.roll(mask,(dy,dx),(0,1))
            fl|=mask&nm&(nP!=P)&(P>=12)&(nP>=12)&((P<17)==(nP<17))&(not GEN)
        line&=~fl
    if OUT=='none': line[:]=False
    # level changes of the surface: small depth steps and concave folds
    soft_=np.zeros((n,n),bool); lev_=None; px=UNIT/n
    if OUT=='full' and LINES>0 and n>=64:
        px=UNIT/n; free=mask&~((P==1)&bool(marks))&~((P>=12)&(not GEN))&(P!=(3 if not GEN else -1))&(P!=(4 if not GEN else -1))
        def hyst(v,hi,lo,minlen):
            lc,c=nd.label(v>lo,np.ones((3,3)))
            if not c: return np.zeros_like(mask)
            pk=np.array(nd.maximum(v,lc,range(1,c+1))); sz=nd.sum_labels(v>lo,lc,range(1,c+1))
            return np.isin(lc,np.nonzero((pk>hi)&(sz>=minlen))[0]+1)
        # depth step beyond the slope of the surface, on the far side
        st=np.zeros((n,n))
        for dy,dx in((0,1),(0,-1),(1,0),(-1,0)):
            nb=np.roll(zd,(dy,dx),(0,1)); op=np.roll(zd,(-dy,-dx),(0,1)); nm=np.roll(mask,(dy,dx),(0,1)); om=np.roll(mask,(-dy,-dx),(0,1))
            slope=np.where(om,np.abs(op-zd),0); st=np.maximum(st,np.where(mask&nm,zd-nb-1.2*slope,0))
        step=hyst(np.where(free,st,0),1.5*px/LINES,.75*px/LINES,4)
        # concave fold: the normals turn towards each other
        g=m.astype(np.float32); gw=np.maximum(nd.gaussian_filter(g,k*.6),1e-3)
        nx_,ny_=(nd.gaussian_filter(np.where(m,nrm[...,c],0),k*.6)/gw for c in(0,1))
        conc=-(np.gradient(nx_,axis=1)-np.gradient(ny_,axis=0))*k; conc[~nd.binary_erosion(m,iterations=k)]=0
        cv=box(conc,n,k); H_=(cv>=np.roll(cv,1,1))&(cv>np.roll(cv,-1,1)); V_=(cv>=np.roll(cv,1,0))&(cv>np.roll(cv,-1,0))
        fold=hyst(np.where(free&(H_|V_),cv,0),.26/LINES,.13/LINES,4 if n>96 else 3) if n>=96 else np.zeros((n,n),bool)
        # border between clearly different colors, also when equally bright; never eats thin stripes
        colr=np.zeros((n,n),bool); wf=np.array([1,1.3,1.3])
        solid=np.zeros((n,n),bool)
        from scipy.cluster.hierarchy import linkage,fcluster
        fam=fcluster(linkage(bases*np.array([.3,1.3,1.3]),'complete'),.12,'distance'); F=fam[Z]   # color families: shades of one hue together
        hue=lambda a_,b_:np.linalg.norm((a_-b_)[...,1:]*1.3,axis=-1)
        for q in np.unique(F[mask]): zq=(F==q)&mask; solid|=nd.binary_opening(zq,np.ones((3,3)))
        for dy,dx in((0,1),(0,-1),(1,0),(-1,0)):
            nm=np.roll(mask,(dy,dx),(0,1)); nZ=np.roll(Z,(dy,dx),(0,1))
            differ=(hue(bases[Z],bases[nZ])>.085/LINES)|(np.abs(bases[Z,0]-bases[nZ,0])>.32/LINES)
            colr|=free&nm&solid&(F!=fam[nZ])&differ&(bases[Z,0]<=bases[nZ,0])
        if n<96: colr[:]=False
        lc,c=nd.label(colr,np.ones((3,3)))
        if c: colr&=np.isin(lc,np.nonzero(nd.sum_labels(colr,lc,range(1,c+1))>=5)[0]+1)
        strong_=(step&(st>1.5*px/LINES))|(fold&(cv>.36/LINES))|colr
        soft_=(step|fold)&~strong_&~line; lev_=step; line|=strong_&free
    lc,c=nd.label(line,np.ones((3,3)))
    if c: 
        sz=nd.sum_labels(line,lc,range(1,c+1)); line&=np.isin(lc,np.nonzero(sz>=(2 if n<=36 else 3))[0]+1)
    ink=np.array([.13,0,0])
    out[line]=ink if BLACK else (R[Z,0][line] if n>36 or OUT=='full' else (R[Z,0]*.6+R[Z,1]*.4)[line])
    # weak level change: darker tone, always visible against its surroundings
    sc=R[Z,np.maximum(T-1,0)].copy(); base_=R[Z,T+1]; sc[...,0]=np.minimum(sc[...,0],base_[...,0]-.085); sc[...,0]=np.maximum(sc[...,0],.10); out[soft_]=sc[soft_]
    # thin light on the near side of the step, so both levels read apart
    if lev_ is not None:
        rim=np.zeros((n,n),bool)
        for dy,dx in((0,1),(0,-1),(1,0),(-1,0)):
            l2=np.roll(lev_,(-dy,-dx),(0,1)); z2=np.roll(zd,(-dy,-dx),(0,1)); rim|=l2&(z2-zd>.8*px)
        rim&=mask&~line&~soft_&~((P==1)&bool(marks))&(T<t-1); out[rim]=R[Z,np.minimum(T+2,t)][rim]
    out[fl]=(R[Z,0]*.6+R[Z,1]*.4)[fl]
    # 6. face: strokes placed on the head landmarks
    def vis(q): 
        x,y,dz=q; X,Y=int(x*k),int(y*k)
        if not(0<=X<H and 0<=Y<H): return False
        return m[Y,X] and z[Y,X]>dz-.05 and part[Y,X]==1
    dark=np.array([.20,.012,.008]); white=np.array([.93,.0,.012])
    def put(x,y,c):
        if 0<=x<n and 0<=y<n and mask[y,x]: out[y,x]=c
    if marks and n<256:
        skinz=int(np.nonzero(SKIN)[0][0]); SR=R[skinz]
        fc=lambda q:(int(np.floor(q[0])),int(np.floor(q[1])))
        # one eye layout for the whole animation: which eye is near, and the pixel gap between them
        near,far,gap=EYES[n]; side=1 if near=='B' else -1
        nx,ny=fc(marks['eye'+near]); fx=nx-side*gap
        head=lambda X,Y:0<=X<n and 0<=Y<n and mask[Y,X] and P[Y,X]==1
        for _ in range(2):   # the far eye needs one skin pixel before the outline: move the pair, never drop an eye
            if not(head(fx,ny) and head(fx-side,ny)): nx+=side; fx+=side
        if n<256 and vis(marks['eye'+near]) and vis(marks['eye'+far]): CHECK.append((n,i,bool(head(fx,ny) and head(fx-side,ny) and abs(nx-fx)>1)))
        if n<96:   # skin between and beside the eyes, so fringe or outline never merges with them
            for X in(fx-side,fx+side): put(X,ny,SR[2])
        hgt=1 if n==36 or abs(marks['eye'+near+'0'][0]-marks['eye'+near+'1'][0])<1.3 else 2
        seen=[]
        for X,e in((nx,near),(fx,far)):
            if not vis(marks['eye'+e]): continue
            seen.append(X)
            for q in range(hgt): put(X,ny+q,dark if q==0 or n<96 else np.array([.34,.045,.04]))
            put(X,ny-1,SR[2 if n>36 else 1]) if n>36 else None
        wide=np.mean([abs(marks[f'eye{q}0'][0]-marks[f'eye{q}1'][0]) for q in 'AB'])
        if n==96 and nx in seen and wide>1.7:
            for q in(0,1): put(nx+side,ny+q,white)
        if n>=64:
            yb=ny-(1 if n==64 else 2); lid=R[hair,0]
            if nx in seen:
                for X in range(0,2 if n==64 else 3): put(nx+side*X,yb,lid)
            if fx in seen: put(fx,yb,lid)
        if 64<=n:
            a0,a1=marks['mouth0'],marks['mouth1']; mid=[(a0[q]+a1[q])/2 for q in range(3)]
            xs=sorted((a0[0],a1[0])); y=int(round(mid[1]))
            if vis(mid) or True:
                for X in range(int(np.ceil(xs[0])),int(np.floor(xs[1]))+1): 
                    if P[min(y,n-1),min(X,n-1)]==1: put(X,y,np.array([.42,.075,.045]))
    if marks and n==256:
        # the real features of the model: same shape and place, reduced to a few face colors
        w=np.maximum(box(m.astype(np.float32),n,k),1e-3)
        av=np.stack([box(np.where(m,o[...,c],0),n,k)/w for c in range(3)],-1)
        g=(w>.5).astype(np.float32); gw=np.maximum(nd.gaussian_filter(g,1.3),1e-3)
        soft=np.stack([nd.gaussian_filter(av[...,c]*g,1.3)/gw for c in range(3)],-1); sharp=av+SHARP*(av-soft)
        sharp[...,0]=np.minimum(sharp[...,0],np.maximum(av[...,0],bases[sk,0]))
        yy,xx=np.mgrid[0:n,0:n]; area=np.zeros((n,n),bool); seen=0; good=0
        for e in 'AB':
            if not vis(marks['eye'+e]): continue
            q=[marks[g+e+j] for g,j in(('eye','0'),('eye','1'),('brow','0'),('brow','1'))]
            x0,x1=min(v[0] for v in q)-1.2,max(v[0] for v in q)+1.2; y0=min(v[1] for v in q)-1.6; y1=max(q[0][1],q[1][1])+2.2
            bx=(xx+.5>x0)&(xx+.5<x1)&(yy+.5>y0)&(yy+.5<y1); area|=bx; seen+=1
            ex,ey=int(marks['eye'+e][0]),int(marks['eye'+e][1]); good+=sharp[ey-1:ey+2,ex-1:ex+2,0].min()<bases[sk,0]-.15
        eyes_=area.copy(); a0,a1=marks['mouth0'],marks['mouth1']
        if vis([(a0[q]+a1[q])/2 for q in range(3)]) or vis(a0) or vis(a1):
            area|=(xx+.5>min(a0[0],a1[0])-.6)&(xx+.5<max(a0[0],a1[0])+.6)&(yy+.5>min(a0[1],a1[1])-1.6)&(yy+.5<max(a0[1],a1[1])+2)
        area&=mask&(P==1)
        WF=np.array([1,1.6,1.6])
        snap=lambda pal:pal[(((sharp[:,:,None]-pal)*WF)**2).sum(3).argmin(2)]
        feat=np.where(eyes_[...,None],snap(FACE[0]),snap(FACE[1]))
        # eye white: clearly less colored than skin, inside the real eye opening only
        ch=np.hypot(av[...,1],av[...,2]); opening=np.zeros((n,n),bool)
        for e in 'AB':
            if vis(marks['eye'+e]):
                e0,e1=marks[f'eye{e}0'],marks[f'eye{e}1']; opening|=(xx+.5>min(e0[0],e1[0])-.3)&(xx+.5<max(e0[0],e1[0])+.3)&(np.abs(yy+.5-marks['eye'+e][1])<1.6)
        wh=opening&(ch<.62*np.hypot(*bases[sk,1:]))&(av[...,0]>bases[sk,0]-.17); feat[wh]=FACE[0][FACE[0][:,0].argmax()]
        near_skin=~wh&(np.linalg.norm((sharp-bases[sk])*np.array([1,1.6,1.6]),axis=2)<np.where(eyes_,.05,.03))
        lit=R[sk][T+1][...,0]/bases[sk,0]; feat[...,0]*=np.clip(lit,.82,1.06)     # same light steps as the skin
        use=area&~near_skin; out[use]=feat[use]
        CHECK.append((n,i,seen==2 and good==2))
    # 7. outer line: colored with the dark tone of the zone it touches, not plain black
    full=np.zeros((n,n,4)); full[...,:3]=unlab(out); full[...,3]=mask
    ring=nd.binary_dilation(mask)&~mask
    for _ in range(THICK-1): ring|=nd.binary_dilation(ring|mask)&~mask
    idx=nd.distance_transform_edt(~mask,return_indices=True)[1]
    rc=unlab(R[:,0]*np.array([.80,1,1]))
    zz=Z[idx[0],idx[1]]
    if OUT!='none':
        full[ring,:3]=unlab(ink) if BLACK else rc[zz[ring]]; full[ring,3]=1
        if LIT:   # lighter line where the light hits
            lit=ring&(T[idx[0],idx[1]]==t-1)&(idx[0]>=np.arange(n)[:,None])&(idx[1]>=np.arange(n)[None]); full[lit,:3]=unlab(R[:,1])[zz[lit]]
        if CUSTOM: full[ring,:3]=np.array([int(CUSTOM[q:q+2],16)/255 for q in(0,2,4)])
    return Image.fromarray((np.clip(full,0,1)*255+.5).astype(np.uint8))
SKIN=None; FACE=None; SHARP=float(os.environ.get('SHARP','.7')); EYES={}; CHECK=[]
def eye_layout(frames):
    w={e:np.mean([abs(m[f'eye{e}1'][0]-m[f'eye{e}0'][0]) for m in frames]) for e in 'AB'}
    near=max(w,key=w.get); sep=np.mean([abs(m['eyeA'][0]-m['eyeB'][0]) for m in frames])
    return near,'AB'.replace(near,''),max(2,int(sep))
def main(d,tag):
    global SKIN
    zc=zones(d if GEN else 'buf'); bases=zc/W
    SKIN=(bases[:,0]>.6)&(np.hypot(bases[:,1],bases[:,2])>.075)&(bases[:,1]>.035)
    if GEN:
        SKIN[:]=False; mk=json.load(open(f'{d}/256.json')); got=[]
        for i,q in enumerate(mk):   # skin = the zone around the face points, whatever its color
            a=load(d,256,i,'a'); D=load(d,256,i,'d')
            for name in('nose',):
                x,y,dz=q[name]; X,Y=int(x*4),int(y*4); z=(D[Y,X,0]-64+(D[Y,X,1]-64)/191)/191*10
                if abs(z-dz)<.02: got.append(lab(a[Y-4:Y+5,X-4:X+5,:3].reshape(-1,3)/255).mean(0))
        if got:
            sk=np.mean(got,0); ds=np.linalg.norm((bases-sk)*np.array([.6,1.5,1.5]),axis=1); SKIN[(ds<.06)|(ds==ds.min())]=True
    print('zones',[('#%02x%02x%02x'%tuple((unlab(b)*255).astype(int)),bool(s)) for b,s in zip(bases,SKIN)])
    global FACE
    mk=json.load(open(f'{d}/256.json')) if not (len(sys.argv)>3 and sys.argv[3]!='256') else []
    px=[[],[]]
    for i,q in enumerate(mk):
        if not q: break
        a=load(d,256,i,'a'); D=load(d,256,i,'d'); z=(D[...,0]-64+(D[...,1]-64)/191)/191*10
        for w_,g in((0,('eyeA0','eyeA1','browA0','browA1')),(0,('eyeB0','eyeB1','browB0','browB1')),(1,('mouth0','mouth1'))):
            c=np.array([q[j] for j in g]); X,Y=int(c[:,0].mean()*4),int(c[:,1].mean()*4)
            if abs(z[Y,X]-c[:,2].mean())>.04: continue
            x0,x1=int(c[:,0].min()*4-3),int(c[:,0].max()*4+4); y0,y1=int(c[:,1].min()*4-4),int(c[:,1].max()*4+7)
            t_=a[y0:y1,x0:x1]; px[w_].append(lab(t_[t_[...,3]>128][:,:3]/255))
    def small_palette(parts,count):
        X=np.concatenate(parts); c=[np.median(X,0)]
        for _ in range(count-1):
            D_=np.min([((X-q)**2).sum(1) for q in c],0); c.append(np.median(X[D_>=np.quantile(D_,.992)],0))
        c=np.array(c)
        for _ in range(15):
            lb=((X[:,None]-c[None])**2).sum(2).argmin(1); c=np.array([X[lb==q].mean(0) if (lb==q).any() else c[q] for q in range(len(c))])
        return c
    if px[0] and px[1]: FACE=(small_palette(px[0],9),small_palette(px[1],5))
    for n in ([int(sys.argv[3])] if len(sys.argv)>3 else K):
        mk=json.load(open(f'{d}/{n}.json')) or [None]*8; EYES[n]=eye_layout(mk) if mk[0] else None; fr=[draw(d,n,i,zc,bases,mk[i]) if i in FR else Image.new('RGBA',(n,n)) for i in range(8)]
        print(tag,n,'frames with two separate eyes:',sum(c[2] for c in CHECK if c[0]==n),'/',len(fr))
        cols={tuple(p) for f in fr for p in np.asarray(f).reshape(-1,4) if p[3]}
        print(n,'colors',len(cols))
        new=Image.new('RGBA',(n*8,n)); old=new.copy()
        for i,f in enumerate(fr): new.paste(f,(i*n,0)); old.paste(Image.open(f'{d}/{n}_{i:02d}_base.png'),(i*n,0))
        new.save(f'{tag}_{n}_new.png'); old.save(f'{tag}_{n}_old.png')
        z={36:12,64:8,96:6,256:3}[n]; q=4 if n<256 else 2
        o=Image.new('RGBA',(n*q,n*2),(112,120,130,255)); o.alpha_composite(old.crop((0,0,n*q,n))); o.alpha_composite(new.crop((0,0,n*q,n)),(0,n))
        o.resize((o.width*z,o.height*z),0).save(f'{tag}_{n}_cmp.png')
main(*sys.argv[1:3])
