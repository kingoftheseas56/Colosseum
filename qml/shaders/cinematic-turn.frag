#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float progress;
    float direction;
    float gloss;
    float aspect;
    float corner;
    float single;
    float flip;
    float shade;     // a paused spread rests in shade
} u;
layout(binding=1) uniform sampler2D aLeft;
layout(binding=2) uniform sampler2D aRight;
layout(binding=3) uniform sampler2D bLeft;
layout(binding=4) uniform sampler2D bRight;
const float PI=3.14159265;
vec4 paper(vec2 uv, bool second, bool right, float light, float shine, float raised) {
    vec4 ink=second?(right?texture(bRight,uv):texture(bLeft,uv)):(right?texture(aRight,uv):texture(aLeft,uv));
    // The gutter only darkens while a leaf is in the air, so the turn starts and lands on the flat scan.
    float spine=right?uv.x:1.-uv.x;
    float shade=1.-sin(u.progress*PI)*(1.-raised)*(.22*exp(-spine*42.)+.22*exp(-spine*220.));
    return vec4(ink.rgb*light*shade+shine*ink.a,ink.a);
}
void main(){
    bool forwards=u.direction>0.;
    bool old=u.flip>.5;
    float count=2.-u.single;
    vec2 st=qt_TexCoord0;
    if(!forwards)st.x=1.-st.x;
    vec2 p=vec2(1.+count*(st.x-1.),st.y*u.aspect);
    bool right=p.x>=0.;
    vec2 baseUV=vec2(right?p.x:p.x+1.,st.y);
    if(!forwards)baseUV.x=1.-baseUV.x;
    bool face=forwards==right;
    if(u.single>.5)face=false;
    float t=u.progress;
    if(t<=.00001){
        vec4 flat_=paper(baseUV,old,face,1.,0.,0.);fragColor=vec4(flat_.rgb*(1.-u.shade),flat_.a)*u.qt_Opacity;return;
    }
    // Orthographic inverse of a cylindrical bend. The arc uses r*theta
    // units of the printed sheet, retaining its length around the fold.
    float wave=sin(t*PI);
    float tilt=u.corner*.23*wave*(1.-t);
    vec2 normal=normalize(vec2(1.,tilt));
    float r=mix(.116,.082,u.gloss)*wave+.00001;
    float axis=1.-t;
    float d=dot(p-vec2(axis,.5*u.aspect),normal);
    bool turned=false,back=false;
    float angle=0.;
    vec2 sheet=p;
    if(d<r){
        float arc;
        if(d>=0.){
            angle=PI-asin(clamp(d/r,0.,1.));
            arc=angle*r;
        }else{angle=PI;arc=r*PI-d;}
        sheet=p+normal*(arc-d);
        back=sheet.x<=1. && sheet.y>=0. && sheet.y<=u.aspect;
        if(!back){
            angle=d<0.?0.:asin(clamp(d/r,0.,1.));
            sheet=d<0.?p:p+normal*(r*angle-d);
        }
        turned=sheet.x>=0. && sheet.x<=1. && sheet.y>=0. && sheet.y<=u.aspect;
    }
    vec4 color;
    if(turned){
        vec2 uv=vec2(sheet.x,sheet.y/u.aspect);
        if(forwards==back)uv.x=1.-uv.x;
        float bend=sin(angle);
        float shine=mix(.021,.31,u.gloss)*exp(-pow(abs(angle-2.38)*5.,2.));
        shine+=u.gloss*.18*exp(-pow(abs(angle-.52)*7.,2.));
        float diffuse=1.-.37*bend*bend+(back?-.096:.035)*wave;
        // Broad softbox reflection with a narrower streak on coated paper.
        float band=abs(sheet.x+.24*uv.y-(.2+.98*t));
        shine+=u.gloss*wave*(.106*(1.-smoothstep(.046,.066,band))+.053*exp(-band*band*16.));
        bool side=u.single<.5 && (forwards!=back);
        color=paper(uv,back?!old:old,side,diffuse,shine,wave);
        if(back && u.single>.5)color=mix(color,paper(uv,old,false,diffuse,shine,wave),.9);
    }else{
        float shadow=wave*(.27*exp(-abs(d-r)*20.)+.13*exp(-abs(d-r)*6.));
        float edgeDist=max(0.,1.+PI*r-2.*t-p.x-2.*tilt*(p.y-.5*u.aspect));
        if(d<0.)shadow+=wave*.30*exp(-edgeDist*21.);
        color=paper(baseUV,right?!old:old,face,1.-shadow,0.,0.);
    }
    fragColor=vec4(color.rgb*(1.-u.shade),color.a)*u.qt_Opacity;
}
