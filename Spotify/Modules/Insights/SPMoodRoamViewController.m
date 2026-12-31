//
//  SPMoodRoamViewController.m
//  Spotify
//

#import "SPMoodRoamViewController.h"
#import "SPGradientView.h"
#import "SPScaleButton.h"
#import "SPBottomSheetController.h"
#import "SPMediaCells.h"
#import "SPAuthService.h"
#import "SPMusicRepository.h"
#import "SPLibraryStore.h"
#import "SPLibraryActionSheet.h"
#import "SPPlayerService.h"
#import "SPPlaylist.h"
#import "SPAlbum.h"
#import "SPHaptics.h"
#import "SPToast.h"

#pragma mark - Station Model

@interface SPMoodStation : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *tagline;
@property (nonatomic, assign) CGFloat frequencyMHz;
@property (nonatomic, copy) NSArray<NSString *> *keywords;
@property (nonatomic, strong) UIColor *accentColor;
@property (nonatomic, strong) UIColor *lightTextAccentColor;
@property (nonatomic, copy) NSString *symbolName;
@end

@implementation SPMoodStation
@end

#pragma mark - Precision Analog Frequency Scale View

@interface SPFrequencyDialView : UIView <UIScrollViewDelegate>
@property (nonatomic, copy) NSArray<SPMoodStation *> *stations;
@property (nonatomic, assign) CGFloat currentFrequency;
@property (nonatomic, strong) UIColor *needleColor;
/// 拨盘自由滑动 / 惯性滑行期间实时回调（用于 120fps 更新频率读数与氛围色，不触发网络请求）
@property (nonatomic, copy, nullable) void (^frequencyDidChangeHandler)(CGFloat liveFrequency, NSInteger nearestStationIndex);
/// 拨盘减速吸附并停靠到某一频段后回调（触发曲目切换）
@property (nonatomic, copy, nullable) void (^stationScrubbedHandler)(NSInteger stationIndex);

@property (nonatomic, strong) UIView *maskContainer;
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIView *scaleContainer;
@property (nonatomic, strong) CAShapeLayer *ticksLayer;
@property (nonatomic, strong) UIView *centerNeedle;
@property (nonatomic, strong) UIView *needleGlowDot;
@property (nonatomic, strong) CAGradientLayer *edgeMaskLayer;
@property (nonatomic, strong) NSMutableArray<UIView *> *stationBeacons;

@property (nonatomic, assign) CGFloat lastLaidOutWidth;
@property (nonatomic, assign) BOOL isApplyingLayout;
@property (nonatomic, assign) BOOL isProgrammaticScroll;
@property (nonatomic, assign) BOOL isUserInteractiveScroll;
@property (nonatomic, assign) BOOL didTriggerBoundaryBump;
@property (nonatomic, assign) NSInteger dragStartStationIndex;
@property (nonatomic, assign) NSInteger pendingSnapIndex;
@property (nonatomic, assign) NSInteger lastTickStep;
@property (nonatomic, assign) CGFloat lastScrollFrequency;
@property (nonatomic, assign) CGFloat lastScrollOffsetX;
@property (nonatomic, assign) CFAbsoluteTime lastScrollTimestamp;
@end

@implementation SPFrequencyDialView

static const CGFloat SPDialMinFreq = 88.0;
static const CGFloat SPDialMaxFreq = 112.0;
static const CGFloat SPDialPixelsPerMHz = 38.0;
static const CGFloat SPDialTickStepMHz = 0.2;

- (instancetype)initWithFrame:(CGRect)frame {
    if (self = [super initWithFrame:frame]) {
        self.clipsToBounds = YES;
        self.backgroundColor = SPTheme.highlightColor;
        self.layer.cornerRadius = 12;
        self.layer.cornerCurve = kCACornerCurveContinuous;

        _needleColor = SPTheme.accentColor;
        _currentFrequency = 92.4;
        _lastScrollFrequency = 92.4;
        _pendingSnapIndex = -1;
        _lastTickStep = NSIntegerMin;
        _stationBeacons = [NSMutableArray array];

        // 静态边缘羽化容器包裹 UIScrollView，避免滚动期间每帧重设 mask 位置
        _maskContainer = [UIView new];
        _maskContainer.backgroundColor = UIColor.clearColor;
        [self addSubview:_maskContainer];

        _scrollView = [UIScrollView new];
        _scrollView.backgroundColor = UIColor.clearColor;
        _scrollView.showsHorizontalScrollIndicator = NO;
        _scrollView.showsVerticalScrollIndicator = NO;
        _scrollView.alwaysBounceHorizontal = YES;
        _scrollView.alwaysBounceVertical = NO;
        _scrollView.directionalLockEnabled = YES;
        _scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        // 0.9945 接近物理铜质飞轮的自由滑行阻尼：轻拨可越过相邻频段，快甩可丝滑扫过全场再磁性吸附
        _scrollView.decelerationRate = 0.9945;
        _scrollView.delegate = self;
        [_maskContainer addSubview:_scrollView];

        _scaleContainer = [UIView new];
        _scaleContainer.userInteractionEnabled = NO;
        [_scrollView addSubview:_scaleContainer];

        _ticksLayer = [CAShapeLayer layer];
        _ticksLayer.fillColor = UIColor.clearColor.CGColor;
        _ticksLayer.lineWidth = 1.25;
        _ticksLayer.lineCap = kCALineCapRound;
        [_scaleContainer.layer addSublayer:_ticksLayer];

        _centerNeedle = [UIView new];
        _centerNeedle.layer.cornerRadius = 1.25;
        _centerNeedle.userInteractionEnabled = NO;
        [self addSubview:_centerNeedle];

        _needleGlowDot = [UIView new];
        _needleGlowDot.layer.cornerRadius = 3.5;
        _needleGlowDot.userInteractionEnabled = NO;
        [self addSubview:_needleGlowDot];

        _edgeMaskLayer = [CAGradientLayer layer];
        _edgeMaskLayer.startPoint = CGPointMake(0.0, 0.5);
        _edgeMaskLayer.endPoint = CGPointMake(1.0, 0.5);
        _edgeMaskLayer.colors = @[
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:1.0].CGColor,
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:1.0].CGColor,
            (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
        ];
        _edgeMaskLayer.locations = @[@0.0, @0.10, @0.90, @1.0];
        _maskContainer.layer.mask = _edgeMaskLayer;

        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleTap:)];
        [self addGestureRecognizer:tap];

        [self updateColors];
    }
    return self;
}

- (void)setStations:(NSArray<SPMoodStation *> *)stations {
    _stations = [stations copy];
    if (CGRectGetWidth(self.bounds) > 0) {
        [self rebuildScaleForWidth:CGRectGetWidth(self.bounds) height:CGRectGetHeight(self.bounds)];
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self updateColors];
    }
}

- (void)updateColors {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    UIColor *tickColor = isLight ? [UIColor colorWithWhite:0.0 alpha:0.24] : [UIColor colorWithWhite:1.0 alpha:0.30];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.ticksLayer.strokeColor = tickColor.CGColor;
    [CATransaction commit];

    UIColor *resolvedNeedle = [self.needleColor resolvedColorWithTraitCollection:tc];
    self.centerNeedle.backgroundColor = resolvedNeedle;
    self.needleGlowDot.backgroundColor = resolvedNeedle;
    self.centerNeedle.layer.shadowColor = resolvedNeedle.CGColor;
    self.centerNeedle.layer.shadowOpacity = isLight ? 0.35 : 0.58;
    self.centerNeedle.layer.shadowRadius = 6.0;
    self.centerNeedle.layer.shadowOffset = CGSizeZero;

    for (NSInteger i = 0; i < (NSInteger)self.stationBeacons.count && i < (NSInteger)self.stations.count; i++) {
        SPMoodStation *st = self.stations[i];
        UIColor *c = isLight ? (st.lightTextAccentColor ?: st.accentColor) : st.accentColor;
        UIColor *resolved = [c resolvedColorWithTraitCollection:tc];
        UIView *marker = self.stationBeacons[i];
        if (marker.subviews.count >= 2) {
            marker.subviews[0].backgroundColor = resolved;
            marker.subviews[1].backgroundColor = [resolved colorWithAlphaComponent:0.82];
        }
    }
}

- (CGFloat)offsetXForFrequency:(CGFloat)freq {
    return (freq - SPDialMinFreq) * SPDialPixelsPerMHz;
}

- (CGFloat)frequencyForOffsetX:(CGFloat)offsetX {
    return SPDialMinFreq + offsetX / SPDialPixelsPerMHz;
}

