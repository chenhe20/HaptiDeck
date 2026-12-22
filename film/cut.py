"""Composite the Blender passes and procedural signal topography at 24 fps."""
from PIL import Image,ImageDraw,ImageFont,ImageFilter,ImageChops
from functools import lru_cache
import os,sys,numpy as np,subprocess,math
original='.build/film/'
ds='--dualsense' in sys.argv
if ds:sys.argv.remove('--dualsense')
P='.build/ds/' if ds else original
def renderpath(f):
    return P+('final%03d.png'%f if ds and f>=340 else 'f%03d.png'%f)
W,H=1280,720
ink='#0b0d17';purple='#5f54df'
@lru_cache(None)
def font(sz,weight):
    return ImageFont.truetype('/System/Library/Fonts/HelveticaNeue.ttc' if weight!=-1 else '/System/Library/Fonts/SFNSMono.ttf',sz,index=max(0,weight))
def text(d,p,t,sz,col=ink,b=10,anchor='la',tracking=0):
    face=font(sz,b)
    if tracking==0:d.text(p,t,col,font=face,anchor=anchor);return
    x,y=p
    for ch in t:
        d.text((x,y),ch,col,font=face);x+=face.getlength(ch)+tracking
@lru_cache(None)
def paper(col):
    from PIL import ImageColor
    c=np.array(ImageColor.getrgb(col))
    y,x=np.mgrid[:H,:W]
    t=np.clip(((x-780)/1080)**2+((y-450)/790)**2,0,1)[...,None]
    return Image.fromarray((c*(1-t)+t*np.array([255,255,255])).astype('uint8'))
def grid(d,s=64,col='#d4d2ee',step=0):
    for x in range(step%s,W,s):d.line((x,0,x,H),col)
    for y in range(40,H,s):d.line((0,y,W,y),col)
def landscape(f,col,paper,center=450,scale=1,rows=49):
    # Perspective projection, hidden lines removed by the next strip.
    layer=Image.new('RGBA',(W*2,H*2));d=ImageDraw.Draw(layer)
    x=np.linspace(-1.75,1.75,420)
    for row,z in enumerate(np.linspace(-1,1,rows)):
        a=z*2+f*.057
        y=np.exp(-((x-.36*np.sin(a))**2)*2)*(1+.38*np.sin(x*8+a))*(.5+.5*np.cos(x*22-a*2))
        y+=.15*np.sin(x*10-z+f*.09)+.07*np.cos(15*x-z*2)
        screen=2*(center+z*195*scale-scale*y*(130+65*np.exp(-.38*(f%10))))
        xx=2*(W*.5+(x*620)*(1+.28*z))
        xy=list(zip(xx,screen))
        d.polygon(xy+[(xx[-1],H*3),(xx[0],H*3)],paper)
        d.line(xy,col,width=3 if row%6==0 else 2)
        if row%5==0:
            for i in range(12,len(x),39):
                u,v=xy[i];d.ellipse((u-4,v-4,u+4,v+4),col)
    return layer.resize((W,H),Image.Resampling.LANCZOS)
def mark(d,x,y,r,col,f):
    for j,h in enumerate([.23,.51,.88,.38,.69,.46,.22]):
        u=x+(j-3)*r*.37;v=r*h*(1+.14*math.cos(j+f*.38));w=.11*r
        d.rounded_rectangle((u-w,y-v,u+w,y+v),w,col)
