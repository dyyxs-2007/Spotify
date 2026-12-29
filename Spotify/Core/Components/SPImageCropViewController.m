//
//  SPImageCropViewController.m
//  Spotify
//

#import "SPImageCropViewController.h"
#import "SPScaleButton.h"
#import "SPHaptics.h"

@interface SPImageCropViewController () <UIScrollViewDelegate>
@property (nonatomic, strong) UIImage *sourceImage;
@property (nonatomic, assign) SPImageCropShape shape;
@property (nonatomic, copy) void (^completionBlock)(UIImage *_Nullable, NSData *_Nullable);

@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) UIView *overlayView;
@property (nonatomic, strong) CAShapeLayer *dimMaskLayer;
@property (nonatomic, strong) CAShapeLayer *borderStrokeLayer;
@property (nonatomic, assign) CGRect cropRect;
@property (nonatomic, assign) BOOL didConfigureInitialZoom;
@end

@implementation SPImageCropViewController

- (instancetype)initWithImage:(UIImage *)image
                        shape:(SPImageCropShape)shape
                   completion:(void (^)(UIImage * _Nullable, NSData * _Nullable))completion {
    if (self = [super initWithNibName:nil bundle:nil]) {
        _sourceImage = [self normalizedUpOrientationImage:image];
        _shape = shape;
        _completionBlock = [completion copy];
        self.modalPresentationStyle = UIModalPresentationFullScreen;
    }
    return self;
}

- (UIStatusBarStyle)preferredStatusBarStyle { return UIStatusBarStyleLightContent; }

