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
    float BladeCount;
    float BladeAngle;
    float AspectRatio;
}

static const float PI = 3.14159265359;

float GetCoC(float depth, float focusPoint, float focusRange)
{
    float d = max(depth, 0.0001);
    float f = max(focusPoint, 0.0001);
    return clamp((1.0 / f - 1.0 / d) * focusRange, -1.0, 1.0);
}

float2 ShapeOffset(float2 dir, float blades, float angleRad)
{
    float2 d = dir;
    if (blades >= 3.0)
    {
        float sector = 2.0 * PI / blades;
        float a = atan2(d.y, d.x) - angleRad;
        // wrap to [-sector/2, sector/2]
        a = a - sector * floor(a / sector + 0.5);
        float rPoly = cos(sector * 0.5) / max(cos(a), 0.0001);
        d *= rPoly;
    }
    return d;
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
    // alpha-weighted accumulation to avoid dark fringes at transparent edges
    float3 colorAcc = centerSample.rgb * centerSample.a;
    float alphaAcc = centerSample.a;
    float total = 1.0;

    const float GOLDEN_ANGLE = 2.39996323;
    int maxSamples = (int)clamp(MaxSamples, 4, 1024);
    float stepScale = max(RadiusScale, 0.1);
    float radius = stepScale;
    float blades = round(clamp(BladeCount, 0.0, 12.0));
    float angleRad = BladeAngle * (PI / 180.0);
    float aspect = max(AspectRatio, 0.01);

    [loop]
    for (int s = 0; s < maxSamples && radius < MaxBlurSize; s++)
    {
        float ang = (float)s * GOLDEN_ANGLE;
        float2 dir = float2(cos(ang), sin(ang));
        dir = ShapeOffset(dir, blades, angleRad);
        dir.x *= aspect;

        float2 tc = uv + dir * pixelSize * radius;

        if (tc.x < 0.0 || tc.x > 1.0 || tc.y < 0.0 || tc.y > 1.0)
        {
            radius += stepScale;
            continue;
        }

        float4 sCol = ColorTexture.SampleLevel(TexSampler, tc, 0);
        float sampleAlpha = sCol.a;
        float sampleDepth = DepthTexture.SampleLevel(TexSampler, tc, 0) * Far;
        float sampleCoc = GetCoC(sampleDepth, FocusCenter, FocusRange);
        float sampleRadius = abs(sampleCoc) * MaxBlurSize;

        // reduce background bleeding into foreground
        if (sampleDepth > centerDepth)
            sampleRadius = clamp(sampleRadius, 0.0, centerRadius * 2.0);

        float m = smoothstep(radius - 0.75, radius + 0.75, sampleRadius);

        // mild highlight emphasis for bokeh-like response
        float lum = dot(sCol.rgb, float3(0.2126, 0.7152, 0.0722));
        float highlight = 1.0 + smoothstep(0.7, 1.4, lum) * lum * 0.6;
        float3 weightedC = sCol.rgb * sampleAlpha * highlight;
        float weightedA = sampleAlpha;

        colorAcc += lerp(colorAcc / total, weightedC, m);
        alphaAcc += lerp(alphaAcc / total, weightedA, m);
        total += 1.0;

        // linear step keeps large radii reachable (old shader's RadiusScale/radius stalled)
        radius += stepScale;
    }

    float outA = alphaAcc / max(total, 0.0001);
    float3 outRgb = outA > 0.00001 ? (colorAcc / max(total, 0.0001)) / outA : float3(0, 0, 0);
    OutputTexture[i.xy] = float4(outRgb, outA);
}
