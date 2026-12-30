#import "crt_pass.h"
#import <Metal/Metal.h>

/* Single-pass phosphor optic. State and display are written in one dispatch:
   state holds the undistorted accumulated light for the next frame, display
   holds the distorted / dispersed / bloomed image for this frame. */
static NSString *const kCWKernel = @"\
#include <metal_stdlib>\n\
using namespace metal;\n\
\n\
static inline float4 sampleLit(texture2d<float, access::read> src,\n\
                               texture2d<float, access::read> prev,\n\
                               int2 q, float decay)\n\
{\n\
    int w = (int)src.get_width();\n\
    int h = (int)src.get_height();\n\
    uint2 uq = uint2(clamp(q, int2(0), int2(w - 1, h - 1)));\n\
    float4 cur = src.read(uq);\n\
    float4 old = prev.read(uq);\n\
    return min(max(cur, old * decay) + cur * 0.025f, float4(1.0f));\n\
}\n\
\n\
kernel void cw_crt(texture2d<float, access::read> src [[texture(0)]],\n\
                   texture2d<float, access::read> prev [[texture(1)]],\n\
                   texture2d<float, access::write> state [[texture(2)]],\n\
                   texture2d<float, access::write> outTex [[texture(3)]],\n\
                   constant float &decay [[buffer(0)]],\n\
                   uint2 gid [[thread_position_in_grid]])\n\
{\n\
    int w = (int)src.get_width();\n\
    int h = (int)src.get_height();\n\
    if ((int)gid.x >= w || (int)gid.y >= h) return;\n\
    int2 p = int2(gid);\n\
\n\
    float4 lit = sampleLit(src, prev, p, decay);\n\
    state.write(lit, uint2(p));\n\
\n\
    float2 uv = (float2(p) + 0.5f) / float2(w, h);\n\
    float2 ndc = uv * 2.0f - 1.0f;\n\
    /* Inverse glass curvature that stays inside [0,1] so edges never smear. */\n\
    float2 duv = 0.5f + (uv - 0.5f) * (1.0f - 0.035f * dot(ndc, ndc));\n\
    int2 base = int2(clamp(duv * float2(w, h), float2(0), float2(w - 1, h - 1)));\n\
\n\
    float4 bloom = float4(0.0f);\n\
    const int2 taps[8] = {\n\
        int2(-2, 0), int2(2, 0), int2(0, -2), int2(0, 2),\n\
        int2(-4, 0), int2(4, 0), int2(0, -4), int2(0, 4)\n\
    };\n\
    for (int i = 0; i < 8; i++) {\n\
        bloom += sampleLit(src, prev, base + taps[i], decay) * (i < 4 ? 0.16f : 0.07f);\n\
    }\n\
    float2 ca = (duv - 0.5f) * 0.0015f;\n\
    float2 caPx = float2(w, h) * ca;\n\
    float4 cr = sampleLit(src, prev, base + int2(caPx), decay);\n\
    float4 cg = sampleLit(src, prev, base, decay);\n\
    float4 cb = sampleLit(src, prev, base - int2(caPx), decay);\n\
    float3 col = float3(cr.r, cg.g, cb.b) + bloom.rgb * 0.24f;\n\
\n\
    float scan = ((p.y % 3) == 0) ? 0.84f : 1.0f;\n\
    float grille = ((p.x % 3) == 0) ? 1.03f : (((p.x % 3) == 1) ? 0.985f : 1.005f);\n\
    col *= scan * grille;\n\
    col *= 1.0f - smoothstep(0.35f, 1.30f, length(ndc)) * 0.34f;\n\
    col += float3(0.010f, 0.018f, 0.016f) *\n\
           exp(-length(ndc - float2(-0.38f, 0.52f)) * 3.2f);\n\
    outTex.write(float4(min(col, float3(1.0f)), 1.0f), uint2(p));\n\
}\n";

static void cwFreeBytes(void *info, const void *data, size_t size)
{
    (void)info; (void)size;
    free((void *)data);
}

@implementation CWCRTPass {
    id<MTLDevice> _device;
    id<MTLCommandQueue> _queue;
    id<MTLComputePipelineState> _pipeline;
    id<MTLTexture> _srcTex, _prevTex, _stateTex, _displayTex, _blankTex;
    id<MTLBuffer> _decayBuf;
    int _w, _h;
    BOOL _hasPrev;
}