- (void)rebuildScaleForWidth:(CGFloat)w height:(CGFloat)h {
    if (w <= 0 || h <= 0) return;
    for (UIView *sub in self.scaleContainer.subviews) [sub removeFromSuperview];
    [self.stationBeacons removeAllObjects];

    CGFloat halfW = w * 0.5;
    CGFloat spanW = (SPDialMaxFreq - SPDialMinFreq) * SPDialPixelsPerMHz;
    CGFloat contentW = spanW + w;
    self.scaleContainer.frame = CGRectMake(0, 0, contentW, h);
    self.scrollView.contentSize = CGSizeMake(contentW, h);

    UIBezierPath *path = [UIBezierPath bezierPath];
    NSInteger totalSteps = (NSInteger)llround((SPDialMaxFreq - SPDialMinFreq) / SPDialTickStepMHz);
    for (NSInteger step = 0; step <= totalSteps; step++) {
        CGFloat freq = SPDialMinFreq + step * SPDialTickStepMHz;
        CGFloat x = halfW + (freq - SPDialMinFreq) * SPDialPixelsPerMHz;
        BOOL isMajor = (step % 10 == 0); // 每 2.0 MHz 主刻度
        BOOL isMid = (step % 5 == 0);    // 每 1.0 MHz 中刻度
        CGFloat tickH = isMajor ? 18.0 : (isMid ? 12.0 : 6.5);
        CGFloat yTop = (h - tickH) * 0.5 - 4.0;
        [path moveToPoint:CGPointMake(x, yTop)];
        [path addLineToPoint:CGPointMake(x, yTop + tickH)];

        if (isMajor) {
            UILabel *lbl = [UILabel new];
            lbl.text = [NSString stringWithFormat:@"%.0f", freq];
            lbl.font = [SPTheme monospacedDigitFontOfSize:9.5 weight:UIFontWeightSemibold];
            lbl.textColor = SPTheme.textTertiaryColor;
            [lbl sizeToFit];
            lbl.center = CGPointMake(x, h - 10.0);
            [self.scaleContainer addSubview:lbl];
        }
    }
    self.ticksLayer.path = path.CGPath;

    // 在每个电台对应频点绘制彩色信号刻度条 + 顶部信标点，滑行时直观看到下一频段靠拢指针
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    for (SPMoodStation *st in self.stations) {
        CGFloat sx = halfW + (st.frequencyMHz - SPDialMinFreq) * SPDialPixelsPerMHz;
        UIColor *c = isLight ? (st.lightTextAccentColor ?: st.accentColor) : st.accentColor;
        UIColor *resolved = [c resolvedColorWithTraitCollection:tc];

        UIView *marker = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 8.0, 26.0)];
        marker.center = CGPointMake(sx, 20.0);

        UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(1.5, 0.0, 5.0, 5.0)];
        dot.layer.cornerRadius = 2.5;
        dot.backgroundColor = resolved;
        [marker addSubview:dot];

        UIView *bar = [[UIView alloc] initWithFrame:CGRectMake(3.0, 7.0, 2.0, 17.0)];
        bar.layer.cornerRadius = 1.0;
        bar.backgroundColor = [resolved colorWithAlphaComponent:0.82];
        [marker addSubview:bar];

        [self.scaleContainer addSubview:marker];
        [self.stationBeacons addObject:marker];
    }

    [self updateBeaconHighlightsForFrequency:self.currentFrequency];
}

