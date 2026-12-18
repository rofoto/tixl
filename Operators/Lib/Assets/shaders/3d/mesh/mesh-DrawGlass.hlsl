#include "shared/point.hlsl"
#include "shared/quat-functions.hlsl"
#include "shared/point-light.hlsl"
#include "shared/pbr.hlsl"
#include "shared/velocity-functions.hlsl"

cbuffer Transforms : register(b0)
{
    float4x4 CameraToClipSpace;
    float4x4 ClipSpaceToCamera;
    float4x4 WorldToCamera;
    float4x4 CameraToWorld;
    float4x4 WorldToClipSpace;
    float4x4 ClipSpaceToWorld;
    float4x4 ObjectToWorld;
    float4x4 WorldToObject;
    float4x4 ObjectToCamera;
    float4x4 ObjectToClipSpace;
};

cbuffer Params : register(b1)
{
    float4 Color;

    float AlphaCutOff;
    float UseFlatShading;
    float SpecularAA;
    float IOR;
};

cbuffer FogParams : register(b2)
{
    float4 FogColor;
    float FogDistance;
    float FogBias;
}

cbuffer PointLights : register(b3)
{
    PointLight Lights[8];
    int ActiveLightCount;
}

cbuffer PbrParams : register(b4)
{
    float4 BaseColor;
    float4 EmissiveColor;
    float Roughness;
    float Specular;
    float Metal;
}

cbuffer FloatParams : register(b5)
{
    /*{FLOAT_PARAMS}*/
}

/** Last frame's transforms of this draw, for the velocity target. Unbound (all 0) in [DrawScene]. */
cbuffer PreviousTransforms : register(b6)
{
    float4x4 PrevCameraToClipSpace;
    float4x4 PrevClipSpaceToCamera;
    float4x4 PrevWorldToCamera;
    float4x4 PrevCameraToWorld;
    float4x4 PrevWorldToClipSpace;
    float4x4 PrevClipSpaceToWorld;
    float4x4 PrevObjectToWorld;
    float4x4 PrevWorldToObject;
    float4x4 PrevObjectToCamera;
    float4x4 PrevObjectToClipSpace;
};

/** Set by [SetShadow] for the draws inside it. Elsewhere all 0, so the transparent ShadowColor skips the lookup. */
cbuffer ShadowParams : register(b7)
{
    float4x4 WorldToLightClipSpace;
    float4 ShadowColor; // Alpha is the strength
    float ShadowBias;
    float ShadowNormalOffset; // In shadow map texels
    float ShadowTexelSizePerW;
    float ShadowSpotCosInner;
    float ShadowSpotCosOuter; // Below -1 when the shadow doesn't come from a spot light
    float ShadowTanHalfFieldOfView;
};

struct psInput
{
    float2 texCoord : TEXCOORD;
    float4 pixelPosition : SV_POSITION;
    float3 worldPosition : POSITION;
    float3x3 tbnToWorld : TBASIS;
    float3 colorRGB : COLOR;
    float fog : VPOS;
    float4 clipPosition : CLIP_POSITION;
    float4 previousClipPosition : PREVIOUS_CLIP_POSITION;
};

struct psOutput
{
    float4 Color : SV_Target0;
    float4 Normal : SV_Target1;
    float4 Velocity : SV_Target2;
    float4 BaseColor : SV_Target3;
    float4 Material : SV_Target4;
};

sampler WrappedSampler : register(s0);
sampler ClampedSampler : register(s1);

StructuredBuffer<PbrVertex> PbrVertices : register(t0);
StructuredBuffer<int3> FaceIndices : register(t1);

Texture2D<float4> BaseColorMap : register(t2);
Texture2D<float4> EmissiveColorMap : register(t3);
Texture2D<float4> RSMOMap : register(t4);
Texture2D<float4> NormalMap : register(t5);

TextureCube<float4> PrefilteredSpecular : register(t6);
Texture2D<float4> BRDFLookup : register(t7);
Texture2D<float> ShadowMap : register(t8);

psInput vsMain(uint id : SV_VertexID)
{
    psInput output;

    int faceIndex = id / 3;
    int faceVertexIndex = id % 3;

    PbrVertex vertex = PbrVertices[FaceIndices[faceIndex][faceVertexIndex]];

    float4 posInObject = float4(vertex.Position, 1);

    float4 posInClipSpace = mul(posInObject, ObjectToClipSpace);
    output.pixelPosition = posInClipSpace;
    output.clipPosition = posInClipSpace;
    output.previousClipPosition = mul(posInObject, PrevObjectToClipSpace);

    float2 uv = vertex.TexCoord;
    output.texCoord = float2(uv.x, 1 - uv.y);

    output.colorRGB = vertex.ColorRGB;

    float3x3 TBN = float3x3(vertex.Tangent, vertex.Bitangent, vertex.Normal);
    TBN = mul(TBN, (float3x3)ObjectToWorld);

    output.tbnToWorld = float3x3(
        normalize(TBN._m00_m01_m02),
        normalize(TBN._m10_m11_m12),
        normalize(TBN._m20_m21_m22));

    output.worldPosition = mul(posInObject, ObjectToWorld).xyz;

    // Fog
    if (FogDistance > 0)
    {
        float4 posInCamera = mul(posInObject, ObjectToCamera);
        float fog = pow(saturate(-posInCamera.z / FogDistance), FogBias);
        output.fog = fog;
    }
    else
    {
        output.fog = 0;
    }

    return output;
}

