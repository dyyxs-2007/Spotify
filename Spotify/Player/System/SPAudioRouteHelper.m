//
//  SPAudioRouteHelper.m
//  Spotify
//

#import "SPAudioRouteHelper.h"
#import "SPToast.h"
#import <AVFoundation/AVFoundation.h>
#import <AVKit/AVKit.h>

@implementation SPAudioRouteHelper

+ (nullable AVAudioSessionPortDescription *)primaryOutputPort {
    AVAudioSessionRouteDescription *route = [AVAudioSession sharedInstance].currentRoute;
    return route.outputs.firstObject;
}

+ (BOOL)isExternalOutputConnected {
    AVAudioSessionPortDescription *port = [self primaryOutputPort];
    if (!port) return NO;
    AVAudioSessionPort type = port.portType;
    if ([type isEqualToString:AVAudioSessionPortBuiltInSpeaker] ||
        [type isEqualToString:AVAudioSessionPortBuiltInReceiver]) {
        return NO;
    }
    return YES;
}

+ (NSString *)currentOutputName {
    AVAudioSessionPortDescription *port = [self primaryOutputPort];
    if (!port) return NSLocalizedString(@"本机扬声器", nil);

    AVAudioSessionPort type = port.portType;
    if ([type isEqualToString:AVAudioSessionPortBuiltInSpeaker]) {
        return NSLocalizedString(@"本机扬声器", nil);
    }
    if ([type isEqualToString:AVAudioSessionPortBuiltInReceiver]) {
        return NSLocalizedString(@"听筒", nil);
    }
    if ([type isEqualToString:AVAudioSessionPortHeadphones]) {
        return port.portName.length > 0 && ![port.portName.lowercaseString isEqualToString:@"headphones"]
            ? port.portName
            : NSLocalizedString(@"有线耳机", nil);
    }
    if ([type isEqualToString:AVAudioSessionPortBluetoothA2DP] ||
        [type isEqualToString:AVAudioSessionPortBluetoothHFP] ||
        [type isEqualToString:AVAudioSessionPortBluetoothLE]) {
        return port.portName.length > 0 ? port.portName : NSLocalizedString(@"蓝牙耳机", nil);
    }
    if ([type isEqualToString:AVAudioSessionPortAirPlay]) {
        return port.portName.length > 0 ? port.portName : @"AirPlay";
    }
    if ([type isEqualToString:AVAudioSessionPortCarAudio]) {
        return port.portName.length > 0 ? port.portName : NSLocalizedString(@"车载音频", nil);
    }
    if ([type isEqualToString:AVAudioSessionPortUSBAudio]) {
        return port.portName.length > 0 ? port.portName : NSLocalizedString(@"USB 音频", nil);
    }
    if ([type isEqualToString:AVAudioSessionPortHDMI]) {
        return port.portName.length > 0 ? port.portName : NSLocalizedString(@"HDMI 输出", nil);
    }
    return port.portName.length > 0 ? port.portName : NSLocalizedString(@"本机扬声器", nil);
}

+ (NSString *)currentOutputSymbolName {
    AVAudioSessionPortDescription *port = [self primaryOutputPort];
    if (!port) return @"hifispeaker";

    AVAudioSessionPort type = port.portType;
    NSString *lowerName = (port.portName ?: @"").lowercaseString;
    if ([type isEqualToString:AVAudioSessionPortBluetoothA2DP] ||
        [type isEqualToString:AVAudioSessionPortBluetoothHFP] ||
        [type isEqualToString:AVAudioSessionPortBluetoothLE]) {
        if ([lowerName containsString:@"airpods max"]) {
            return @"airpodsmax";
        }
        if ([lowerName containsString:@"airpods pro"]) {
            return @"airpodspro";
        }
        if ([lowerName containsString:@"airpods"]) {
            return @"airpods";
        }
        if ([lowerName containsString:@"beats"]) {
            return @"beats.headphones";
        }
        return @"headphones";
    }
    if ([type isEqualToString:AVAudioSessionPortHeadphones] ||
        [type isEqualToString:AVAudioSessionPortUSBAudio]) {
        return @"headphones";
    }
    if ([type isEqualToString:AVAudioSessionPortAirPlay]) {
        return @"airplayaudio";
    }
    if ([type isEqualToString:AVAudioSessionPortCarAudio]) {
        return @"car.fill";
    }
    if ([type isEqualToString:AVAudioSessionPortHDMI]) {
        return @"tv";
    }
    return @"hifispeaker";
}

+ (void)presentSystemRoutePickerFromView:(UIView *)anchorView {
    NSString *currentName = [self currentOutputName];
    if (!anchorView || !anchorView.window) {
        [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"当前输出：%@", nil), currentName]];
        return;
    }

    AVRoutePickerView *picker = [[AVRoutePickerView alloc] initWithFrame:CGRectMake(0, 0, 1, 1)];
    picker.alpha = 0.01;
    picker.hidden = NO;
    picker.prioritizesVideoDevices = NO;
    [anchorView addSubview:picker];

    UIButton *routeBtn = nil;
    for (UIView *sub in picker.subviews) {
        if ([sub isKindOfClass:UIButton.class]) {
            routeBtn = (UIButton *)sub;
            break;
        }
    }

    if (routeBtn) {
        [routeBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [picker removeFromSuperview];
        });
#if TARGET_OS_SIMULATOR
        [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"当前输出：%@", nil), currentName]];
#endif
    } else {
        [picker removeFromSuperview];
        [SPToast showMessage:[NSString stringWithFormat:NSLocalizedString(@"当前输出：%@", nil), currentName]];
    }
}

@end
