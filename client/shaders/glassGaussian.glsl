// Merge neighboring Gaussian taps into one bilinear lookup on each side.
// Weights are advanced by recurrence, with a cutoff at three sigma.
vec4 gaussianAxis(sampler2D img, vec2 uv, vec2 texel, float sigma)
{
    vec4 sum = texture(img, uv);
    float total = 1.0;
    float weight = 1.0;
    float ratio = exp(-0.5 / (sigma * sigma));
    float ratioStep = ratio * ratio;
    for (int i = 1; i < 73; i += 2) {
        if (float(i) > 3.0 * sigma)
            break;
        weight *= ratio;
        ratio *= ratioStep;
        float first = weight;
        weight *= ratio;
        ratio *= ratioStep;
        float pair = first + weight;
        vec2 delta = texel * (float(i) + weight / pair);
        sum += pair * (texture(img, uv - delta) + texture(img, uv + delta));
        total += 2.0 * pair;
    }
    return sum / total;
}
