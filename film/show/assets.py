from PIL import Image,ImageDraw,ImageFont
from pathlib import Path
import re
import numpy as np,os
# Derive the end card from the public download link in the project README.
repository=re.search(r'https://(github[.]com/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/releases/',Path('README.md').read_text())[1]
brand=Image.open('film/brand/Mark.png').convert('RGBA')
os.chdir('.build/show')
def store(name,img):
    print(name,img.size)
    a=np.array(img.convert('RGBA'))
    a[:,:,:3]=(a[:,:,:3].astype('f')*(a[:,:,3:4]/255)).round().astype('B')
    a.tofile(name+'.rgba')
# Primary panels are captured at 4x. Keep archived headers usable.
shots=[Image.open('panel%d.png'%i).convert('RGBA') for i in (474,0,758)]
joy_h,sony_h,pro_h=[img.height for img in shots]
header=pro_h-4*286
assert header in (4*16,4*44,4*60) and sony_h==header+4*448
panels=Image.new('RGBA',(1392,joy_h+sony_h+pro_h))
for img,y in zip(shots,(0,joy_h,joy_h+sony_h)):
    assert img.width==panels.width
    panels.paste(img,(0,y))
np.array([joy_h,sony_h,pro_h,header],'<f4').tofile('layout.bin')
store('panels',panels)
ink='#F3F3FF';slate='#C5C4EC'
def font(size,face):
    return ImageFont.truetype('/System/Library/Fonts/'+face,size,index=int(face=='HelveticaNeue.ttc'))
labels=Image.new('RGBA',(2160,3600))
labels.paste(brand,(824,320))
d=ImageDraw.Draw(labels)
def center(x,y,txt,size,col,face):
    f=font(size,face);l,t,r,b=d.textbbox((0,0),txt,font=f)
    d.text((round(x-(r+l)/2),round(y-(b+t)/2)),txt,col,font=f)
