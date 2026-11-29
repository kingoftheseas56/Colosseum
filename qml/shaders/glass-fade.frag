#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 fadeEdges; // left, right, top, bottom, as fractions of the source
} ubuf;
layout(binding = 1) uniform sampler2D source;

void main()
{
    vec2 uv = qt_TexCoord0;
    const float epsilon = 0.0001;
    vec4 weights = clamp(vec4(uv.x, 1.0 - uv.x, uv.y, 1.0 - uv.y)
                         / max(ubuf.fadeEdges, vec4(epsilon)), 0.0, 1.0);
    weights = mix(weights, vec4(1.0), vec4(1.0) - step(vec4(epsilon), ubuf.fadeEdges));
    fragColor = texture(source, uv) * (weights.x * weights.y * weights.z * weights.w * ubuf.qt_Opacity);
}
