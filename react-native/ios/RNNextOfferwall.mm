#import "RNNextOfferwall.h"

#import <UIKit/UIKit.h>
// The core (NextOfferwall.xcframework, built by this repository's CI from the same commit).
#import <NextOfferwall/NextOfferwall-Swift.h>

@implementation RNNextOfferwall {
  // Requests of the core that the JavaScript side has not taken yet, and the call that waits for the next one.
  NSMutableArray<NSString *> *_requests;
  RCTPromiseResolveBlock _waiting;
}

RCT_EXPORT_MODULE(NextOfferwall)

- (instancetype)init
{
  if ((self = [super init])) {
    _requests = [NSMutableArray new];
  }
  return self;
}

+ (BOOL)requiresMainQueueSetup
{
  return NO;
}

// Every method runs on the main queue: the core's calls and the request list need no further locking.
- (dispatch_queue_t)methodQueue
{
  return dispatch_get_main_queue();
}

/// Hands one request of the core to the JavaScript side, now or as soon as it asks for the next one.
- (void)hand:(NSDictionary *)request
{
  NSData *data = [NSJSONSerialization dataWithJSONObject:request options:0 error:nil];
  if (data == nil) return;
  NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
  dispatch_block_t work = ^{
    RCTPromiseResolveBlock waiting = self->_waiting;
    if (waiting != nil) {
      self->_waiting = nil;
      waiting(text);
    } else {
      [self->_requests addObject:text];
      while (self->_requests.count > 64) [self->_requests removeObjectAtIndex:0];
    }
  };
  if ([NSThread isMainThread]) work(); else dispatch_async(dispatch_get_main_queue(), work);
}

RCT_EXPORT_METHOD(configure:(NSString *)appId
                  appKey:(NSString *)appKey
                  baseUrl:(NSString *)baseUrl
                  debugLogging:(BOOL)debugLogging
                  resolve:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject)
{
  [NextOfferwallLayer configureWithAppId:appId ?: @"" appKey:appKey ?: @"" baseUrl:baseUrl debugLogging:debugLogging];
  __weak RNNextOfferwall *weakSelf = self;
  [NextOfferwallLayer setOpenCancelHandler:^(int64_t requestId, NSString *wall) {
    [weakSelf hand:@{@"kind": @"cancel", @"id": @(requestId)}];
  }];
  resolve(@YES);
}

RCT_EXPORT_METHOD(setUserId:(NSString *)userId)
{
  [NextOfferwallLayer setUserId:userId];
}

RCT_EXPORT_METHOD(setAdvertisingId:(NSString *)advertisingId)
{
  [NextOfferwallLayer setAdvertisingId:advertisingId];
}

RCT_EXPORT_METHOD(registerSdkWall:(NSString *)wall isDefault:(BOOL)isDefault number:(double)number)
{
  __weak RNNextOfferwall *weakSelf = self;
  int64_t openNumber = (int64_t)number;
  [NextOfferwallLayer registerSdkWall:wall ?: @"" isDefault:isDefault opener:^(NextOfferwallLayerOpenRequest *request) {
    [weakSelf hand:@{
      @"kind": @"open",
      @"id": @(request.requestId),
      @"number": @(openNumber),
      @"tagNumber": @(request.tagToken),
      @"decisionId": request.decisionId ?: @"",
    }];
  }];
}

RCT_EXPORT_METHOD(setTag:(NSString *)wall number:(double)number)
{
  [NextOfferwallLayer setTag:wall ?: @"" token:(int64_t)number];
}

RCT_EXPORT_METHOD(opened:(double)requestId)
{
  [NextOfferwallLayer opened:(int64_t)requestId];
}

RCT_EXPORT_METHOD(failed:(double)requestId reason:(NSString *)reason)
{
  [NextOfferwallLayer failed:(int64_t)requestId reason:reason];
}

// defaultWall: the offerwall this button opened before the integration; an empty text when the app did not pass it.
RCT_EXPORT_METHOD(show:(NSString *)placement
                  defaultWall:(NSString *)defaultWall
                  resolve:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject)
{
  [NextOfferwallLayer showWithPlacement:placement defaultWall:defaultWall];
  resolve(@YES);
}

RCT_EXPORT_METHOD(nextRequest:(RCTPromiseResolveBlock)resolve
                  reject:(RCTPromiseRejectBlock)reject)
{
  if (_requests.count > 0) {
    NSString *text = _requests.firstObject;
    [_requests removeObjectAtIndex:0];
    resolve(text);
  } else {
    // A newer call replaces an older one that is still waiting (the JavaScript side was loaded again).
    _waiting = resolve;
  }
}

#ifdef RCT_NEW_ARCH_ENABLED
- (std::shared_ptr<facebook::react::TurboModule>)getTurboModule:(const facebook::react::ObjCTurboModule::InitParams &)params
{
  return std::make_shared<facebook::react::NativeNextOfferwallSpecJSI>(params);
}
#endif

@end