center(1080,1124,'HaptiDeck',275,ink,'HelveticaNeue.ttc')
center(1080,1825,repository,97,'#D2D1FF','HelveticaNeue.ttc')
# A single horizontal lockup for both formats, outside the app UI.
wordmark='HaptiDeck'
word_font=font(128,'HelveticaNeue.ttc')
l,t,r,b=d.textbbox((0,0),wordmark,font=word_font)
mark=brand.resize((152,152),Image.Resampling.LANCZOS)
left=1080-(mark.width+30+r-l)//2
labels.paste(mark,(left,2250-mark.height//2))
d.text((left+mark.width+30-l,2250-(b+t)//2),wordmark,ink,font=word_font)
clear=(0,0,0,0)
def dot(x,y,r,c=clear):
    d.ellipse((x-r,y-r,x+r,y+r),c)
center(1080,1632,'DualSense   ·   Joy-Con   ·   Switch Pro',72,'#E4E3FA','SFNS.ttf')
# Each platform and its caption share a centre line in both aspect ratios.
apple,windows,android=740,1080,1420
center(apple,1355,'\uf8ff',124,slate,'SFNS.ttf')
for dx in (-49,4):
    for dy in (-49,4):
        d.rectangle((windows+dx,1355+dy,windows+45+dx,1400+dy),slate)
d.pieslice((android-73,1321,android+73,1467),180,360,slate)
for sign in (-1,1):
    d.line((android+sign*33,1334,android+sign*50,1304),slate,7)
    dot(android+sign*50,1304,3,slate)
    dot(android+sign*34,1363,7)
for x,system in ((apple,'macOS'),(windows,'Windows'),(android,'Android')):
    center(x,1470,system,54,'#D4D2F5','SFNS.ttf')
# Cursor tip at (940, 2480). Kept sharp on top of the transport.
arrow=[(940+u,2480+v) for u,v in [(0,0),(15,131),(47,100),(76,156),(101,142),(70,88),(115,83)]]
d.polygon(arrow,ink)
d.line(arrow+[arrow[0]],'#12122C',9,joint='curve')
center(1080,2850,'R2',63,'white','HelveticaNeue.ttc')
center(1080,3200,'R',76,'white','HelveticaNeue.ttc')
center(720,3420,'ZL',58,'white','HelveticaNeue.ttc')
center(1440,3420,'ZR',58,'white','HelveticaNeue.ttc')
store('labels',labels)
data=np.fromfile('controls.bin','<f4').reshape(1200,12)
aud=np.fromfile('output.f32','<f4').reshape(-1,2)
assert np.isfinite(aud).all() and np.max(abs(aud))<=1
# The player opens before the downbeat. Write the offset once for both
# render.swift and the sound mix so playback and feedback start together.
lead=18
np.array([lead],'<i4').tofile('lead.bin')
if os.getenv('PULSE')=='1':
    intro=np.fromfile('intro.f32','<f4').reshape(lead*800,2)
    np.concatenate((intro,aud[:-len(intro)])).astype('<f4').tofile('film.f32')
else:
    t=np.arange(lead*800)/48000
    u=t/t[-1]
    rise=np.sin(np.pi*u/2)**3
    air=np.random.default_rng(12).normal(size=len(t))
    air=np.convolve(air,np.hanning(23)/7,'same')
    whoosh=(.09*air+.058*np.sin(2*np.pi*(97*t+680*t*t)))*rise
    dt=np.maximum(t-(lead-2)/60,0.)
    click=.24*np.sin(2*np.pi*1430*dt)*np.exp(-dt*210)
    intro=(whoosh+click)*np.minimum(1,(t[-1]-t)*200)
    np.vstack([np.column_stack([intro,intro]),aud[:-len(t)]]).astype('<f4').tofile('film.f32')
wave=np.zeros((1200,128),'f')
peaks=np.zeros(2);age=np.zeros(2)+50
for j,row in enumerate(data):
    peaks=np.maximum(peaks*.865,np.abs(row[:2]))
    age=np.where((row[:2]>.15)&(age>9),0,age+1)
    wave[j,:12]=row
    wave[j,12:16]=[*peaks,*age]
    seg=aud[max(0,(j+1)*800-4096):(j+1)*800].mean(1)
    spec=np.abs(np.fft.rfft(np.hanning(len(seg))*seg,4096))
    edge=np.geomspace(3,1410,57).astype(int)
    for i in range(56):
        v=spec[edge[i]:max(edge[i]+1,edge[i+1])].max()
        wave[j,16+i]=max(wave[j-1,16+i]*.84,np.log1p(v)/6.5)
encore=os.environ.get('ENCORE')=='1'
if encore:
    cues=np.fromfile('score.bin','<f4').reshape(1200,16)
    wave[:,80:86]=np.fromfile('actions.bin','<f4').reshape(1200,6)
    wave[:,112]=1
    wave[:,113]=cues[:,0]
    wave[:,114:122]=cues[:,6:14]
    extended=os.environ.get('CHORUS')=='1'
    stops=(1120,1042,995) if extended else (840,711,758)
    wave[:,122]=extended
    if extended:
        groove=os.environ.get('GROOVE')=='1'
        wave[:,126]=groove
        if groove and os.getenv('PUNCH')=='1':
            # Positive clock identifies Punch. Restart on each physical press.
            keys=wave[:,80]
            frames=np.arange(len(keys))
            start=np.where(np.diff(keys,prepend=-1)!=0,frames,0)
            wave[:,127]=1+frames-np.maximum.accumulate(start)
        bend_start=700 if groove else 758
        wave[bend_start:858,123:125]=cues[bend_start:858,8:10]
        wave[:,125]=np.any(wave[:,123:125])
    for kind,(name,a,b) in enumerate([('DualSense',0,stops[0]),('Joy-Con',284,stops[1]),('Switch-Pro',474,stops[2])]):
        active=np.flatnonzero(cues[a:b,0]==kind)
        def load(ext):return np.fromfile('../kine/'+name+'.'+ext,'<f4').reshape(b-a,-1)[active]
        wave[a+active,72:80]=load('marks')
        if kind<2:
            targets=load('targets')
            wave[a+active,86:86+targets.shape[1]]=targets
    wave[:stops[0],108:112]=np.fromfile('../kine/DualSense.bursts','<f4').reshape(stops[0],4)
    # The pre-roll uses a separate light-off state in render.swift.
else:
    for name,a,b in [('DualSense',0,474),('Joy-Con',474,758),('Switch-Pro',758,1100)]:
        wave[a:b,72:80]=np.fromfile('../kine/'+name+'.marks','<f4').reshape(-1,8)
    wave[:,80:86]=np.fromfile('actions.bin','<f4').reshape(1200,6)
    wave[:474,86:96]=np.fromfile('../kine/DualSense.targets','<f4').reshape(474,10)
    wave[474:758,86:90]=np.fromfile('../kine/Joy-Con.targets','<f4').reshape(284,4)
# Detect the kick attack from the mixed track within each beat. Feed a
# damped return stroke and two expanding waves, never a global brightness cut.
beat=3600/152
frames=np.arange(len(wave))
impulse=np.zeros(len(wave))
for at in np.arange(0,1120 if encore and extended else 1042,beat):
    i=round(at)
    peak=np.max(data[i:i+5,2])
    bass=np.max(data[i:i+6,11])
    strength=np.clip(max(peak*1.65,bass*.83),0,1)
    if strength>.14:impulse[i]=strength
def response(envelope):
    return np.convolve(impulse,envelope)[:len(impulse)]
t=frames/60
wave[:,96]=response(np.sin(16*t+.08)*np.exp(-5.7*t)*1.55)
wave[:,97]=response((1-np.exp(-52*t))*np.exp(-6*t))
wave[:,98]=np.cumsum(impulse)*.38
wave[:,98]=np.convolve(np.pad(wave[:,98],(8,8),mode='edge'),np.hanning(17)/8,'valid')
wave[:,99]=np.clip((data[:,1]-data[:,0])*3.4,-1,1)
wave[:,99]=np.convolve(wave[:,99],np.hanning(9)/4,'same')
# Latest two outgoing fronts have their own strength, lifetime and origin.
last=[(-50,0),(-50,0)]
for i,hit in enumerate(impulse):
    if hit>0:last=[(i,hit),last[0]]
    wave[i,100:104]=[v for j,h in last for v in ((i-j)/36,h)]
mask=wave[:,80].astype(int)
for col,bit in enumerate([3,2,4,9],104):
    key=((mask>>bit)&1).astype(float)
    wave[:,col]=np.convolve(key,np.hanning(13)/6,'same')
if not encore:wave[:474,108:112]=np.fromfile('../kine/DualSense.bursts','<f4').reshape(474,4)
if os.getenv('FIELD')=='1':
    field=np.fromfile('field.bin','<f4').reshape(1200,2)
    hit=np.flatnonzero(field[:,1]>=0)
    assert len(hit)==2 and field[hit[0],1]<.32 and field[hit[1],1]>.68, (hit,field[hit,1])
    # These channels are unused on separated controllers.
    wave[284:568,94]=1
    wave[284:568,95]=field[284:568,0]
    wave[284:568,120]=-1
    for i in hit:
        end=min(568,i+42)
        wave[i:end,120]=np.arange(end-i)
        wave[i:end,121]=field[i,1]
if os.getenv('PULSE')=='1':
    # The two projected trigger positions follow the rig through the reveal.
    zone=slice(568,924)
    wave[zone,86:90]=np.fromfile('../kine/Switch-Pro.targets','<f4').reshape(-1,4)[94:450]
    cue=np.fromfile('shoulders.bin','<f4').reshape(1200,2)
    wave[zone,90:92]=cue[zone]
    wave[zone,92]=1
    assert cue[758,0]>.65 and cue[758,1]==0 and cue[829].min()>.7
    for lane in range(2):
        impacts=np.flatnonzero(np.diff(cue[:,lane],prepend=0)>.1)
        for frame in impacts:
            wave[frame:frame+24,93+lane]=np.arange(1,25)
wave.tofile('animation.bin')
