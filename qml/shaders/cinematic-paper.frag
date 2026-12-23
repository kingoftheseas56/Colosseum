#version 440
// Cinematic Reading's one sheet of paper: tints and grains the picture.
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 size;       // window
    vec3 camera;     // where the page's corner is, and its scale: the grain belongs to the page
} u;
layout(binding=1) uniform sampler2D source;
float hash(vec2 p) { p=fract(p*vec2(123.34,456.21)); p+=dot(p,p+45.32); return fract(p.x*p.y); }
void main() {
    vec2 p=qt_TexCoord0*u.size;
    vec2 at=(p-u.camera.xy)/u.camera.z, cell=floor(at), f=fract(at);
    f=f*f*(3.-2.*f);
    float n=mix(mix(hash(cell),hash(cell+vec2(1,0)),f.x),mix(hash(cell+vec2(0,1)),hash(cell+vec2(1,1)),f.x),f.y);
    vec3 paper=vec3(.963,.943,.900)+(n-.5)*vec3(.034,.034,.041);
    vec4 ink=texture(source,qt_TexCoord0);   // clear around the spread while paused
    fragColor=vec4(ink.rgb*paper,ink.a)*u.qt_Opacity;
}
