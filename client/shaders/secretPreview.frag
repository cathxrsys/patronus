#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform Block {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec2 panelSize;
    float cornerRadius;
    vec4 fallbackColor;
    float hasPreview;
    float seed;
};
layout(binding = 1) uniform sampler2D source;

vec3 sampleMosaic(vec2 uv)
{
    // Extend the outermost texels through the whole blur kernel. Sampling
    // transparent padding here would produce a dark frame around the image.
    const vec2 edge = vec2(0.5 / 8.0);
    return texture(source, clamp(uv, edge, 1.0 - edge)).rgb;
}

vec3 blurRow(vec2 uv)
{
    // Each offset lookup merges two adjacent Gaussian taps by linear filtering.
    const vec2 stepX = vec2(1.3 / 8.0, 0.0);
    return 0.36 * sampleMosaic(uv)
         + 0.32 * (sampleMosaic(uv - stepX) + sampleMosaic(uv + stepX));
}

float noiseAt(vec2 cell)
{
    vec3 p = fract(vec3(cell, seed) * vec3(0.1031, 0.1137, 0.1379));
    p += dot(p, p.yzx + 33.33);
    return fract((p.x + p.y) * p.z);
}

void main()
{
    vec2 uv = qt_TexCoord0;
    vec2 local = uv * panelSize;
    vec2 p = local - 0.5 * panelSize;
    vec2 q = abs(p) - (0.5 * panelSize - cornerRadius);
    float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - cornerRadius;
    float coverage = 1.0 - smoothstep(-max(fwidth(d), 0.001), 0.0, d);

    const vec2 stepY = vec2(0.0, 1.3 / 8.0);
    vec3 color = fallbackColor.rgb;
    if (hasPreview > 0.5) {
        color = 0.36 * blurRow(uv) + 0.32 * (blurRow(uv - stepY) + blurRow(uv + stepY));
    }

    // Keep the lock and caption legible. The edges retain their original hue.
    float outside = smoothstep(0.12, 0.53, length(uv - 0.5));
    color *= mix(0.50, 0.83, outside);
    float speck = noiseAt(floor(local));
    float flash = step(0.996, speck) * (0.55 + 0.45 * fract(speck * 250.0));
    color = mix(color, vec3(1.0), flash * mix(0.35, 1.0, outside));
    fragColor = vec4(color, 1.0) * (coverage * qt_Opacity);
}
