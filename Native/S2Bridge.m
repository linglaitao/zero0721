#import "S2Bridge.h"
#import <AVFoundation/AVFoundation.h>
#import "Software.h"
#import "Suika/apple/GameRenderer.h"
#import "Suika/apple/aunit.h"

// The iOS target normally runs a single data01.arc out of NSBundle. Scope both
// loose files and archives to one installation, without changing the process cwd.
static NSString *gameRoot, *saveRoot, *lastError;
static __weak S2Session *owner;

char *make_valid_path(const char *dir, const char *name)
{
    if (!name) return NULL;
    NSString *file = [NSString stringWithUTF8String:name];
    NSString *folder = dir ? [NSString stringWithUTF8String:dir] : @"";
    if (!folder || !file || file.isAbsolutePath || folder.isAbsolutePath) return NULL;
    BOOL save = [folder isEqualToString:@"sav"];
    NSString *base = save ? saveRoot : gameRoot;
    if (!base) return NULL;
    NSString *relative = save || !folder.length ? file : [folder stringByAppendingPathComponent:file];
    if ([relative containsString:@"\\"] || [relative.pathComponents containsObject:@".."]) return NULL;
    NSString *path = [base stringByAppendingPathComponent:relative].stringByStandardizingPath;
    if (![path hasPrefix:[base stringByAppendingString:@"/"]]) return NULL;
    return strdup(path.fileSystemRepresentation);
}

bool make_sav_dir(void)
{
    return saveRoot && [NSFileManager.defaultManager createDirectoryAtPath:saveRoot
                                              withIntermediateDirectories:YES attributes:nil error:nil];
}

static bool message(const char *format, va_list args, BOOL isError)
{
    char text[2048];
    vsnprintf(text, sizeof(text), format, args);
    if (isError && NSThread.isMainThread && !lastError) lastError = [NSString stringWithUTF8String:text];
    NSLog(@"Suika2 %s", text);
    return true;
}

#define LOG(level, flag) bool log_##level(const char *format, ...) { \
    va_list args; va_start(args, format); bool ok=message(format,args,flag); va_end(args); return ok; }
LOG(info, NO)
LOG(warn, NO)
LOG(error, YES)

extern float s2_fade_fraction(void);

@interface S2Viewport : UIView
@property(nonatomic,strong) UIView *screen;
@property(nonatomic,strong) AVPlayerLayer *movie;
@end

@implementation S2Viewport
- (void)layoutSubviews
{
    [super layoutSubviews];
    if (!_screen || conf_window_width <= 0 || conf_window_height <= 0) return;
    CGFloat ratio = MIN(self.bounds.size.width/conf_window_width, self.bounds.size.height/conf_window_height);
    CGSize size = CGSizeMake(conf_window_width * ratio, conf_window_height * ratio);
    _screen.frame = CGRectMake((self.bounds.size.width-size.width)*0.5,
                               (self.bounds.size.height-size.height)*0.5, size.width, size.height);
    _movie.frame = _screen.bounds;
}
@end

@interface S2Session () <GameViewControllerProtocol>
@end

@implementation S2Session {
    S2Viewport *_host;
    MTKView *_metal;
    GameRenderer *_renderer;
    CADisplayLink *_clock;
    AVPlayer *_player;
    CFTimeInterval _lastFrame, _began;
    BOOL _opened, _audio, _initialized, _events, _paused, _saved, _loaded;
    BOOL _captureFade;
    NSString *_audioCategory;
    AVAudioSessionCategoryOptions _audioOptions;
    NSString *_audioMode;
}

- (instancetype)init
{
    if ((self=[super init])) {
        _host = [[S2Viewport alloc] initWithFrame:CGRectZero];
        _host.backgroundColor = UIColor.blackColor;
    }
    return self;
}

- (UIView *)viewport { return _host; }