- (void)updateBeaconHighlightsForFrequency:(CGFloat)freq {
    for (NSInteger i = 0; i < (NSInteger)self.stationBeacons.count && i < (NSInteger)self.stations.count; i++) {
        CGFloat dist = fabs(self.stations[i].frequencyMHz - freq);
        CGFloat proximity = MAX(0.0, 1.0 - dist / 1.5);
        CGFloat scale = 0.92 + 0.20 * proximity;
        UIView *marker = self.stationBeacons[i];
        marker.transform = CGAffineTransformMakeScale(scale, scale);
        marker.alpha = 0.55 + 0.45 * proximity;
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    if (w <= 0 || h <= 0) return;

    self.maskContainer.frame = self.bounds;
    self.scrollView.frame = self.bounds;
    self.centerNeedle.frame = CGRectMake((w - 2.5) * 0.5, 7.0, 2.5, h - 14.0);
    self.needleGlowDot.frame = CGRectMake((w - 7.0) * 0.5, 4.0, 7.0, 7.0);

    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.edgeMaskLayer.frame = self.bounds;
    [CATransaction commit];

    if (fabs(self.lastLaidOutWidth - w) > 0.5) {
        self.lastLaidOutWidth = w;
        self.isApplyingLayout = YES;
        [self rebuildScaleForWidth:w height:h];
        CGFloat targetX = [self offsetXForFrequency:self.currentFrequency];
        self.scrollView.contentOffset = CGPointMake(targetX, 0);
        self.lastScrollOffsetX = targetX;
        self.lastScrollFrequency = self.currentFrequency;
        self.lastTickStep = (NSInteger)llround((self.currentFrequency - SPDialMinFreq) / SPDialTickStepMHz);
        self.isApplyingLayout = NO;
    }
}

- (void)setFrequency:(CGFloat)frequency accentColor:(UIColor *)accent animated:(BOOL)animated {
    self.currentFrequency = frequency;
    self.needleColor = accent ?: SPTheme.brandGreenColor;
    [self updateColors];
    [self updateBeaconHighlightsForFrequency:frequency];

    if (CGRectGetWidth(self.bounds) <= 0) return;
    CGFloat targetX = [self offsetXForFrequency:frequency];
    BOOL needsMove = fabs(self.scrollView.contentOffset.x - targetX) > 0.5;
    BOOL shouldAnim = animated && needsMove && !UIAccessibilityIsReduceMotionEnabled();
    self.isProgrammaticScroll = shouldAnim;
    self.isUserInteractiveScroll = NO;
    self.pendingSnapIndex = -1;
    if (needsMove) {
        [self.scrollView setContentOffset:CGPointMake(targetX, 0) animated:shouldAnim];
    }
    self.lastScrollOffsetX = targetX;
    self.lastScrollFrequency = frequency;
    self.lastTickStep = (NSInteger)llround((frequency - SPDialMinFreq) / SPDialTickStepMHz);
}

- (NSInteger)nearestStationIndexForFrequency:(CGFloat)freq {
    NSInteger best = 0;
    CGFloat minDiff = CGFLOAT_MAX;
    for (NSInteger i = 0; i < (NSInteger)self.stations.count; i++) {
        CGFloat d = fabs(self.stations[i].frequencyMHz - freq);
        if (d < minDiff) {
            minDiff = d;
            best = i;
        }
    }
    return best;
}

- (void)finishDockingAtIndex:(NSInteger)snappedIndex fireLockHaptic:(BOOL)fireLock {
    if (snappedIndex < 0 || snappedIndex >= (NSInteger)self.stations.count) return;
    BOOL wasInteractive = self.isUserInteractiveScroll;
    self.isUserInteractiveScroll = NO;
    self.isProgrammaticScroll = NO;
    self.pendingSnapIndex = -1;

    SPMoodStation *st = self.stations[snappedIndex];
    self.currentFrequency = st.frequencyMHz;
    self.lastScrollFrequency = st.frequencyMHz;
    self.lastTickStep = (NSInteger)llround((st.frequencyMHz - SPDialMinFreq) / SPDialTickStepMHz);
    [self updateBeaconHighlightsForFrequency:st.frequencyMHz];

    if (!wasInteractive) return;
    if (fireLock) {
        [SPHaptics dialStationLock];
    }
    if (self.stationScrubbedHandler) {
        self.stationScrubbedHandler(snappedIndex);
    }
}

#pragma mark - UIScrollViewDelegate (Free Spin + Live Haptics + Magnetic Auto-Dock)

- (void)scrollViewWillBeginDragging:(UIScrollView *)scrollView {
    if (self.stations.count == 0) return;
    [SPHaptics prepareDialHaptics];
    self.isProgrammaticScroll = NO;
    self.isUserInteractiveScroll = YES;
    self.didTriggerBoundaryBump = NO;
    self.pendingSnapIndex = -1;
    self.dragStartStationIndex = [self nearestStationIndexForFrequency:self.currentFrequency];
    self.lastScrollOffsetX = scrollView.contentOffset.x;
    self.lastScrollFrequency = [self frequencyForOffsetX:scrollView.contentOffset.x];
    self.lastScrollTimestamp = CFAbsoluteTimeGetCurrent();
    self.lastTickStep = (NSInteger)llround((MIN(MAX(self.lastScrollFrequency, SPDialMinFreq), SPDialMaxFreq) - SPDialMinFreq) / SPDialTickStepMHz);
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    if (self.isApplyingLayout || self.stations.count == 0) return;

    CGFloat offsetX = scrollView.contentOffset.x;
    CGFloat rawFreq = [self frequencyForOffsetX:offsetX];
    CGFloat clampedFreq = MIN(MAX(rawFreq, SPDialMinFreq), SPDialMaxFreq);
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    CFAbsoluteTime dt = MAX(now - self.lastScrollTimestamp, 0.004);
    CGFloat ptsPerSec = fabs(offsetX - self.lastScrollOffsetX) / (CGFloat)dt;

    CGFloat prevClamped = MIN(MAX(self.lastScrollFrequency, SPDialMinFreq), SPDialMaxFreq);
    self.currentFrequency = clampedFreq;
    self.lastScrollOffsetX = offsetX;
    self.lastScrollFrequency = rawFreq;
    self.lastScrollTimestamp = now;

    [self updateBeaconHighlightsForFrequency:clampedFreq];

    if (!self.isUserInteractiveScroll || self.isProgrammaticScroll) return;

    // 1. 到达 88.0 / 112.0 MHz 边界时触发柔缓冲碰壁反馈
    if (rawFreq < SPDialMinFreq - 0.18 || rawFreq > SPDialMaxFreq + 0.18) {
        if (!self.didTriggerBoundaryBump && (scrollView.isDragging || scrollView.isDecelerating)) {
            self.didTriggerBoundaryBump = YES;
            [SPHaptics dialBoundaryBump];
        }
    } else if (rawFreq > SPDialMinFreq + 0.30 && rawFreq < SPDialMaxFreq - 0.30) {
        self.didTriggerBoundaryBump = NO;
    }

    // 2. 检查是否刚滑过某个电台的精确频点（给出温润磁性卡槽触感，离开起点时不误触发）
    BOOL crossedStation = NO;
    if (clampedFreq > prevClamped + 0.001) {
        for (SPMoodStation *st in self.stations) {
            if (st.frequencyMHz > prevClamped && st.frequencyMHz <= clampedFreq) {
                crossedStation = YES;
                break;
            }
        }
    } else if (clampedFreq < prevClamped - 0.001) {
        for (SPMoodStation *st in self.stations) {
            if (st.frequencyMHz < prevClamped && st.frequencyMHz >= clampedFreq) {
                crossedStation = YES;
                break;
            }
        }
    }

    NSInteger step = (NSInteger)llround((clampedFreq - SPDialMinFreq) / SPDialTickStepMHz);
    if (crossedStation) {
        self.lastTickStep = step;
        [SPHaptics dialStationPass];
    } else if (step != self.lastTickStep) {
        self.lastTickStep = step;
        // 按滑动速度动态调制马达强度与锐度：慢调细腻、快甩清脆
        CGFloat speedNorm = MIN(MAX(ptsPerSec / 1300.0, 0.0), 1.0);
        if (step % 5 == 0) {
            // 每 1.0 MHz 主/中刻度：更清晰干脆的机械棘轮感
            [SPHaptics dialTickWithIntensity:(0.42 + 0.18 * speedNorm) sharpness:0.88];
        } else {
            // 每 0.2 MHz 细分刻度：极轻清脆微振
            [SPHaptics dialTickWithIntensity:(0.22 + 0.16 * speedNorm) sharpness:(0.76 + 0.12 * speedNorm)];
        }
    }

    if (self.frequencyDidChangeHandler) {
        NSInteger nearest = [self nearestStationIndexForFrequency:clampedFreq];
        self.frequencyDidChangeHandler(clampedFreq, nearest);
    }
}

- (void)scrollViewWillEndDragging:(UIScrollView *)scrollView
                     withVelocity:(CGPoint)velocity
              targetContentOffset:(inout CGPoint *)targetContentOffset {
    if (self.stations.count == 0) return;

    // 读取 UIKit 原生惯性落点，吸附到最近电台频段
    CGFloat projectedFreq = [self frequencyForOffsetX:targetContentOffset->x];
    NSInteger targetIdx = [self nearestStationIndexForFrequency:projectedFreq];

    // 轻甩辅助：若有明确横向初速度但自然落点仍停在起始电台，自动推进一档，手感更跟手
    if (fabs(velocity.x) > 0.22 && targetIdx == self.dragStartStationIndex) {
        CGFloat startFreq = self.stations[self.dragStartStationIndex].frequencyMHz;
        if (fabs(self.currentFrequency - startFreq) < 1.4) {
            if (velocity.x > 0 && targetIdx + 1 < (NSInteger)self.stations.count) {
                targetIdx += 1;
            } else if (velocity.x < 0 && targetIdx - 1 >= 0) {
                targetIdx -= 1;
            }
        }
    }

    self.pendingSnapIndex = targetIdx;
    targetContentOffset->x = [self offsetXForFrequency:self.stations[targetIdx].frequencyMHz];
}

- (void)scrollViewDidEndDragging:(UIScrollView *)scrollView willDecelerate:(BOOL)decelerate {
    if (decelerate || self.stations.count == 0) return;
    NSInteger targetIdx = (self.pendingSnapIndex >= 0 && self.pendingSnapIndex < (NSInteger)self.stations.count)
        ? self.pendingSnapIndex
        : [self nearestStationIndexForFrequency:self.currentFrequency];
    CGFloat snapX = [self offsetXForFrequency:self.stations[targetIdx].frequencyMHz];
    if (fabs(scrollView.contentOffset.x - snapX) > 0.5) {
        self.pendingSnapIndex = targetIdx;
        [scrollView setContentOffset:CGPointMake(snapX, 0) animated:YES];
    } else {
        [self finishDockingAtIndex:targetIdx fireLockHaptic:YES];
    }
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    if (self.stations.count == 0) return;
    NSInteger targetIdx = (self.pendingSnapIndex >= 0 && self.pendingSnapIndex < (NSInteger)self.stations.count)
        ? self.pendingSnapIndex
        : [self nearestStationIndexForFrequency:[self frequencyForOffsetX:scrollView.contentOffset.x]];
    CGFloat snapX = [self offsetXForFrequency:self.stations[targetIdx].frequencyMHz];
    if (fabs(scrollView.contentOffset.x - snapX) > 0.8) {
        [scrollView setContentOffset:CGPointMake(snapX, 0) animated:YES];
        return;
    }
    [self finishDockingAtIndex:targetIdx fireLockHaptic:YES];
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scrollView {
    if (self.isProgrammaticScroll) {
        self.isProgrammaticScroll = NO;
        return;
    }
    if (!self.isUserInteractiveScroll || self.stations.count == 0) return;
    NSInteger targetIdx = (self.pendingSnapIndex >= 0 && self.pendingSnapIndex < (NSInteger)self.stations.count)
        ? self.pendingSnapIndex
        : [self nearestStationIndexForFrequency:[self frequencyForOffsetX:scrollView.contentOffset.x]];
    [self finishDockingAtIndex:targetIdx fireLockHaptic:YES];
}

- (void)handleTap:(UITapGestureRecognizer *)tap {
    if (self.stations.count == 0) return;
    CGFloat locX = [tap locationInView:self].x;
    CGFloat deltaX = locX - CGRectGetWidth(self.bounds) * 0.5;
    CGFloat tappedFreq = self.currentFrequency + deltaX / SPDialPixelsPerMHz;
    NSInteger snapped = [self nearestStationIndexForFrequency:tappedFreq];
    CGFloat snapX = [self offsetXForFrequency:self.stations[snapped].frequencyMHz];

    [SPHaptics prepareDialHaptics];
    self.isProgrammaticScroll = NO;
    self.isUserInteractiveScroll = YES;
    self.pendingSnapIndex = snapped;
    if (fabs(self.scrollView.contentOffset.x - snapX) > 0.8) {
        [self.scrollView setContentOffset:CGPointMake(snapX, 0) animated:YES];
    } else {
        [self finishDockingAtIndex:snapped fireLockHaptic:YES];
    }
}

@end

#pragma mark - SPMoodRoamViewController

@interface SPMoodRoamViewController () <UITableViewDataSource, UITableViewDelegate, SPPlayerObserver, SPAuthObserver>
@property (nonatomic, copy) NSArray<SPMoodStation *> *stations;
@property (nonatomic, assign, readwrite) NSInteger selectedStationIndex;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSArray<SPTrack *> *> *stationTracksCache;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, NSNumber *> *stationKeywordCursor;
@property (nonatomic, copy) NSArray<SPTrack *> *currentTracks;
@property (nonatomic, assign) NSUInteger fetchToken;

@property (nonatomic, strong) SPGradientView *ambientGradient;
@property (nonatomic, strong) UIView *navBar;
@property (nonatomic, strong) UIView *navDivider;
@property (nonatomic, strong) UIView *onAirDot;
@property (nonatomic, strong) UILabel *onAirLabel;

@property (nonatomic, strong) UITableView *tableView;
@property (nonatomic, strong) UIView *tunerCard;
@property (nonatomic, strong) UILabel *freqNumberLabel;
@property (nonatomic, strong) UILabel *stationTitleLabel;
@property (nonatomic, strong) UILabel *stationTaglineLabel;
@property (nonatomic, strong) SPFrequencyDialView *dialView;
@property (nonatomic, strong) UIView *chipClipHost;
@property (nonatomic, strong) UIScrollView *chipScrollView;
@property (nonatomic, strong) CAGradientLayer *chipEdgeMaskLayer;
@property (nonatomic, copy) NSArray<SPScaleButton *> *stationChipButtons;
@property (nonatomic, assign) NSInteger livePreviewStationIndex;

@property (nonatomic, strong) UIView *showcaseBox;
@property (nonatomic, strong) UIImageView *showcaseCover;
@property (nonatomic, strong) UILabel *showcaseTitleLabel;
@property (nonatomic, strong) UILabel *showcaseArtistLabel;
@property (nonatomic, strong) UIActivityIndicatorView *loadingSpinner;
@property (nonatomic, strong) SPScaleButton *roamPlayButton;
@property (nonatomic, strong) SPScaleButton *shuffleBatchButton;
@end

@implementation SPMoodRoamViewController

- (UIStatusBarStyle)preferredStatusBarStyle { return [SPTheme preferredStatusBarStyle]; }

- (NSUInteger)currentTrackCount { return self.currentTracks.count; }

- (void)dealloc {
    [[SPAuthService shared] removeObserver:self];
    [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = SPTheme.backgroundColor;
    self.stations = [self buildCuratedStations];
    self.stationTracksCache = [NSMutableDictionary dictionary];
    self.stationKeywordCursor = [NSMutableDictionary dictionary];
    self.currentTracks = @[];

    [self setupViews];
    [[SPPlayerService shared] addObserver:self];
    [[SPAuthService shared] addObserver:self];
    NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
    [nc addObserver:self selector:@selector(themeDidChange) name:SPThemeDidChangeNotification object:nil];
    [nc addObserver:self selector:@selector(musicSourceDidChange) name:SPMusicSourceDidChangeNotification object:nil];

    [self selectStationAtIndex:0 autoPlay:NO];
}

- (void)authServiceDidChangeUser:(SPAuthService *)authService {
    [self syncVisibleTrackRows];
}

- (void)musicSourceDidChange {
    [self.stationTracksCache removeAllObjects];
    [self.stationKeywordCursor removeAllObjects];
    self.currentTracks = @[];
    [self.tableView reloadData];
    [self selectStationAtIndex:self.selectedStationIndex autoPlay:NO];
}

- (NSArray<SPMoodStation *> *)buildCuratedStations {
    NSArray<NSDictionary *> *specs = @[
        @{@"name": SPText(@"深夜独处"), @"freq": @92.4, @"symbol": @"moon.stars.fill", @"hex": @0x6366F1, @"lightHex": @0x4338CA,
          @"tag": SPText(@"静谧民谣与温柔人声，陪你潜入安静夜色"),
          @"kw": @[@"民谣 温柔", @"独立 抒情", @"安静 夜晚"]},
        @{@"name": SPText(@"专注心流"), @"freq": @96.8, @"symbol": @"sparkles", @"hex": @0x10B981, @"lightHex": @0x047857,
          @"tag": SPText(@"纯净器乐与轻柔钢琴，过滤外界纷扰"),
          @"kw": @[@"纯音乐 钢琴", @"轻音乐 治愈", @"古典 弦乐"]},
        @{@"name": SPText(@"落日兜风"), @"freq": @101.2, @"symbol": @"sun.haze.fill", @"hex": @0xF59B23, @"lightHex": @0xB45309,
          @"tag": SPText(@"松弛律动与都市流行，迎着晚风出发"),
          @"kw": @[@"流行 律动", @"华语 精选", @"R&B 浪漫"]},
        @{@"name": SPText(@"雨夜爵士"), @"freq": @104.6, @"symbol": @"cloud.drizzle.fill", @"hex": @0xEC4899, @"lightHex": @0xBE185D,
          @"tag": SPText(@"慵懒萨克斯与复古蓝调，微醺松弛时刻"),
          @"kw": @[@"爵士 蓝调", @"复古 慵懒", @"灵魂乐 经典"]},
        @{@"name": SPText(@"元气律动"), @"freq": @108.0, @"symbol": @"bolt.heart.fill", @"hex": @0x1ED760, @"lightHex": @0x15803D,
          @"tag": SPText(@"鲜活节拍与摇滚电音，瞬间唤醒多巴胺"),
          @"kw": @[@"摇滚 乐队", @"电子 节奏", @"运动 活力"]},
    ];
    NSMutableArray<SPMoodStation *> *arr = [NSMutableArray arrayWithCapacity:specs.count];
    for (NSUInteger idx = 0; idx < specs.count; idx++) {
        NSDictionary *d = specs[idx];
        SPMoodStation *s = [SPMoodStation new];
        s.name = d[@"name"];
        s.frequencyMHz = [d[@"freq"] doubleValue];
        s.symbolName = d[@"symbol"];
        s.accentColor = [SPTheme moodStationColorForIndex:idx lightText:NO];
        s.lightTextAccentColor = [SPTheme moodStationColorForIndex:idx lightText:YES];
        s.tagline = d[@"tag"];
        s.keywords = d[@"kw"];
        [arr addObject:s];
    }
    return arr;
}

- (UIColor *)displayAccentForStation:(SPMoodStation *)station traitCollection:(UITraitCollection *)tc {
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    return isLight ? (station.lightTextAccentColor ?: station.accentColor) : station.accentColor;
}

#pragma mark - UI Construction

- (void)setupViews {
    _ambientGradient = [SPGradientView new];
    [self.view addSubview:_ambientGradient];

    _navBar = [UIView new];
    [self.view addSubview:_navBar];

    SPScaleButton *backBtn = [SPScaleButton buttonWithType:UIButtonTypeSystem];
    [backBtn sp_setSymbol:@"chevron.left" size:18 weight:UIImageSymbolWeightSemibold animated:NO];
    backBtn.tintColor = SPTheme.textPrimaryColor;
    [backBtn addTarget:self action:@selector(backTapped) forControlEvents:UIControlEventTouchUpInside];
    [_navBar addSubview:backBtn];

    UILabel *titleLabel = [UILabel new];
    titleLabel.text = SPText(@"漫游调频");
    titleLabel.font = [SPTheme fontOfSize:16 weight:UIFontWeightBold];
    titleLabel.textColor = SPTheme.textPrimaryColor;
    [_navBar addSubview:titleLabel];

    UIView *onAirPill = [UIView new];
    onAirPill.backgroundColor = SPTheme.highlightColor;
    onAirPill.layer.cornerRadius = 12;
    onAirPill.layer.cornerCurve = kCACornerCurveContinuous;
    [_navBar addSubview:onAirPill];

    _onAirDot = [UIView new];
    _onAirDot.layer.cornerRadius = 3.5;
    [onAirPill addSubview:_onAirDot];

    _onAirLabel = [UILabel new];
    _onAirLabel.font = [SPTheme monospacedDigitFontOfSize:11 weight:UIFontWeightBold];
    _onAirLabel.textColor = SPTheme.textSecondaryColor;
    _onAirLabel.text = @"FM READY";
    [onAirPill addSubview:_onAirLabel];

    [_onAirDot mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(onAirPill).offset(9);
        make.centerY.equalTo(onAirPill);
        make.size.mas_equalTo(CGSizeMake(7, 7));
    }];
    [_onAirLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.onAirDot.mas_right).offset(5);
        make.right.equalTo(onAirPill).offset(-9);
        make.centerY.equalTo(onAirPill);
    }];

    _navDivider = [UIView new];
    _navDivider.backgroundColor = SPTheme.separatorColor;
    _navDivider.alpha = 0.0;
    [_navBar addSubview:_navDivider];

    _tableView = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _tableView.backgroundColor = UIColor.clearColor;
    _tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    _tableView.showsVerticalScrollIndicator = NO;
    if (@available(iOS 15.0, *)) {
        _tableView.sectionHeaderTopPadding = 0;
    }
    _tableView.contentInset = UIEdgeInsetsMake(8, 0, 28, 0);
    _tableView.dataSource = self;
    _tableView.delegate = self;
    [_tableView registerClass:SPMediaRowCell.class forCellReuseIdentifier:[SPMediaRowCell reuseId]];
    [self.view addSubview:_tableView];

    UIView *headerWrap = [self buildTableHeaderView];
    _tableView.tableHeaderView = headerWrap;

    [_ambientGradient mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.height.mas_equalTo(300);
    }];
    [_navBar mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.left.right.equalTo(self.view);
        make.bottom.equalTo(self.view.mas_safeAreaLayoutGuideTop).offset(48);
    }];
    [backBtn mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.navBar).offset(8);
        make.bottom.equalTo(self.navBar).offset(-2);
        make.size.mas_equalTo(CGSizeMake(44, 44));
    }];
    [titleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerX.equalTo(self.navBar);
        make.centerY.equalTo(backBtn);
    }];
    [onAirPill mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.navBar).offset(-14);
        make.centerY.equalTo(backBtn);
        make.height.mas_equalTo(24);
    }];
    [_navDivider mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.right.bottom.equalTo(self.navBar);
        make.height.mas_equalTo(1.0 / UIScreen.mainScreen.scale);
    }];
    [_tableView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.navBar.mas_bottom);
        make.left.right.bottom.equalTo(self.view);
    }];
}

