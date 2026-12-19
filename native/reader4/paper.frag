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
    float measure;
    float topInset;
    float bottomInset;
    float photo;
    vec4 photoInk;
} u;
layout(binding=1) uniform sampler2D aLeft;
layout(binding=2) uniform sampler2D aRight;
layout(binding=3) uniform sampler2D bLeft;
layout(binding=4) uniform sampler2D bRight;
layout(binding=5) uniform sampler2D field;
layout(binding=6) uniform sampler2D photoStock;
const float PI=3.14159265;
vec3 printAt(vec2 uv, bool second, bool right) {
    vec4 raw;
    vec2 v=vec2(.5+(uv.x-.5)/u.measure,(uv.y-u.topInset)/(1.-u.topInset-u.bottomInset));
    if(any(lessThan(v,vec2(0)))||any(greaterThan(v,vec2(1))))return vec3(1);
    if(second) raw=right?texture(bRight,v):texture(bLeft,v);
    else raw=right?texture(aRight,v):texture(aLeft,v);
    return mix(vec3(1),raw.rgb,raw.a);
}
vec3 paper(vec2 uv, bool second, bool right, float light, float shine, float raised) {
    vec3 printColor=printAt(uv,second,right);
    float edge= min(min(uv.x,1.-uv.x),min(uv.y,1.-uv.y)*u.aspect);
    float spine=right?uv.x:1.-uv.x;
    vec3 n=texture(field,fract(uv*vec2(.83,.83*u.aspect)+vec2(right?.11:.0,second?.23:.0))).rgb-.5;
    vec3 stock;
    if(u.photo>.5){
        // A photographed paper: tile the picture, shift it per page so leaves differ,
        // and print the ink into it. Black type takes the paper's ink, which stays
        // readable on dark papers; coloured artwork keeps its own colours.
        stock=texture(photoStock,fract(uv*vec2(.83,.83*u.aspect)+vec2(right?.37:.0,second?.61:.0))).rgb;
        stock*=1.-.16*exp(-edge*40.)-.08*exp(-edge*320.);
        const vec3 luma=vec3(.299,.587,.114);
        vec3 type=mix(u.photoInk.rgb,stock,dot(printColor,luma));
        float chroma=max(max(printColor.r,printColor.g),printColor.b)-min(min(printColor.r,printColor.g),printColor.b);
        vec3 art=dot(stock,luma)<.5?printColor*.92:printColor*mix(vec3(1),stock,.55);
        printColor=mix(type,art,smoothstep(.08,.3,chroma));
    }else if(u.gloss<.5){
        stock=vec3(.939,.87,.727)+vec3(.082,.111,.148)*n.r+.059*n.g-.12*max(n.b-.14,0.);
        stock-=vec3(.115,.184,.226)*exp(-edge*33.)*(.79+n.r);
        stock-=vec3(.09,.12,.14)*exp(-edge*320.);
        printColor=stock*mix(vec3(.175,.11,.068),vec3(1),printColor);
    }else{
        stock=vec3(.927,.929,.945)+n.g*.009;
        printColor=stock*printColor;
        float d=uv.y+.24*uv.x-.168;
        shine+=.042*exp(-d*d*190.)+.018*exp(-d*d*22.);
    }
    float fold=(1.-u.single)*(1.-raised);
    float shade=1.-fold*(.22*exp(-spine*42.)+.22*exp(-spine*220.)-.025*exp(-pow(abs(spine-.09)*13.,2.)));
    return printColor*light*shade+vec3(.96,.978,1.)*shine;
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
        fragColor=vec4(paper(baseUV,old,face,1.,0.,0.),1.)*u.qt_Opacity;return;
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
    vec3 color;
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
    fragColor=vec4(color,1.)*u.qt_Opacity;
}
