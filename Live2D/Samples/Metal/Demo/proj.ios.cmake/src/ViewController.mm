/**
 * Copyright(c) Live2D Inc. All rights reserved.
 *
 * Use of this source code is governed by the Live2D Open Software license
 * that can be found at https://www.live2d.com/eula/live2d-open-software-license-agreement_en.html.
 */

#import "ViewController.h"
#import <math.h>
#import <QuartzCore/QuartzCore.h>
#import <QuartzCore/CAMetalLayer.h>
#import <Metal/Metal.h>
#import <string>
#import "CubismFramework.hpp"
//#import "AppDelegate.h"
#import "LAppSprite.h"
#import "LAppDefine.h"
#import "LAppLive2DManager.h"
#import "LAppTextureManager.h"
#import "LAppPal.h"
#import "LAppAllocator.h"
#import "LAppModel.h"
#import "TouchManager.h"
#import "MetalUIView.h"
#import <Math/CubismMatrix44.hpp>
#import <Math/CubismViewMatrix.hpp>
#import "Rendering/Metal/CubismRenderingInstanceSingleton_Metal.h"


#define BUFFER_OFFSET(bytes) ((GLubyte *)NULL + (bytes))

using namespace std;
using namespace LAppDefine;

namespace {
    LAppAllocator s_cubismAllocator;
    bool s_cubismInitialized = false;
}

@interface ViewController ()
@property (nonatomic) LAppSprite *back; //背景画像
@property (nonatomic) LAppSprite *gear; //歯車画像
@property (nonatomic) LAppSprite *power; //電源画像
@property (nonatomic) LAppSprite *renderSprite; //レンダリングターゲット描画用
@property (nonatomic) TouchManager *touchManager; ///< タッチマネージャー
@property (nonatomic) Csm::CubismMatrix44 *deviceToScreen;///< デバイスからスクリーンへの行列
@property (nonatomic) Csm::CubismViewMatrix *viewMatrix;
@property (nonatomic) LAppTextureManager *textureManager;

@end

@implementation ViewController

- (void)releaseView
{
    _renderSprite = nil;
    [_gear release];
    [_back release];
    [_power release];
    _gear = nil;
    _back = nil;
    _power = nil;

    MetalUIView *view = (MetalUIView*)self.view;

    view = nil;

    delete(_viewMatrix);
    _viewMatrix = nil;
    delete(_deviceToScreen);
    _deviceToScreen = nil;
    _touchManager = nil;
    
    [_textureManager release];
    _textureManager = nil;
}

// Implement loadView to create a view hierarchy programmatically, without using a nib.
- (void)loadView
{
    MetalUIView *metalUiView = [[MetalUIView alloc] init];
    [self setView:metalUiView];
}

- (void)viewDidLoad
{
    [super viewDidLoad];

    if (!s_cubismInitialized)
    {
        Csm::CubismFramework::Option cubismOption;
        cubismOption.LogFunction = LAppPal::PrintMessageLn;
        cubismOption.LoggingLevel = LAppDefine::CubismLoggingLevel;

        Csm::CubismFramework::StartUp(&s_cubismAllocator, &cubismOption);
        Csm::CubismFramework::Initialize();

        s_cubismInitialized = true;

        NSLog(@"[Live2D] CubismFramework initialized");
    }


//#if TARGET_OS_MACCATALYST
//    if (AppDelegate* appDelegate = (AppDelegate*)[[UIApplication sharedApplication] delegate])
//    {
//        appDelegate.window.windowScene.titlebar.titleVisibility = UITitlebarTitleVisibilityHidden;
//    }
//#endif

    //Fremework層でもMTLDeviceを参照するためシングルトンオブジェクトに登録
    CubismRenderingInstanceSingleton_Metal *single = [CubismRenderingInstanceSingleton_Metal sharedManager];
    id<MTLDevice> device = MTLCreateSystemDefaultDevice();
    [single setMTLDevice:device];

    MetalUIView *view = (MetalUIView*)self.view;

    // Set the device for the layer so the layer can create drawable textures that can be rendered to
    // on this device.
    if (self.neuroVieTransparentBackground) {
        view.opaque = NO;
        view.backgroundColor = [UIColor clearColor];
        view.metalLayer.opaque = NO;
        view.metalLayer.backgroundColor = [UIColor clearColor].CGColor;
    }
    view.metalLayer.device = device;

    // Set this class as the delegate to receive resize and render callbacks.
    view.delegate = self;

    view.metalLayer.pixelFormat = MTLPixelFormatBGRA8Unorm;
    [single setMetalLayer:view.metalLayer];

    _commandQueue = [device newCommandQueue];
    
    _textureManager = [[LAppTextureManager alloc] init];

    _anotherTarget = false;
    _clearColorR = _clearColorG = _clearColorB = 1.0f;
    _clearColorA = 0.0f;

    // タッチ関係のイベント管理
    _touchManager = [[TouchManager alloc]init];

    // デバイス座標からスクリーン座標に変換するための
    _deviceToScreen = new CubismMatrix44();

    // 画面の表示の拡大縮小や移動の変換を行う行列
    _viewMatrix = new CubismViewMatrix();

    [self initializeScreen];
    
    // The Swift-facing host selects the model after initialization.
}