- (UIView *)buildTableHeaderView {
    UIView *wrap = [[UIView alloc] initWithFrame:CGRectMake(0, 0, UIScreen.mainScreen.bounds.size.width, 410)];

    // 外层调频主机卡（外圆角 26 = 内部 dial/showcase 圆角 12 + 内边距 14）
    _tunerCard = [UIView new];
    _tunerCard.backgroundColor = SPTheme.elevatedColor;
    _tunerCard.layer.cornerRadius = 26;
    _tunerCard.layer.cornerCurve = kCACornerCurveContinuous;
    _tunerCard.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
    [wrap addSubview:_tunerCard];

    _freqNumberLabel = [UILabel new];
    _freqNumberLabel.font = [SPTheme monospacedDigitFontOfSize:28 weight:UIFontWeightBold];
    _freqNumberLabel.textColor = SPTheme.textPrimaryColor;
    [_tunerCard addSubview:_freqNumberLabel];

    UILabel *mhzUnit = [UILabel new];
    mhzUnit.text = @"MHz";
    mhzUnit.font = [SPTheme monospacedDigitFontOfSize:13 weight:UIFontWeightSemibold];
    mhzUnit.textColor = SPTheme.textSecondaryColor;
    [_tunerCard addSubview:mhzUnit];

    _stationTitleLabel = [UILabel new];
    _stationTitleLabel.font = [SPTheme fontOfSize:16 weight:UIFontWeightBold];
    _stationTitleLabel.textColor = SPTheme.textPrimaryColor;
    _stationTitleLabel.textAlignment = NSTextAlignmentRight;
    [_tunerCard addSubview:_stationTitleLabel];

    _stationTaglineLabel = [UILabel new];
    _stationTaglineLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightRegular];
    _stationTaglineLabel.textColor = SPTheme.textSecondaryColor;
    _stationTaglineLabel.numberOfLines = 2;
    [_tunerCard addSubview:_stationTaglineLabel];

    __weak typeof(self) weakSelf = self;
    _dialView = [SPFrequencyDialView new];
    _dialView.stations = self.stations;
    _dialView.frequencyDidChangeHandler = ^(CGFloat liveFreq, NSInteger nearestIdx) {
        [weakSelf handleDialLiveFrequency:liveFreq nearestStationIndex:nearestIdx];
    };
    _dialView.stationScrubbedHandler = ^(NSInteger stationIndex) {
        [weakSelf selectStationAtIndex:stationIndex autoPlay:NO];
    };
    [_tunerCard addSubview:_dialView];

    // 横向频段快选胶囊栏（内缩 14pt 并加右侧柔化羽化遮罩，消除生硬截断）
    _chipClipHost = [UIView new];
    _chipClipHost.backgroundColor = UIColor.clearColor;
    _chipClipHost.clipsToBounds = YES;
    [_tunerCard addSubview:_chipClipHost];

    _chipEdgeMaskLayer = [CAGradientLayer layer];
    _chipEdgeMaskLayer.startPoint = CGPointMake(0.0, 0.5);
    _chipEdgeMaskLayer.endPoint = CGPointMake(1.0, 0.5);
    _chipEdgeMaskLayer.colors = @[
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:1.0].CGColor,
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:1.0].CGColor,
        (__bridge id)[UIColor colorWithWhite:1.0 alpha:0.0].CGColor,
    ];
    _chipEdgeMaskLayer.locations = @[@0.0, @0.88, @1.0];
    _chipClipHost.layer.mask = _chipEdgeMaskLayer;

    UIScrollView *chipScroll = [UIScrollView new];
    chipScroll.showsHorizontalScrollIndicator = NO;
    chipScroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    chipScroll.clipsToBounds = NO;
    _chipScrollView = chipScroll;
    [_chipClipHost addSubview:chipScroll];

    NSMutableArray<SPScaleButton *> *chips = [NSMutableArray arrayWithCapacity:self.stations.count];
    for (NSInteger i = 0; i < (NSInteger)self.stations.count; i++) {
        SPMoodStation *st = self.stations[i];
        UIButtonConfiguration *cfg = [UIButtonConfiguration plainButtonConfiguration];
        cfg.title = st.name;
        cfg.image = [SPTheme symbol:st.symbolName size:11.5 weight:UIImageSymbolWeightSemibold];
        cfg.imagePadding = 5;
        cfg.contentInsets = NSDirectionalEdgeInsetsMake(6, 11, 6, 12);
        SPScaleButton *btn = [SPScaleButton buttonWithType:UIButtonTypeCustom];
        btn.configuration = cfg;
        btn.tag = i;
        btn.layer.cornerRadius = 15;
        btn.layer.cornerCurve = kCACornerCurveContinuous;
        btn.layer.borderWidth = 1.0 / UIScreen.mainScreen.scale;
        [btn addTarget:self action:@selector(stationChipTapped:) forControlEvents:UIControlEventTouchUpInside];
        [chips addObject:btn];
    }
    _stationChipButtons = chips;
    UIStackView *chipStack = [[UIStackView alloc] initWithArrangedSubviews:chips];
    chipStack.axis = UILayoutConstraintAxisHorizontal;
    chipStack.spacing = 8;
    [chipScroll addSubview:chipStack];

    // 当前频段主打曲目与漫游主控区（12pt 容器圆角与 6pt 内封面圆角 + 8pt 边距同心）
    _showcaseBox = [UIView new];
    _showcaseBox.backgroundColor = SPTheme.highlightColor;
    _showcaseBox.layer.cornerRadius = 12;
    _showcaseBox.layer.cornerCurve = kCACornerCurveContinuous;
    [_tunerCard addSubview:_showcaseBox];

    _showcaseCover = [UIImageView new];
    _showcaseCover.contentMode = UIViewContentModeScaleAspectFill;
    _showcaseCover.clipsToBounds = YES;
    _showcaseCover.layer.cornerRadius = 6;
    [_showcaseBox addSubview:_showcaseCover];

    _showcaseTitleLabel = [UILabel new];
    _showcaseTitleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
    _showcaseTitleLabel.textColor = SPTheme.textPrimaryColor;

    _showcaseArtistLabel = [UILabel new];
    _showcaseArtistLabel.font = [SPTheme fontOfSize:12 weight:UIFontWeightRegular];
    _showcaseArtistLabel.textColor = SPTheme.textSecondaryColor;

    UIStackView *showcaseText = [[UIStackView alloc] initWithArrangedSubviews:@[_showcaseTitleLabel, _showcaseArtistLabel]];
    showcaseText.axis = UILayoutConstraintAxisVertical;
    showcaseText.spacing = 2;
    [_showcaseBox addSubview:showcaseText];

    _loadingSpinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
    _loadingSpinner.color = SPTheme.accentColor;
    _loadingSpinner.hidesWhenStopped = YES;
    [_showcaseBox addSubview:_loadingSpinner];

    _roamPlayButton = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _roamPlayButton.layer.cornerRadius = 22;
    _roamPlayButton.layer.cornerCurve = kCACornerCurveContinuous;
    _roamPlayButton.titleLabel.font = [SPTheme fontOfSize:15 weight:UIFontWeightBold];
    [_roamPlayButton setContentHuggingPriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    [_roamPlayButton addTarget:self action:@selector(roamPlayTapped) forControlEvents:UIControlEventTouchUpInside];
    [_tunerCard addSubview:_roamPlayButton];

    UIButtonConfiguration *shufCfg = [UIButtonConfiguration plainButtonConfiguration];
    shufCfg.title = SPText(@"换一批");
    shufCfg.image = [SPTheme symbol:@"arrow.triangle.2.circlepath" size:13 weight:UIImageSymbolWeightSemibold];
    shufCfg.imagePadding = 5;
    shufCfg.baseForegroundColor = SPTheme.textPrimaryColor;
    shufCfg.contentInsets = NSDirectionalEdgeInsetsMake(0, 14, 0, 14);
    shufCfg.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
        NSMutableDictionary *attrs = [incoming mutableCopy];
        attrs[NSFontAttributeName] = [SPTheme fontOfSize:13 weight:UIFontWeightSemibold];
        return attrs;
    };
    _shuffleBatchButton = [SPScaleButton buttonWithType:UIButtonTypeCustom];
    _shuffleBatchButton.configuration = shufCfg;
    _shuffleBatchButton.backgroundColor = SPTheme.highlightColor;
    _shuffleBatchButton.layer.cornerRadius = 22;
    _shuffleBatchButton.layer.cornerCurve = kCACornerCurveContinuous;
    [_shuffleBatchButton setContentHuggingPriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_shuffleBatchButton setContentCompressionResistancePriority:UILayoutPriorityRequired forAxis:UILayoutConstraintAxisHorizontal];
    [_shuffleBatchButton addTarget:self action:@selector(shuffleBatchTapped) forControlEvents:UIControlEventTouchUpInside];
    [_tunerCard addSubview:_shuffleBatchButton];

    UILabel *sectionHeader = [UILabel new];
    sectionHeader.text = SPText(@"本频段漫游曲目");
    sectionHeader.font = [SPTheme fontOfSize:16 weight:UIFontWeightBold];
    sectionHeader.textColor = SPTheme.textPrimaryColor;
    [wrap addSubview:sectionHeader];

    [_tunerCard mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(wrap).offset(4);
        make.left.equalTo(wrap).offset(SPMarginHorizontal);
        make.right.equalTo(wrap).offset(-SPMarginHorizontal);
    }];
    [_freqNumberLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.tunerCard).offset(16);
        make.left.equalTo(self.tunerCard).offset(16);
    }];
    [mhzUnit mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.freqNumberLabel.mas_right).offset(5);
        make.lastBaseline.equalTo(self.freqNumberLabel).offset(-2);
    }];
    [_stationTitleLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.tunerCard).offset(-16);
        make.centerY.equalTo(self.freqNumberLabel);
        make.left.greaterThanOrEqualTo(mhzUnit.mas_right).offset(8);
    }];
    [_stationTaglineLabel mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.freqNumberLabel.mas_bottom).offset(4);
        make.left.equalTo(self.tunerCard).offset(16);
        make.right.equalTo(self.tunerCard).offset(-16);
    }];
    [_dialView mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.stationTaglineLabel.mas_bottom).offset(14);
        make.left.equalTo(self.tunerCard).offset(14);
        make.right.equalTo(self.tunerCard).offset(-14);
        make.height.mas_equalTo(56);
    }];
    [_chipClipHost mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.dialView.mas_bottom).offset(7);
        make.left.equalTo(self.tunerCard).offset(14);
        make.right.equalTo(self.tunerCard).offset(-14);
        make.height.mas_equalTo(40);
    }];
    [chipScroll mas_makeConstraints:^(MASConstraintMaker *make) {
        make.edges.equalTo(self.chipClipHost);
    }];
    chipStack.translatesAutoresizingMaskIntoConstraints = NO;
    [NSLayoutConstraint activateConstraints:@[
        [chipStack.leadingAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.leadingAnchor],
        [chipStack.trailingAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.trailingAnchor constant:-16.0],
        [chipStack.topAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.topAnchor constant:5.0],
        [chipStack.bottomAnchor constraintEqualToAnchor:chipScroll.contentLayoutGuide.bottomAnchor constant:-5.0],
        [chipStack.heightAnchor constraintEqualToConstant:30.0],
    ]];
    [_showcaseBox mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.chipClipHost.mas_bottom).offset(7);
        make.left.equalTo(self.tunerCard).offset(14);
        make.right.equalTo(self.tunerCard).offset(-14);
        make.height.mas_equalTo(66);
    }];
    [_showcaseCover mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.showcaseBox).offset(8);
        make.centerY.equalTo(self.showcaseBox);
        make.size.mas_equalTo(CGSizeMake(48, 48));
    }];
    [_loadingSpinner mas_makeConstraints:^(MASConstraintMaker *make) {
        make.right.equalTo(self.showcaseBox).offset(-14);
        make.centerY.equalTo(self.showcaseBox);
    }];
    [showcaseText mas_makeConstraints:^(MASConstraintMaker *make) {
        make.left.equalTo(self.showcaseCover.mas_right).offset(12);
        make.right.equalTo(self.showcaseBox).offset(-40);
        make.centerY.equalTo(self.showcaseBox);
    }];
    [_roamPlayButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.showcaseBox.mas_bottom).offset(12);
        make.left.equalTo(self.tunerCard).offset(14);
        make.right.equalTo(self.shuffleBatchButton.mas_left).offset(-10);
        make.height.mas_equalTo(44);
        make.bottom.equalTo(self.tunerCard).offset(-14);
    }];
    [_shuffleBatchButton mas_makeConstraints:^(MASConstraintMaker *make) {
        make.centerY.equalTo(self.roamPlayButton);
        make.right.equalTo(self.tunerCard).offset(-14);
        make.height.mas_equalTo(44);
        make.width.mas_greaterThanOrEqualTo(98);
    }];
    [sectionHeader mas_makeConstraints:^(MASConstraintMaker *make) {
        make.top.equalTo(self.tunerCard.mas_bottom).offset(20);
        make.left.equalTo(wrap).offset(SPMarginHorizontal);
        make.bottom.equalTo(wrap).offset(-8);
    }];

    return wrap;
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.chipEdgeMaskLayer.frame = self.chipClipHost.bounds;
    [CATransaction commit];

    UIView *header = self.tableView.tableHeaderView;
    CGFloat w = CGRectGetWidth(self.tableView.bounds);
    if (header && w > 0) {
        if (fabs(CGRectGetWidth(header.frame) - w) > 0.5) {
            header.frame = CGRectMake(0, 0, w, CGRectGetHeight(header.frame));
        }
        [header setNeedsLayout];
        [header layoutIfNeeded];
        CGSize target = CGSizeMake(w, UILayoutFittingCompressedSize.height);
        CGFloat h = [header systemLayoutSizeFittingSize:target
                          withHorizontalFittingPriority:UILayoutPriorityRequired
                                verticalFittingPriority:UILayoutPriorityFittingSizeLevel].height;
        if (fabs(CGRectGetHeight(header.frame) - h) > 0.5 || fabs(CGRectGetWidth(header.frame) - w) > 0.5) {
            header.frame = CGRectMake(0, 0, w, h);
            self.tableView.tableHeaderView = header;
        }
    }
}

