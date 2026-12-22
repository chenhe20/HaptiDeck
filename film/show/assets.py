from PIL import Image,ImageDraw,ImageFont,ImageFilter
import subprocess,numpy as np,os,json
os.chdir('.build/show')
def store(name,img):
    print(name,img.size)
    a=np.array(img.convert('RGBA'))
    a[:,:,:3]=(a[:,:,:3].astype('f')*(a[:,:,3:4]/255)).round().astype('B')
    a.tofile(name+'.rgba')
def paste(sheet,n,xy):sheet.paste(Image.open(n+'.png').convert('RGBA'),xy)
sheet=Image.new('RGBA',(1800,3600))
shadow=Image.new('RGBA',sheet.size)
for i,k in enumerate(['joy','dual','pro']):
    paste(sheet,k,(0,1200*i))
    shade=Image.open(k+'.png').convert('RGBA').getchannel('A')
    shadow.paste((33,24,74,255),(0,1200*i,1800,1200*(i+1)),shade.filter(ImageFilter.GaussianBlur(54)))
store('gamepad',sheet);store('shadow',shadow)
travel=Image.new('RGBA',(1280,1500))
for j in range(16):paste(travel,'stick%02d'%(j+1),(320*(j%4),320*(j//4)))
paste(travel,'press',(0,1280))
store('travel',travel)
panels=Image.new('RGBA',(1392,4800))
for i,y,h in [(0,0,1384),(400,1384,2032),(600,3416,1384)]:
    assert Image.open('panel%d.png'%i).size==(1392,h)
    paste(panels,'panel%d'%i,(0,y))
store('panels',panels)
ink='#151525';violet='#6536e4';slate='#585479'
pf=subprocess.check_output(['fc-match','-f','%{file}','PingFang SC']).decode()
def font(size,face=11):
    return ImageFont.truetype(pf if isinstance(face,int) else '/System/Library/Fonts/'+face,size,index=face if isinstance(face,int) else (1 if face=='HelveticaNeue.ttc' else 0))
labels=Image.new('RGBA',(2160,3600))
d=ImageDraw.Draw(labels)
def center(x,y,txt,size,col=ink,face=11):
    f=font(size,face);l,t,r,b=d.textbbox((0,0),txt,font=f)
    d.text((round(x-(r+l)/2),round(y-(b+t)/2)),txt,col,font=f)
for i,(tag,headline) in enumerate([
 ('U N D E R T O N E','用手柄玩音乐'),
 ('01    /    Joy-Con','鼓点在双手间跳动'),
 ('02    /    DualSense','滑动触摸板搓碟'),
 ('03    /    Switch Pro','按住 R，循环切片'),
 ('04    /    Switch Pro','下拉右摇杆扫频'),
 ('U N D E R T O N E','松手，回到原曲')]):
    y=i*400
    center(1080,y+78,tag,56,violet,'HelveticaNeue.ttc')
    center(1080,y+252,headline,153)
center(1080,2740,'Undertone',297,ink,'HelveticaNeue.ttc')
center(1080,3032,'macOS      /      Windows      /      Android',62,slate,'HelveticaNeue.ttc')
center(1080,3200,'R',76,'white','HelveticaNeue.ttc')
center(1080,3480,'PS5 Controller  ·  Taohid Animation  /  SafaElmali  ·  adapted under CC BY 4.0',36,slate,7)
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
for i,name in enumerate(['joy','dual','pro']):
    pts=json.load(open(name+'.json'));a=[0,400,600][i];b=[400,600,1200][i]
    wave[a:b,72:80]=pts['left']+pts['right']+pts.get('control',[0,0])+pts.get('stick',pts.get('touch'))
wave.tofile('animation.bin')