- (void)initializeScreen
{
    CGRect screenRect = [[UIScreen mainScreen] bounds];
    int width = screenRect.size.width;
    int height = screenRect.size.height;

    // 縦サイズを基準とする
    float ratio = static_cast<float>(width) / static_cast<float>(height);
    float left = -ratio;
    float right = ratio;
    float bottom = ViewLogicalLeft;
    float top = ViewLogicalRight;

    // デバイスに対応する画面の範囲。 Xの左端, Xの右端, Yの下端, Yの上端
    _viewMatrix->SetScreenRect(left, right, bottom, top);
    _viewMatrix->Scale(ViewScale, ViewScale);

    _deviceToScreen->LoadIdentity(); // サイズが変わった際などリセット必須
    if (width > height)
    {
        float screenW = fabsf(right - left);
        _deviceToScreen->ScaleRelative(screenW / width, -screenW / width);
    }
    else
    {
        float screenH = fabsf(top - bottom);
        _deviceToScreen->ScaleRelative(screenH / height, -screenH / height);
    }
    _deviceToScreen->TranslateRelative(-width * 0.5f, -height * 0.5f);

    // 表示範囲の設定
    _viewMatrix->SetMaxScale(ViewMaxScale); // 限界拡大率
    _viewMatrix->SetMinScale(ViewMinScale); // 限界縮小率

    // 表示できる最大範囲
    _viewMatrix->SetMaxScreenRect(
                                  ViewLogicalMaxLeft,
                                  ViewLogicalMaxRight,
                                  ViewLogicalMaxBottom,
                                  ViewLogicalMaxTop
                                  );
}

- (void)resizeScreen
{
    CGSize viewSize = self.view.bounds.size;

    int width = (int)viewSize.width;
    int height = (int)viewSize.height;

    if (width <= 0 || height <= 0)
    {
        CGRect screenRect = [[UIScreen mainScreen] bounds];
        width = (int)screenRect.size.width;
        height = (int)screenRect.size.height;
    }

    float ratio = static_cast<float>(width) / static_cast<float>(height);
    float left = -ratio;
    float right = ratio;
    float bottom = ViewLogicalLeft;
    float top = ViewLogicalRight;

    _viewMatrix->SetScreenRect(left, right, bottom, top);
    _viewMatrix->Scale(ViewScale, ViewScale);

    _deviceToScreen->LoadIdentity();

    if (width > height)
    {
        float screenW = fabsf(right - left);
        _deviceToScreen->ScaleRelative(screenW / width, -screenW / width);
    }
    else
    {
        float screenH = fabsf(top - bottom);
        _deviceToScreen->ScaleRelative(screenH / height, -screenH / height);
    }

    _deviceToScreen->TranslateRelative(-width * 0.5f, -height * 0.5f);

    _viewMatrix->SetMaxScale(ViewMaxScale);
    _viewMatrix->SetMinScale(ViewMinScale);

    _viewMatrix->SetMaxScreenRect(
                                  ViewLogicalMaxLeft,
                                  ViewLogicalMaxRight,
                                  ViewLogicalMaxBottom,
                                  ViewLogicalMaxTop
                                  );

#if TARGET_OS_MACCATALYST
    [self resizeSprite:width Height:height];
#endif
}