#pragma mark - Station Switching & Data

- (NSString *)contextTitleForStation:(SPMoodStation *)station {
    return [NSString stringWithFormat:SPText(@"漫游 · %@"), station.name ?: @""];
}

- (BOOL)isPlayingSelectedStation {
    SPMoodStation *st = self.stations[self.selectedStationIndex];
    SPPlayerService *player = [SPPlayerService shared];
    return player.isPlaying && player.currentTrack && [player.contextTitle isEqualToString:[self contextTitleForStation:st]];
}

- (void)handleDialLiveFrequency:(CGFloat)liveFreq nearestStationIndex:(NSInteger)nearestIdx {
    self.freqNumberLabel.text = [NSString stringWithFormat:@"%.1f", liveFreq];
    self.onAirLabel.text = [NSString stringWithFormat:@"TUNING · %.1f", liveFreq];
    if (nearestIdx < 0 || nearestIdx >= (NSInteger)self.stations.count) return;
    if (nearestIdx != self.livePreviewStationIndex) {
        self.livePreviewStationIndex = nearestIdx;
        SPMoodStation *st = self.stations[nearestIdx];
        UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
        UIColor *accent = [self displayAccentForStation:st traitCollection:tc];
        self.stationTitleLabel.text = st.name;
        self.stationTitleLabel.textColor = accent;
        self.stationTaglineLabel.text = st.tagline;
        self.dialView.needleColor = accent;
        [self.dialView updateColors];
        self.onAirDot.backgroundColor = accent;
        self.onAirLabel.textColor = accent;
        BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
        UIColor *topGlow = [st.accentColor colorWithAlphaComponent:(isLight ? 0.12 : 0.24)];
        [self.ambientGradient setColors:@[topGlow, SPTheme.backgroundColor] animated:YES];
    }
}