- (NSString *)beginAt:(NSURL *)root saves:(NSURL *)folder
{
    NSAssert(NSThread.isMainThread, @"Suika2 requires the main thread");
    if (owner) return @"已有 Suika2 游戏正在运行。";
    if (!root.isFileURL || !folder.isFileURL) return @"游戏目录无效。";
    owner = self;
    gameRoot = root.path.stringByStandardizingPath;
    saveRoot = folder.path.stringByStandardizingPath;
    lastError = nil;
    S2ResetRenderer(self);
    if (!make_sav_dir()) return [self fail:@"无法创建游戏存档目录。"];
    init_locale_code();
    if (!init_file() || !init_conf()) return [self fail:@"需要完整的 Suika2 游戏目录，旧示例请重新下载。"];
    if (conf_window_width < 1 || conf_window_height < 1 || conf_window_width > 8192 || conf_window_height > 8192 ||
        (long long)conf_window_width * conf_window_height > 16777216 ||
        conf_save_data_thumb_width < 1 || conf_save_data_thumb_height < 1 ||
        conf_save_data_thumb_width > 4096 || conf_save_data_thumb_height > 4096)
        return [self fail:@"游戏分辨率或存档缩略图尺寸无效。"];

    id<MTLDevice> gpu = MTLCreateSystemDefaultDevice();
    if (gpu) {
        _metal = [[MTKView alloc] initWithFrame:CGRectZero device:gpu];
        _metal.paused = YES;
        _metal.enableSetNeedsDisplay = NO;
        _metal.autoResizeDrawable = NO;
        _metal.drawableSize = CGSizeMake(conf_window_width, conf_window_height);
        _renderer = [[GameRenderer alloc] initWithMetalKitView:_metal andController:self];
        if (_renderer) _metal.delegate = _renderer;
        else { _metal = nil; S2ResetRenderer(self); }
    }
    if (!_metal) {
        s2_surface = create_image(conf_window_width, conf_window_height);
        if (!s2_surface) return [self fail:@"无法创建 Suika2 画布。"];
        clear_image_black(s2_surface);
    }
    UIImageView *screen = [[UIImageView alloc] initWithFrame:CGRectZero];
    screen.userInteractionEnabled = YES;
    screen.contentMode = UIViewContentModeScaleToFill;
    _host.screen = screen;
    [_host addSubview:screen];
    screen.isAccessibilityElement = YES;
    screen.accessibilityIdentifier = @"suika-stage";
    screen.accessibilityLabel = @"Suika2";
    screen.accessibilityTraits = UIAccessibilityTraitButton;
    screen.multipleTouchEnabled = YES;
    [screen addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)]];
    UITapGestureRecognizer *menu = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)];
    menu.numberOfTouchesRequired = 2;
    [screen addGestureRecognizer:menu];
    UILongPressGestureRecognizer *press = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(tap:)];
    [screen addGestureRecognizer:press];
    for (NSNumber *direction in @[@(UISwipeGestureRecognizerDirectionUp),@(UISwipeGestureRecognizerDirectionDown)]) {
        UISwipeGestureRecognizer *swipe = [[UISwipeGestureRecognizer alloc] initWithTarget:self action:@selector(swipe:)];
        swipe.direction = direction.unsignedIntegerValue;
        [screen addGestureRecognizer:swipe];
    }
    [_host setNeedsLayout];

    AVAudioSession *session = AVAudioSession.sharedInstance;
    _audioCategory = session.category;
    _audioMode = session.mode;
    _audioOptions = session.categoryOptions;
    [session setCategory:AVAudioSessionCategoryPlayback mode:AVAudioSessionModeDefault options:0 error:nil];
    [session setActive:YES error:nil];
    if (!init_aunit()) return [self fail:@"Suika2 无法开启 Audio Unit 输出。"];
    _audio = YES;
    _events = YES;
    if (!on_event_init()) return [self fail:@"Suika2 初始化失败，请检查脚本、字库和图像。"];
    _initialized = YES;
    _opened = YES;
