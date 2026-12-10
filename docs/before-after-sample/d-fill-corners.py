import numpy as np
from PIL import Image, ImageFilter
exec(open('/tmp/up/rect.py').read().split("out=im.transform")[0])
white=Image.new('L',im.size,255)
m=white.transform(im.size,Image.PERSPECTIVE,tuple(c),Image.BILINEAR).filter(ImageFilter.MinFilter(5))
valid=np.asarray(m)>250
Hh,Ww=valid.shape
idx=np.where(valid,np.arange(Ww)[None,:],-1)
left=np.maximum.accumulate(idx,axis=1)             # nearest valid to the left
idx2=np.where(valid,np.arange(Ww)[None,:],Ww)
right=np.minimum.accumulate(idx2[:,::-1],axis=1)[:,::-1]
src=np.where(left>=0,left,right); src=np.clip(src,0,Ww-1)
# columns where nothing valid in row: use vertical nearest later (rare)
for f in ['before','after']:
    a=np.asarray(Image.open(f'/tmp/up/{f}.jpg').convert('RGB'))
    rows=np.arange(Hh)[:,None]
    filled=a[rows,src]
    soft=np.asarray(Image.fromarray(filled).filter(ImageFilter.GaussianBlur(6)))
    out=np.where(valid[...,None],a,soft)
    Image.fromarray(out.astype(np.uint8)).crop((110,90,1350,1830)).save(f'/tmp/up/{f}_c.jpg',quality=93)