- (void)selectStationAtIndex:(NSInteger)index autoPlay:(BOOL)autoPlay {
    if (index < 0 || index >= (NSInteger)self.stations.count) return;
    self.selectedStationIndex = index;
    self.livePreviewStationIndex = index;
    SPMoodStation *station = self.stations[index];
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    UIColor *displayAccent = [self displayAccentForStation:station traitCollection:tc];

    self.freqNumberLabel.text = [NSString stringWithFormat:@"%.1f", station.frequencyMHz];
    self.stationTitleLabel.text = station.name;
    self.stationTitleLabel.textColor = displayAccent;
    self.stationTaglineLabel.text = station.tagline;
    [self.dialView setFrequency:station.frequencyMHz accentColor:displayAccent animated:YES];
    [self updateStationVisualsAnimated:YES];

    if (index < (NSInteger)self.stationChipButtons.count && self.chipScrollView) {
        UIButton *chip = self.stationChipButtons[index];
        CGRect rect = [chip convertRect:chip.bounds toView:self.chipScrollView];
        [self.chipScrollView scrollRectToVisible:CGRectInset(rect, -14, 0) animated:!UIAccessibilityIsReduceMotionEnabled()];
    }

    NSArray<SPTrack *> *cached = self.stationTracksCache[@(index)];
    if (cached.count > 0) {
        self.currentTracks = cached;
        [self.tableView reloadData];
        [self refreshShowcaseAndPlayButton];
        if (autoPlay) {
            [[SPPlayerService shared] playTracks:cached startIndex:0 contextTitle:[self contextTitleForStation:station]];
        }
        return;
    }

    [self fetchTracksForStationIndex:index forceNextKeyword:NO autoPlay:autoPlay];
}