def stamp(d,f):
    text(d,(59,44),'UNDERTONE',16,ink,1,tracking=1)
    text(d,(1218,45),'144 BPM    /    %02d : %02d'%(f//24,f%24),14,ink,-1,'ra')
@lru_cache(None)
def music():
    import wave
    with wave.open(original+'music.wav','rb') as fp:
        return np.frombuffer(fp.readframes(fp.getnframes()),dtype='<i2').reshape((-1,2)).astype(float)/32768
def panel(f):
    ui=Image.open('docs/mac.png').convert('RGBA')
    d=ImageDraw.Draw(ui)
    end=(f+1)*2000
    data=music()[end-42048:end].reshape((219,192,2))
    d.rectangle((59,178,501,276),'#14151a')
    for j in range(9):d.line((60+j*55,180,60+j*55,272),'#2c2c33',2)
    for j in range(3):d.line((60,201+j*25,497,201+j*25),'#2c2c33',2)
    peak=np.abs(data).max((1,2))
    for k in range(218):
        col=(int(169-k*.24),int(244-k*.33),int(184+k*.32)) if k<120 else (int(140+(k-120)*.32),int(205-(k-120)*.43),int(222+(k-120)*.32))
        for sign in [-1,1]:
            d.line((60+2*k,226+sign*peak[k]*50,62+2*k,226+sign*peak[k+1]*50),col,3)
    d.rectangle((60,286,497,290),'#383942')
    d.rectangle((60,286,60+peak[-5:].max()*438,290),'#92f5ca')
    mask=Image.new('L',ui.size);ImageDraw.Draw(mask).rounded_rectangle((0,0,695,783),54,255)
    ui.putalpha(mask)
    return ui.resize((358,403),Image.Resampling.LANCZOS)

def scene(f):
    hit=math.exp(-(f%10)*.43)
    if f<40:
        im=paper('#f5f3ff').copy();d=ImageDraw.Draw(im)
        grid(d,56,'#e2dff8',-f*2)
        hills=landscape(f,purple,'#f5f3ff',center=574-5*f,scale=.5+f*.023)
        im.paste(hills,(0,0),hills);stamp(d,f)
        y=247-int(f*1.5)
        d.rectangle((135,y-21,1145,y+99),'#fafaff',purple,1)
        for x in (135,1145):
            for yy in (y-21,y+99):d.rectangle((x-4,yy-4,x+4,yy+4),purple)
        text(d,(640,y+35),'What if sound had weight?',72,ink,10,'mm')
        if f<5:im=Image.blend(Image.new('RGB',im.size,'white'),im,.2+f*.2)
    elif 310<=f<340:
        im=paper('#e7fff4').copy();d=ImageDraw.Draw(im);grid(d,68,'#c5ecdd',f*4)
        l=landscape(f,'#068a77','#edfff7',center=608,scale=.8+hit*.28)
        im.paste(l,(0,0),l);stamp(d,f)
        text(d,(635,241),'Sound in' if f<320 else 'your hands.',112,ink,10,'mm')
    elif f>=420:
        im=paper('#f8f9ff').copy();d=ImageDraw.Draw(im)
        t=min(1,(f-420)/12);y=337+22*(1-t)**3
        mark(d,324,y+1,53,ink,f)
        text(d,(414,y-73),'Undertone',116,ink,1,tracking=-4)
        if ds:
            text(d,(640,654),'PS5 Controller  /  Taohid Animation  /  adapted from Sketchfab  /  CC BY 4.0',16,'#505262',0,'mm')
            text(d,(640,679),'creativecommons.org/licenses/by/4.0',14,'#505262',0,'mm')
        if f>428:text(d,(640,451),'macOS     /     Windows     /     Android',27,'#44495c',0,'mm')
    else:
        im=paper('#e4e3ff' if f<100 or f>=340 else '#f8eff5' if f<140 or f>=230 else '#e6f5ff').copy()
        d=ImageDraw.Draw(im)
        if 140<=f<190 or 340<=f:
            grid(d,72,'#d6ddee' if f<190 else '#d6d3f6',f//2)
        if f>=340:
            for j in range(6):
                rad=256+34*j+hit*57
                d.ellipse((846-rad,360-rad,846+rad,360+rad),'#eeefff' if j==0 else None,'#9d99ef',2)
        obj=Image.open(renderpath(f)).convert('RGBA')
        assert obj.size==(W,H)
        if f>=340 or f<100:
            shadow=obj.getchannel('A').resize((320,180)).filter(ImageFilter.GaussianBlur(12)).resize((W,H)).point(lambda x:x*.14)
            im.paste('#372c83',(0,38,W,H+38),shadow)
        im.paste(obj,(0,0),obj)
        if 40<=f<100:
            # An edge pass draws the enclosure before the surface is revealed.
            if f<60:
                cr=obj.convert('L').filter(ImageFilter.FIND_EDGES).point(lambda v:min(255,v*5))
                lines=paper('#f4f4ff').copy();lines.paste(purple,(0,0,W,H),cr)
                cutoff=int((f-40)*85)
                if cutoff<W:
                    im.paste(lines.crop((cutoff,0,W,H)),(cutoff,0));d.line((cutoff,0,cutoff,H),purple,2)
        if 100<=f<310:
            starts=[100,140,190,230,270]
            j=sum(f>=x for x in starts)-1
            title=['Bend the note.','Feel the bass.','Pull the beat.','Remix live.','Light in sync.'][j]
            tag=['PITCH','HAPTICS','TRIGGERS','DJ','RGB'][j]
            x=64 if j!=1 else 778;y=536 if j!=1 else 74
            w=round(font(48,10).getlength(title))+63
            t=min(1,(f-starts[j]+1)/6)
            y+=round(28*(1-t)**2)
            d.rectangle((x,y,x+w,y+125),'#fafaff',ink,1)
            text(d,(x+25,y+18),'0%d    /    %s'%(j+1,tag),15,purple,-1)
            text(d,(x+24,y+46),title,48,ink,10,tracking=-1)
            d.rectangle((x,y+121,x+w*t,y+125),purple)
            for u,v in [(x,y),(x+w,y+125)]:d.rectangle((u-4,v-4,u+4,v+4),ink)
        if f>=365:
            app=panel(f)
            y=162+int(77*max(0,(375-f)/10)**3)
            alpha=app.getchannel('A').point(lambda x:x*min(1,(f-364)/6))
            shadow=Image.new('L',im.size);shadow.paste(alpha,(51,y+24))
            im.paste('#aca7cf',(0,0,W,H),shadow.filter(ImageFilter.GaussianBlur(30)))
            im.paste(app,(51,y),alpha)
    return im
if __name__=='__main__':
    if len(sys.argv)>1:
        for f in map(int,sys.argv[1:]):scene(f).save(P+'p%03d.png'%f)
    else:
        credit=['-metadata','comment=PS5 Controller by Taohid Animation, adapted from https://sketchfab.com/3d-models/ps5-controller-b7bb9c5102a04cb0b1966c6d02bad7d6 via SafaElmali. CC BY 4.0 https://creativecommons.org/licenses/by/4.0/ . New rig, fitted geometry and materials.'] if ds else []
        args=['ffmpeg','-loglevel','error','-y','-f','rawvideo','-pix_fmt','rgb24','-s','1280x720','-r','24','-i','-','-i',original+'music.wav','-c:v','libx264','-threads','5','-preset','fast','-crf','15','-pix_fmt','yuv420p','-colorspace','bt709','-vf','scale=out_color_matrix=bt709','-c:a','aac','-b:a','224k','-movflags','+faststart',*credit,P+'Undertone.mp4']
        p=subprocess.Popen(args,stdin=subprocess.PIPE)
        for f in range(480):
            if f in range(340,420):
                import time
                for j in range(150):
                    if os.path.isfile(renderpath(f)):
                        if j>0:time.sleep(.2)
                        break
                    time.sleep(1)
            frame=scene(f);p.stdin.write(frame.tobytes())
            if f==407:frame.save('docs/dualsense.jpg' if ds else 'docs/cover.jpg',quality=94)
        p.stdin.close();sys.exit(p.wait())
