#version 440

layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;

layout(std140, binding = 0) uniform Block {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 accent;
};

void main()
{
    vec2 p = qt_TexCoord0 - 0.5;
    float vertical = 0.10 * (1.0 - smoothstep(0.0, 1.0, qt_TexCoord0.y));
    float diagonalPosition = 0.5 - dot(p, vec2(0.707107, -0.707107));
    float diagonal = 0.10 * (1.0 - smoothstep(0.0, 1.0, diagonalPosition));
    float highlightPosition = 0.5 - dot(p, vec2(0.939693, -0.342020));
    float highlight = 0.11 * pow(1.0 - smoothstep(0.0, 0.72, highlightPosition), 2.0);
    const float strength = 0.5;
    float alpha = strength * (1.0 - (1.0 - vertical) * (1.0 - diagonal) * (1.0 - highlight));

    // Dither the combined gradient before it is rounded to framebuffer precision.
    float noise = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));
    float radius = length(p);
    float pixelWidth = max(fwidth(radius), 0.0001);
    float coverage = 1.0 - smoothstep(0.5 - pixelWidth * 0.5, 0.5 + pixelWidth * 0.5, radius);
    alpha = max(0.0, alpha + (noise - 0.5) / 255.0) * coverage * qt_Opacity;
    fragColor = vec4(accent.rgb * alpha, alpha);
}