- (void)fetchTracksForStationIndex:(NSInteger)stationIdx forceNextKeyword:(BOOL)nextKw autoPlay:(BOOL)autoPlay {
    SPMoodStation *station = self.stations[stationIdx];
    NSUInteger kwIdx = [self.stationKeywordCursor[@(stationIdx)] unsignedIntegerValue];
    if (nextKw) {
        kwIdx = (kwIdx + 1) % MAX((NSUInteger)1, station.keywords.count);
        self.stationKeywordCursor[@(stationIdx)] = @(kwIdx);
    }
    NSString *keyword = station.keywords[kwIdx % station.keywords.count];

    self.fetchToken += 1;
    NSUInteger token = self.fetchToken;
    [self.loadingSpinner startAnimating];
    [self.showcaseCover sp_cancelCoverLoadAndReset];
    self.showcaseTitleLabel.text = [NSString stringWithFormat:SPText(@"正在调谐 %.1f MHz..."), station.frequencyMHz];
    self.showcaseArtistLabel.text = station.name;

    __weak typeof(self) weakSelf = self;
    SPMusicRepository *repo = [SPMusicRepository shared];
    [repo searchWithKeyword:keyword completion:^(SPSearchResult *result, NSError *error) {
        if (!weakSelf) return;
        if (!error && result.tracks.count > 0) {
            NSArray<SPTrack *> *slice = result.tracks.count > 12
                ? [result.tracks subarrayWithRange:NSMakeRange(0, 12)]
                : result.tracks;
            [weakSelf applyLoadedTracks:slice forStationIndex:stationIdx token:token autoPlay:autoPlay notifyIfEmpty:(nextKw || autoPlay)];
        } else {
            // Mock 或无结果兜底：从首页精选提取真实可播曲目
            [repo fetchHomeSectionsWithCompletion:^(NSArray<SPHomeSection *> *sections, NSError *homeErr) {
                if (!weakSelf) return;
                NSMutableArray<SPTrack *> *fallback = [NSMutableArray array];
                SPPlaylist *firstLazyPlaylist = nil;
                for (SPHomeSection *sec in sections) {
                    for (id<SPMediaItem> item in sec.items) {
                        if ([item isKindOfClass:SPPlaylist.class]) {
                            SPPlaylist *pl = (SPPlaylist *)item;
                            if (!firstLazyPlaylist && pl.identifier.length > 0 && !pl.isPodcast) {
                                firstLazyPlaylist = pl;
                            }
                            [fallback addObjectsFromArray:pl.tracks ?: @[]];
                        } else if ([item isKindOfClass:SPAlbum.class]) {
                            [fallback addObjectsFromArray:((SPAlbum *)item).tracks ?: @[]];
                        }
                    }
                }
                if (fallback.count > 0) {
                    NSMutableArray<SPTrack *> *picked = [NSMutableArray array];
                    NSUInteger start = ((NSUInteger)stationIdx * 3 + kwIdx) % fallback.count;
                    for (NSUInteger k = 0; k < MIN((NSUInteger)10, fallback.count); k++) {
                        [picked addObject:fallback[(start + k) % fallback.count]];
                    }
                    [weakSelf applyLoadedTracks:picked forStationIndex:stationIdx token:token autoPlay:autoPlay notifyIfEmpty:(nextKw || autoPlay)];
                    return;
                }
                if (firstLazyPlaylist) {
                    [repo fetchPlaylistWithId:firstLazyPlaylist.identifier completion:^(SPPlaylist *pl, NSError *plErr) {
                        if (!weakSelf) return;
                        NSArray<SPTrack *> *plTracks = pl.tracks ?: @[];
                        NSMutableArray<SPTrack *> *picked = [NSMutableArray array];
                        if (plTracks.count > 0) {
                            NSUInteger start = ((NSUInteger)stationIdx * 3 + kwIdx) % plTracks.count;
                            for (NSUInteger k = 0; k < MIN((NSUInteger)10, plTracks.count); k++) {
                                [picked addObject:plTracks[(start + k) % plTracks.count]];
                            }
                        }
                        [weakSelf applyLoadedTracks:picked forStationIndex:stationIdx token:token autoPlay:autoPlay notifyIfEmpty:(nextKw || autoPlay)];
                    }];
                    return;
                }
                [weakSelf applyLoadedTracks:@[] forStationIndex:stationIdx token:token autoPlay:autoPlay notifyIfEmpty:(nextKw || autoPlay)];
            }];
        }
    }];
}

- (void)applyLoadedTracks:(NSArray<SPTrack *> *)tracks
          forStationIndex:(NSInteger)stationIdx
                    token:(NSUInteger)token
                 autoPlay:(BOOL)autoPlay
            notifyIfEmpty:(BOOL)notifyIfEmpty {
    if (tracks.count > 0) {
        self.stationTracksCache[@(stationIdx)] = tracks;
    }
    if (token != self.fetchToken || stationIdx != self.selectedStationIndex) return;

    [self.loadingSpinner stopAnimating];
    self.currentTracks = tracks ?: @[];
    [self.tableView reloadData];
    [self refreshShowcaseAndPlayButton];

    if (tracks.count == 0 && notifyIfEmpty) {
        [SPToast showMessage:SPText(@"暂未获取到该频段曲目，可轻触「换一批」重试")];
    }
    if (autoPlay && tracks.count > 0) {
        SPMoodStation *st = self.stations[stationIdx];
        [[SPPlayerService shared] playTracks:tracks startIndex:0 contextTitle:[self contextTitleForStation:st]];
    }
}

