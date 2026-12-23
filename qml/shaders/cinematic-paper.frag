#version 440
// Cinematic Reading's one sheet of paper: tints and grains the picture, and pales it under the controls.
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float veil;      // 0 reading, 1 controls showing
    float sides;     // 1 while the back and forward symbols show
    vec2 size;       // window
    vec3 camera;     // where the page's corner is, and its scale: the grain belongs to the page
} u;
layout(binding=1) uniform sampler2D source;
float hash(vec2 p) { p=fract(p*vec2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
float spot(vec2 p, float x, float solid, float edge) {
    return .93*(1.-smoothstep(solid,edge,distance(p,vec2(u.size.x*.5+x,u.size.y*.5))));
}
void main() {
    vec2 p=qt_TexCoord0*u.size;
    vec2 at=(p-u.camera.xy)/u.camera.z, cell=floor(at), f=fract(at);
    f=f*f*(3.-2.*f);
    float n=mix(mix(hash(cell),hash(cell+vec2(1,0)),f.x),mix(hash(cell+vec2(0,1)),hash(cell+vec2(1,1)),f.x),f.y);
    vec3 paper=vec3(.963,.943,.900)+(n-.5)*vec3(.034,.034,.041);
    vec3 color=texture(source,qt_TexCoord0).rgb*paper;
    float a=.26;
    a=max(a,spot(p,0.,54.,104.));
    a=max(a,u.sides*max(spot(p,-162.,36.,72.),spot(p,162.,36.,72.)));
    a=max(a,.94*(1.-clamp(p.y/118.,0.,1.)));
    a=max(a,.94*clamp((p.y-u.size.y+220.)/140.,0.,1.));
    fragColor=vec4(mix(color,vec3(.957,.937,.894),a*u.veil),1.)*u.qt_Opacity;
}