- (instancetype)initWithWidth:(int)w height:(int)h
{
    self = [super init];
    if (!self) return nil;
    if (w < 4 || h < 4) return nil;
    _w = w; _h = h;
    _device = MTLCreateSystemDefaultDevice();
    if (!_device) return nil;
    NSError *err = nil;
    id<MTLLibrary> lib = [_device newLibraryWithSource:kCWKernel options:nil error:&err];
    if (!lib) { NSLog(@"CWCRTPass shader compile failed: %@", err); return nil; }
    id<MTLFunction> fn = [lib newFunctionWithName:@"cw_crt"];
    _pipeline = [_device newComputePipelineStateWithFunction:fn error:&err];
    if (!_pipeline) { NSLog(@"CWCRTPass pipeline failed: %@", err); return nil; }
    _queue = [_device newCommandQueue];

    MTLTextureDescriptor *d = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm
                                                                                width:(NSUInteger)w
                                                                               height:(NSUInteger)h
                                                                            mipmapped:NO];
    d.usage = MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
    d.storageMode = MTLStorageModeShared;
    _srcTex = [_device newTextureWithDescriptor:d];
    _prevTex = [_device newTextureWithDescriptor:d];
    _stateTex = [_device newTextureWithDescriptor:d];
    _displayTex = [_device newTextureWithDescriptor:d];
    _blankTex = [_device newTextureWithDescriptor:d];
    size_t blankBytes = (size_t)w * (size_t)h * 4;
    void *zero = calloc(1, blankBytes);
    [_blankTex replaceRegion:MTLRegionMake2D(0, 0, (NSUInteger)w, (NSUInteger)h)
                 mipmapLevel:0 withBytes:zero bytesPerRow:(NSUInteger)(w * 4)];
    free(zero);
    _decayBuf = [_device newBufferWithLength:sizeof(float) options:MTLResourceStorageModeShared];
    return self;
}

- (void)feedCGImage:(CGImageRef)img decay:(float)decay
{
    if (!_pipeline || !img) return;
    int w = (int)CGImageGetWidth(img), h = (int)CGImageGetHeight(img);
    if (w != _w || h != _h) return;
    size_t bpr = (size_t)w * 4;
    size_t len = bpr * (size_t)h;
    void *raw = malloc(len);
    if (!raw) return;
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef c = CGBitmapContextCreate(raw, (size_t)w, (size_t)h, 8, bpr, cs,
                                           kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst);
    CGContextDrawImage(c, CGRectMake(0, 0, w, h), img);
    CGContextRelease(c);
    CGColorSpaceRelease(cs);
    [_srcTex replaceRegion:MTLRegionMake2D(0, 0, (NSUInteger)w, (NSUInteger)h)
               mipmapLevel:0 withBytes:raw bytesPerRow:bpr];
    free(raw);
    memcpy([_decayBuf contents], &decay, sizeof(float));

    id<MTLCommandBuffer> cb = [_queue commandBuffer];
    id<MTLComputeCommandEncoder> enc = [cb computeCommandEncoder];
    [enc setComputePipelineState:_pipeline];
    [enc setTexture:_srcTex atIndex:0];
    [enc setTexture:(_hasPrev ? _prevTex : _blankTex) atIndex:1];
    [enc setTexture:_stateTex atIndex:2];
    [enc setTexture:_displayTex atIndex:3];
    [enc setBuffer:_decayBuf offset:0 atIndex:0];
    [enc dispatchThreadgroups:MTLSizeMake((NSUInteger)((w + 15) / 16), (NSUInteger)((h + 15) / 16), 1)
        threadsPerThreadgroup:MTLSizeMake(16, 16, 1)];
    [enc endEncoding];
    [cb commit];
    [cb waitUntilCompleted];
    id<MTLTexture> tmp = _prevTex;
    _prevTex = _stateTex;
    _stateTex = tmp;
    _hasPrev = YES;
}

- (CGImageRef)currentDisplayImage
{
    if (!_displayTex) return NULL;
    size_t bpr = (size_t)_w * 4;
    size_t len = bpr * (size_t)_h;
    void *raw = malloc(len);
    if (!raw) return NULL;
    [_displayTex getBytes:raw bytesPerRow:bpr
               fromRegion:MTLRegionMake2D(0, 0, (NSUInteger)_w, (NSUInteger)_h)
             mipmapLevel:0];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGDataProviderRef prov = CGDataProviderCreateWithData(NULL, raw, len, cwFreeBytes);
    CGImageRef img = CGImageCreate((size_t)_w, (size_t)_h, 8, 32, bpr, cs,
                                   kCGBitmapByteOrder32Little | kCGImageAlphaPremultipliedFirst,
                                   prov, NULL, false, kCGRenderingIntentDefault);
    CGDataProviderRelease(prov);
    CGColorSpaceRelease(cs);
    return img;
}

@end
