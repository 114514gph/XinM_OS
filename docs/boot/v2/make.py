from PIL import Image, ImageDraw, ImageFont, ImageFilter
import numpy as np, os

W,H=1920,1080; S=2
FB='/usr/share/fonts/truetype/lato/Lato-Bold.ttf'
FL='/usr/share/fonts/truetype/lato/Lato-Light.ttf'

def background():
    y=np.linspace(0,1,H)[:,None]
    top=np.array([26,8,38]); mid=np.array([43,14,64]); bot=np.array([16,5,28])
    bg=np.zeros((H,W,3),dtype=np.float32)
    for c in range(3):
        bg[:,:,c]=np.where(y<0.5, top[c]+(mid[c]-top[c])*(y/0.5), mid[c]+(bot[c]-mid[c])*((y-0.5)/0.5))
    rng=np.random.default_rng(7); bg += rng.normal(0,0.7,(H,W,1))
    img=Image.fromarray(bg.clip(0,255).astype(np.uint8),'RGB').convert('RGBA')
    glow=Image.new('L',(W,H),0); ImageDraw.Draw(glow).ellipse([W//2-560,160,W//2+560,930],fill=85)
    glow=glow.filter(ImageFilter.GaussianBlur(240))
    img=Image.composite(Image.new('RGBA',(W,H),(124,58,237,255)),img,glow.point(lambda v:int(v*0.5)))
    vig=Image.new('L',(W,H),0); ImageDraw.Draw(vig).ellipse([-600,-500,W+600,H+500],fill=255)
    vig=vig.filter(ImageFilter.GaussianBlur(320))
    img=Image.composite(Image.new('RGBA',(W,H),(8,3,14,255)),img,vig.point(lambda v:int((255-v)*0.45)))
    return img.resize((W*S,H*S),Image.LANCZOS).convert('RGBA')

def tile(size,radius,c1,c2):
    w,h=size; arr=np.zeros((h,w,4),dtype=np.uint8)
    for yy in range(h):
        t=yy/(h-1); t=t*t*(3-2*t)
        arr[yy,:,:3]=[int(c1[i]+(c2[i]-c1[i])*t) for i in range(3)]; arr[yy,:,3]=255
    im=Image.fromarray(arr,'RGBA')
    mask=Image.new('L',(w,h),0); ImageDraw.Draw(mask).rounded_rectangle([0,0,w-1,h-1],radius=radius,fill=255)
    im.putalpha(mask); return im

def shadow(canvas,box,radius,blur=48,alpha=160):
    sh=Image.new('RGBA',canvas.size,(0,0,0,0)); ImageDraw.Draw(sh).rounded_rectangle(box,radius=radius,fill=(0,0,0,alpha))
    return Image.alpha_composite(canvas,sh.filter(ImageFilter.GaussianBlur(blur)))

def text_center(d,text,font,y,fill,tracking=0):
    ws=[d.textlength(ch,font=font) for ch in text]
    total=sum(ws)+tracking*(len(text)-1); x=(W*S-total)//2
    for ch,w in zip(text,ws):
        d.text((x,y),ch,font=font,fill=fill); x+=w+tracking

def wordmark(canvas,y=760,big=92,sub=True):
    d=ImageDraw.Draw(canvas); y=y*S
    f1=ImageFont.truetype(FB,big*S); f2=ImageFont.truetype(FL,big*S)
    w1=d.textlength('XinM',font=f1); w2=d.textlength('OS',font=f2); gap=14*S
    x=(W*S-(w1+w2+gap))//2
    d.text((x,y),'XinM',font=f1,fill=(248,245,255,255))
    d.text((x+w1+gap,y),'OS',font=f2,fill=(216,200,245,255))
    if sub:
        text_center(d,'NEXUS  ·  PLASMA DESKTOP',ImageFont.truetype(FL,19*S),y+big*S+38*S,(196,181,253,210),7*S)

def progress(canvas,p=0.35,y=964):
    d=ImageDraw.Draw(canvas); barw=430*S; barh=4*S; bx=(W*S-barw)//2; by=y*S
    d.rounded_rectangle([bx,by,bx+barw,by+barh],radius=barh//2,fill=(60,28,92,255))
    fillw=int(barw*p); d.rounded_rectangle([bx,by,bx+fillw,by+barh],radius=barh//2,fill=(168,85,247,255))
    d.ellipse([bx+fillw-5*S,by-3*S,bx+fillw+5*S,by+barh+3*S],fill=(221,196,255,255))

def m_points(cx,cy,scale,width):
    return [(cx-120*scale,cy+100*scale),(cx-120*scale,cy-100*scale),(cx,cy+40*scale),(cx+120*scale,cy-100*scale),(cx+120*scale,cy+100*scale)],int(width)

def polyline(d,pts,w,fill):
    for a,b in zip(pts,pts[1:]):
        d.line([a,b],fill=fill,width=w); r=w//2
        for p in (a,b): d.ellipse([p[0]-r,p[1]-r,p[0]+r,p[1]+r],fill=fill)

def finish(canvas,name):
    canvas.resize((W,H),Image.LANCZOS).convert('RGB').save(f'docs/boot/v2/{name}.png',quality=95)
    print(name)

# A
c=background(); box=[(960-180)*S,300*S,(960+180)*S,660*S]
c=shadow(c,box,92*S,42*S,160); c.alpha_composite(tile((360*S,360*S),92*S,(168,85,247),(76,29,149)),(box[0],box[1]))
d=ImageDraw.Draw(c); pts,mw=m_points(960*S,480*S,1.0,27*S); polyline(d,pts,mw,(255,255,255,245))
d.polygon([(960*S,498*S),(975*S,513*S),(960*S,528*S),(945*S,513*S)],fill=(221,196,255,255))
wordmark(c,730); progress(c); finish(c,'v2a-m-monogram')

# B
c=background(); glow=Image.new('RGBA',c.size,(0,0,0,0)); gd=ImageDraw.Draw(glow)
gd.rounded_rectangle([(960-150)*S,300*S,(960+150)*S,700*S],radius=90*S,fill=(124,58,237,110))
c=Image.alpha_composite(c,glow.filter(ImageFilter.GaussianBlur(70*S)))
box=[(960-130)*S,280*S,(960+130)*S,700*S]; c=shadow(c,box,70*S,40*S,150)
c.alpha_composite(tile((260*S,420*S),70*S,(168,85,247),(76,29,149)),(box[0],box[1])); d=ImageDraw.Draw(c)
d.rounded_rectangle([(box[0]+10*S,box[1]+10*S),(box[2]-10*S,box[3]-10*S)],radius=60*S,outline=(255,255,255,55),width=2*S)
pts,mw=m_points(960*S,500*S,0.86,25*S); polyline(d,pts,mw,(255,255,255,240))
wordmark(c,760); progress(c); finish(c,'v2b-portal')

# C: A mark, bigger, wordmark-led
c=background(); ms=240*S; mx=960*S-ms//2; my=270*S
c=shadow(c,[mx,my,mx+ms,my+ms],62*S,38*S,150)
c.alpha_composite(tile((ms,ms),62*S,(168,85,247),(76,29,149)),(mx,my)); d=ImageDraw.Draw(c)
# weak top highlight
hl=Image.new('RGBA',(ms,ms),(0,0,0,0)); hd=ImageDraw.Draw(hl)
hd.rounded_rectangle([0,0,ms,ms],radius=62*S,fill=(255,255,255,20)); hl=hl.filter(ImageFilter.GaussianBlur(6*S))
c.alpha_composite(hl,(mx,my)); d=ImageDraw.Draw(c)
pts,mw=m_points(mx+ms//2,my+ms//2,0.667,18*S); polyline(d,pts,mw,(255,255,255,245))
# center node
ccx,ccy=mx+ms//2,my+ms//2
d.polygon([(ccx,ccy+12*S),(ccx+10*S,ccy+22*S),(ccx,ccy+32*S),(ccx-10*S,ccy+22*S)],fill=(221,196,255,255))
f1=ImageFont.truetype(FB,110*S); f2=ImageFont.truetype(FL,110*S)
w1=d.textlength('XinM',font=f1); w2=d.textlength('OS',font=f2); gap=18*S
x=(W*S-(w1+w2+gap))//2; y=585*S
d.text((x,y),'XinM',font=f1,fill=(248,245,255,255)); d.text((x+w1+gap,y),'OS',font=f2,fill=(210,190,245,255))
# no subtitle: the boot screen carries the mark and wordmark only
progress(c,0.0); finish(c,'v2c-wordmark-static')
progress(c,0.35); finish(c,'v2c-wordmark')
