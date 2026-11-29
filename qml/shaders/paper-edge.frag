#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 inset;
    float grainSeed;
} ubuf;
float hash(float n) { return fract(sin(n * 43.17) * 43758.5453); }
void main() {
    vec2 uv = qt_TexCoord0;
    float top = (1.0-uv.x) * ubuf.inset.x;
    float bottom = 1.0 - (1.0-uv.x) * ubuf.inset.y;
    float mask = smoothstep(top-0.001, top+0.001, uv.y)
               * (1.0-smoothstep(bottom-0.001, bottom+0.001, uv.y));
    float warp = .009*sin(uv.y*8.0+ubuf.grainSeed) + .005*sin(uv.y*29.0);
    float page = (uv.x+warp)*16.0;
    float line = smoothstep(.65, .96, fract(page));
    float grain = (hash(floor(page)+ubuf.grainSeed)-.5)*.13;
    float speckle = (hash(floor(uv.y*280.)+19.0*floor(page))-.5)*.055;
    float light = .70 + .24*sin(uv.x*2.43) - .06*uv.y;
    float ends = .83 + .17*smoothstep(.0,.06,min(uv.y-top,bottom-uv.y));
    vec3 paper = vec3(.83,.77,.67) * (light + grain + speckle - .11*line) * ends;
    // The tiny lip is the shadow under the printed cover, not an invented spine.
    paper *= 1. - .24*smoothstep(.88,.99,uv.x);
    fragColor = vec4(paper * mask, mask) * ubuf.qt_Opacity;
}
