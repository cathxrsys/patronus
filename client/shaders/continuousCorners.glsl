// p is measured from the centre. Return signed distance near the rim and
// the outward normal used by both the tapered stroke and glass refraction.
float continuousCorner(vec2 p, vec2 halfSize, float radius, out vec2 normal)
{
    vec2 inset = halfSize - abs(p);
    // Allow each straight edge to run into the corner over a longer interval.
    // On a capsule only the long axis has room. A circle has none on either.
    vec2 span = min(halfSize, vec2(1.7 * radius));
    vec2 extra = span / radius - 1.0;
    vec2 u = max(1.0 - inset / span, vec2(0.0));

    // The contour is F(x) + F(y) = 1. F starts cubically at the join,
    // so both slope and curvature match the straight edge. With no room
    // for a transition F reduces to u^2, giving an exact circular arc.
    vec2 denom = u + 2.0 * extra * (1.0 - u);
    vec2 ratio = u / max(denom, vec2(0.00001));
    vec2 f = u * u * ratio;
    vec2 gradient = ratio * ratio * (denom + extra) / span;
    float slope = length(gradient);
    normal = sign(p) * gradient / max(slope, 0.00001);
    return (sqrt(f.x + f.y) - 1.0) * radius;
}

float cornerCoverage(float distanceToEdge, float pixel)
{
    return clamp(0.5 - distanceToEdge / max(pixel, 0.0001), 0.0, 1.0);
}