//=== Global functions ==============================================
/*{GLOBALS}*/

//=== Additional Resources ==========================================
/*{RESOURCES(t9)}*/

//=== Field functions ===============================================
/*{FIELD_FUNCTIONS}*/

//-------------------------------------------------------------------

inline float4 GetField(float4 p)
{
    float4 f = 1;
    /*{FIELD_CALL}*/
    return f;
}

float GetDistance(float3 p3)
{
    return GetField(float4(p3.xyz, 0)).w;
}
//===================================================================

#include "shared/shadow-receive.hlsl"
#include "shared/pbr-render.hlsl"

static bool IsFrontFacing = true;

float3 ComputeNormal(psInput pin, float3x3 tbnToWorld)
{
    float3 N;
    if (UseFlatShading > 0.5)
    {
        float3 dpdx = ddx(pin.worldPosition);
        float3 dpdy = ddy(pin.worldPosition);
        float3 geometricNormal = normalize(cross(dpdy, dpdx));

        float4 normalMap = NormalMap.Sample(WrappedSampler, pin.texCoord);
        float3 normalDetail = normalize(2.0 * normalMap.rgb - 1.0);

        float3 T = normalize(dpdx);
        float3 B = normalize(cross(geometricNormal, T));
        T = cross(B, geometricNormal);
        float3x3 flatTBN = float3x3(T, B, geometricNormal);

        N = normalize(mul(normalDetail, flatTBN));
    }
    else
    {
        float4 normalMap = NormalMap.Sample(WrappedSampler, pin.texCoord);
        N = normalize(2.0 * normalMap.rgb - 1.0);
        N = normalize(mul(N, tbnToWorld));

        if (!IsFrontFacing)
            N = -N;
    }
    return N;
}

inline float AdjustRoughnessAA(float baseRoughness)
{
    float3 Nx = ddx(frag.N);
    float3 Ny = ddy(frag.N);
    float normalVar = max(0.0, max(dot(Nx, Nx), dot(Ny, Ny)));
    normalVar *= SpecularAA;
    float baseR = saturate(baseRoughness);
    float baseR2 = baseR * baseR;
    float adjustedR = sqrt(baseR2 + normalVar);
    return saturate(adjustedR);
}

