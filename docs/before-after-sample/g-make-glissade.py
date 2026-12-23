import numpy as np
from PIL import Image, ImageFilter
APP='/home/user/gidc-utilities/measurement-app/'
photo=Image.open('/tmp/up/rect.jpg').convert('RGB')
P=np.asarray(photo).astype(np.float32)/255
H0,W0=P.shape[:2]
TW,TH=720,1927   # texture, 1-lite-mirror.jpg ratio 176:471
def homog(src,dst):
    A=[]
    for (x,y),(u,v) in zip(src,dst):
        A.append([x,y,1,0,0,0,-u*x,-u*y,-u]); A.append([0,0,0,x,y,1,-v*x,-v*y,-v])
    _,_,V=np.linalg.svd(np.array(A,float)); return V[-1].reshape(3,3)/V[-1][-1]
def sample(img,x,y):
    x=np.clip(x,0,img.shape[1]-1.001); y=np.clip(y,0,img.shape[0]-1.001)
    x0=np.floor(x).astype(int); y0=np.floor(y).astype(int); fx=(x-x0)[...,None]; fy=(y-y0)[...,None]
    a=img[y0,x0];b=img[y0,x0+1];c=img[y0+1,x0];d=img[y0+1,x0+1]
    return (a*(1-fx)+b*fx)*(1-fy)+(c*(1-fx)+d*fx)*fy
R=np.array([(0,0),(TW,0),(TW,TH),(0,TH)],float)
# 1 Panel Shaker, measured from 1-panel-shaker.jpg (177 x 472): panel x 26..152, y 26..421
sx=TW/176; sy=TH/471
panels=[]
GL=(int(28*sx),int(25*sy),int(151*sx),int(416*sy))
def relief():
    rel=np.ones((TH,TW),np.float32); b=int(6*sx)
    for (x0,y0,x1,y1) in panels:
        x0,y0,x1,y1=map(int,(x0,y0,x1,y1))
        rel[y0:y1,x0:x1]=0.985
        rel[y0:y0+b,x0:x1]=np.linspace(0.72,0.94,b)[:,None]
        rel[y0:y1,x0:x0+b]=np.minimum(rel[y0:y1,x0:x0+b],np.linspace(0.82,0.96,b)[None,:])
        rel[y1-3:y1,x0:x1]=1.05; rel[y0:y1,x1-3:x1]=1.03; rel[y0-2:y0,x0:x1]=1.04
    im=Image.fromarray(np.clip(rel*200,0,255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.3))
    return np.asarray(im).astype(np.float32)/200
