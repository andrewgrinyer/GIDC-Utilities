import numpy as np
from PIL import Image
im=Image.open('before-photo.jpg').convert('RGB')
# casing outer corners give the true verticals; use the slab corners to rectify
Q=[(251,110),(873,102),(862,1497),(338,1502)]
# target rectangle: keep the slab size, centred
W,H=600,1395; x0=(1200-W)//2+20; y0=105
R=[(x0,y0),(x0+W,y0),(x0+W,y0+H),(x0,y0+H)]
def coeffs(dst,src):
    A=[];B=[]
    for (x,y),(u,v) in zip(dst,src):
        A+= [[x,y,1,0,0,0,-u*x,-u*y],[0,0,0,x,y,1,-v*x,-v*y]]; B+=[u,v]
    return np.linalg.solve(np.array(A,float),np.array(B,float))
c=coeffs(R,Q)
out=im.transform(im.size,Image.PERSPECTIVE,c,Image.BICUBIC)
out.save('straight_full.jpg',quality=95)
out.resize((600,800)).save('straight_small.jpg')
print(R)
