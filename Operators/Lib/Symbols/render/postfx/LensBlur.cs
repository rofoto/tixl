namespace Lib.render.postfx;

[Guid("b830d803-ee71-4262-a7c4-58349c4f49db")]
internal sealed class LensBlur : Instance<LensBlur>
{

    [Output(Guid = "245b27f5-5a29-4ae4-b79a-a86adcad465e")]
    public readonly Slot<Texture2D> TextureOut = new();

    [Input(Guid = "bc1685a8-0a92-460f-85ca-7f096db965f0")]
    public readonly InputSlot<Texture2D> TextureBuffer = new();

    [Input(Guid = "c2e7ebf7-5056-4380-9a9f-850b350804c9")]
    public readonly InputSlot<Texture2D> DepthBuffer = new();

    [Input(Guid = "3655d507-96b3-4ded-9cef-886ea703ca89")]
    public readonly InputSlot<float> Amount = new();

    [Input(Guid = "97b76d02-e735-4e93-88ad-5c9b8766a63c")]
    public readonly InputSlot<float> FocusDistance = new();

    [Input(Guid = "493c40f0-21e6-466b-afc2-eff570229c86")]
    public readonly InputSlot<int> MaxSamples = new();

    [Input(Guid = "40de51d8-91dd-461d-a7be-d4096313eec2")]
    public readonly InputSlot<Vector2> NearFarRange = new();

    [Input(Guid = "e8179d44-661d-4003-8a2b-9fa9fa486d90")]
    public readonly InputSlot<float> BladeCount = new();

    [Input(Guid = "f2fad5b2-73b0-4a6a-a2d0-107865278bf9")]
    public readonly InputSlot<float> BladeAngle = new();

    [Input(Guid = "e270cac6-3448-4599-9f57-061658c67721")]
    public readonly InputSlot<float> AspectRatio = new();

    [Input(Guid = "935ce487-1a64-4ebc-8572-2df9f3812ea6")]
    public readonly InputSlot<float> FStop = new();

    [Input(Guid = "31d8b5e0-1e01-4a54-bfaf-1e1e43ca0e75")]
    public readonly InputSlot<float> FocalLength = new();

    [Input(Guid = "c7fa3791-dba5-4af7-b915-30499a6efba2")]
    public readonly InputSlot<float> SensorWidth = new();

}
