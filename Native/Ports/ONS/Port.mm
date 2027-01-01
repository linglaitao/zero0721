#import "Port.h"
#if TARGET_OS_SIMULATOR
#include <atomic>
#include <SDL_mixer.h>
static std::atomic<bool> onsAudio{false};
static void SDLCALL meter(void *, Uint8 *stream, int count) {
    for (int i=0; i+1<count && !onsAudio.load(); i+=2) {
        Sint16 v = *reinterpret_cast<Sint16 *>(stream+i);
        if (v > 32 || v < -32) onsAudio.store(true);
    }
}
#endif
#include "onscripter_runtime.h"

using namespace aetherkiri::onscripter;
@implementation ZROnsStage {
    std::unique_ptr<Runtime> _engine;
    NSString *_root, *_save, *_font;
    CADisplayLink *_display;
    UIImageView *_stage;
    uint64_t _serial;
    CGSize _size;
}
- (instancetype)initWithRoot:(NSString *)root saves:(NSString *)saves font:(NSString *)font {
    if ((self = [super init])) {
        _root = [root copy]; _save = [saves copy]; _font = [font copy];
    }
    return self;
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.blackColor;
    _stage = [[UIImageView alloc] initWithFrame:self.view.bounds];
    _stage.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _stage.contentMode = UIViewContentModeScaleAspectFit;
    [self.view addSubview:_stage];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(pause:) name:UIApplicationWillResignActiveNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(resume:) name:UIApplicationDidBecomeActiveNotification object:nil];
    [NSFileManager.defaultManager createDirectoryAtPath:_save withIntermediateDirectories:YES attributes:nil error:nil];
    _engine = std::make_unique<Runtime>();
    NSString *cache = [NSTemporaryDirectory() stringByAppendingPathComponent:@"ons"];
    [NSFileManager.defaultManager createDirectoryAtPath:cache withIntermediateDirectories:YES attributes:nil error:nil];
    if (!_engine->initialize(_save.UTF8String, cache.UTF8String)) { [self failed]; return; }
    NSFileManager *fm = NSFileManager.defaultManager;
    NSString *localFont = [_root stringByAppendingPathComponent:@"default.ttf"];
    if (![fm fileExistsAtPath:localFont]) localFont = [_root stringByAppendingPathComponent:@"default.TTF"];
    if ([fm fileExistsAtPath:localFont]) _engine->set_option("default_font", localFont.UTF8String);
    else if (_font.length) _engine->set_option("default_font", _font.UTF8String);
    // Most original ONS scripts are Shift-JIS; Chinese ports can specify --enc:gbk in ons_args.
    NSString *argsText = [NSString stringWithContentsOfFile:[_root stringByAppendingPathComponent:@"ons_args"]
                                                   encoding:NSUTF8StringEncoding error:nil] ?: @"";
    if (![argsText containsString:@"--enc:"]) _engine->set_option("onscripter_encoding", "sjis");
    if (!_engine->open_game(_root.UTF8String)) { [self failed]; return; }
    _display = [CADisplayLink displayLinkWithTarget:self selector:@selector(frame:)];
    [_display addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)failed {
    NSString *reason = [NSString stringWithUTF8String:_engine->last_error().c_str()] ?: @"";
    NSLog(@"ONS ERROR %@",reason);
    [self stop];
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectInset(self.view.bounds,24,20)];
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    label.numberOfLines = 0; label.textColor = UIColor.whiteColor;
    label.accessibilityIdentifier = @"native-error";
    label.text = [@"ONScripter 无法启动，请检查脚本、字体和游戏资源。\n" stringByAppendingString:reason];
    [self.view addSubview:label];
}
- (void)frame:(CADisplayLink *)link {
    if (!_engine) return;
    _engine->tick();
#if TARGET_OS_SIMULATOR
    static bool tapped = false;
    if (!tapped && getenv("ZERO_PORT_TRACE") && Mix_QuerySpec(nullptr,nullptr,nullptr)) {
        Mix_SetPostMix(meter,nullptr);
        tapped = true;
    }
    if (tapped && onsAudio.exchange(false)) {
        Mix_SetPostMix(nullptr,nullptr);
        [@"OnscripterYuri SDL mixer output" writeToFile:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/ons.pcm-ok"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    }
#endif
    if (_engine->startup_state()==StartupState::Failed) { [self failed]; return; }
    Frame f;
    if (!_engine->read_frame(f) || f.serial==_serial || !f.width || !f.height ||
        f.stride_bytes < (uint64_t)f.width*4 || (uint64_t)f.stride_bytes*f.height > f.rgba.size()) return;
    NSData *bytes = [NSData dataWithBytes:f.rgba.data() length:f.rgba.size()];
    CGDataProviderRef provider = CGDataProviderCreateWithCFData((__bridge CFDataRef)bytes);
    CGColorSpaceRef color = CGColorSpaceCreateDeviceRGB();
    CGImageRef image = CGImageCreate(f.width,f.height,8,32,f.stride_bytes,color,kCGImageAlphaNoneSkipLast,provider,NULL,false,kCGRenderingIntentDefault);
    CGColorSpaceRelease(color); CGDataProviderRelease(provider);
    if (image) {
        if (!_serial) NSLog(@"ONS FRAME %u x %u", f.width, f.height);
        _size = CGSizeMake(f.width, f.height); _serial = f.serial;
        _stage.image = [UIImage imageWithCGImage:image];
        CGImageRelease(image);
    }
}
- (void)send:(UITouch *)touch type:(int)type {
    if (!_engine || !_size.width) return;
    CGPoint p = [touch locationInView:_stage];
    CGSize v = _stage.bounds.size;
    CGFloat scale = MIN(v.width/_size.width, v.height/_size.height);
    if (scale <= 0) return;
    CGFloat x = (p.x - v.width/2)/scale + _size.width/2;
    CGFloat y = (p.y - v.height/2)/scale + _size.height/2;
    _engine->send_pointer_event(type,0,MAX(0,MIN(_size.width-1,x)),MAX(0,MIN(_size.height-1,y)),0,0,0,0);
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self send:touches.anyObject type:1]; }
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self send:touches.anyObject type:2]; }
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self send:touches.anyObject type:3]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self send:touches.anyObject type:3]; }
- (void)rightClick {
    if (!_engine) return;
    for (int t : {1,3}) _engine->send_pointer_event(t,0,_size.width/2,_size.height/2,0,0,1,0);
}
- (void)sendKey:(NSString *)key {
    if (!_engine) return;
    static NSDictionary<NSString *, NSNumber *> *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{@"esc":@0x1b, @"return":@0x0d, @"enter":@0x0d, @"space":@0x20, @"tab":@0x09,
                @"up":@0x26, @"down":@0x28, @"left":@0x25, @"right":@0x27,
                @"f1":@0x70, @"f5":@0x74, @"f9":@0x78, @"f12":@0x7b};
    });
    NSNumber *code = map[key.lowercaseString];
    if (!code) return;
    int vk = code.intValue;
    _engine->send_key_event(true, vk, 0, 0);
    _engine->send_key_event(false, vk, 0, 0);
}
- (void)pause:(NSNotification *)note { if (_engine) _engine->pause(); }
- (void)resume:(NSNotification *)note { if (_engine) _engine->resume(); }
- (void)stop {
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_display invalidate]; _display = nil;
    if (_engine) { _engine->shutdown(); _engine.reset(); }
}
- (void)viewDidDisappear:(BOOL)animated { [super viewDidDisappear:animated]; [self stop]; }
@end
