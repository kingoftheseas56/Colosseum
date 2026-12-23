#version 440
// One word of a speech bubble's lettering: as drawn, with more ink on it, or inked in from the left.
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    float heavy;     // 0 as drawn, 1 as if the pen had pressed hard
    float flow;      // how much of it is inked, 0 to 1
    float faint;     // how much of the rest shows through
    vec4 place;      // the quad on the lettering picture, as fractions
    vec4 word;       // the word itself, likewise: its neighbours are not drawn
    vec2 press;      // how far heavy ink spreads
} u;
layout(binding=1) uniform sampler2D source;
vec4 ink(vec2 at) {
    vec2 a=step(u.word.xy,at)*step(at,u.word.xy+u.word.zw);
    return texture(source,at)*a.x*a.y;
}
void main() {
    vec2 at=u.place.xy+qt_TexCoord0*u.place.zw;
    vec4 drawn=ink(at);
    if (u.heavy>0.) {
        vec4 most=drawn;
        for (int i=0;i<12;++i) {
            float t=float(i)*.5235988;
            vec4 s=ink(at+vec2(cos(t),sin(t))*u.press);
            if (s.a>most.a) most=s;
        }
        float a=smoothstep(.27,.8,most.a)*u.heavy;      // faint paper grain does not thicken
        drawn=vec4(most.a>0. ? most.rgb/most.a : vec3(0.),1.)*a+drawn*(1.-a);
    }
    float edge=u.flow*1.35, wet=u.flow>=1. ? 1. : 1.-smoothstep(edge-.35,edge,(qt_TexCoord0.x+qt_TexCoord0.y*.12)/1.12);
    fragColor=drawn*mix(u.faint,1.,wet)*u.qt_Opacity;
}
