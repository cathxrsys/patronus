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
    float phase;
    float density;
    float smoothness;
};
layout(binding = 1) uniform sampler2D source;

float dotBrightness(vec2 cell, float seed)
{
    vec3 p = fract(vec3(cell, seed) * vec3(0.1031, 0.1137, 0.1379));
    // Vary the seed across cells so sparse flashes do not cluster in time.
    p.z = fract(p.z + 17.0 * p.x + 23.0 * p.y);
    p += dot(p, p.yzx + 33.33);
    float speck = fract((p.x + p.y) * p.z);
    return step(1.0 - density, speck) * (0.55 + 0.45 * fract(speck / density));
}

float twinkle(vec2 cell)
{
    if (smoothness <= 0.0)
        return dotBrightness(cell, phase);

    // Stagger the transitions per cell. The next sample becomes the current
    // sample at the boundary, including when the animation clock wraps.
    float time = phase + fract(dot(cell, vec2(0.7548777, 0.5698403)));
    float tick = floor(time);
    float a = dotBrightness(cell, mod(tick, 4096.0));
    float b = dotBrightness(cell, mod(tick + 1.0, 4096.0));
    return mix(a, b, smoothstep(0.0, 1.0, fract(time)));
}

void main()
{
    vec2 uv = qt_TexCoord0;
    vec2 local = uv * panelSize;
    vec2 p = local - 0.5 * panelSize;
    vec2 q = abs(p) - (0.5 * panelSize - cornerRadius);
    float d = length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - cornerRadius;
    float coverage = 1.0 - smoothstep(-max(fwidth(d), 0.001), 0.0, d);

    vec3 color = hasPreview > 0.5 ? texture(source, uv).rgb : fallbackColor.rgb;

    // Keep the lock and caption legible. The edges retain their original hue.
    float outside = smoothstep(0.12, 0.53, length(uv - 0.5));
    color *= mix(0.50, 0.83, outside);
    if (density > 0.0) {
        float flash = twinkle(floor(local));
        color = mix(color, vec3(1.0), flash * mix(0.35, 1.0, outside));
    }
    fragColor = vec4(color, 1.0) * (coverage * qt_Opacity);
}
