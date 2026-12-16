#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform Block {
    mat4 qt_Matrix;
    float qt_Opacity;
};
layout(binding = 1) uniform sampler2D source;

void main()
{
    float radius = length(qt_TexCoord0 - vec2(0.5));
    float pixel = max(fwidth(radius), 0.00001);
    float mask = 1.0 - smoothstep(0.5 - pixel, 0.5, radius);
    fragColor = texture(source, qt_TexCoord0) * (mask * qt_Opacity);
}
