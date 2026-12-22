#include <metal_stdlib>
using namespace metal;
struct V {float4 xyzIndex,normalKind,paint;};
struct Point {float4 clip [[position]];float3 pos,N,local,eye;float4 paint;float kind [[flat]];};
constant float3 keyLight=float3(-.545,.622,.562);
float3 lightPos(float3 w){
    float3 x=normalize(cross(float3(0,1,0),keyLight));
    return float3(dot(x,w),dot(cross(keyLight,x),w),dot(keyLight,w));
}
vertex float4 cast(uint id [[vertex_id]],device V *mesh [[buffer(0)]],device float4x4 *poses [[buffer(1)]]){
    float4 v=mesh[id].xyzIndex;
    float3 p=lightPos((poses[int(v.w)]*float4(v.xyz,1)).xyz);
    return float4(p.xy/3.85,.5-p.z/9,1);
}
vertex Point studio(uint id [[vertex_id]],device V *mesh [[buffer(0)]],device float4x4 *poses [[buffer(1)]],constant float &distance [[buffer(2)]]){
    V v=mesh[id];float4x4 pose=poses[int(v.xyzIndex.w)];
    float3 p=(pose*float4(v.xyzIndex.xyz,1)).xyz;
    float w=distance-p.z;
    Point q;
    q.clip=float4(p.xy*(270*distance)/float2(1024,720),w*1.5-distance*.63559322,w);
    q.eye=float3(0,0,distance)-p;
    q.pos=p;q.local=v.xyzIndex.xyz;
    q.N=(pose*float4(v.normalKind.xyz,0)).xyz;
    q.kind=v.normalKind.w;q.paint=v.paint;
    return q;
}
float hash3(float3 point){
    float3 p=fract(point*.1031);
    p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}
