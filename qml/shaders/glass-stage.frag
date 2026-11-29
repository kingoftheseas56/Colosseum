#version 440
layout(location=0) in vec2 qt_TexCoord0;
layout(location=0) out vec4 fragColor;
layout(std140,binding=0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 pixel;
} ubuf;
layout(binding=1) uniform sampler2D source;

void main()
{
    vec2 uv = qt_TexCoord0;
    float edge = min(uv.x, 1.0 - uv.x);
    // the bottom fades too, so the stage sits in a page with a wallpaper behind it
    float fade = clamp(edge / .08, 0., 1.) * clamp(uv.y / .10, 0., 1.) * clamp((1. - uv.y) / .12, 0., 1.);
    vec4 color = texture(source, uv);
    // One blur over the composed stage. It softens each outer cover and
    // its reflection together without creating per-book blur framebuffers.
    float intensity = 1. - smoothstep(.016, .095, edge);
    if (intensity > .001) color = texture(source, uv, intensity * 3.0);
    fragColor = color * (fade * ubuf.qt_Opacity);
}