- (UIImage *)normalizedUpOrientationImage:(UIImage *)img {
    if (!img || img.imageOrientation == UIImageOrientationUp) return img;
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1.0;
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:img.size format:fmt];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [img drawInRect:CGRectMake(0, 0, img.size.width, img.size.height)];
    }];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = SPTheme.surfaceVoidDarkColor;

    _scrollView = [UIScrollView new];
    _scrollView.backgroundColor = UIColor.clearColor;
    _scrollView.showsHorizontalScrollIndicator = NO;
    _scrollView.showsVerticalScrollIndicator = NO;
    _scrollView.bouncesZoom = YES;
    _scrollView.alwaysBounceHorizontal = YES;
    _scrollView.alwaysBounceVertical = YES;
    _scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _scrollView.delegate = self;
    [self.view addSubview:_scrollView];

    _imageView = [[UIImageView alloc] initWithImage:self.sourceImage];
    _imageView.contentMode = UIViewContentModeScaleAspectFit;
    _imageView.frame = CGRectMake(0, 0, self.sourceImage.size.width, self.sourceImage.size.height);
    [_scrollView addSubview:_imageView];
    _scrollView.contentSize = self.sourceImage.size;

    _overlayView = [UIView new];
    _overlayView.userInteractionEnabled = NO;
    [self.view addSubview:_overlayView];

    _dimMaskLayer = [CAShapeLayer layer];
    _dimMaskLayer.fillRule = kCAFillRuleEvenOdd;
    _dimMaskLayer.fillColor = [UIColor colorWithWhite:0 alpha:0.62].CGColor;
    [_overlayView.layer addSublayer:_dimMaskLayer];

    _borderStrokeLayer = [CAShapeLayer layer];
    _borderStrokeLayer.fillColor = UIColor.clearColor.CGColor;
    _borderStrokeLayer.strokeColor = [UIColor colorWithWhite:1.0 alpha:0.86].CGColor;
    _borderStrokeLayer.lineWidth = 1.5;
    [_overlayView.layer addSublayer:_borderStrokeLayer];

    UILabel *titleLabel = [UILabel new];
    titleLabel.text = (self.shape == SPImageCropShapeCircle) ? NSLocalizedString(@"裁剪头像", nil) : NSLocalizedString(@"裁剪主页背景", nil);
    titleLabel.font = [SPTheme fontOfSize:16 weight:UIFontWeightBold];
    titleLabel.textColor = UIColor.whiteColor;
    titleLabel.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:titleLabel];

    UILabel *hintLabel = [UILabel new];
    hintLabel.text = NSLocalizedString(@"双指缩放 · 拖动调整显示区域", nil);
    hintLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightMedium];
    hintLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.65];
    hintLabel.textAlignment = NSTextAlignmentCenter;
    [self.view addSubview:hintLabel];

    UIView *bottomBar = [UIView new];
    bottomBar.backgroundColor = [SPTheme.surfaceDarkColor colorWithAlphaComponent:0.92];
    [self.view addSubview:bottomBar];

    UIView *barHairline = [UIView new];
    barHairline.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    [bottomBar addSubview:barHairline];

    SPScaleButton *cancelBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [cancelBtn setTitle:NSLocalizedString(@"取消", nil) forState:UIControlStateNormal];
    [cancelBtn setTitleColor:[UIColor colorWithWhite:1.0 alpha:0.86] forState:UIControlStateNormal];
    cancelBtn.titleLabel.font = [SPTheme fontOfSize:16 weight:UIFontWeightMedium];
    [cancelBtn addTarget:self action:@selector(cancelTapped) forControlEvents:UIControlEventTouchUpInside];
    [bottomBar addSubview:cancelBtn];

    SPScaleButton *confirmBtn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    confirmBtn.backgroundColor = UIColor.whiteColor;
    confirmBtn.layer.cornerRadius = 18.0;
    confirmBtn.layer.cornerCurve = kCACornerCurveContinuous;
    [confirmBtn setTitle:NSLocalizedString(@"使用照片", nil) forState:UIControlStateNormal];
    [confirmBtn setTitleColor:SPTheme.onLightSurfaceColor forState:UIControlStateNormal];
    confirmBtn.titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
    [confirmBtn addTarget:self action:@selector(confirmTapped) forControlEvents:UIControlEventTouchUpInside];
    [bottomBar addSubview:confirmBtn];

    [_scrollView mas_makeConstraints:^(MASConstraintMaker *make) { make.edges.equalTo(self.view); }];
    [_overlayView mas_makeConstraints:^(MASConstraintMaker *make) { make.edges.equalTo(self.view); }];
    [titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.view.mas_safeAreaLayoutGuideTop).offset(14);
        make.centerX.equalTo(self.view);
    }];
    [bottomBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.bottom.equalTo(self.view);
        make.top.equalTo(self.view.mas_safeAreaLayoutGuideBottom).offset(-64);
    }];
    [barHairline mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(bottomBar);
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];
    [cancelBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(bottomBar).offset(20);
        make.top.equalTo(bottomBar).offset(10);
        make.height.mas_equalTo(44);
    }];
    [confirmBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(bottomBar).offset(-20);
        make.centerY.equalTo(cancelBtn);
        make.width.mas_equalTo(96);
        make.height.mas_equalTo(36);
    }];
    [hintLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.bottom.equalTo(bottomBar.mas_top).offset(-18);
        make.centerX.equalTo(self.view);
    }];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGSize bounds = self.view.bounds.size;
    if (bounds.width <= 0 || bounds.height <= 0) return;

    CGFloat cropW, cropH;
    if (self.shape == SPImageCropShapeCircle) {
        cropW = MIN(bounds.width - 56.0, 320.0);
        cropH = cropW;
    } else {
        cropW = bounds.width - 28.0;
        cropH = floor(cropW * 9.0 / 16.0);
    }
    CGFloat centerY = (bounds.height - 44.0) * 0.5;
    self.cropRect = CGRectMake((bounds.width - cropW) * 0.5, centerY - cropH * 0.5, cropW, cropH);

    UIBezierPath *full = [UIBezierPath bezierPathWithRect:self.view.bounds];
    UIBezierPath *hole = (self.shape == SPImageCropShapeCircle)
        ? [UIBezierPath bezierPathWithOvalInRect:self.cropRect]
        : [UIBezierPath bezierPathWithRoundedRect:self.cropRect cornerRadius:14.0];
    [full appendPath:hole];
    self.dimMaskLayer.path = full.CGPath;
    self.borderStrokeLayer.path = hole.CGPath;

    // 调整 contentInset 使裁剪框四边恰好可拖动到图片四边
    UIEdgeInsets insets = UIEdgeInsetsMake(CGRectGetMinY(self.cropRect),
                                           CGRectGetMinX(self.cropRect),
                                           bounds.height - CGRectGetMaxY(self.cropRect),
                                           bounds.width - CGRectGetMaxX(self.cropRect));
    self.scrollView.contentInset = insets;

    if (!self.didConfigureInitialZoom && self.sourceImage.size.width > 0 && self.sourceImage.size.height > 0) {
        self.didConfigureInitialZoom = YES;
        CGFloat scaleX = cropW / self.sourceImage.size.width;
        CGFloat scaleY = cropH / self.sourceImage.size.height;
        CGFloat minScale = MAX(scaleX, scaleY);
        self.scrollView.minimumZoomScale = minScale;
        self.scrollView.maximumZoomScale = MAX(minScale * 4.5, 4.0);
        self.scrollView.zoomScale = minScale;

        CGFloat scaledW = self.sourceImage.size.width * minScale;
        CGFloat scaledH = self.sourceImage.size.height * minScale;
        CGFloat offsetX = (scaledW - cropW) * 0.5 - insets.left;
        CGFloat offsetY = (scaledH - cropH) * 0.5 - insets.top;
        self.scrollView.contentOffset = CGPointMake(offsetX, offsetY);
    }
}