REL=relief()
def gdl_tex():
    # Glissade Square Style 8, black aluminium frame: top insert, 3 frosted glass lites, bottom insert
    t=np.zeros((TH,TW,3),np.float32)
    BLACK=np.array([0.09,0.09,0.095]); GLASS=np.array([0.80,0.82,0.81]); INS=np.array([0.16,0.155,0.15])
    t[:]=BLACK
    fw=int(0.045*TW); ft=int(0.03*TH); fb=int(0.04*TH); dv=int(0.008*TH)
    x0,x1,y0,y1=fw,TW-fw,ft,TH-fb
    h=y1-y0; parts=[('i',0.12),('g',0.25),('g',0.25),('g',0.25),('i',0.13)]
    y=y0
    for k,f in parts:
        ye=y+int(f*h)
        a,b=y+(dv//2 if y>y0 else 0), ye-(dv//2 if ye<y1-2 else 0)
        if k=='g':
            g=np.linspace(1.0,0.93,b-a)[:,None,None]*np.linspace(0.97,1.0,x1-x0)[None,:,None]
            t[a:b,x0:x1]=GLASS*g
        else:
            t[a:b,x0:x1]=INS
        # thin divider shine
        t[a:a+2,x0:x1]*=0.85
        y=ye
    # satin highlights on the frame edges
    t[:,1:4]+=0.10; t[:,fw-3:fw]+=0.06; t[:,TW-fw:TW-fw+3]+=0.06; t[:,TW-4:TW-1]+=0.10
    rng=np.random.default_rng(5); t+=rng.normal(0,0.006,t.shape).astype(np.float32)
    img=Image.fromarray((np.clip(t,0,1)*255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.0))
    return np.asarray(img).astype(np.float32)/255

def mirror_tex():
    # soft reflection of the hallway behind the camera: ceiling, wall, dark floor, with a diagonal sheen
    gx0,gy0,gx1,gy1=GL; h=gy1-gy0; w=gx1-gx0
    y=np.linspace(0,1,h)[:,None]; x=np.linspace(0,1,w)[None,:]
    wall=np.array([0.66,0.68,0.64]); ceil=np.array([0.80,0.80,0.78]); floor=np.array([0.20,0.14,0.10])
    t=np.zeros((h,w,3),np.float32)
    t[:]=wall
    top=np.clip((0.12-y)/0.12,0,1)[...,None]; t=t*(1-top)+ceil*top
    fl=np.clip((y-0.84)/0.02,0,1)[...,None]; t=t*(1-fl)+floor*fl
    bb=np.clip(1-abs(y-0.815)/0.022,0,1)[...,None]; t=t*(1-bb)+np.array([0.86,0.86,0.83])*bb   # baseboard across the hall
    t*= (1-0.18*y)[...,None]   # a touch darker lower down
    t*= (0.92+0.08*np.cos((x-0.3)*2.0))[...,None]
    sheen=np.exp(-((x*0.8+y*0.6-0.55)/0.08)**2)*0.10 + np.exp(-((x*0.8+y*0.6-0.75)/0.04)**2)*0.06
    t=np.clip(t+sheen[...,None],0,1)
    img=Image.fromarray((t*255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(3))
    return np.asarray(img).astype(np.float32)/255
MIR=mirror_tex()

out=P.copy()
def leaf(Q):
    global out
    Q=np.array(Q,float); Hpt=homog(Q,R); Htp=np.linalg.inv(Hpt)
    yy,xx=np.mgrid[0:TH,0:TW]; pts=np.stack([xx.ravel()+.5,yy.ravel()+.5,np.ones(xx.size)])
    m=Htp@pts; old=sample(P,(m[0]/m[2]).reshape(TH,TW),(m[1]/m[2]).reshape(TH,TW))
    oi=Image.fromarray((old*255).astype(np.uint8))
    light=oi.resize((TW//8,TH//8)).filter(ImageFilter.MedianFilter(9)).filter(ImageFilter.GaussianBlur(10)).resize((TW,TH),Image.BICUBIC)
    L=np.asarray(light).astype(np.float32)/255
    # paint colour rule: the new door is the CONTRACT colour (STD White), never the old door's off white.
    # Only the room's light falloff (brightness) is kept from the photo, not its colour.
    lum=L.mean(axis=2,keepdims=True); shade=np.clip(lum/np.percentile(lum,97),0,1)
    door=gdl_tex()*(0.80+0.20*shade)
    yy,xx=np.mgrid[0:H0,0:W0]; pts=np.stack([xx.ravel()+.5,yy.ravel()+.5,np.ones(xx.size)])
    m=Hpt@pts; u=(m[0]/m[2]).reshape(H0,W0); v=(m[1]/m[2]).reshape(H0,W0)
    inside=(u>=0)&(u<TW)&(v>=0)&(v<TH)
    new=sample(door,u,v)
    M=(np.asarray(Image.fromarray((inside*255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.2))).astype(np.float32)/255)[...,None]
    out=out*(1-M)+new*M
leaf([(223,386),(748,386),(748,1756),(223,1757)])
leaf([(746,386),(1240,386),(1239,1767),(746,1770)])
after=Image.fromarray((out*255).astype(np.uint8)).convert('RGBA')
# handle: R Latitude Collins, Chrome (f10-bwe622-uld.jpg)
h=Image.open(APP+'f10-bwe622-uld.jpg').convert('RGB'); ha=np.asarray(h).astype(np.float32)
alpha=np.clip((250-ha.min(axis=2))/30,0,1)
base=Image.fromarray(np.dstack([ha,alpha*255]).astype(np.uint8),'RGBA')
bb=base.getbbox(); base=base.crop(bb)
rcx=(132-bb[0])/base.width; rcy=(150-bb[1])/base.height
sc=0.21
def put(img,cx,cy,flip):
    hl=img.transpose(Image.FLIP_LEFT_RIGHT) if flip else img
    hl=hl.resize((int(hl.width*sc),int(hl.height*sc)),Image.LANCZOS)
    rx=(1-rcx if flip else rcx)*hl.width; ry=rcy*hl.height
    x,y=int(cx-rx),int(cy-ry)
    sh=Image.new('RGBA',after.size,(0,0,0,0)); s=Image.new('RGBA',hl.size,(40,35,30,0)); s.putalpha(hl.split()[3].point(lambda a:int(a*0.35)))
    sh.paste(s,(x+3,y+5),s); sh=sh.filter(ImageFilter.GaussianBlur(4))
    after.alpha_composite(sh); after.alpha_composite(hl,(x,y))
#   # left leaf, lever points to its hinges on the left
#    # right leaf, lever points right
photo.save('/tmp/up/before.jpg',quality=93); after.convert('RGB').save('/tmp/up/after.jpg',quality=93)
