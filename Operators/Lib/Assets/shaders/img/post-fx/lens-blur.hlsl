Texture2D<float4> ColorTexture : register(t0);
Texture2D<float> DepthTexture : register(t1);
RWTexture2D<float4> OutputTexture : register(u0);

sampler TexSampler : register(s0);

cbuffer ParamConstants : register(b0)
{
    float Near;
    float Far;
    float FocusCenter;
    float FocusRange;
    float MaxBlurSize;
    float RadiusScale;
    float MaxSamples;
}

float GetCoC(float depth, float focusPoint, float focusRange)
{
    float d = max(depth, 0.0001);
    float f = max(focusPoint, 0.0001);
    return clamp((1.0 / f - 1.0 / d) * focusRange, -1.0, 1.0);
}

[numthreads(16, 16, 1)]
void main(uint3 i : SV_DispatchThreadID)
{
    int width, height;
    ColorTexture.GetDimensions(width, height);
    if ((int)i.x >= width || (int)i.y >= height)
        return;

    float2 uv = (float2(i.xy) + 0.5) / float2(width, height);
    float2 pixelSize = 1.0 / float2(width, height);

    float centerDepth = DepthTexture.SampleLevel(TexSampler, uv, 0) * Far;
    float centerCoc = GetCoC(centerDepth, FocusCenter, FocusRange);
    float centerRadius = abs(centerCoc) * MaxBlurSize;

    float4 centerSample = ColorTexture.SampleLevel(TexSampler, uv, 0);
    float3 color = centerSample.rgb;
    float total = 1.0;

    const float GOLDEN_ANGLE = 2.39996323;
    int maxSamples = (int)clamp(MaxSamples, 4, 1024);
    float stepScale = max(RadiusScale, 0.1);
    float radius = stepScale;

    [loop]
    for (int s = 0; s < maxSamples && radius < MaxBlurSize; s++)
    {
        float ang = (float)s * GOLDEN_ANGLE;
        float2 tc = uv + float2(cos(ang), sin(ang)) * pixelSize * radius;

        if (tc.x < 0.0 || tc.x > 1.0 || tc.y < 0.0 || tc.y > 1.0)
        {
            radius += stepScale;
            continue;
        }

        float3 sampleColor = ColorTexture.SampleLevel(TexSampler, tc, 0).rgb;
        float sampleDepth = DepthTexture.SampleLevel(TexSampler, tc, 0) * Far;
        float sampleCoc = GetCoC(sampleDepth, FocusCenter, FocusRange);
        float sampleRadius = abs(sampleCoc) * MaxBlurSize;

        // reduce background bleeding into foreground
        if (sampleDepth > centerDepth)
            sampleRadius = clamp(sampleRadius, 0.0, centerRadius * 2.0);

        float m = smoothstep(radius - 0.75, radius + 0.75, sampleRadius);

        // mild highlight emphasis for bokeh-like response
        float lum = dot(sampleColor, float3(0.2126, 0.7152, 0.0722));
        float highlight = 1.0 + smoothstep(0.7, 1.4, lum) * lum * 0.6;
        float3 weighted = sampleColor * highlight;

        color += lerp(color / total, weighted, m);
        total += 1.0;

        // linear step keeps large radii reachable (old shader's RadiusScale/radius stalled)
        radius += stepScale;
    }

    color /= max(total, 0.0001);
    OutputTexture[i.xy] = float4(color, centerSample.a);
}
