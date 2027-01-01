import numpy as np, re, json
from PIL import Image
t=open('buf/face.txt').read()
def xf(k):
    v=[float(x) for x in re.search(r'"%s": Transform3D\(([^)]*)\)'%k,t).group(1).split(',')]
    M=np.eye(4); M[:3,:3]=np.array(v[:9]).reshape(3,3); M[:3,3]=v[9:]; return M
C,H=xf('cam'),xf('head')
d=np.asarray(Image.open('buf/face_d.png')).astype(float)
P=dict(eyeA=(325,403),eyeA0=(284,405),eyeA1=(351,403),eyeB=(452,397),eyeB0=(427,400),eyeB1=(496,398),
 browA0=(266,366),browA1=(370,357),browB0=(412,354),browB1=(514,362),mouth0=(345,546),mouth1=(453,541),nose=(395,480))
out={}
for k,(x,y) in P.items():
    z=(d[y,x,0]-64+(d[y,x,1]-64)/191)/191*10
    p=C@np.array([(x+.5-400)*.4/800,-(y+.5-400)*.4/800,-z,1])
    out[k]=(np.linalg.inv(H)@p)[:3].tolist()
json.dump(out,open('buf/marks.json','w')); print(out['eyeA'],out['mouth0'],d[403,325])