psOutput psMain(psInput pin, bool isFrontFace : SV_IsFrontFace)
{
    IsFrontFacing = isFrontFace;
    psOutput output;

    float4 roughnessMetallicOcclusion = RSMOMap.Sample(WrappedSampler, pin.texCoord);

    frag.Metalness = saturate(roughnessMetallicOcclusion.y + Metal);
    frag.Occlusion = roughnessMetallicOcclusion.z;
    frag.albedo = BaseColorMap.Sample(WrappedSampler, pin.texCoord);
    frag.albedo.rgb *= pin.colorRGB;
    frag.uv = pin.texCoord;
    frag.N = ComputeNormal(pin, pin.tbnToWorld);
    frag.Roughness = AdjustRoughnessAA(roughnessMetallicOcclusion.x + Roughness);
    frag.fog = pin.fog;
    frag.worldPosition = pin.worldPosition;

    float4 eyePosition = mul(float4(0, 0, 0, 1), CameraToWorld);
    float3 V = normalize(eyePosition.xyz - frag.worldPosition);
    frag.Lo = V;

    float3 N = frag.N;
    float NdotV = saturate(abs(dot(N, V)));

    // IOR: direct parameter (glass ~1.45-1.52, water 1.33, diamond 2.4)
    float ior = clamp(IOR > 0.001 ? IOR : 1.5, 1.0, 3.0);
    float f0Scalar = (ior - 1.0) / (ior + 1.0);
    f0Scalar = f0Scalar * f0Scalar;
    float3 F0 = float3(f0Scalar, f0Scalar, f0Scalar);

    // Schlick Fresnel
    float fresnel = f0Scalar + (1.0 - f0Scalar) * pow(1.0 - NdotV, 5.0);
    fresnel = saturate(fresnel);

    uint width, height, levels;
    PrefilteredSpecular.GetDimensions(0, width, height, levels);
    float maxLevel = max((float)levels - 1.0, 0.0);
    float mip = frag.Roughness * maxLevel;

    // Reflection
    float3 R = reflect(-V, N);
    float3 reflectionColor = PrefilteredSpecular.SampleLevel(ClampedSampler, R, mip).rgb;

    // Fake refraction via env map (small chromatic split)
    float dispersion = 0.015;
    float etaR = 1.0 / max(ior - dispersion, 1.0001);
    float etaG = 1.0 / max(ior, 1.0001);
    float etaB = 1.0 / max(ior + dispersion, 1.0001);

    float3 refrDirR = refract(-V, N, etaR);
    float3 refrDirG = refract(-V, N, etaG);
    float3 refrDirB = refract(-V, N, etaB);

    // Total internal reflection fallback
    if (dot(refrDirR, refrDirR) < 0.0001) refrDirR = R;
    if (dot(refrDirG, refrDirG) < 0.0001) refrDirG = R;
    if (dot(refrDirB, refrDirB) < 0.0001) refrDirB = R;

    float3 refractionColor;
    refractionColor.r = PrefilteredSpecular.SampleLevel(ClampedSampler, refrDirR, mip).r;
    refractionColor.g = PrefilteredSpecular.SampleLevel(ClampedSampler, refrDirG, mip).g;
    refractionColor.b = PrefilteredSpecular.SampleLevel(ClampedSampler, refrDirB, mip).b;

    // Tint / absorption (Beer-Lambert-ish fake): thicker view angles absorb more
    float3 tint = BaseColor.rgb * Color.rgb * frag.albedo.rgb;
    float viewThickness = (1.0 - NdotV);
    float3 absorption = exp(-max(1.0 - tint, 0.0) * (0.6 + viewThickness * 1.8));
    refractionColor *= absorption;

    // Glass mix: mostly refraction, reflection at grazing angles
    float3 glassColor = lerp(refractionColor, reflectionColor, fresnel);

    // Add a bit of clear reflection boost so it reads as glass
    glassColor += reflectionColor * fresnel * 0.15 * (1.0 - frag.Roughness);

    // Analytic specular highlights (sparkle)
    float3 directSpec = 0.0;
    for (uint i = 0; i < (uint)ActiveLightCount; ++i)
    {
        float3 L;
        float3 Lradiance;
        EvaluateLight(Lights[i], frag.worldPosition, L, Lradiance);

        float NdotL = saturate(dot(N, L));
        float3 H = normalize(L + V);
        float NdotH = saturate(dot(N, H));
        float VdotH = saturate(dot(V, H));

        float3 F = fresnelSchlick(F0, VdotH);
        float D = ndfGGX(NdotH, max(frag.Roughness, 0.03));
        float G = gaSchlickGGX(NdotL, saturate(NdotV), max(frag.Roughness, 0.03));

        float3 specularBRDF = (F * D * G) / max(Epsilon, 4.0 * NdotL * NdotV + 0.0001);
        directSpec += specularBRDF * Lradiance * NdotL;
    }
    glassColor += directSpec;

    // Alpha: transparent center, more opaque at grazing Fresnel
    float baseAlpha = saturate(Color.a * BaseColor.a * frag.albedo.a);
    float alpha = saturate(lerp(baseAlpha * (0.15 + 0.55 * (1.0 - frag.Roughness)), 1.0, fresnel * 0.85));

    // Smooth alpha cutoff (gradual, not binary)
    if (AlphaCutOff > 0.0001)
    {
        float edge = AlphaCutOff;
        float fade = smoothstep(edge, min(edge + 0.08, 1.0), alpha);
        alpha *= fade;
        if (alpha < 0.001)
            discard;
    }

    float4 litColor = float4(glassColor, alpha);
    litColor.rgb = PBR_APPLY_SHADOW(litColor.rgb);

    litColor += float4(EmissiveColorMap.Sample(WrappedSampler, frag.uv).rgb * EmissiveColor.rgb, 0);
    litColor.rgb = lerp(litColor.rgb, FogColor.rgb, frag.fog * FogColor.a);

    float4 fieldColor = GetField(float4(pin.worldPosition.xyz, 0));
    litColor.rgb *= fieldColor.rgb;
    litColor.a *= lerp(1.0, fieldColor.a, step(0.001, abs(fieldColor.a - 1.0)));

    output.Color = litColor;
    output.Normal = float4(N, 1.0);
    output.Velocity = EncodeVelocity(pin.clipPosition, pin.previousClipPosition, CameraToClipSpace, PrevCameraToClipSpace);

    float4 baseOut = float4(saturate(tint), saturate(frag.Occlusion));
    float4 materialOut = float4(saturate(frag.Roughness), 0.0, saturate(ior / 3.0), 1.0);
    output.BaseColor = baseOut;
    output.Material = materialOut;

    return output;
}