- (UIView *)viewForZoomingInScrollView:(UIScrollView *)scrollView {
    return self.imageView;
}

- (void)cancelTapped {
    [SPHaptics light];
    void (^cb)(UIImage *, NSData *) = [self.completionBlock copy];
    [self dismissViewControllerAnimated:YES completion:^{
        if (cb) cb(nil, nil);
    }];
}

- (void)confirmTapped {
    [SPHaptics medium];
    CGSize outSize = (self.shape == SPImageCropShapeCircle) ? CGSizeMake(360.0, 360.0) : CGSizeMake(960.0, 540.0);
    CGFloat maxBytes = (self.shape == SPImageCropShapeCircle) ? (420.0 * 1024.0) : (850.0 * 1024.0);

    // 将屏幕上的 cropRect 精确映射到 imageView 内部坐标系（像素级准确）
    CGRect cropInImageView = [self.view convertRect:self.cropRect toView:self.imageView];
    CGFloat scale = outSize.width / MAX(1.0, cropInImageView.size.width);

    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = 1.0;
    fmt.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:outSize format:fmt];
    UIImage *cropped = [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [SPTheme.surfaceDarkColor setFill];
        UIRectFill(CGRectMake(0, 0, outSize.width, outSize.height));
        CGRect drawRect = CGRectMake(-cropInImageView.origin.x * scale,
                                     -cropInImageView.origin.y * scale,
                                     self.sourceImage.size.width * scale,
                                     self.sourceImage.size.height * scale);
        [self.sourceImage drawInRect:drawRect];
    }];

    CGFloat quality = 0.84;
    NSData *jpeg = UIImageJPEGRepresentation(cropped, quality);
    while (jpeg.length > maxBytes && quality > 0.35) {
        quality -= 0.12;
        jpeg = UIImageJPEGRepresentation(cropped, quality);
    }

    void (^cb)(UIImage *, NSData *) = [self.completionBlock copy];
    [self dismissViewControllerAnimated:YES completion:^{
        if (cb) cb(cropped, jpeg);
    }];
}

@end
