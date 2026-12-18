#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 repeatCount;
} u;
layout(binding=1) uniform sampler2D source;

void main() {
    // The spine is a photograph, not a seamless tile. Overlap opposite edges
    // of its unembossed centre, retaining the original scale of the grain.
    vec2 span=vec2(.9,.78);
    vec2 uv=fract(qt_TexCoord0*u.repeatCount)*span;
    vec2 w=smoothstep(vec2(0.),1.-span,uv);
    vec3 a=mix(texture(source,uv+span).rgb,texture(source,uv+vec2(0.,span.y)).rgb,w.x);
    vec3 b=mix(texture(source,uv+vec2(span.x,0.)).rgb,texture(source,uv).rgb,w.x);
    fragColor=vec4(mix(a,b,w.y),1.)*u.qt_Opacity;
}
