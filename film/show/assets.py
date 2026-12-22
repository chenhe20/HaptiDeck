from PIL import Image,ImageDraw,ImageFont
from pathlib import Path
import re
import subprocess,numpy as np,os
# Derive the end card from the public download link in the project README.
repository=re.search(r'https://(github[.]com/[^/]+/[^/]+)/releases/tag/',Path('README.md').read_text())[1]
os.chdir('.build/show')
def store(name,img):
    print(name,img.size)
    a=np.array(img.convert('RGBA'))
    a[:,:,:3]=(a[:,:,:3].astype('f')*(a[:,:,3:4]/255)).round().astype('B')
    a.tofile(name+'.rgba')
def paste(sheet,n,xy):sheet.paste(Image.open(n+'.png').convert('RGBA'),xy)
panels=Image.new('RGBA',(1392,4800))
for i,y,h in [(474,0,1384),(0,1384,2032),(758,3416,1384)]:
    assert Image.open('panel%d.png'%i).size==(1392,h)
    paste(panels,'panel%d'%i,(0,y))
store('panels',panels)
ink='#F3F3FF';slate='#C5C4EC'
pf=subprocess.check_output(['fc-match','-f','%{file}','PingFang SC']).decode()
def font(size,face=11):
    return ImageFont.truetype(pf if isinstance(face,int) else '/System/Library/Fonts/'+face,size,index=face if isinstance(face,int) else (1 if face=='HelveticaNeue.ttc' else 0))
labels=Image.new('RGBA',(2160,3600))
d=ImageDraw.Draw(labels)
def center(x,y,txt,size,col=ink,face=11):
    f=font(size,face);l,t,r,b=d.textbbox((0,0),txt,font=f)
    d.text((round(x-(r+l)/2),round(y-(b+t)/2)),txt,col,font=f)
center(1080,200,'触碰音乐',202,ink,11)
# Two rows of monochrome marks. Negative space exposes the moving background.
center(1080,1124,'HaptiDeck',275,ink,'HelveticaNeue.ttc')
center(1080,1910,repository,85,'#ABA9FF','HelveticaNeue.ttc')
clear=(0,0,0,0)
def dot(x,y,r,c=clear):
    d.ellipse((x-r,y-r,x+r,y+r),c)
def cross(x,y,c=clear):
    for w,h in [(24,8),(8,24)]:
        d.rounded_rectangle((x-w,y-h,x+w,y+h),3,c)
def cluster(x,y):
    for dx,dy in [(0,19),(0,-19),(-19,0),(19,0)]:dot(x+dx,y+dy,7)
def stick(x,y):
    dot(x,y,22)
    dot(x,y,14,ink)
def pad(x,y,dual):
    # Cubic curves describe one grip. Mirror it across the centreline.
    curves=([(0,-76),(-61,-76),(-110,-83),(-126,-57),
        (-153,-16),(-159,88),(-133,90),(-109,94),(-94,42),(-74,42),
        (-41,40),(-21,41),(0,41)] if dual else
        [(0,-72),(-44,-72),(-82,-102),(-109,-61),
        (-132,-26),(-161,67),(-130,84),(-98,101),(-88,40),(-54,40),
        (-31,39),(-14,39),(0,39)])
    points=[]
    for i in range(0,len(curves)-1,3):
        for t in np.linspace(0,1,48):
            u=1-t
            points.append(np.array([u**3,3*t*u*u,3*t*t*u,t**3]) @ curves[i:i+4])
    d.polygon([(x+a,y+b) for a,b in points]+[(x-a,y+b) for a,b in reversed(points)],ink)
    if dual:
        d.rounded_rectangle((x-49,y-62,x+49,y-18),11,clear)
        cross(x-94,y-28)
        stick(x-45,y+11)
    else:
        stick(x-88,y-31)
        cross(x-39,y+10)
        d.rectangle((x-32,y-49,x-13,y-43),clear)
        d.rectangle((x+13,y-49,x+31,y-43),clear)
        d.rectangle((x+19,y-55,x+25,y-37),clear)
    stick(x+44,y+11)
    cluster(x+91,y-29)
pad(673,1616,True)
pad(1487,1616,False)
for side in (-1,1):
    x=1080+side*61
    d.rounded_rectangle((x-36,1526,x+36,1706),34,ink)
    d.rounded_rectangle((x-32 if side>0 else x,1526,x if side>0 else x+32,1706),7,ink)
    stick(x,1616+side*36)
    cluster(x,1616-side*36)
# macOS system glyph, four panes and Android's antenna silhouette.
center(853,1355,'\uf8ff',124,slate,'SFNS.ttf')
for dx in (-49,4):
    for dy in (-49,4):
        d.rectangle((1080+dx,1355+dy,1125+dx,1400+dy),slate)
d.pieslice((1234,1321,1380,1467),180,360,slate)
for sign in (-1,1):
    d.line((1307+sign*33,1334,1307+sign*50,1304),slate,7)
    dot(1307+sign*50,1304,3,slate)
    dot(1307+sign*34,1363,7)
center(1080,2850,'R2',63,'white','HelveticaNeue.ttc')
center(1080,3200,'R',76,'white','HelveticaNeue.ttc')
store('labels',labels)
data=np.fromfile('controls.bin','<f4').reshape(1200,12)
aud=np.fromfile('output.f32','<f4').reshape(-1,2)
assert np.isfinite(aud).all() and np.max(abs(aud))<=1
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
for at in np.arange(0,1042,beat):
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
wave[:474,108:112]=np.fromfile('../kine/DualSense.bursts','<f4').reshape(474,4)
wave.tofile('animation.bin')
