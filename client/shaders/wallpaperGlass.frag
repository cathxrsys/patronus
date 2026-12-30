#version 440
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform Block {
    mat4 qt_Matrix;
    float qt_Opacity;
    float cornerRadius;
    vec2 panelSize;
    vec2 sourceOrigin;
    vec2 sourceSize;
    vec4 backdrop;
    float refraction;
    float tint;
    float highlightStrength;
    float dispersionStrength;
    float dispersionDistance;
};
layout(binding = 1) uniform sampler2D source;

vec3 overBackdrop(vec4 sampleColor)
{
    return sampleColor.rgb + backdrop.rgb * (1.0 - sampleColor.a);
}

void main()
{
    vec2 local = qt_TexCoord0 * panelSize;
    vec2 p = local - 0.5 * panelSize;
    float r = min(cornerRadius, 0.5 * min(panelSize.x, panelSize.y));
    vec2 q = abs(p) - (0.5 * panelSize - r);
    vec2 corner = max(q, vec2(0.0));
    float distance = length(corner) + min(max(q.x, q.y), 0.0) - r;
    float coverage = r == 0.0 ? 1.0 : 1.0 - smoothstep(-fwidth(distance), 0.0, distance);

    vec2 normal = length(corner) > 0.001 ? normalize(corner) :
                  (q.x > q.y ? vec2(1.0, 0.0) : vec2(0.0, 1.0));
    normal *= sign(p);
    // A docked strip bends the backdrop along its horizontal edges.
    float bevelRadius = r;
    if (r == 0.0) {
        normal = vec2(0.0, sign(p.y));
        distance = abs(p.y) - panelSize.y * 0.5;
        bevelRadius = panelSize.y * 0.5;
    }
    float bevel = 1.0 - smoothstep(0.0, max(1.0, bevelRadius * 0.85), -distance);
    // Let displacement reach zero before the normal flips at the center.
    vec2 offset = normal * refraction * bevel;
    vec2 uv = (sourceOrigin + local - offset) / sourceSize;
    vec3 surface = overBackdrop(texture(source, uv));
    // Keep both samples inside the bend. The distance is the full red-to-blue
    // separation in logical pixels at the rim.
    float split = min(0.5 * dispersionDistance, refraction) * bevel;
    if (split > 0.0 && dispersionStrength > 0.0 && tint < 1.0) {
        vec2 delta = normal * split / sourceSize;
        float red = overBackdrop(texture(source, uv + delta)).r;
        float blue = overBackdrop(texture(source, uv - delta)).b;
        surface.rb = mix(surface.rb, vec2(red, blue), dispersionStrength * bevel * bevel);
    }
    float light = r == 0.0 ? 0.0 : 0.025 + 0.055 * highlightStrength * bevel * max(dot(normal, vec2(-0.45, -0.89)), 0.0);
    vec3 glass = mix(mix(surface, vec3(1.0), light), backdrop.rgb, tint);
    fragColor = vec4(glass, 1.0) * (coverage * qt_Opacity);
}
