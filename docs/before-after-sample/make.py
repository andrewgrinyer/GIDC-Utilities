import numpy as np
from PIL import Image, ImageFilter, ImageDraw
import os; SRC=os.path.join(os.path.dirname(os.path.abspath(__file__)),'before-straight.jpg')
APP='/home/user/gidc-utilities/measurement-app/'
photo=Image.open(SRC).convert('RGB')
P=np.asarray(photo).astype(np.float32)/255
H0,W0=P.shape[:2]
# slab corners in the photo: TL, TR, BR, BL
Q=np.array([(210,75),(810,75),(810,1470),(210,1470)],float)
TW,TH=720,1925   # door texture size (style image ratio 178:476)

def homog(src,dst):
    A=[]
    for (x,y),(u,v) in zip(src,dst):
        A.append([x,y,1,0,0,0,-u*x,-u*y,-u]); A.append([0,0,0,x,y,1,-v*x,-v*y,-v])
    _,_,V=np.linalg.svd(np.array(A)); return V[-1].reshape(3,3)/V[-1][-1]
R=np.array([(0,0),(TW,0),(TW,TH),(0,TH)],float)
Hpt=homog(Q,R)   # photo -> texture

# --- lighting: sample the old slab into texture space, blur away its panels
Htp=np.linalg.inv(Hpt)
yy,xx=np.mgrid[0:TH,0:TW]
pts=np.stack([xx.ravel()+.5,yy.ravel()+.5,np.ones(xx.size)])
m=Htp@pts; px=(m[0]/m[2]).reshape(TH,TW); py=(m[1]/m[2]).reshape(TH,TW)
def sample(img,x,y):
    x=np.clip(x,0,img.shape[1]-1.001); y=np.clip(y,0,img.shape[0]-1.001)
    x0=np.floor(x).astype(int); y0=np.floor(y).astype(int); fx=(x-x0)[...,None]; fy=(y-y0)[...,None]
    a=img[y0,x0];b=img[y0,x0+1];c=img[y0+1,x0];d=img[y0+1,x0+1]
    return (a*(1-fx)+b*fx)*(1-fy)+(c*(1-fx)+d*fx)*fy
old=sample(P,px,py)
oldim=Image.fromarray((old*255).astype(np.uint8))
# median then big blur removes the raised panels and the old knob, keeps the room light falloff
light=oldim.resize((TW//8,TH//8)).filter(ImageFilter.MedianFilter(9)).filter(ImageFilter.GaussianBlur(10)).resize((TW,TH),Image.BICUBIC)
L=np.asarray(light).astype(np.float32)/255
# fresh paint reads a touch brighter and less yellow than a 20 year old slab
lum=L.mean(axis=2,keepdims=True)
L=(0.8*L+0.2*lum)*1.06

# --- relief of the chosen style: 2 Panel Shaker, proportions measured from 2-panel-shaker.jpg (178 x 476)
sx=TW/178; sy=TH/476
panels=[(26*sx,26*sy,152*sx,242*sy),(26*sx,285*sy,152*sx,423*sy)]
rel=np.ones((TH,TW),np.float32)
b=int(7*sx)   # inside profile width
for (x0,y0,x1,y1) in panels:
    x0,y0,x1,y1=map(int,(x0,y0,x1,y1))
    rel[y0:y1,x0:x1]=0.985
    # shaker square inside edge: shadow on top and left inner wall (light from above), highlight bottom and right
    rel[y0:y0+b,x0:x1]=np.linspace(0.70,0.93,b)[:,None]
    rel[y0:y1,x0:x0+b]=np.minimum(rel[y0:y1,x0:x0+b],np.linspace(0.80,0.96,b)[None,:])
    rel[y1-3:y1,x0:x1]=1.05; rel[y0:y1,x1-3:x1]=1.03
    rel[y0-2:y0,x0:x1]=1.04
relim=Image.fromarray(np.clip(rel*200,0,255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.3))
rel=np.asarray(relim).astype(np.float32)/200
rng=np.random.default_rng(3)
noise=Image.fromarray((rng.normal(128,7,(TH,TW))).clip(0,255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(0.8))
grain=(np.asarray(noise).astype(np.float32)-128)/255*0.35
door=np.clip(L*rel[...,None]+grain[...,None],0,1)
# slab edge: thin darker arris all round
e=5
for sl in [(slice(0,e),slice(None)),(slice(TH-e,TH),slice(None)),(slice(None),slice(0,e)),(slice(None),slice(TW-e,TW))]:
    door[sl]*=0.9

# --- warp the new slab back into the photo
Hpt_=Hpt
yy,xx=np.mgrid[0:H0,0:W0]
pts=np.stack([xx.ravel()+.5,yy.ravel()+.5,np.ones(xx.size)])
m=Hpt_@pts; u=(m[0]/m[2]).reshape(H0,W0); v=(m[1]/m[2]).reshape(H0,W0)
inside=(u>=0)&(u<TW)&(v>=0)&(v<TH)
new=sample(door,u,v)
mask=Image.fromarray((inside*255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2))
M=(np.asarray(mask).astype(np.float32)/255)[...,None]
out=P*(1-M)+new*M
after=Image.fromarray((out*255).astype(np.uint8))

# --- handle: C - Eller Kinsler, Matte Black (fc21-elr622-kin.jpg), lever turned to point at the hinges
h=Image.open(APP+'fc21-elr622-kin.jpg').convert('RGB')
ha=np.asarray(h).astype(np.float32)
alpha=np.clip((250-ha.min(axis=2))/40,0,1)
hl=Image.fromarray(np.dstack([ha,alpha*255]).astype(np.uint8),'RGBA').transpose(Image.FLIP_LEFT_RIGHT)
hl=hl.crop(hl.getbbox())
sc=0.47; hl=hl.resize((int(hl.width*sc),int(hl.height*sc)),Image.LANCZOS)
# rosette centre sits where the old knob was (backset is the same)
cx,cy=262,850
rx,ry=int(0.33*hl.width),int(0.42*hl.height)   # rosette centre inside the flipped picture
# soft contact shadow
sh=Image.new('RGBA',after.size,(0,0,0,0))
sa=hl.split()[3].point(lambda a:int(a*0.35))
shadow=Image.new('RGBA',hl.size,(40,35,30,0)); shadow.putalpha(sa)
sh.paste(shadow,(cx-rx+6,cy-ry+8),shadow)
sh=sh.filter(ImageFilter.GaussianBlur(6))
after=Image.alpha_composite(after.convert('RGBA'),sh)
after.alpha_composite(hl,(cx-rx,cy-ry))
after=after.convert('RGB')
photo.save('/tmp/bawork/before.jpg',quality=92)
after.save('/tmp/bawork/after.jpg',quality=92)
