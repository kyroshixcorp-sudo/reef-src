// SPDX-FileCopyrightText: 2026 Alexandru Balan
// SPDX-License-Identifier: BSD-2-Clause
//
// CPAnalytics (private, Photos' analytics): events are not collected on Reef. Constant values read on macOS 26.

#import <Foundation/Foundation.h>

NSString *const CPAnalyticsEventViewDidAppear = @"com.apple.photos.CPAnalytics.viewDidAppear";
NSString *const CPAnalyticsEventViewDidDisappear = @"com.apple.photos.CPAnalytics.viewDidDisappear";
NSString *const CPAnalyticsPayloadClassNameKey = @"className";
NSString *const CPAnalyticsPayloadViewIDKey = @"viewID";

@interface CPAnalytics : NSObject
@end
@implementation CPAnalytics
+ (instancetype)sharedInstance
{
    static CPAnalytics *shared;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ shared = [CPAnalytics new]; });
    return shared;
}
+ (void)sendEvent:(NSString *)event withPayload:(NSDictionary *)payload {}
- (void)sendEvent:(NSString *)event withPayload:(NSDictionary *)payload {}
+ (void)setupWithConfigurationFilename:(NSString *)name inBundle:(NSBundle *)bundle {}
@end
