import numpy as np
from PIL import Image
im=Image.open('/tmp/up/real_o.jpg').convert('RGB')
Q=[(242,374),(1295,454),(1253,1714),(280,1893)]
R=[(220,380),(1220,380),(1220,1740),(220,1740)]
def H(src,dst):
    A=[]
    for (x,y),(u,v) in zip(src,dst):
        A.append([x,y,1,0,0,0,-u*x,-u*y,-u]); A.append([0,0,0,x,y,1,-v*x,-v*y,-v])
    _,_,V=np.linalg.svd(np.array(A,float)); return V[-1].reshape(3,3)/V[-1][-1]
Hf=H(Q,R); Hi=np.linalg.inv(Hf)
c=(Hi.flatten()[:8])
out=im.transform(im.size,Image.PERSPECTIVE,tuple(c),Image.BICUBIC)
out.save('/tmp/up/rect.jpg',quality=95)
def f(p):
    v=Hf@np.array([p[0],p[1],1.]); return (v[0]/v[2],v[1]/v[2])
for n,p in {'mt':(816,416),'mb':(812,1799),'levL':(751,1207),'levR':(864,1211)}.items(): print(n,[round(x) for x in f(p)])