- (void)initializeSprite
{
    CGSize viewSize = self.view.bounds.size;

    float width = viewSize.width;
    float height = viewSize.height;

    if (width <= 0 || height <= 0)
    {
        CGRect screenRect = [[UIScreen mainScreen] bounds];
        width = screenRect.size.width;
        height = screenRect.size.height;
    }

    LAppTextureManager* textureManager = _textureManager;
    const string resourcesPath = ResourcesPath;

    string imageName = BackImageName;
    TextureInfo* backgroundTexture = [textureManager createTextureFromPngFile:resourcesPath + imageName];

    float x = width * 0.5f;
    float y = height * 0.5f;
    float fWidth = fmaxf(width, static_cast<float>(backgroundTexture->width * 2.0f));
    float fHeight = static_cast<float>(height) * 0.95f;

    _back = [[LAppSprite alloc] initWithMyVar:x
                                            Y:y
                                        Width:fWidth
                                       Height:fHeight
                                     MaxWidth:width
                                    MaxHeight:height
                                      Texture:backgroundTexture->id];

    imageName = GearImageName;
    TextureInfo* gearTexture = [textureManager createTextureFromPngFile:resourcesPath + imageName];

    x = static_cast<float>(width - gearTexture->width * 0.5f);
    y = static_cast<float>(height - gearTexture->height * 0.5f);
    fWidth = static_cast<float>(gearTexture->width);
    fHeight = static_cast<float>(gearTexture->height);

    _gear = [[LAppSprite alloc] initWithMyVar:x
                                            Y:y
                                        Width:fWidth
                                       Height:fHeight
                                     MaxWidth:width
                                    MaxHeight:height
                                      Texture:gearTexture->id];

    imageName = PowerImageName;
    TextureInfo* powerTexture = [textureManager createTextureFromPngFile:resourcesPath + imageName];

    x = static_cast<float>(width - powerTexture->width * 0.5f);
    y = static_cast<float>(powerTexture->height * 0.5f);
    fWidth = static_cast<float>(powerTexture->width);
    fHeight = static_cast<float>(powerTexture->height);

    _power = [[LAppSprite alloc] initWithMyVar:x
                                             Y:y
                                         Width:fWidth
                                        Height:fHeight
                                      MaxWidth:width
                                     MaxHeight:height
                                       Texture:powerTexture->id];
}

- (void)resizeSprite:(float)width Height:(float)height
{
    if (width <= 0 || height <= 0) { return; }
    CGSize viewSize = self.view.bounds.size;

    float maxWidth = viewSize.width;
    float maxHeight = viewSize.height;

    if (maxWidth <= 0 || maxHeight <= 0)
    {
        maxWidth = width;
        maxHeight = height;
    }

    float x = width * 0.5f;
    float y = height * 0.5f;
    float fWidth = fmaxf(width, static_cast<float>(_back.GetTextureId.width * 2.0f));
    float fHeight = static_cast<float>(height) * 0.95f;

    [_back resizeImmidiate:x Y:y Width:fWidth Height:fHeight MaxWidth:maxWidth MaxHeight:maxHeight];

    x = static_cast<float>(width - _gear.GetTextureId.width * 0.5f);
    y = static_cast<float>(height - _gear.GetTextureId.height * 0.5f);
    fWidth = static_cast<float>(_gear.GetTextureId.width);
    fHeight = static_cast<float>(_gear.GetTextureId.height);

    [_gear resizeImmidiate:x Y:y Width:fWidth Height:fHeight MaxWidth:maxWidth MaxHeight:maxHeight];

    x = static_cast<float>(width - _power.GetTextureId.width * 0.5f);
    y = static_cast<float>(_power.GetTextureId.height * 0.5f);
    fWidth = static_cast<float>(_power.GetTextureId.width);
    fHeight = static_cast<float>(_power.GetTextureId.height);

    [_power resizeImmidiate:x Y:y Width:fWidth Height:fHeight MaxWidth:maxWidth MaxHeight:maxHeight];
}

- (void)touchesBegan:(NSSet *)touches withEvent:(UIEvent *)event
{
    UITouch *touch = [touches anyObject];
    CGPoint point = [touch locationInView:self.view];

    [_touchManager touchesBegan:point.x DeciveY:point.y];
}

- (void)touchesMoved:(NSSet *)touches withEvent:(UIEvent *)event
{
    UITouch *touch = [touches anyObject];
    CGPoint point = [touch locationInView:self.view];

    float viewX = [self transformViewX:[_touchManager getX]];
    float viewY = [self transformViewY:[_touchManager getY]];

    [_touchManager touchesMoved:point.x DeviceY:point.y];
    [[LAppLive2DManager getInstance] onDrag:viewX floatY:viewY];
}

- (void)touchesEnded:(NSSet *)touches withEvent:(UIEvent *)event
{
    UITouch *touch = [touches anyObject];
    NSLog(@"%@", touch.view);

    CGPoint point = [touch locationInView:self.view];
    float pointY = [self transformTapY:point.y];

    // タッチ終了
    LAppLive2DManager* live2DManager = [LAppLive2DManager getInstance];
    [live2DManager onDrag:0.0f floatY:0.0f];
    {
        // シングルタップ
        float getX = [_touchManager getX];// 論理座標変換した座標を取得。
        float getY = [_touchManager getY]; // 論理座標変換した座標を取得。
        float x = _deviceToScreen->TransformX(getX);
        float y = _deviceToScreen->TransformY(getY);

        if (DebugTouchLogEnable)
        {
            LAppPal::PrintLogLn("[APP]touchesEnded x:%.2f y:%.2f", x, y);
        }

        [live2DManager onTap:x floatY:y];

        // 歯車にタップしたか
        // NeuroVie: sample gear tap action disabled.

//        // 電源ボタンにタップしたか
//        if ([_power isHit:point.x PointY:pointY])
//        {
//            AppDelegate *delegate = (AppDelegate *) [[UIApplication sharedApplication] delegate];
//            [delegate finishApplication];
//        }
        // NeuroVie: sample power tap action disabled.
    }
}

