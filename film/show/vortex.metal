#include <metal_stdlib>
using namespace metal;
constexpr sampler px(coord::pixel,filter::linear,address::clamp_to_zero);
float3 over(float3 c,float4 top,float alpha=1){return c*(1-alpha*top.a)+alpha*top.rgb;}
float aa(float d){return 1-smoothstep(-1.f,1.f,d);}
float rect(float2 p,float2 r,float corner){
    float2 q=abs(p)-r+corner;
    return length(max(q,0.f))+min(max(q.x,q.y),0.f)-corner;
}
float glow(float d,float size){return exp(-d*d/(size*size));}
float arc(float r,float radius,float w){return aa(abs(r-radius)-w);}
constant float3 ink=float3(.09,.075,.155);
// Keep playback visible through the first controller gesture.
// Its playhead, rotating record and button share the track's downbeat at f=0.
float triangleIcon(float2 v,float size){
    return aa(max(-v.x-.63*size,abs(v.y)*.88+.5*v.x-.52*size));
}
float3 transport(float3 bg,float2 p,float f,float alpha,bool portrait,constant float *s,texture2d<float> type){
    float enter=smoothstep(-18.f,-7.f,f);
    float down=glow(f+1.,2.5);
    float play=smoothstep(-1.f,1.f,f);
    float elapsed=max(f,0.f);
    float2 v=(p-float2(0,42*(1-enter)-76*(1-alpha)))/(.94+.06*enter+.025*glow(f+7,3.6));
    float box=rect(v,float2(776,portrait?550:432),89);
    float3 c=mix(bg,float3(.35,.29,1),.22*glow(box,117)*alpha);
    if(box>2)return c;
    float3 sky=float3(.35,.79,1),pink=float3(.99,.23,.72);
    float3 win=float3(.058,.052,.126)+.064*(1-v.y/432);
    win+=float3(.093,.062,.205)*glow(length(v+float2(340,40)),490);
    win+=float3(.069,.023,.085)*glow(length(v-float2(720,343)),340);
    win+=.29*glow(box,3.5);
    // Record sleeve, with an iridescent pressed disc and a cut-out note.
    float2 record=portrait ? (v+float2(396,178))/.91 : v+float2(411,0);
    float sleeve=rect(record,float2(309),48);
    if(sleeve<1){
        float a=atan2(record.y,record.x),r=length(record);
        float phi=a-.068*elapsed;
        float3 edge=mix(sky,pink,.5+.5*sin(phi*2+sin(r*.018)));
        float3 art=mix(edge,float3(.18,.11,.6),.37+.32*cos(r*.036+phi*3));
        float gloss=powr(.5+.5*cos(2*a+1.1),6.f);
        float3 vinyl=float3(.028,.019,.094)+edge*(.052+gloss*.52)*(.71+.29*cos(r*1.39));
        vinyl+=edge*(.38*arc(r,279,2)+.24*arc(r,114,2)+.22*arc(r,264,1));
        art=mix(art,vinyl,aa(r-284));
        art=mix(art,edge,aa(r-101));
        float2 note=record;
        note.y+=.22*note.x;
        float mark=max(aa(rect(note-float2(5,-35),float2(42,10),3)),aa(rect(float2(abs(note.x-5)-36,note.y),float2(6,42),3)));
        mark=max(mark,aa(length(float2(abs(note.x+8)-36,(note.y-37)*1.23))-19));
        art=mix(art,float3(1),mark);
        win=mix(win,art,aa(sleeve));
    }
    // Mirror the live bands around a spine in place of track metadata.
    float2 b=v-float2(309,0);
    float2 barsAt=b+float2(0,portrait ? 235:177);
    if(abs(barsAt.y)<134 && abs(barsAt.x)<308){
        int rib=clamp(int(round(barsAt.x/20)), -15,15);
        float band=s[16+int(round((rib+15)*55.f/30))];
        float height=8+smoothstep(0.f,6.f,16.f-abs(float(rib)))*
            (26+16*sin(1.61*rib+.4)+11*cos(.51*rib)+play*(65*band+13*sin(.83*rib-.28*f)));
        float line=aa(rect(barsAt-float2(rib*20,0),float2(5.9,max(8.f,height)),5.9));
        float3 tone=mix(sky,float3(.81,.60,1),saturate(barsAt.x/600+.5));
        win=mix(win,tone,.32*aa(abs(barsAt.y)-2.5));
        win=mix(win,mix(tone,float3(1),.21),line);
    }
    float2 rail=b-float2(0,portrait ? -47:-14);
    float x=-301+elapsed*4.2;
    win=mix(win,float3(.36,.34,.52),aa(rect(rail,float2(301,6),6)));
    win=mix(win,sky,aa(rect(rail,float2(301,6),6))*aa(rail.x-x));
    win=mix(win,float3(1),aa(length(rail-float2(x,0))-13));
    float2 button=portrait ? (v-float2(0,291))/1.30:b-float2(0,177);
    float2 side=float2(abs(button.x)-(portrait?283:238),button.y);
    float skip=max(triangleIcon(side,37),aa(rect(side-float2(39,0),float2(5,33),4)));
    win=mix(win,float3(.92,.93,1),skip);
    float radius=length(button);
    win+=sky*.28*glow(radius-108,44);
    win=mix(win,float3(.96,.97,1),aa(radius-(114-15*down)));
    float bars=aa(rect(float2(abs(button.x)-22,button.y),float2(12,42),4));
    win=mix(win,ink,mix(triangleIcon(button-float2(1,0),55),bars,play));
    win+=sky*(1-smoothstep(0.,16.,elapsed))*play*arc(radius,111+elapsed*3.6,4);
    float2 cursor=(button-float2(21,19)-float2(164,41)*(1-smoothstep(-16.f,-2.f,f)))/.78;
    if(all(cursor>float2(-13)) && all(cursor<float2(145,173)))
        win=over(win,type.sample(px,cursor+float2(940,2480)),1-smoothstep(1.f,9.f,f));
    return mix(c,win,alpha*aa(box));
}
// Radial particles with independent speed and angular drift. Each birth
// time is the matching grip's last contact, measured in video frames.
float dust(float2 v,float age,float seed){
    if(age>=22 || age<0)return 0;
    float t=age/22.,angle=atan2(v.y,v.x),radius=length(v);
    float sum=0;
    for(int j=0;j<3;j++){
        float count=63.+j*16.;
        float u=(angle/6.283185+.5)*count+seed+float(j)*3.42-.89*t;
        float id=floor(u);
        float3 r=float3(hash3(float3(id,seed,j)),hash3(float3(seed,j,id)),hash3(float3(j,id,seed+13)));
        float distance=110.+78.*r.x+(1.-exp(-3.*t))*(175.+490.*r.y);
        float2 d=float2((fract(u)-.5)*radius*6.283185/count,radius-distance);
        d.y/=1.+4.5*(1.-t)*r.y;
        sum+=glow(length(d),1.2+3.5*r.z)*(.31+.92*r.x);
    }
    return sum*(1.-t)*smoothstep(0.,.08,t);
}
kernel void film(texture2d<float> pads [[texture(0)]],texture2d<float> geom [[texture(1)]],
                 texture2d<float> diffuser [[texture(2)]],texture2d<float> ui [[texture(3)]],
                 texture2d<float> type [[texture(4)]],texture2d<float> meter [[texture(5)]],
                 texture2d<float,access::write> output [[texture(6)]],constant float *s [[buffer(0)]],
                 constant float &f [[buffer(1)]],constant float4 &layout [[buffer(2)]],
                 uint2 gid [[thread_position_in_grid]]) {
    float2 p=float2(gid)+.5;
    bool portrait=output.get_width()<output.get_height();
    float2 canvasCenter=portrait ? float2(1080,1920):float2(1920,1080);
    bool compact=layout.w<240;
    bool edit=s[112]>0,extended=s[122]>0;
    bool dual=edit ? s[113]==0:f<474;
    bool joy=edit ? s[113]==1:f>=474 && f<758;
    bool groove=extended && s[126]>.5;
    bool punch=groove && s[127]>0;
    bool mounted=punch && joy && f>=858 && f<995;
    bool air=joy && !mounted && s[94]>.5f;
    float opening=air ? s[95]:0;
    float ringAge=air ? s[120]:-1;
    float snap=ringAge>=0 ? s[121]:0;
    float macro=groove ? smoothstep(57.f,74.f,f)*(1.-smoothstep(116.f,135.f,f)):edit ? smoothstep(38.f,53.f,f)*(1-smoothstep(108.f,121.f,f)):0.;
    float finale=extended ? smoothstep(982.f,995.f,f):edit ? smoothstep(648.f,663.f,f):0.;
    float start=smoothstep(-1.f,2.f,f);
    float dismiss=edit ? 29.f:(portrait ? 73.f:61.f);
    float player=1-smoothstep(dismiss,dismiss+10,f);
    float beat=max(f,0.f)*152/3600;
    uint pressed=uint(s[80]);
    // Projected Switch Pro triggers, with independent app motor envelopes.
    bool squeeze=!dual && !joy && s[92]>.5 && f>=746 && f<858;
    float charge=squeeze ? saturate((f-782.)/43.2)*(1.-smoothstep(829.f,842.f,f)):0.;
    float rebound=squeeze ? glow(f-831.,5.3):0.;
    float pitch=s[81],room=s[82];
    float3 lamp=float3(s[83],s[84],s[85]);
    float power=max(lamp.x,max(lamp.y,lamp.z));
    float3 hue=lamp/max(.02,power);

    float lift=smoothstep(35.f,62.f,f);
    bool alternate=extended && s[125]>.5;
    float2 bend=alternate ? float2(s[123],-s[124]):float2(0);
    bool loopSection=punch ? (f>=635 && f<680):groove ? (f>=630 && f<671):alternate ? (f>=478 && f<545):extended ? ((f>=474 && f<545) || (f>=758 && f<858)):edit ? (f>=474 && f<559):f>=758 && beat<36.2;
    float phase=s[8],scratch=s[4],speed=s[5],hold=s[6],pull=s[7];
    float tick=fract(beat),sub=fract(4*(beat-(groove ? 27.5:edit ? 21.3222:0.)));
    // Same subdivisions as Remix: sixth-beat freeze, dotted eighth echo, quarter-beat loop.
    float elapsed=max(0.f,s[127]-1)*152/3600;
    float cycles=elapsed*(pressed==8 ? 6.f:pressed==4 ? 4.f/3.f:4.f);
    float sweep=fract(cycles);
    if(punch && pressed==512)sub=sweep;
    float shock=max(s[12],s[13]),push=hold*exp(-sub*3.3);
    float outro=extended ? smoothstep(1030.f,1052.f,f):edit ? smoothstep(794.f,815.f,f):smoothstep(1020.f,1050.f,f);
    float live=1-smoothstep(0.f,.73f,outro);
    float kick=s[96]*live,hit=s[97]*live,side=s[99]*live;
    float trip=s[104],echo=s[105],jump=s[106],loop=s[107];
    float2 center=float2(2720,mix(987.f,947.f,lift));
    if(portrait)center=float2(1080,mix(978.f,1040.f,lift));
    float zoom=dual ? 1.08+.035*lift+.04*shock : 1.215;
    if(portrait)zoom=dual ? 1.087+.046*lift+.04*shock:1.12;
    // Punch in on the controller alone. The UI and the spectrum stay locked.
    float closeup=smoothstep(320.f,336.f,f)*(1-smoothstep(368.f,385.f,f));
    if(edit){
        closeup=dual ? start*(1-macro)*(1-smoothstep(174.f,188.f,f)+finale):0.;
        if(portrait){
            center.y=1170+macro*282+finale*688;
            zoom=(dual ? 1.10:joy ? 1.31:1.11)+.035*shock+.92*macro;
        }else{
            center=mix(float2(2720,1040),canvasCenter,finale);
            zoom=(dual ? 1.06:joy ? 1.27:1.14)+.033*shock+.24*macro;
        }
        if(portrait && !dual && !joy){
            float detail=smoothstep(481.f,503.f,f)*(1.-smoothstep(534.f,545.f,f));
            if(extended && f>=758)detail=.85*smoothstep(758.f,774.f,f)*(1.-smoothstep(840.f,862.f,f));
            if(groove)detail=smoothstep(624.f,646.f,f)*(1.-smoothstep(663.f,686.f,f))+
                .82*smoothstep(706.f,726.f,f)*(1.-smoothstep(751.f,780.f,f));
            zoom+=(groove ? .075:alternate ? .122:.24)*detail;
            center+=(alternate && f>=(groove ? 700:758) ? float2(61,74):float2(groove ? 5:alternate ? -70:-234,121))*detail;
        }
        if(mounted){
            zoom=(portrait ? 1.16:1.14)+.032*shock;
            if(!portrait)center.x+=38*(1-finale);
        }
        zoom+=.046*finale;
    }
    if(compact && portrait){
        center.y+=(edit ? 96-66*macro:140)*(1-finale);
        if(edit)zoom-=.12*macro;
    }
    zoom+=closeup*(portrait?.066:.12);
    zoom+=.083*glow(f-4,5.3)-.066*(1-start);
    float2 q=p-mix(center,canvasCenter,outro);
    if(portrait)q.y*=mix(.89,.68,outro);
    float3 purple=float3(.39,.17,.97),aqua=float3(.01,.70,.96);
    float3 tint=mix(float3(.44,.31,1),hue,.76);
    // Keep the diffuser true to the app's RGB. The stage wash responds
    // independently to trigger depth, scratch direction and controller tilt.
    if(dual){
        tint=mix(tint,float3(.17,.64,1),.83*pitch+.73*room);
        tint=mix(tint,float3(.08,.92,1),saturate(-speed*1.76));
    }
    // Nested contour ribbons. Touch velocity integrates to the angle of the field.
    float2 z=q/float2(1020,750+lift*106);
    float2 stage=z;
    // Displace the field independently from the lens, lettering and panel.
    z.x+=.076*sin(z.y*3+phase*.4)+.31*scratch-.16*side+.24*room*z.y;
    z.y+=.21*pitch+.29*jump+.09*kick*sin(z.x*3+phase);
    z*=float2(1-.125*kick+.11*room,1-.105*kick-.13*pitch);
    z-=bend*float2(.54,.41);
    z*=1.+.29*charge-.34*rebound;
    z*=float2(1-.31*opening,1+.18*opening);
    float rho=length(z);
    float angle=atan2(z.y,z.x);
    float k=phase+.32*sin(phase*.6)+s[98]+.43*kick+scratch*.58;
    if(edit)k+=1.49*macro*scratch+.16*push;
    k+=bend.x*2.4-bend.y*1.8;
    float spin=angle-1.62*log(.27+rho)-k;
    float flare=sin(3*spin+.53*rho);
    float twist=(3.1+2.2*pull+shock*.48+2.9*room-1.8*pitch)*log(.28+rho);
    float t=angle-twist-k;
    float field=rho+(.12+.073*hit+.048*abs(speed))*sin(3*t)+.04*cos(5*t+k)+.095*sin(2*angle+rho*2.6-k);
    float sector=abs(fract((angle-.33*k)*.477465+.5)-.5);
    float triangle=rho*cos(sector*2.094395)*1.24;
    field=mix(field,triangle,trip*.89);
    field=mix(field,rho+.047*sin(5*angle-k),echo*.89);
    float radius=.945+shock*.155-.25*pull+.137*push+.21*kick+.36*outro;
    float d=field-radius;

    float layers=field*(26+9*pull)-1.6*shock-phase*.61+1.42*sin(t*2)-2.07*kick;
    float l=abs(fract(layers)-.5);
    float fine=1-smoothstep(.034,.12,l);
    float heavy=glow(d-.015,.012);
    float spokes=abs(fract((angle-.6*twist-phase*.14)*3.81971863)-.5);
    float gate=mix(1.f,smoothstep(.065,.10,spokes),hold);
    float crowd=smoothstep(382.f-396*lift,683.f-413*lift,p.y)*(1-smoothstep(1750.f,2060.f,p.y));
    if(portrait)crowd=1-smoothstep(1910.,2560.,p.y);
    crowd=mix(crowd,smoothstep(760.f,1340.f,length(q)),outro);
    // One continuous light field. Crossfade the controller palettes while
    // keeping the phase, bass envelopes and low-pass response uninterrupted.
    float3 split=mix(float3(.08,.78,1),float3(1,.10,.52),smoothstep(-490.f,490.f,q.x+side*128));
    float3 pro=mix(float3(.51,.22,1),float3(.04,.74,1),.19+.76*pull+.14*sin(t+beat*.36));
    pro=mix(pro,float3(1,.16,.56),saturate(-bend.x*1.66));
    float3 deck=mix(split,pro,smoothstep(743.f,780.f,f));
    tint=mix(tint,deck,smoothstep(455.f,474.f,f));
    if(edit){
        if(dual)tint=mix(mix(float3(.38,.24,1),hue,.67),aqua,saturate(-speed*2.6));
        else tint=joy ? split:pro;
    }
    tint=mix(tint,mix(float3(.32,.31,1),float3(.84,.20,1),.5+.5*sin(t+beat*.32)),outro);
    float3 night=float3(.035,.028,.084);
    float3 wash=float3(.16,.099,.37)*glow(rho-.73,.62);
    float fan=glow(d,.30)*(.23+.77*fine);
    float skip=1-trip*.64*(1-smoothstep(.16,.24,fract(3*angle/6.283-beat)));
    float lampLevel=mix(power,.86,smoothstep(458.f,474.f,f));
    float3 radiance=tint*(.33+.37*lampLevel+.32*shock)*(fan*skip+.48*heavy)*(.35+.65*gate);
    if(echo>0){
        for(int repeat=0;repeat<3;repeat++){
            float front=.4+fract((beat-4)*1.33+repeat/3.)*1.08;
            if(punch && pressed==4)front=.22+(cycles-repeat)*.75;
            radiance+=tint*glow(rho-front,.022)*(punch ? .61:.37)*echo;
        }
    }
    float3 c=night+wash+tint*glow(rho-.68,.46)*(.10+.20*lampLevel)+radiance;
    c+=tint*glow(rho-.67-.72*tick,.028)*(1-tick)*.33*shock;
    c*=.91+.09*smoothstep(0.,.6,rho);
    if(edit){
        float rest=mix(.29,1.,start);
        float focus=1.-.33*macro-.19*hold-.15*pull;
        c=mix(night,c,rest*focus);
    }
    // Reserve the darkest part of the field for the wordmark and glyphs.
    float veil=1-smoothstep(.78,1.48,length(q/float2(1260,934)));
    c=mix(c,night+float3(.037,.022,.107)*rho,outro*veil*.94);
    c+=outro*(1-veil)*tint*glow(d,.23)*(.13+.23*fine);
    // A curling luminous edge travels out from each bass strike. When an
    // effect is held, the contour takes on the shape and rhythm of its key.
    if(f<(extended ? 1052:edit ? 815:1050)){
        float motion=0;
        float waveRadius=mix(rho+.063*flare,field,trip+.58*echo);
        for(int j=0;j<2;j++){
            float u=s[100+2*j],strength=s[101+2*j];
            if(u<1){
                float distance=waveRadius-(.43+1.57*u);
                float fall=strength*(1-u)*smoothstep(.0,.14,u);
                motion+=fall*(glow(distance,.074)*.52+glow(distance,.011)
                    +.55*glow(distance+.081,.008)+.32*glow(distance+.14,.005));
            }
        }
        float beams=fract(spin*.477465+.5);
        float streak=glow(beams-.51,.016)+.48*glow(beams-.54,.009)+.25*glow(beams-.57,.004);
        float tail=glow(rho-1.24,.62)*streak*(.37+.42*hit+.32*abs(speed));
        float steps=abs(fract((angle+.63*beat)*.63662)-.5);
        float cuts=loop*smoothstep(.1,.16,steps)*glow(rho-.97-.34*sub,.03);
        float stereo=joy ? mix(.92-side,.92+side,smoothstep(-.2,.2,stage.x)):1.;
        float energy=saturate((motion+.70*tail+cuts)*stereo)*live*(edit ? start*(.72-.4*macro):1.);
        float3 front=mix(tint,float3(1),.56);
        c=mix(c,front,energy*crowd*.86);
        c+=.23*energy*tint*crowd;

        float scopeY=portrait ? mix(1775.f,1920.f,1-player):1902.f;
        if(!edit)c=mix(c,float3(.055,.038,.14),.57*glow((p.y-scopeY)/154.,1.));
        float2 local=(p-center)/zoom+float2(1024,720);
        bool left=local.x<1024;
        float age=left?s[14]:s[15];
        float2 haptic=local-(left?float2(s[72],s[73]):float2(s[74],s[75]));
        float dist=length(haptic);
        float opacity=live;
        // Independent impulse trains aligned with the two grip envelopes.
        if(!edit && ((dual && closeup<.1) || joy || f>=983)){
            float a=saturate(1-age/24);
            float energy=0;
            for(int i=0;i<4;i++){
                float u=dist-137-29*age+62*i;
                energy+=(.92-i*.17)*(aa(abs(u)-8*a)+.24*glow(u,21));
            }
            c=mix(c,tint,saturate(energy*sqrt(a)*opacity)*smoothstep(5.f,90.f,abs(q.x)));
        }
        float drive=left?s[108]:s[109];
        float travel=left?s[110]:s[111];
        float3 accent=left ? float3(.16,.84,1):float3(.96,.37,1);
        if(air && f>=351){
            // Stretch a small bank of standing waves between the moving rails.
            // The envelope follows the actual mixer's stereo width, not a timer.
            float2 arm=local-float2(1024,708);
            float span=max(155.f,.5*(s[74]-s[72])-85.f);
            float along=arm.x/span;
            float window=1-smoothstep(.71f,1.f,abs(along));
            float trail=ringAge<0 ? 0:(1-snap)*exp(-ringAge*.074);
            float amount=opening+.70*trail;
            if(amount>.001 && window>.001){
                float3 shade=mix(aqua,float3(1.,.18,.57),smoothstep(-.79,.79,along));
                float envelope=pow(max(0.f,1-along*along),.72f);
                float power=amount*envelope*(114+72*shock);
                float energy=0;
                for(int j=0;j<7;j++){
                    float v=(float(j)-3)*.24;
                    float h=power*(.70*sin(5.9*along-4.5*beat+v)+.31*sin(11.2*along+2.6*beat-v)+v*.73);
                    float d=arm.y-h;
                    energy+=(glow(d,2.5)+.22*glow(d,15))*(1-.69*abs(v));
                }
                c+=window*amount*(shade*(.51*energy+.19*glow(arm.y,158))+.19*pow(energy,1.4));
            }
            if(ringAge>=0){
                float r=length(arm*float2(1,1.21));
                float3 color=mix(split,float3(.86,.8,1),.47*snap);
                for(int j=0;j<3;j++){
                    float a=ringAge-j*mix(10.f,2.4f,snap);
                    float d=r-64-a*mix(26.f,54.f,snap);
                    if(a>=0)c+=color*max(0.f,1-a/27.f)*(.72*snap+.48)*(.63*glow(d,6)+.35*glow(d,32));
                }
                c+=snap*color*(.84*glow(r,498)*exp(-.29*ringAge)+dust(arm,ringAge,21)*1.9);
            }
        }
        if(edit && joy && (!extended || f<(air ? 351:groove ? 520:545) || f>=995)){
            // A drum head under each moving shell lights only on contact.
            float a=left?s[118]:s[119];
            float force=max(0.,1.-a/19.);
            float2 head=local-float2(left?640:1408,1310);
            float radial=length(head*float2(1.,3.8));
            float3 neon=left?aqua:float3(1.,.16,.34);
            float fade=smoothstep(0.f,100.f,abs(local.x-1024));
            float drum=.68*arc(radial,271,6)+.26*arc(radial,245,3)+.55*glow(radial-270,40);
            float ring=glow(radial-188-23*a,12)+.47*glow(radial-112-23*a,8);
            float twin=saturate(1.-max(s[118],s[119])/15.);
            c+=fade*neon*((.21+force)*drum+force*(ring+.66*glow(radial,255)));
            c+=split*.43*twin*glow(length(stage-float2(0,.89)),1.05);
            c+=fade*mix(neon,float3(1),.49)*dust(head,a,left?13:17)*2.;
        }
        if(closeup>0){
            // Pressure fronts travel from Blender's grip anchors. Use the
            // actual rendered silhouette for a pair of displaced edge echoes.
            float direction=left?-1.:1.;
            float2 axis=normalize(float2(direction*.67,1));
            float2 at=local/float2(2048,1440);
            float spread=0;
            for(int j=1;j<=3;j++){
                float2 offset=axis*j*(19+52*abs(travel))/float2(2048,1440);
                float edge=pads.sample(blurSample,at-offset,level(1)).a;
                edge-=pads.sample(blurSample,at-offset+axis*6/float2(2048,1440),level(1)).a;
                spread+=abs(edge)*(1.-.22*j);
            }
            float mask=1-smoothstep(220.,520.,dist);
            c+=accent*spread*mask*min(1.,drive*2.8);
            float pressure=0;
            if(edit){
                float a=left?s[120]:s[121];
                float u=saturate(a/21.);
                float front=dist-118-609*(1.-(1.-u)*(1.-u));
                pressure=(1.-u)*(.63*glow(front,47)+glow(front,7)+.79*glow(front+41,4)+.48*glow(front+74,3));
                c+=mix(accent,float3(1),.54)*dust(haptic,a,left?9:31)*2.35*closeup;
            }else for(int j=0;j<4;j++){
                float age=f-round((14+.5*j)*3600/152);
                if(age<0 || age>=23 || (j==0 && !left) || (j==1 && left))continue;
                float u=age/23;
                float front=dist-118-555*(1-(1-u)*(1-u));
                pressure+=(1-u)*(.52*glow(front,41)+glow(front,7)
                    +.85*glow(front+39,4)+.60*glow(front+68,3));
            }
            float strength=closeup*smoothstep(48.,260.,abs(local.x-1024));
            c+=accent*strength*(.70*pressure+.60*drive*glow(dist,275));
            c=mix(c,float3(.93,.97,1),saturate(pressure-.94)*strength);
        }
        if(!edit && f<36){
            // A pair of pressure fronts moves from the grips on the first kick.
            float age=clamp(f/36,0.f,1.f);
            float band=dist-108-800*age;
            float3 flash=left ? aqua:float3(.81,.35,1);
            c+=flash*start*(1-age)*(.62*glow(band,44)+.95*glow(band,9)+.64*glow(band+56,5));
            c*=.66+.34*start;
        }
        float strike=0;
        if(squeeze){
            // Pull the wavefronts in as the hands squeeze. Release both at
            // the same instant, expanding from the filmed grips independently.
            float clock=left?s[93]:s[94];
            strike=(clock>0 ? exp(-.15*(clock-1)):0.)+rebound*.45;
            c+=accent*glow(dist-395.+105.*charge,33.)*charge*.6;
            if(clock>0){
                float t=clock-1;
                float u=dist-164.-t*(f>=829 ? 39.:25.);
                float ridges=glow(u,6.)+.57*glow(u+42.,4.)+.30*glow(u+84.,3.);
                c+=accent*strike*(1.55*ridges+.48*glow(u,41.)+.54*glow(dist,360.));
                if(f>=829)c+=accent*1.56*dust(haptic,t,left ? 17:29);
            }
        }
        c=padShade(local,pads,geom,c,opacity);
        if(squeeze){
            float2 uv=local/float2(2048,1440);
            float inside=pads.sample(blurSample,uv,level(0)).a;
            float rim=1.-pads.sample(blurSample,uv,level(5.4)).a;
            c+=inside*glow(dist,385.)*accent*((1.89*rim+.12)*strike+.59*rim*charge);
            // These anchors move with the actual ZL and ZR meshes.
            float2 anchor=left ? float2(s[86],s[87]):float2(s[88],s[89]);
            float sideSign=left ? -1.:1.;
            float2 offset=float2(sideSign*144.,-146.);
            float2 delta=local-anchor;
            float2 tag=delta-offset;
            float on=(pressed & (left ? 1024u:2048u))!=0 ? 1.:0.;
            float show=smoothstep(746.f,756.f,f)*(1.-smoothstep(829.f,840.f,f));
            float3 led=mix(float3(.74,.78,.96),accent,on);
            float leash=length(delta-offset*clamp(dot(delta,offset)/dot(offset,offset),0.f,1.f));
            c=mix(c,led,show*max(aa(leash-2.6),aa(length(delta)-12.)));
            c+=show*led*on*(.77*glow(length(delta),49.)+.62*arc(length(delta),32.+strike*24.,4.));
            float badge=rect(tag,float2(79.,48.),24.);
            c=mix(c,led,show*aa(badge));
            c=mix(c,ink,show*aa(badge+4.)*(1.-.44*on));
            if(badge<0)c=over(c,type.sample(px,tag+float2(left ? 720.:1440.,3420.)),show);
        }
        if(edit && dual){
            float2 uv=local/float2(2048,1440);
            float silhouette=pads.sample(blurSample,uv,level(0)).a;
            float2 at=.5*float2(s[76]+s[78],s[77]+s[79]);
            c*=1.-silhouette*(.15*(1.-start)+.40*macro*smoothstep(223.f,597.f,length(local-at)));
        }
        if(closeup>0){
            float2 at=local/float2(2048,1440);
            float silhouette=pads.sample(blurSample,at,level(0)).a;
            float rim=1-pads.sample(blurSample,at,level(5.2)).a;
            c+=accent*silhouette*drive*(1.48*rim+.12)*glow(dist,334);
        }
        if(dual){
            // Bloom from the visible emission pass, including occlusion by the shell.
            float2 uv=local/float2(2048,1440);
            float3 nearGlow=diffuser.sample(blurSample,uv,level(3.4)).rgb;
            float3 wideGlow=diffuser.sample(blurSample,uv,level(5.7)).rgb;
            float3 halo=(nearGlow*1.95+wideGlow*3.8)*start;
            c=mix(c,hue,saturate(max(halo.x,max(halo.y,halo.z))*.77));
            c+=halo*.28;
        }
        // Markers follow actual animated cap and hinge world coordinates.
        if((dual || joy) && (pressed!=0 || pitch>.05)){
            int slot=joy ? ((pressed==16 || pressed==32) ? 86:88):(pressed==8 || pressed==16) ? 86:pressed==4 ? 88:pressed==16384 ? 92:90;
            float2 delta=local-float2(s[slot],s[slot+1]);
            float rr=length(delta);
            float radius=joy ? 50:slot==92 ? 103:slot==90 ? 49:66;
            if(edit)c+=float3(.33,.55,1)*.32*glow(rr,139);
            float wave=fract(beat*(pressed==8 ? 3.:1.));
            if(punch && (pressed==8 || pressed==4)){
                wave=sweep;
                float reach=pressed==8 ? 150.f:440.f;
                float front=rr-radius-reach*wave;
                c+=mix(aqua,purple,wave)*(.72*arc(front,0,5)+.39*glow(front,24))*(1-wave);
            }
            float3 cue=joy ? float3(.83,.77,1):(edit ? mix(aqua,float3(.6,.64,1),.28):tint);
            c=mix(c,cue,(1-wave)*(.38*glow(rr-radius-88*wave,18)+.6*arc(rr,radius+88*wave,3)));
            c=mix(c,cue,aa(rr-radius)*.28);
            c=mix(c,cue,arc(rr,radius,9));
            c=mix(c,float3(1),arc(rr,radius-2,3));
            if(dual && slot==90){
                float2 label=delta+float2(0,137);
                c=mix(c,tint,aa(rect(label,float2(72,45),30)));
                float progress=saturate(abs(atan2(delta.x,-delta.y))/3.14159);
                c=mix(c,float3(1),arc(rr,68,5)*smoothstep(progress-.03,progress+.03,pitch));
                if(abs(label.x)<70 && abs(label.y)<40)c=over(c,type.sample(px,label+float2(1080,2850)));
            }
        }
        if(dual && (edit ? macro>.01:beat>9.76 && beat<14.0)){
            float strength=edit ? macro:smoothstep(231.f,239.f,f)*(1-smoothstep(323.f,332.f,f));
            float2 axis=float2(s[78]-s[76],s[79]-s[77]);
            float2 dx=normalize(axis);
            float2 offset=local-.5*float2(s[76]+s[78],s[77]+s[79]);
            float2 touch=float2(dot(offset,dx)*447/length(axis),dot(offset,float2(-dx.y,dx.x)));
            float2 dial=touch-float2(scratch*206,0);
            float r=length(dial);
            float track=aa(rect(touch,float2(215,4),4));
            if(edit){
                // The touchpad becomes a scrubbable waveform, aligned to its own 3D axes.
                int j=clamp(int(round(touch.x/8.)), -26,26);
                float h=(5+39*s[42+j])*(1.-smoothstep(21.f,28.f,abs(float(j))));
                float rib=aa(rect(touch-float2(j*8,0),float2(2.4,h),2));
                float3 stroke=mix(float3(.065,.04,.26),float3(.24,.15,.8),saturate(touch.x/420+.5));
                c=mix(c,stroke,.77*strength*rib);
                c+=aqua*glow(dial.x,26)*glow(dial.y,66)*.25*strength;
            }
            c=mix(c,purple,(.41*track+.42*glow(r,100))*strength);
            float trail=aa(rect(touch-float2(103*scratch,0),float2(103*abs(scratch)+5,8),8));
            c=mix(c,tint,strength*max(trail,aa(r-47)));
            c=mix(c,float3(1),strength*max(arc(r,46,4),aa(r-18)));
            c=mix(c,purple,.7*strength*arc(r,68+43*abs(speed),3));
        }
        if(alternate && f>=(groove ? 700:758) && f<858){
            // Cap centre comes from the evaluated Blender gimbal. The stroke
            // and chevron follow the same analog axes as the audio engine.
            float2 offset=local-float2(s[76],s[77]);
            float travel=length(bend);
            float amount=smoothstep(.015,.21,travel);
            float2 dir=bend/max(.0001,travel);
            float2 arrow=float2(dot(offset,float2(-dir.y,dir.x)),dot(offset,dir));
            float r=length(offset);
            float3 light=mix(float3(.22,.86,1.),float3(1,.26,.61),saturate(-dir.x));
            c+=light*amount*(.44*glow(r-101,26)+.20*glow(r-140,67));
            c=mix(c,light,arc(r,100,6)*amount);
            float head=133+travel*71;
            float stem=aa(rect(arrow-float2(0,.5*(head+111)),float2(5,.5*(head-111)),5));
            float point=aa(abs(arrow.y-head+.84*abs(arrow.x))-6)*aa(abs(arrow.x)-32);
            c=mix(c,mix(light,float3(1),.55),amount*max(stem,point));
        }
        if(!dual && !joy && (pressed==1 || pressed==32768)){
            bool echo=pressed==32768;
            float2 center=echo ? float2(s[78],s[79]):float2(s[76],s[77]);
            float2 d=local-center;
            float r=length(d), radius=echo ? 89.:58.;
            float u=fract(elapsed*1.2);
            float3 a=echo ? aqua:float3(1,.34,.72);
            float ray=echo ? r-radius-u*165.:abs(d.x+.52*d.y)-u*175.;
            c+=a*(.37*glow(r-radius,33)+.5*glow(ray,13)*(1-u)*glow(r,246));
            c=mix(c,a,arc(r,radius,8));
            c=mix(c,float3(1),arc(r,radius-2,3));
        }
        if(loopSection){
            float2 target=float2(s[76],s[77]);
            float2 offset=float2(159,max(-99.f,122-target.y));
            float2 badge=(local-target-offset)/(edit ? 1.33:1.);
            if(edit && hold>0.){
                float rr=length(local-target);
                float3 light=mix(aqua,purple,sub);
                c+=light*(.6*glow(rr,112)+.64*arc(rr,66+125*sub,5)*(1-sub));
            }
            float span=clamp(dot(local-target,offset)/dot(offset,offset),0.f,1.f);
            float line=length(local-target-span*offset);
            c=mix(c,mix(ink,purple,hold),.87*aa(line-2.6));
            c=mix(c,float3(1),aa(length(local-target)-15));
            c=mix(c,purple,aa(length(local-target)-10));

            float mask=aa(rect(badge,float2(63,48),32));
            c=mix(c,purple,hold*.67*(1-sub)*arc(length(local-target),53+sub*141,5)*smoothstep(94.f,154.f,local.y));
            c=mix(c,mix(ink,purple,hold),mask);
            if(mask>0)c=over(c,type.sample(px,badge+float2(1080,3200)));
        }
        if(extended ? ((f>=858 && f<990)||(!dual && !joy && pull>.015)):edit ? (f>=564 && f<663):(beat>36.2 && beat<41.95)){
            float2 origin=local-float2(s[78],s[79]);
            float r=length(origin);
            if(mounted){
                // Follow the smaller moving cap until the filter opens.
                float amount=smoothstep(0.f,.20f,pull);
                float3 ray=mix(aqua,float3(.84,.89,1.),1.-pull);
                float u=fract(beat);
                c+=ray*amount*(.37*glow(r-88,23)+.68*arc(r,91,5));
                c+=ray*(1.-u)*amount*.54*arc(r,96+97*u,3);
                float2 tip=origin-float2(0,106+23*pull);
                c=mix(c,ray,amount*aa(abs(tip.y+.74*abs(tip.x))-5)*aa(abs(tip.x)-27));
            }else{
                c=mix(c,aqua,.52*pull*glow(r-92,28));
                c=mix(c,mix(purple,aqua,pull),arc(r,95,6));
                float2 tip=origin-float2(0,126+10*pull);
                c=mix(c,mix(purple,aqua,pull),aa(abs(tip.y+.81*abs(tip.x))-6)*aa(abs(tip.x)-35));
            }
        }
        // A real SwiftUI panel with its native waveform, phase and filter strip.
        float scale=portrait ? 1.19:(dual?.922:1.f);
        float2 size=float2(1392,portrait ? layout.w+742:(dual?layout.y:joy?layout.x:layout.z));
        if(edit){
            scale=portrait ? 1.265:1.10;
            size.y=layout.w+(air ? 725:446);
        }
        float2 x=(p-(portrait ? float2(1080,edit?2685:2755):float2(931,1080)))/scale;
        if(air && portrait)x.y-=139.5;
        float box=rect(x,.5*size,76);
        float reveal=smoothstep(dismiss+9,dismiss+17,f);
        if(edit)reveal=smoothstep(37.f,48.f,f)*(1-finale);
        if(mounted)reveal*=1.-smoothstep(977.f,984.f,f);
        if(box<380 && reveal>0){
            float sd=rect(x-float2(0,68),.5*size,76);
            c=mix(c,ink,(.152*glow(max(sd,0.f),124)+.088*glow(max(box,0.f),22))*opacity*reveal);
            if(box<1){
                float2 pt=x+.5*size;
                float4 panel=ui.sample(px,pt+float2(0,joy ? 0.f:layout.x+(dual ? 0.f:layout.y)));
                float2 v=pt-float2(72,layout.w);
                if(all(v>=0.f) && all(v<float2(1248,380))){
                    float4 scope=meter.sample(px,v);
                    if(punch && !squeeze && pressed!=0 && v.y>132 && v.y<330){
                        // Read head follows each repeated slice. Echoes trail it at decreasing gain.
                        float u=(v.x-48)/1152;
                        float beam=0;
                        if(pressed==4){
                            for(int j=0;j<3;j++)beam+=glow(u-(cycles-j)*.78,.057)/(1+j);
                        }else{
                            float count=pressed==8 ? 6.f:4.f;
                            float pos=u*count;
                            beam=glow(pos-cycles,.25)+.29*glow(fract(pos+.5)-.5,.085);
                        }
                        scope.rgb=mix(scope.rgb,float3(1),saturate(beam)*smoothstep(.23,.56,scope.b));
                    }
                    panel.rgb=over(panel.rgb,scope);
                }
                c=over(c,panel,opacity*aa(box)*reveal);
            }
        }
        if(player>0){
            float2 playerPoint=portrait ? (p-float2(1080,2565))/1.11:x*1.07;
            c=transport(c,playerPoint,f,player,portrait,s,type);
        }
        float2 spec=p-float2(center.x,scopeY);
        if(!edit && abs(spec.x)<784 && abs(spec.y)<178){
            int idx=clamp(int(abs(spec.x)/14),0,55);
            float value=s[16+idx]*start;
            // Read the live cutoff on the same logarithmic axis as the mirrored FFT.
            float edge=s[10]<0 ? clamp(log2(abs(s[10])/35.16)/8.86,0.f,1.f)*784:784;
            float lit=1-smoothstep(edge-12,edge+20,abs(spec.x));
            float slice=hold*(1-smoothstep(.0,.13,abs(fract((spec.x+784)/392)-sub)));
            float shape=rect(float2(fract(spec.x/14)*14-7,spec.y),float2(4.1,6+137*value),4);
            float3 bar=mix(float3(.76,.73,1),mix(tint,float3(1),.29),saturate(value*.96+.11+slice));
            c=mix(c,bar,aa(shape)*opacity*mix(.16f,1.f,lit));
            if(s[10]<0)c=mix(c,aqua,smoothstep(0.f,.13f,pull)*aa(rect(float2(abs(spec.x)-edge,spec.y),float2(3.4,124),3)));
        }
    }
    // Keep the identity independent of camera movement and clear the end card.
    if(compact && live>0){
        float2 title=(p-float2(canvasCenter.x,portrait ? 229.f:141.f))/(portrait ? .82f:.72f);
        if(abs(title.y)<300 && abs(title.x)<1010){
            float falloff=glow(title.x,570)*glow(title.y,157);
            c=mix(c,float3(.03,.028,.087),.62*falloff*live);
            if(all(abs(title)<float2(510,90))){
                float4 text=type.sample(px,title+float2(1080,2250));
                c=over(c,text,live);
            }
        }
    }
    if(outro>0){
        float2 v=(p-canvasCenter)/(portrait ? 1.06:1.);
        if(v.y> -490 && v.y<734)c=over(c,type.sample(px,v+float2(1080,1300)),smoothstep(.38,1.,outro));
        // Hold the dual-wave mark still while the outer field continues on beat.
        float scale=.77+.14*outro+.037*s[19]*(1.-outro);
        float2 mark=(v+float2(0,584))/scale;
        if(all(abs(mark)<float2(256))){
            float4 symbol=type.sample(px,mark+float2(1080,576));
            float glint=glow(mark.x+mark.y*.41+340.-800.*smoothstep(.17,1.,outro),79.);
            symbol.rgb+=symbol.a*glint*.17;
            c=over(c,symbol,outro);
        }
    }
    output.write(float4(c,1),gid);
}
