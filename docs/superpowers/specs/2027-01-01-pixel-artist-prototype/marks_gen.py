import numpy as np, json
from PIL import Image
d=np.asarray(Image.open('b_adventurer/face_d.png')).astype(float)
P=dict(eyeA=(187,403),eyeA0=(154,405),eyeA1=(212,402),eyeB=(355,399),eyeB0=(320,400),eyeB1=(384,401),
 browA0=(122,380),browA1=(235,385),browB0=(300,388),browB1=(410,372),mouth0=(207,578),mouth1=(333,575),nose=(270,470))
o={}
for k,(x,y) in P.items():
    z=(d[y,x,0]-64+(d[y,x,1]-64)/191)/191*10; o[k]=[(x+.5-400)*.34/800,.80-(y+.5-400)*.34/800,3-z]
json.dump(o,open('b_adventurer/marks.json','w')); print(o['eyeA'],o['mouth0'])