struct Surfaces {half4 light [[color(0)]];half4 geom [[color(1)]];half4 diffuser [[color(2)]];};
float falloff(float x){return exp2(-x*x);}
float strip(float3 R,float3 D,float w,float h,float blur){
    D=normalize(D);
    float3 x=normalize(cross(float3(0,1,0),D)),y=cross(D,x);
    float facing=dot(R,D);
    float2 d=abs(float2(dot(R,x),dot(R,y)))-float2(w,h)*facing;
    return smoothstep(.0,.29,facing)*falloff(length(max(d,0.0f))/blur);
}
fragment Surfaces surface(Point q [[stage_in]],depth2d<float> map [[texture(0)]],constant float *s [[buffer(0)]]){
    float3 V=normalize(q.eye),N=normalize(q.N);
    if(dot(V,N)<0)N=-N;
    float3 n=N;
    int m=int(q.kind);
    float3 base=q.paint.rgb;
    float rough=q.paint.w;
    float grain=hash3(floor(q.local*243))-.5;
    float grit=.018;
    if(m==1 || m==2)grit=.093;
    if(m==3 || m==4 || m==5 || m==9)grit=.04;
    if(m==8 || m==11)grit=.003;
    if(m==2){
        float2 node=q.local.xy*31;
        node.x+=.5*fract(floor(node.y)*.5)*2;
        float2 uv=fract(node)-.5;
        float ring=falloff(length(uv)*3.7);
        n.xy-=uv*ring*1.10;
        base*=1-.36*ring;
    }
    if(m==1 && length(q.local.xy)<.38){
        float2 r=q.local.xy;
        float theta=atan2(r.y,r.x);
        n.xy+=float2(r.y,-r.x)*.14*sin(theta*106)*smoothstep(.24,.295,length(r));
    }
    float3 micro=float3(grain,hash3(floor(q.local*196)+9)-.5,hash3(floor(q.local*178)-4)-.5);
    n=normalize(n+grit*micro);
    base*=1+grain*grit*2;
    float3 R=reflect(-V,n);
    float3 p=lightPos(q.pos+N*.005);
    float2 uv=p.xy*float2(.5,-.5)/3.85+.5;
    float z=.5-p.z/9;
    constexpr sampler ds(filter::linear,address::clamp_to_edge,compare_func::less_equal);
    float occ=0;
    for(int i=0;i<13;i++){
        float theta=2.4*i;
        occ+=map.sample_compare(ds,uv+float2(cos(theta),sin(theta))*sqrt(float(i))*.0017,z-.00145);
    }
    occ/=13;
    float diffuse=max(0.f,dot(n,keyLight))*(.16+.84*occ);
    float sky=.144+.087*n.y+.046*n.x;
    float3 energy=sky*float3(.84,.905,1)+diffuse*float3(1.08,1.033,.984);
    energy+=max(0.f,dot(n,float3(.82,-.3,.48)))*float3(.33,.33,.385);
    energy+=max(0.f,dot(n,float3(.52,.69,-.5)))*float3(.38,.56,.93);
    float blur=rough*rough+.033;
    float3 radiance=strip(R,float3(-.76,1.1,.92)-.12*q.pos,.84,.33,blur)*float3(2.5,2.43,2.4)*(.13+.87*occ);
    radiance+=strip(R,float3(.85,.07,.21)-.07*q.pos,.082,.79,blur)*float3(.71,.82,1.18);
    radiance+=strip(R,float3(-.65,.36,-.78),.083,.89,blur)*float3(.48,.76,1.38);
    radiance+=strip(R,float3(.5,1,-.7),.93,.072,blur)*float3(1.7,1.71,1.97);
    radiance+=strip(R,float3(-.3,-1,-.23),.84,.09,blur)*float3(.49,.35,.30);
    // Narrow soft boxes in front of the soft key put highlights on the moving bevels.
    radiance+=strip(R,float3(.11,.61,.92)-.22*q.pos,.86,.039,blur*.78)*float3(1.86,1.95,2.21);
    radiance+=strip(R,float3(-.82,-.18,.56)-.19*q.pos,.048,.66,blur)*float3(.96,1.34,1.73);
    float edge=powr(saturate(1-dot(V,n)),4.f);
    float spec=m==11 || m==12?.05:m==1?.27:m==2?.29:m==8?2.25:m==14?1.46:m==0?1.25:.73;
    float3 light=base*energy+radiance*(.05+.53*edge)*spec/(.71+5*rough*rough);
    light+=edge*float3(.038,.056,.096)*spec;
    if(m==8)light+=.29*edge;
    if(m==9 || m==15){
        // Smoked cover with a faint second reflection from its inner surface.
        float2 at=q.local.xy-V.xy*.035;
        float rib=falloff((abs(at.x)-1.67+.36*at.y)*66);
        if(m==9) {
            float2 a=float2(abs(at.x),at.y);
            float2 pad=a-float2(.39,.74);
            float boss=falloff((length(pad)-.229)*68);
            float arch=falloff((length(a-float2(1.47,.746))-.646)*72);
            float2 b=a-float2(.795,-.045);
            float support=falloff((length(b)-.579)*69);
            float screw=falloff((length(a-float2(.171,-.063))-.065)*93);
            float ribs=falloff((a.y+.646)*55)*smoothstep(.16,.91,a.x);
            light*=1.-.21*min(1.,boss+arch+support+screw+ribs);
        }
        float trace=falloff((abs(at.y)-.298)*120);
        light+=float3(.0025,.003,.004)*(rib+trace);
        light+=.008*strip(R,float3(-.72,.76,.85)-.14*q.pos,.63,.24,.20);
    }
    if(m==2) light+=base*.37;
    if(m==15) light+=base*.16;
    if(m==9) {
        light+=base*(.19+.12*n.y)+.043*strip(R,float3(-.1,.58,.83)-.06*q.pos,.84,.13,.32);
    }
    if(m==3){
        float k=clamp((q.local.y+2.)*.25,0.f,1.f);
        light*=float3(1.02,1.13,1.06)*(.89+.24*k);
    }
    float3 led=float3(s[83],s[84],s[85]);
    if(m==4 || m==5 || m==10){
        float rimGlow=falloff((abs(q.local.x)-1.055)*10)*smoothstep(.35,.87,q.local.z);
        light+=led*led*1.44*rimGlow;
    }
    if(m==1 || m==2 || m==10){
        float sheen=falloff((dot(N,V)-.17)*3);
        light+=sheen*float3(.009,.012,.019);
    }
    if(m==11 && base.r>.6) light+=.39*base;
    if(m==6) light=led*led*(8+5*max(s[12],s[13]));
    if(m==7)light=base.g>.6?float3(.08,1,.22):float3(.67,.81,1);
    // Film shoulder, preserving texture on the white shell and detail in graphite.
    light=light*(1+.21*light)/(.88+.79*light);
    return {half4(half3(light),1),half4(half3(N),half(q.pos.z)),half4(m==6 ? half3(led):half3(0),1)};
}
constexpr sampler blurSample(coord::normalized,filter::linear,mip_filter::linear,address::clamp_to_zero);
float3 padShade(float2 pixel,texture2d<float> color,texture2d<float> geom,float3 background,float opacity){
    float2 uv=pixel/float2(2048,1440);
    float contact=color.sample(blurSample,uv-float2(.014,.052),level(6.6)).a;
    float broad=color.sample(blurSample,uv-float2(.02,.071),level(7.6)).a;
    background=mix(background,float3(.094,.062,.18),(.155*broad+.22*contact)*opacity);
    float4 base=color.sample(blurSample,uv,level(0));
    if(base.a<.001)return background;
    float4 pos=geom.sample(blurSample,uv,level(0))/base.a;
    float3 n=normalize(pos.xyz);
    float sum=0;
    for(int j=0;j<24;j++){
        float a=j*2.39996;
        float2 v=float2(cos(a),sin(a))*(3.1+.165*j*j);
        float4 hit=geom.sample(blurSample,uv+v/float2(2048,1440),level(0));
        float3 r=float3(v*float2(1,-1)/270,hit.w-pos.w);
        sum+=smoothstep(.7,.97,dot(hit.xyz,hit.xyz))*max(0.f,dot(n,normalize(r))-.044)/(1+14*dot(r,r));
    }
    float shade=exp(-.105*sum);
    float3 rgb=powr(max(base.rgb/base.a*shade,0.f),float3(.461));
    return mix(background,rgb,opacity*base.a);
}
