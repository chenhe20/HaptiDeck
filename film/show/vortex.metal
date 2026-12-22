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
kernel void film(texture2d<float> pads [[texture(0)]],texture2d<float> geom [[texture(1)]],
                 texture2d<float> ui [[texture(3)]],
                 texture2d<float> type [[texture(4)]],texture2d<float> meter [[texture(5)]],
                 texture2d<float,access::write> output [[texture(6)]],constant float *s [[buffer(0)]],
                 constant float &f [[buffer(1)]],uint2 gid [[thread_position_in_grid]]) {
    float2 p=float2(gid)+.5;
    bool joy=f<400,dual=f>=400 && f<600,pro=f>=600;

    float lift=smoothstep(81.f,126.f,f);
    float title=1-smoothstep(79.f,102.f,f);
    bool loopSection=f>=600 && f<800;
    float phase=s[8],scratch=s[4],speed=s[5],hold=s[6],pull=s[7];
    float tick=fract(f/25.f),sub=fract(4*f/25.f);
    float shock=max(s[12],s[13]),push=hold*exp(-sub*3.3);
    float outro=smoothstep(1080.f,1100.f,f);
    float intro=smoothstep(-3.f,23.f,f);
    float2 center=float2(2720,mix(1126.f,947.f,lift));
    float zoom=1.0+.215*lift;
    float2 q=p-mix(center,float2(1920,1080),outro);
    float3 purple=float3(.39,.17,.97),aqua=float3(.01,.70,.96),red=float3(1,.22,.36);
    float3 tint=joy?mix(aqua,red,smoothstep(-330.f,330.f,q.x)):dual?mix(purple,float3(.99,.15,.59),.5+.5*scratch):mix(purple,aqua,pull);
    // Nested contour ribbons. Touch velocity integrates to the angle of the field.
    float2 z=q/float2(1020,750+lift*106);
    z.x+=.08*sin(z.y*3+phase*.4)+.22*scratch;
    float rho=length(z);
    float angle=atan2(z.y,z.x);
    float k=phase+.32*sin(phase*.6);
    float twist=(3.1+2.2*pull+shock*.48)*log(.28+rho);
    float t=angle-twist-k;
    float field=rho+.123*sin(3*t)+.04*cos(5*t+k)+.095*sin(2*angle+rho*2.6-k);
    float radius=1.04+shock*.23-.33*pull+.11*push+.27*outro;
    float d=field-radius;
    float envelope=glow(d,.34);
    float layers=field*32-4.5*shock-phase*.61+1.7*sin(t*2);
    float l=abs(fract(layers)-.5);
    float fine=1-smoothstep(.029,.112,l);
    float heavy=glow(d-.015,.012);
    float spokes=abs(fract((angle-.6*twist-phase*.14)*3.81971863)-.5);
    float gate=mix(1.f,smoothstep(.065,.10,spokes),hold);
    float crowd=smoothstep(382.f-396*lift,683.f-413*lift,p.y)*(1-smoothstep(1750.f,2060.f,p.y));
    crowd=mix(crowd,smoothstep(760.f,1340.f,length(q)),outro);
    float3 c=mix(float3(.988,.985,.978),float3(.928,.932,.984),.53+.46*sin(p.x*.0015+p.y*.002+phase*.12));
    float density=.25+.1*sin(t+rho*3)+.42*shock+.17*abs(speed)+.14*hold;
    c=mix(c,tint,clamp((envelope*(fine*density+.075)+heavy*.48)*gate*crowd,0.f,.89f));
    c=mix(c,tint,.12*glow(rho-.66,.64)*crowd);
    if(f<1100){
        float2 local=(p-center)/zoom+float2(1024,720);
        bool left=local.x<1024;
        float age=left?s[14]:s[15];
        float2 haptic=local-(left?float2(s[72],s[73]):float2(s[74],s[75]));
        float dist=length(haptic);
        float opacity=intro*(1-outro);
        // Independent impulse trains aligned with the two grip envelopes.
        if(joy || f>=1000){
            float a=saturate(1-age/24);
            float energy=0;
            for(int i=0;i<4;i++){
                float u=dist-137-29*age+62*i;
                energy+=(.92-i*.17)*(aa(abs(u)-8*a)+.24*glow(u,21));
            }
            c=mix(c,tint,saturate(energy*sqrt(a)*opacity)*smoothstep(5.f,90.f,abs(q.x)));
        }
        c=padShade(local,pads,geom,c,opacity);
        if(dual && f>=416 && f<584){
            float strength=smoothstep(416.f,425.f,f)*(1-smoothstep(575.f,584.f,f));
            float2 axis=float2(s[78]-s[76],s[79]-s[77]);
            float2 dx=normalize(axis);
            float2 offset=local-.5*float2(s[76]+s[78],s[77]+s[79]);
            float2 touch=float2(dot(offset,dx)*447/length(axis),dot(offset,float2(-dx.y,dx.x)));
            float2 dial=touch-float2(scratch*206,0);
            float r=length(dial);
            float track=aa(rect(touch,float2(215,4),4));
            c=mix(c,purple,(.41*track+.42*glow(r,100))*strength);
            float trail=aa(rect(touch-float2(103*scratch,0),float2(103*abs(scratch)+5,8),8));
            c=mix(c,tint,strength*max(trail,aa(r-47)));
            c=mix(c,float3(1),strength*max(arc(r,46,4),aa(r-18)));
            c=mix(c,purple,.7*strength*arc(r,68+43*abs(speed),3));
        }
        if(loopSection){
            float2 target=float2(s[76],s[77]);
            float2 offset=float2(159,max(-99.f,122-target.y));
            float2 badge=local-target-offset;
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
        if(f>=800 && f<1000){
            float2 origin=local-float2(s[78],s[79]);
            float r=length(origin);
            c=mix(c,aqua,.52*pull*glow(r-92,28));
            c=mix(c,mix(purple,aqua,pull),arc(r,95,6));
            float2 tip=origin-float2(0,126+10*pull);
            c=mix(c,mix(purple,aqua,pull),aa(abs(tip.y+.81*abs(tip.x))-6)*aa(abs(tip.x)-35));
        }
        if(title>0){
            float2 label=p-float2(2720-1080,94+46*(1-intro)-40*(1-title));
            if(label.y>0 && label.y<400)c=over(c,type.sample(px,label),title*opacity);
        }
        // A real SwiftUI panel with its native waveform, phase and filter strip.
        float scale=dual?.922:1.f;
        float2 size=float2(1392,dual?2032:1384);
        float2 x=(p-float2(931,1080+64*(1-intro)))/scale;
        float box=rect(x,.5*size,76);
        if(box<380){
            float sd=rect(x-float2(0,68),.5*size,76);
            c=mix(c,ink,(.152*glow(max(sd,0.f),124)+.088*glow(max(box,0.f),22))*opacity);
            if(box<1){
                float2 pt=x+.5*size;
                float4 panel=ui.sample(px,pt+float2(0,joy?0:dual?1384:3416));
                float2 v=pt-float2(72,240);
                if(all(v>=0.f) && all(v<float2(1248,380))){
                    float4 scope=meter.sample(px,v);
                    panel.rgb=over(float3(.132,.137,.16),scope);
                }
                c=over(c,panel,opacity*aa(box));
            }
        }
        float2 spec=p-float2(2720,1902);
        if(abs(spec.x)<784 && abs(spec.y)<178){
            int idx=clamp(int(abs(spec.x)/14),0,55);
            float value=s[16+idx];
            // Read the live cutoff on the same logarithmic axis as the mirrored FFT.
            float edge=s[10]<0 ? clamp(log2(abs(s[10])/35.16)/8.86,0.f,1.f)*784:784;
            float lit=1-smoothstep(edge-12,edge+20,abs(spec.x));
            float slice=hold*(1-smoothstep(.0,.13,abs(fract((spec.x+784)/392)-sub)));
            float shape=rect(float2(fract(spec.x/14)*14-7,spec.y),float2(4.1,6+137*value),4);
            float3 bar=mix(ink,tint,saturate(value*.96+.11+slice));
            c=mix(c,bar,aa(shape)*opacity*mix(.16f,1.f,lit));
            if(s[10]<0)c=mix(c,aqua,smoothstep(0.f,.13f,pull)*aa(rect(float2(abs(spec.x)-edge,spec.y),float2(3.4,124),3)));
        }
    }
    if(outro>0){
        float2 v=p-float2(1920,1080);
        if(v.y> -296 && v.y<415)c=over(c,type.sample(px,v+float2(1080,2730)),outro);
        if(abs(v.y-930)<60)c=over(c,type.sample(px,v+float2(1080,2550)),outro);
        for(int i=-3;i<=3;i++){
            float dy=40+93*(.5+.5*sin(i*1.5+phase*4))+s[16+abs(i)*8]*80;
            float dd=rect(v-float2(52*i,-394),float2(15,dy),15);
            c=mix(c,purple,outro*aa(dd));
        }
    }
    output.write(float4(c,1),gid);
}
