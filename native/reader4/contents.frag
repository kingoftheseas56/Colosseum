#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float amount;
    float aspect;
    float gloss;
    float scrollMode;
} u;
layout(binding=1) uniform sampler2D source;
const float PI=3.14159265;
void main() {
    vec2 uv=qt_TexCoord0;
    float t=u.amount;
    if(u.scrollMode>.5) {
        uv.y+=t;
        if(uv.y<=1.)fragColor=texture(source,uv)*u.qt_Opacity;
        else fragColor=vec4(0.,0.,0.,.46*exp(-44.*(uv.y-1.))*(1.-t))*u.qt_Opacity;
        return;
    }

    // Peel the left edge toward the spine. Work in sheet widths so the
    // cylindrical arc has the same radius on portrait and landscape pages.
    vec2 p=vec2(uv.x,(uv.y-.5)*u.aspect);
    float wave=sin(PI*t);
    vec2 n=normalize(vec2(1.,-.16*wave));
    float radius=mix(.116,.082,u.gloss)*wave+.00001;
    float axis=t+radius;
    float d=axis-dot(p,n);
    if(d>radius) {
        fragColor=vec4(0.,0.,0.,.57*exp(-29.*(d-radius))*wave)*u.qt_Opacity;
        return;
    }
    float theta=PI-asin(clamp(d/radius,0.,1.));
    float arc=radius*theta-min(d,0.);
    vec2 sheet=p+n*(d-arc);
    bool back=sheet.x>=0. && abs(sheet.y)<=.5*u.aspect;
    if(!back) {
        theta=asin(clamp(d/radius,0.,1.));
        sheet=p+n*(max(d,0.)-radius*theta);
    }
    vec2 sampleUV=vec2(sheet.x,sheet.y/u.aspect+.5);
    if(any(lessThan(sampleUV,vec2(0.))) || any(greaterThan(sampleUV,vec2(1.)))) {
        fragColor=vec4(0.);
        return;
    }
    vec3 ink=texture(source,sampleUV).rgb;
    if(back) {
        // Only faint print shows through the reverse of the leaf.
        ink=mix(ink,texture(source,vec2(.015,sampleUV.y)).rgb,.93);
    }
    float bend=sin(theta);
    float light=1.-.38*bend*bend-(back?.085:0.)*wave;
    float shine=mix(.025,.29,u.gloss)*exp(-pow(abs(theta-2.45)*5.,2.));
    if(!back) light-=.22*wave*exp(-24.*abs(2.*axis-PI*radius-dot(p,n)));
    fragColor=vec4(ink*light+vec3(.96,.98,1.)*shine,1.)*u.qt_Opacity;
}
