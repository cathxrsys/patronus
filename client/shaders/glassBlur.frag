#version 440
#extension GL_GOOGLE_include_directive : require
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform Block {
    mat4 qt_Matrix;
    float qt_Opacity;
    float sigma;
    vec2 texelStep;
};
layout(binding = 1) uniform sampler2D source;
#include "glassGaussian.glsl"
void main()
{
    fragColor = gaussianAxis(source, qt_TexCoord0, texelStep, sigma) * qt_Opacity;
}
