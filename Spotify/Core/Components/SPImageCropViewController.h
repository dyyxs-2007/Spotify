//
//  SPImageCropViewController.h
//  Spotify
//
//  Spotify 风格双指缩放 + 拖动裁剪器（支持圆形头像 1:1 裁剪与主页背景 16:9 宽幅裁剪）。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, SPImageCropShape) {
    SPImageCropShapeCircle = 0, ///< 1:1 圆形头像裁剪（输出 360×360）
    SPImageCropShapeBanner = 1, ///< 16:9 宽幅背景裁剪（输出 960×540）
};

@interface SPImageCropViewController : UIViewController

- (instancetype)initWithImage:(UIImage *)image
                        shape:(SPImageCropShape)shape
                   completion:(void (^)(UIImage *_Nullable croppedImage, NSData *_Nullable jpegData))completion;

@end

NS_ASSUME_NONNULL_END
