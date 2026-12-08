#import <UIKit/UIKit.h>
#import <Vision/Vision.h>

// Khai báo Private API chụp màn hình mức hệ thống (hoạt động cả trong Game Metal)
OBJC_EXTERN UIImage *_UICreateScreenUIImage(void) NS_RETURNS_RETAINED;

@interface STPassThroughWindow : UIWindow
@end

@implementation STPassThroughWindow
// Cho phép chạm xuyên qua vùng trống xuống Game/App bên dưới
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hitView = [super hitTest:point withEvent:event];
    if (hitView == self || hitView == self.rootViewController.view) {
        return nil;
    }
    return hitView;
}
@end

@interface STManager : NSObject
@property (nonatomic, strong) STPassThroughWindow *overlayWindow;
@property (nonatomic, strong) UIButton *floatingButton;
@property (nonatomic, strong) UIView *translationContainer;
@property (nonatomic, strong) UIButton *closeButton;
@property (nonatomic, assign) BOOL isTranslating;
+ (instancetype)sharedInstance;
- (void)setupUI;
@end

@implementation STManager

+ (instancetype)sharedInstance {
    static STManager *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[self alloc] init];
    });
    return shared;
}

- (void)setupUI {
    if (self.overlayWindow) return;

    UIWindowScene *activeScene = nil;
    for (UIScene *scene in [UIApplication sharedApplication].connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]] && scene.activationState == UISceneActivationStateForegroundActive) {
            activeScene = (UIWindowScene *)scene;
            break;
        }
    }
    if (!activeScene) return;

    self.overlayWindow = [[STPassThroughWindow alloc] initWithWindowScene:activeScene];
    self.overlayWindow.frame = [UIScreen mainScreen].bounds;
    self.overlayWindow.windowLevel = UIWindowLevelStatusBar + 500;
    self.overlayWindow.backgroundColor = [UIColor clearColor];

    UIViewController *rootVC = [[UIViewController alloc] init];
    rootVC.view.backgroundColor = [UIColor clearColor];
    self.overlayWindow.rootViewController = rootVC;

    // Container chứa các khung dịch
    self.translationContainer = [[UIView alloc] initWithFrame:self.overlayWindow.bounds];
    self.translationContainer.backgroundColor = [UIColor clearColor];
    self.translationContainer.userInteractionEnabled = NO;
    [rootVC.view addSubview:self.translationContainer];

    // Nút nổi kéo thả
    self.floatingButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.floatingButton.frame = CGRectMake(20, 200, 52, 52);
    self.floatingButton.backgroundColor = [[UIColor systemBlueColor] colorWithAlphaComponent:0.85];
    self.floatingButton.layer.cornerRadius = 26;
    self.floatingButton.layer.shadowColor = [UIColor blackColor].CGColor;
    self.floatingButton.layer.shadowOpacity = 0.3;
    self.floatingButton.layer.shadowOffset = CGSizeMake(0, 3);
    [self.floatingButton setTitle:@"Dịch" forState:UIControlStateNormal];
    self.floatingButton.titleLabel.font = [UIFont boldSystemFontOfSize:14];
    [self.floatingButton addTarget:self action:@selector(onTranslateTapped) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    [self.floatingButton addGestureRecognizer:pan];
    [rootVC.view addSubview:self.floatingButton];

    // Nút đóng/xóa bản dịch
    self.closeButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.closeButton.frame = CGRectMake(20, 260, 52, 32);
    self.closeButton.backgroundColor = [[UIColor systemRedColor] colorWithAlphaComponent:0.85];
    self.closeButton.layer.cornerRadius = 16;
    [self.closeButton setTitle:@"Xóa" forState:UIControlStateNormal];
    self.closeButton.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    self.closeButton.hidden = YES;
    [self.closeButton addTarget:self action:@selector(clearTranslations) forControlEvents:UIControlEventTouchUpInside];
    [rootVC.view addSubview:self.closeButton];

    self.overlayWindow.hidden = NO;
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    CGPoint translation = [pan translationInView:self.overlayWindow];
    CGPoint newCenter = CGPointMake(self.floatingButton.center.x + translation.x, self.floatingButton.center.y + translation.y);
    self.floatingButton.center = newCenter;
    self.closeButton.center = CGPointMake(newCenter.x, newCenter.y + 46);
    [pan setTranslation:CGPointZero inView:self.overlayWindow];
}

- (void)clearTranslations {
    for (UIView *sub in self.translationContainer.subviews) {
        [sub removeFromSuperview];
    }
    self.closeButton.hidden = YES;
}

- (void)onTranslateTapped {
    if (self.isTranslating) return;
    self.isTranslating = YES;
    [self clearTranslations];

    // Ẩn tạm nút nổi để không bị dính vào ảnh chụp màn hình
    self.floatingButton.hidden = YES;

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.05 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        UIImage *screenshot = _UICreateScreenUIImage();
        self.floatingButton.hidden = NO;

        if (!screenshot) {
            self.isTranslating = bool_false;
            return;
        }
        [self performOfflineOCR:screenshot];
    });
}