- (void)updateStationVisualsAnimated:(BOOL)animated {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    SPMoodStation *st = self.stations[self.selectedStationIndex];
    UIColor *displayAccent = [self displayAccentForStation:st traitCollection:tc];

    self.stationTitleLabel.textColor = displayAccent;
    self.dialView.needleColor = displayAccent;
    [self.dialView updateColors];

    UIColor *topGlow = [st.accentColor colorWithAlphaComponent:(isLight ? 0.12 : 0.24)];
    [self.ambientGradient setColors:@[topGlow, SPTheme.backgroundColor] animated:animated];
    self.tunerCard.layer.borderColor = [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;

    for (SPScaleButton *btn in self.stationChipButtons) {
        BOOL sel = (btn.tag == self.selectedStationIndex);
        SPMoodStation *itemSt = self.stations[btn.tag];
        UIColor *chipAccent = [self displayAccentForStation:itemSt traitCollection:tc];
        UIButtonConfiguration *cfg = [btn.configuration copy];
        cfg.baseForegroundColor = sel ? chipAccent : SPTheme.textSecondaryColor;
        cfg.titleTextAttributesTransformer = ^NSDictionary<NSAttributedStringKey, id> *(NSDictionary<NSAttributedStringKey, id> *incoming) {
            NSMutableDictionary *attrs = [incoming mutableCopy];
            attrs[NSFontAttributeName] = [SPTheme fontOfSize:12 weight:(sel ? UIFontWeightBold : UIFontWeightMedium)];
            return attrs;
        };
        btn.configuration = cfg;
        btn.backgroundColor = sel ? [chipAccent colorWithAlphaComponent:(isLight ? 0.12 : 0.18)] : SPTheme.highlightColor;
        btn.layer.borderColor = sel
            ? [chipAccent colorWithAlphaComponent:0.45].CGColor
            : [SPTheme.separatorColor resolvedColorWithTraitCollection:tc].CGColor;
    }
    [self refreshShowcaseAndPlayButton];
}

- (void)refreshShowcaseAndPlayButton {
    UITraitCollection *tc = [SPTheme resolvedTraitCollectionForView:self.view];
    BOOL isLight = (tc.userInterfaceStyle == UIUserInterfaceStyleLight);
    SPMoodStation *st = self.stations[self.selectedStationIndex];
    UIColor *displayAccent = [self displayAccentForStation:st traitCollection:tc];
    SPPlayerService *player = [SPPlayerService shared];
    BOOL stationActive = [player.contextTitle isEqualToString:[self contextTitleForStation:st]] && player.currentTrack != nil;
    BOOL playingNow = stationActive && player.isPlaying;

    self.onAirDot.backgroundColor = playingNow ? displayAccent : SPTheme.textTertiaryColor;
    self.onAirLabel.text = playingNow ? [NSString stringWithFormat:@"ON AIR · %.1f", st.frequencyMHz] : @"FM READY";
    self.onAirLabel.textColor = playingNow ? displayAccent : SPTheme.textSecondaryColor;

    SPTrack *heroTrack = stationActive ? player.currentTrack : self.currentTracks.firstObject;
    if (heroTrack) {
        self.showcaseTitleLabel.text = heroTrack.name;
        self.showcaseArtistLabel.text = [heroTrack artistNames];
        [self.showcaseCover sp_setCoverWithItem:heroTrack];
    } else if (!self.loadingSpinner.isAnimating) {
        self.showcaseTitleLabel.text = SPText(@"暂无曲目，可轻触「换一批」重试");
        self.showcaseArtistLabel.text = st.tagline;
    }

    UIColor *buttonFill = isLight ? displayAccent : st.accentColor;
    self.roamPlayButton.backgroundColor = buttonFill;
    // 根据按钮底色亮度选择高对比文字色
    CGFloat r = 0, g = 0, b = 0, a = 0;
    [buttonFill getRed:&r green:&g blue:&b alpha:&a];
    CGFloat lum = 0.299 * r + 0.587 * g + 0.114 * b;
    UIColor *fg = (lum > 0.62) ? SPTheme.onLightSurfaceColor : UIColor.whiteColor;
    [self.roamPlayButton setTitleColor:fg forState:UIControlStateNormal];
    [self.roamPlayButton setTitle:(playingNow ? SPText(@"暂停漫游") : SPText(@"立即漫游播放")) forState:UIControlStateNormal];
}

- (void)themeDidChange {
    self.view.backgroundColor = SPTheme.backgroundColor;
    [self updateStationVisualsAnimated:NO];
    [self setNeedsStatusBarAppearanceUpdate];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previousTraitCollection]) {
        [self updateStationVisualsAnimated:NO];
    }
}

#pragma mark - Actions

- (void)backTapped {
    [SPHaptics light];
    [self.navigationController popViewControllerAnimated:YES];
}

- (void)stationChipTapped:(SPScaleButton *)sender {
    if (sender.tag == self.selectedStationIndex) return;
    [SPHaptics dialStationLock];
    [self selectStationAtIndex:sender.tag autoPlay:NO];
}

- (void)roamPlayTapped {
    [SPHaptics medium];
    SPMoodStation *st = self.stations[self.selectedStationIndex];
    SPPlayerService *player = [SPPlayerService shared];
    if ([player.contextTitle isEqualToString:[self contextTitleForStation:st]] && player.currentTrack) {
        [player togglePlayPause];
        return;
    }
    if (self.currentTracks.count > 0) {
        [player playTracks:self.currentTracks startIndex:0 contextTitle:[self contextTitleForStation:st]];
    } else {
        [self fetchTracksForStationIndex:self.selectedStationIndex forceNextKeyword:NO autoPlay:YES];
    }
}

- (void)shuffleBatchTapped {
    [SPHaptics light];
    [self.stationTracksCache removeObjectForKey:@(self.selectedStationIndex)];
    [self fetchTracksForStationIndex:self.selectedStationIndex forceNextKeyword:YES autoPlay:[self isPlayingSelectedStation]];
}

#pragma mark - UITableViewDataSource / Delegate

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.currentTracks.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    SPMediaRowCell *cell = [tableView dequeueReusableCellWithIdentifier:[SPMediaRowCell reuseId] forIndexPath:indexPath];
    SPTrack *track = self.currentTracks[indexPath.row];
    SPPlayerService *player = [SPPlayerService shared];
    cell.rowView.coverSize = 50;
    [cell.rowView configureWithItem:track];
    [cell.rowView setActive:[track isEqual:player.currentTrack] isPlaying:player.isPlaying];
    cell.showsMoreButton = YES;
    __weak typeof(self) weakSelf = self;
    cell.moreHandler = ^{
        [weakSelf presentActionSheetForTrack:track atIndex:indexPath.row];
    };
    return cell;
}

- (void)presentActionSheetForTrack:(SPTrack *)track atIndex:(NSInteger)index {
    SPLibraryStore *store = [SPLibraryStore shared];
    BOOL isLiked = [store isTrackLiked:track.identifier];
    __weak typeof(self) weakSelf = self;
    SPBottomSheetOption *likeOpt = [SPBottomSheetOption optionWithIcon:(isLiked ? @"heart.fill" : @"heart")
                                                             iconColor:SPTheme.accentColor
                                                                 title:(isLiked ? SPText(@"取消喜欢") : SPText(@"喜欢这首歌"))
                                                              subtitle:nil
                                                              selected:NO
                                                                action:^{
        BOOL likedNow = [store toggleLikeTrack:track];
        [SPHaptics medium];
        [SPToast showMessage:likedNow ? SPText(@"已添加到「已点赞的歌曲」") : SPText(@"已取消点赞")];
    }];
    SPBottomSheetOption *addOpt = [SPBottomSheetOption optionWithIcon:@"text.badge.plus"
                                                            iconColor:SPTheme.textPrimaryColor
                                                                title:SPText(@"添加到歌单")
                                                             subtitle:nil
                                                             selected:NO
                                                               action:^{
        [SPLibraryActionSheet presentAddTrack:track toPlaylistFrom:weakSelf];
    }];
    SPBottomSheetOption *nextOpt = [SPBottomSheetOption optionWithIcon:@"text.insert"
                                                             iconColor:SPTheme.textPrimaryColor
                                                                 title:SPText(@"下一首播放")
                                                              subtitle:nil
                                                              selected:NO
                                                                action:^{
        [[SPPlayerService shared] insertNextTrack:track];
        [SPToast showMessage:SPText(@"已添加到下一首播放")];
    }];
    SPBottomSheetController *sheet = [SPBottomSheetController optionsSheetWithTitle:track.name ?: SPText(@"歌曲操作")
                                                                           subtitle:[track artistNames]
                                                                         headerIcon:@"music.note"
                                                                    headerIconColor:SPTheme.accentColor
                                                                            options:@[likeOpt, addOpt, nextOpt]];
    [sheet presentFrom:self];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [SPHaptics light];
    SPMoodStation *st = self.stations[self.selectedStationIndex];
    [[SPPlayerService shared] playTracks:self.currentTracks
                              startIndex:indexPath.row
                            contextTitle:[self contextTitleForStation:st]];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    CGFloat offsetY = MAX(0.0, scrollView.contentOffset.y + scrollView.adjustedContentInset.top);
    self.navDivider.alpha = MIN(MAX(offsetY / 18.0, 0.0), 1.0);
}

#pragma mark - SPPlayerObserver

- (void)syncVisibleTrackRows {
    SPPlayerService *player = [SPPlayerService shared];
    for (NSIndexPath *ip in self.tableView.indexPathsForVisibleRows) {
        if (ip.row >= (NSInteger)self.currentTracks.count) continue;
        SPMediaRowCell *cell = [self.tableView cellForRowAtIndexPath:ip];
        if ([cell isKindOfClass:SPMediaRowCell.class]) {
            [cell.rowView setActive:[self.currentTracks[ip.row] isEqual:player.currentTrack] isPlaying:player.isPlaying];
        }
    }
    [self refreshShowcaseAndPlayButton];
}

- (void)playerDidChangeTrack:(SPPlayerService *)player { [self syncVisibleTrackRows]; }
- (void)playerDidChangeState:(SPPlayerService *)player { [self syncVisibleTrackRows]; }

@end