#if DEBUG
    _captureFade = [NSProcessInfo.processInfo.arguments containsObject:@"-UITests"];
    if (_captureFade) [NSFileManager.defaultManager removeItemAtURL:
        [[NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject URLByAppendingPathComponent:@"suika.png"] error:nil];
#endif
    _began = _lastFrame = CACurrentMediaTime();
    _clock = [CADisplayLink displayLinkWithTarget:self selector:@selector(frame:)];
    _clock.preferredFramesPerSecond = 30;
    [_clock addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    lastError = nil;
    NSLog(@"Suika2 on_event_init %dx%d %@",conf_window_width,conf_window_height,_metal ? @"Metal" : @"CPU");
    return nil;
}

- (NSString *)fail:(NSString *)reason
{
    NSString *detail = lastError.length ? [NSString stringWithFormat:@"%@\n%@",reason,lastError] : reason;
    [self shutdown];
    return detail;
}

- (void)frame:(CADisplayLink *)clock
{
    if (!_opened || _paused || CGRectIsEmpty(_host.screen.bounds)) return;
    CFTimeInterval now = CACurrentMediaTime();
    S2PumpSimulatorAudio((unsigned)(44100 * MIN(0.2,now-_lastFrame)), now-_began > 1);
    _lastFrame = now;
    BOOL running;
    const void *pixels;
    size_t stride;
    if (_metal) {
        [_renderer drawInMTKView:_metal];
        running = !S2Finished();
        pixels = _renderer.frameBytes;
        stride = _renderer.rowBytes;
    } else {
        running = on_event_frame();
        pixels = s2_surface->pixels;
        stride = (size_t)s2_surface->width * 4;
    }
    if (running && !_player && pixels) {
        // Only transport the engine's final BGRA buffer. Background, transitions,
        // text, sprites and choices have already been rendered by Suika2.
        CFDataRef data = CFDataCreate(NULL,pixels,stride*conf_window_height);
        CGDataProviderRef provider = CGDataProviderCreateWithCFData(data);
        CGColorSpaceRef rgb = CGColorSpaceCreateDeviceRGB();
        CGImageRef frame = CGImageCreate(conf_window_width,conf_window_height,8,32,stride,rgb,
            kCGBitmapByteOrder32Little|kCGImageAlphaNoneSkipFirst,provider,NULL,true,kCGRenderingIntentDefault);
        ((UIImageView *)_host.screen).image = [UIImage imageWithCGImage:frame];
#if DEBUG
        if (_captureFade && s2_fade_fraction() >= 0.40f && s2_fade_fraction() <= 0.65f &&
            get_script_file_name() && strcmp(get_script_file_name(), "dawn.txt") == 0) {
            NSURL *docs = [NSFileManager.defaultManager URLsForDirectory:NSDocumentDirectory inDomains:NSUserDomainMask].firstObject;
            _captureFade = ![UIImagePNGRepresentation(((UIImageView *)_host.screen).image)
                writeToURL:[docs URLByAppendingPathComponent:@"suika.png"] atomically:YES];
        }
#endif
        CGImageRelease(frame);
        CGColorSpaceRelease(rgb);
        CGDataProviderRelease(provider);
        CFRelease(data);
    }
    if (!running) {
        [self suspendEngine:YES];
        if (self.ended) self.ended(lastError ?: @"已读完，返回游戏库。");
        return;
    }
    int command = get_command_type();
    if (command == COMMAND_MESSAGE || command == COMMAND_SERIF) {
        const char *line = get_line_string();
        NSString *label = line ? [NSString stringWithUTF8String:line] : nil;
        if (label && ![_host.screen.accessibilityLabel isEqualToString:label])
            _host.screen.accessibilityLabel = label;
    } else if (command == COMMAND_BG) {
        _host.screen.accessibilityLabel = @"Suika2 转场";
    } else {
        _host.screen.accessibilityLabel = @"Suika2";
    }
#if DEBUG
    NSString *value = [NSString stringWithFormat:@"%@ %s %@%@%@",
        _metal ? @"Metal" : @"CPU", get_script_file_name(), S2AudioFrames() ? @"PCM" : @"",
        _saved ? @" Saved" : @"", _loaded ? @" Loaded" : @""];
    if (![_host.screen.accessibilityValue isEqual:value]) _host.screen.accessibilityValue = value;
#endif
}

- (void)tap:(UIGestureRecognizer *)gesture
{
    if (!_opened || _paused || gesture.state != UIGestureRecognizerStateEnded) return;
    CGPoint pt = [self windowPointToScreenPoint:[gesture locationInView:_host.screen]];
    int button = [gesture isKindOfClass:UILongPressGestureRecognizer.class] ||
       [(UITapGestureRecognizer *)gesture numberOfTouchesRequired] > 1 ? MOUSE_RIGHT : MOUSE_LEFT;
    on_event_mouse_move((int)pt.x,(int)pt.y);
    on_event_mouse_press(button,(int)pt.x,(int)pt.y);
    on_event_mouse_release(button,(int)pt.x,(int)pt.y);
}

- (void)swipe:(UISwipeGestureRecognizer *)gesture
{
    if (!_opened || _paused) return;
    if (gesture.direction == UISwipeGestureRecognizerDirectionUp) on_event_swipe_up();
    else on_event_swipe_down();
}

- (NSString *)checkpoint:(BOOL)restore
{
    if (!_opened || _paused || is_gui_mode() || !is_save_load_enabled() || !is_in_command_repetition())
        return @"请在对白或选项处操作。";
    int type = get_command_type();
    if (type!=COMMAND_SERIF && type!=COMMAND_MESSAGE && type!=COMMAND_CHOOSE &&
        type!=COMMAND_ICHOOSE && type!=COMMAND_MCHOOSE && type!=COMMAND_MICHOOSE)
        return @"请等到对白或选项出现。";
    if (restore) {
        if (!have_quick_save_data()) return @"尚无快速存档。";
        if (!quick_load(false)) return @"读取失败，请检查存档版本。";
        if (is_in_command_repetition()) stop_command_repetition();
        clear_input_state();
        _loaded = YES;
        return @"已读档";
    }
    draw_stage_to_thumb();
    if (!quick_save(false)) return @"写入存档失败。";
    _saved = YES;
    return @"已存档";
}

- (void)suspendEngine:(BOOL)paused
{
    if (!_opened || paused==_paused) return;
    _paused = paused;
    _clock.paused = paused;
    if (paused) {
        pause_sound();
        [_player pause];
        save_global_data();
        save_seen();
    } else {
        _lastFrame = CACurrentMediaTime();
        [AVAudioSession.sharedInstance setActive:YES error:nil];
        resume_sound();
        [_player play];
    }
}

- (void)shutdown
{
    if (owner != self) return;
    _opened = NO;
    [_clock invalidate];
    _clock = nil;
    [self stopVideo];
    if (_audio) pause_sound();
#if DEBUG
    if (_initialized && [NSProcessInfo.processInfo.arguments containsObject:@"-UITests"]) {
        NSString *out = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory,NSUserDomainMask,YES).firstObject;
        S2WriteAudioTrace([out stringByAppendingPathComponent:@"suika.wav"].fileSystemRepresentation);
        NSDictionary *report = @{@"renderer":_metal ? @"GameRenderer.Metal" : @"Suika2.image.c",
            @"width":@(conf_window_width), @"height":@(conf_window_height), @"blend":@(S2BlendedFrames()),
            @"audio":S2OfflineAudio() ? @"offline simulator callback" : @"RemoteIO",
            @"pcm":@(S2AudioFrames()), @"saved":@(_saved), @"loaded":@(_loaded)};
        [[NSJSONSerialization dataWithJSONObject:report options:0 error:nil]
            writeToFile:[out stringByAppendingPathComponent:@"suika.json"] atomically:YES];
    }
#endif
    if (_initialized) { save_global_data(); save_seen(); }
    if (_events) { cleanup_anime(); on_event_cleanup(); }
    if (_audio) cleanup_aunit();
    if (_audioCategory) {
        AVAudioSession *session = AVAudioSession.sharedInstance;
        [session setActive:NO withOptions:AVAudioSessionSetActiveOptionNotifyOthersOnDeactivation error:nil];
        [session setCategory:_audioCategory mode:_audioMode options:_audioOptions error:nil];
    }
    cleanup_conf();
    cleanup_file();
    if (s2_surface) { destroy_image(s2_surface); s2_surface = NULL; }
    _metal.delegate = nil;
    ((UIImageView *)_host.screen).image = nil;
    [_host.screen removeFromSuperview];
    _host.screen = nil;
    _metal = nil;
    _renderer = nil;
    S2ResetRenderer(nil);
    self.ended = nil;
    gameRoot = saveRoot = lastError = nil;
    owner = nil;
    _initialized = _audio = _events = _paused = _saved = _loaded = NO;
}

