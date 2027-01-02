#version 440
#extension GL_GOOGLE_include_directive : require
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform Block {
    mat4 qt_Matrix;
    float qt_Opacity;
    float cornerRadius;
    vec2 panelSize;
    vec4 fillColor;
    vec4 strokeColor;
    float strokeWidth;
    float taper;
};
#include "continuousCorners.glsl"

void main()
{
    vec2 halfSize = panelSize * 0.5;
    float r = min(cornerRadius, min(halfSize.x, halfSize.y));
    vec2 normal;
    float d = continuousCorner(qt_TexCoord0 * panelSize - halfSize, halfSize, r, normal);
    float pixel = fwidth(d);
    float coverage = cornerCoverage(d, pixel);

    // Keep the glass rim strongest along the horizontal edges. Both the
    // width and the opacity follow the normal continuously around the bend.
    float fade = taper * normal.x * normal.x;
    float thickness = strokeWidth * mix(1.0, 0.3, fade);
    float stroke = coverage - cornerCoverage(d + thickness, pixel);
    vec4 ink = strokeColor * mix(1.0, 0.12, fade);
    fragColor = (fillColor * (coverage - ink.a * stroke) + ink * stroke) * qt_Opacity;
}