- (float)transformViewX:(float)deviceX
{
    float screenX = _deviceToScreen->TransformX(deviceX); // 論理座標変換した座標を取得。
    return _viewMatrix->InvertTransformX(screenX); // 拡大、縮小、移動後の値。
}

- (float)transformViewY:(float)deviceY
{
    float screenY = _deviceToScreen->TransformY(deviceY); // 論理座標変換した座標を取得。
    return _viewMatrix->InvertTransformY(screenY); // 拡大、縮小、移動後の値。
}

- (float)transformScreenX:(float)deviceX
{
    return _deviceToScreen->TransformX(deviceX);
}

- (float)transformScreenY:(float)deviceY
{
    return _deviceToScreen->TransformY(deviceY);
}

//- (float)transformTapY:(float)deviceY
//{
//    AppDelegate *delegate = (AppDelegate *)[[UIApplication sharedApplication] delegate];
//    ViewController* view = [delegate viewController];
//    float height = view.view.frame.size.height;
//    return deviceY * -1 + height;
//}
- (float)transformTapY:(float)deviceY
{
    float height = self.view.bounds.size.height;

    if (height <= 0)
    {
        height = [[UIScreen mainScreen] bounds].size.height;
    }

    return deviceY * -1 + height;
}

- (void)drawableResize:(CGSize)size
{
    if (size.width <= 0 || size.height <= 0)
    {
        return;
    }
    
    MTLTextureDescriptor* depthTextureDescriptor =
        [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatDepth32Float
                                                           width:(NSUInteger)size.width
                                                          height:(NSUInteger)size.height
                                                       mipmapped:false];
    depthTextureDescriptor.usage = MTLTextureUsageRenderTarget | MTLTextureUsageShaderRead;
    depthTextureDescriptor.storageMode = MTLStorageModePrivate;

    CubismRenderingInstanceSingleton_Metal *single = [CubismRenderingInstanceSingleton_Metal sharedManager];
    id <MTLDevice> device = [single getMTLDevice];
    _depthTexture = [device newTextureWithDescriptor:depthTextureDescriptor];

    [self resizeScreen];
    
    if (_back == nil || _gear == nil || _power == nil)
    {
        [self initializeSprite];
    }
    else
    {
        CGSize viewSize = self.view.bounds.size;
        [self resizeSprite:viewSize.width Height:viewSize.height];
    }
}


- (void)renderSprite:(id<MTLRenderCommandEncoder>)renderEncoder
{
    if (!self.neuroVieTransparentBackground && _back != nil)
    {
        [_back renderImmidiate:renderEncoder];
    }

    // NeuroVie: sample gear control is not displayed.

    // NeuroVie: sample power control is not displayed.
}

- (void)renderToMetalLayer:(nonnull CAMetalLayer *)layer
{
    LAppPal::UpdateTime();

    id <MTLCommandBuffer> commandBuffer = [_commandQueue commandBuffer];
    id<CAMetalDrawable> currentDrawable = [layer nextDrawable];
    if (!commandBuffer || !currentDrawable || !_depthTexture) { return; }

    MTLRenderPassDescriptor *renderPassDescriptor = [[[MTLRenderPassDescriptor alloc] init] autorelease];
    renderPassDescriptor.colorAttachments[0].texture = currentDrawable.texture;
    renderPassDescriptor.colorAttachments[0].loadAction = MTLLoadActionClear;
    renderPassDescriptor.colorAttachments[0].storeAction = MTLStoreActionStore;
    renderPassDescriptor.colorAttachments[0].clearColor = self.neuroVieTransparentBackground
        ? MTLClearColorMake(0, 0, 0, 0) : MTLClearColorMake(1, 1, 1, 1);

    id<MTLRenderCommandEncoder> renderEncoder = [commandBuffer renderCommandEncoderWithDescriptor:renderPassDescriptor];

    //モデル以外の描画
    [self renderSprite:renderEncoder];

    [renderEncoder endEncoding];

    LAppLive2DManager* Live2DManager = [LAppLive2DManager getInstance];
    [Live2DManager SetViewMatrix:_viewMatrix];
    [Live2DManager onUpdate:commandBuffer currentDrawable:currentDrawable depthTexture:_depthTexture];

    [commandBuffer presentDrawable:currentDrawable];
    [commandBuffer commit];
}

- (void)dealloc
{
    [super dealloc];
}
@end