- (float)screenScale { return conf_window_width / MAX(1,_host.screen.bounds.size.width); }
- (CGSize)screenSize { return CGSizeMake(conf_window_width,conf_window_height); }
- (CGPoint)screenOffset { return CGPointZero; }
- (CGPoint)windowPointToScreenPoint:(CGPoint)pt {
    return CGPointMake(pt.x*self.screenScale,pt.y*conf_window_height/MAX(1,_host.screen.bounds.size.height));
}
- (BOOL)isFullScreen { return YES; }
- (void)enterFullScreen {}
- (void)leaveFullScreen {}
- (void)setTitle:(NSString *)title {}
- (BOOL)isVideoPlaying { return _player!=nil; }
- (void)playVideoWithPath:(NSString *)path skippable:(BOOL)skip
{
    [self stopVideo];
    _player = [AVPlayer playerWithURL:[NSURL fileURLWithPath:path]];
    _host.movie = [AVPlayerLayer playerLayerWithPlayer:_player];
    _host.movie.frame = _host.screen.bounds;
    [_host.screen.layer addSublayer:_host.movie];
    for (NSString *name in @[AVPlayerItemDidPlayToEndTimeNotification, AVPlayerItemFailedToPlayToEndTimeNotification])
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(videoDone:) name:name object:_player.currentItem];
    [_player play];
}
- (void)videoDone:(NSNotification *)note { [self stopVideo]; }
- (void)stopVideo
{
    [NSNotificationCenter.defaultCenter removeObserver:self];
    [_player pause];
    [_host.movie removeFromSuperlayer];
    _host.movie = nil;
    _player = nil;
}
@end