- (void)performOfflineOCR:(UIImage *)image {
    CGImageRef cgImage = image.CGImage;
    if (!cgImage) {
        self.isTranslating = NO;
        return;
    }

    VNRecognizeTextRequest *request = [[VNRecognizeTextRequest alloc] initWithCompletionHandler:^(VNRequest * _Nonnull req, NSError * _Nullable error) {
        NSArray<VNRecognizedTextObservation *> *results = req.results;
        if (results.count == 0) {
            dispatch_async(dispatch_get_main_queue(), ^{
                self.isTranslating = NO;
            });
            return;
        }
        [self processAndTranslateObservations:results];
    }];

    request.recognitionLevel = VNRequestTextRecognitionLevelAccurate;
    request.usesLanguageCorrection = YES;
    // Hỗ trợ nhận diện đa ngôn ngữ (Anh, Trung, Nhật, Hàn...)
    request.recognitionLanguages = @[@"en-US", @"zh-Hans", @"zh-Hant", @"ja-JP", @"ko-KR"];

    dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0), ^{
        VNImageRequestHandler *handler = [[VNImageRequestHandler alloc] initWithCGImage:cgImage options:@{}];
        [handler performRequests:@[request] error:nil];
    });
}

- (void)processAndTranslateObservations:(NSArray<VNRecognizedTextObservation *> *)observations {
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    NSMutableArray<NSValue *> *frames = [NSMutableArray array];
    CGSize screenSize = [UIScreen mainScreen].bounds.size;

    for (VNRecognizedTextObservation *obs in observations) {
        VNRecognizedText *topCandidate = [obs topCandidates:1].firstObject;
        if (!topCandidate || topCandidate.string.length < 2) continue;

        // Chuyển hệ tọa độ Vision (gốc dưới-trái) sang UIKit (gốc trên-trái)
        CGRect box = obs.boundingBox;
        CGFloat x = box.origin.x * screenSize.width;
        CGFloat y = (1.0 - box.origin.y - box.size.height) * screenSize.height;
        CGFloat w = box.size.width * screenSize.width;
        CGFloat h = box.size.height * screenSize.height;

        [texts addObject:topCandidate.string];
        [frames addObject:[NSValue valueWithCGRect:CGRectMake(x, y, w, h)]];
    }

    if (texts.count == 0) {
        dispatch_async(dispatch_get_main_queue(), ^{ self.isTranslating = NO; });
        return;
    }

    // Gom toàn bộ text thành 1 chuỗi để gọi Google Translate 1 lần duy nhất (tránh bị chặn IP)
    NSString *joinedText = [texts componentsJoinedByString:@"\n|||\n"];
    NSString *encoded = [joinedText stringByAddingPercentEncodingWithAllowedCharacters:[NSCharacterSet URLQueryAllowedCharacterSet]];
    NSString *urlStr = [NSString stringWithFormat:@"https://translate.googleapis.com/translate_a/single?client=gtx&sl=auto&tl=vi&dt=t&q=%@", encoded];

    NSURLSessionDataTask *task = [[NSURLSession sharedSession] dataTaskWithURL:[NSURL URLWithString:urlStr] completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            self.isTranslating = NO;
            if (!data || error) return;

            NSArray *json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if (![json isKindOfClass:[NSArray class]] || json.count == 0) return;

            NSMutableString *fullTranslated = [NSMutableString string];
            for (NSArray *segment in json[0]) {
                if ([segment isKindOfClass:[NSArray class]] && segment.count > 0 && [segment[0] isKindOfClass:[NSString class]]) {
                    [fullTranslated appendString:segment[0]];
                }
            }

            NSArray<NSString *> *translatedLines = [fullTranslated componentsSeparatedByString:@"|||"];
            [self renderOverlaysWithTexts:translatedLines frames:frames];
        });
    }];
    [task resume];
}

- (void)renderOverlaysWithTexts:(NSArray<NSString *> *)texts frames:(NSArray<NSValue *> *)frames {
    NSUInteger count = MIN(texts.count, frames.count);
    for (NSUInteger i = 0; i < count; i++) {
        CGRect rect = [frames[i] CGRectValue];
        NSString *cleanText = [texts[i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        if (cleanText.length == 0) continue;

        UILabel *label = [[UILabel alloc] initWithFrame:CGRectInset(rect, -2, -2)];
        label.backgroundColor = [[UIColor blackColor] colorWithAlphaComponent:0.82];
        label.textColor = [UIColor whiteColor];
        label.text = cleanText;
        label.numberOfLines = 0;
        label.adjustsFontSizeToFitWidth = YES;
        label.minimumScaleFactor = 0.4;
        label.font = [UIFont systemFontOfSize:MAX(10, MIN(16, rect.size.height * 0.75))];
        label.layer.cornerRadius = 4;
        label.clipsToBounds = YES;
        label.textAlignment = NSTextAlignmentCenter;

        [self.translationContainer addSubview:label];
    }
    if (count > 0) {
        self.closeButton.hidden = NO;
    }
}

@end

%hook SpringBoard
- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[STManager sharedInstance] setupUI];
    });
}
%end
