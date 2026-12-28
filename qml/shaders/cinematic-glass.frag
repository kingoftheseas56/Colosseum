#version 440
// Bake with qsb --qt6 --per-target -o cinematic-glass.frag.qsb cinematic-glass.frag
// One piece of thick clear glass. It bends what is behind it, but only near the rim, smokes it a
// little so white symbols read, and catches light along its top edge.
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float radius;
    float frost;     // how blurred the view through it is, in mip levels
    float smoke;     // how dark
    vec2 size;
    vec4 place;      // where it sits in the scene behind it, as fractions
} u;
layout(binding=1) uniform sampler2D scene;
const float RIM=16., BEND=34.;
void main() {
    vec2 p=qt_TexCoord0*u.size, half_=u.size*.5, c=p-half_;
    vec2 q=abs(c)-half_+u.radius;
    float d=length(max(q,0.))+min(max(q.x,q.y),0.)-u.radius;   // distance to the edge, negative inside
    vec2 out_=max(q,0.);
    out_=length(out_)>.001 ? normalize(out_)*sign(c) : (q.x>q.y ? vec2(sign(c.x),0.) : vec2(0.,sign(c.y)));
    float rim=clamp(1.+d/RIM,0.,1.);
    vec2 at=u.place.xy+(p-out_*rim*rim*BEND)/u.size*u.place.zw, step_=u.place.zw/u.size*(1.5+u.frost*2.);
    vec3 seen=vec3(0.);
    for (int i=-1;i<=1;++i) for (int j=-1;j<=1;++j) {
#if defined(QSHADER_GLSL) && QSHADER_GLSL_VERSION < 130
        // GLSL ES 100 and GLSL 120 support mip bias without an optional texture LOD extension.
        seen+=texture(scene,at+vec2(i,j)*step_,u.frost).rgb/9.;
#else
        seen+=textureLod(scene,at+vec2(i,j)*step_,u.frost).rgb/9.;
#endif
    }
    seen=mix(vec3(dot(seen,vec3(.299,.587,.114))),seen,1.45);
    vec3 glass=mix(seen*1.12,vec3(.085,.088,.105),u.smoke)+.055;
    glass+=.05*(1.-smoothstep(0.,.6,qt_TexCoord0.y));          // light falls from above
    float line=smoothstep(-2.1,-.9,d);
    float lit=.16+.5*pow(max(0.,dot(out_,normalize(vec2(-.35,-1.)))),2.)+.26*pow(max(0.,dot(out_,normalize(vec2(.35,1.)))),3.);
    glass=mix(glass,vec3(1.),line*lit);
    fragColor=vec4(clamp(glass,0.,1.),1.)*(1.-smoothstep(-.6,.6,d))*u.qt_Opacity;
}
