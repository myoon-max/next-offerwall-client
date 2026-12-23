// iOS side of NEXT Offerwall Mediation for Unity: C functions for Runtime/NextOfferwall.cs.
// They pass calls on to the core (NextOfferwall.xcframework, built by this repository's CI from the same commit)
// and hand the core's requests to C#. Nothing is decided here.
#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <NextOfferwall/NextOfferwall-Swift.h>

extern "C" {

typedef void (*NextOfferwallUnityOpen)(long long requestId, long long number, long long tagNumber, const char *decisionId);
typedef void (*NextOfferwallUnityCancel)(long long requestId);

static NextOfferwallUnityOpen sOpen = NULL;
static NextOfferwallUnityCancel sCancel = NULL;

static NSString *NextOfferwallUnityText(const char *text)
{
  return text == NULL ? nil : [NSString stringWithUTF8String:text];
}

void NextOfferwallUnity_configure(const char *appId, const char *appKey, const char *baseUrl, int debugLogging,
                                  NextOfferwallUnityOpen open, NextOfferwallUnityCancel cancel)
{
  sOpen = open;
  sCancel = cancel;
  [NextOfferwallLayer configureWithAppId:NextOfferwallUnityText(appId) ?: @""
                                  appKey:NextOfferwallUnityText(appKey) ?: @""
                                 baseUrl:NextOfferwallUnityText(baseUrl)
                            debugLogging:debugLogging != 0];
  [NextOfferwallLayer setOpenCancelHandler:^(int64_t requestId, NSString *wall) {
    if (sCancel != NULL) sCancel(requestId);
  }];
}

void NextOfferwallUnity_setUserId(const char *userId)
{
  [NextOfferwallLayer setUserId:NextOfferwallUnityText(userId)];
}

void NextOfferwallUnity_setAdvertisingId(const char *advertisingId)
{
  [NextOfferwallLayer setAdvertisingId:NextOfferwallUnityText(advertisingId)];
}

void NextOfferwallUnity_registerSdkWall(const char *wall, int isDefault, long long number)
{
  [NextOfferwallLayer registerSdkWall:NextOfferwallUnityText(wall) ?: @"" isDefault:isDefault != 0 opener:^(NextOfferwallLayerOpenRequest *request) {
    if (sOpen == NULL) {
      [request failed:@"no_open_call"];
      return;
    }
    sOpen(request.requestId, number, request.tagToken, [request.decisionId UTF8String]);
  }];
}

void NextOfferwallUnity_setTag(const char *wall, long long number)
{
  [NextOfferwallLayer setTag:NextOfferwallUnityText(wall) ?: @"" token:number];
}

void NextOfferwallUnity_opened(long long requestId)
{
  [NextOfferwallLayer opened:requestId];
}

void NextOfferwallUnity_failed(long long requestId, const char *reason)
{
  [NextOfferwallLayer failed:requestId reason:NextOfferwallUnityText(reason)];
}

// defaultWall: the offerwall this button opened before the integration; an empty text when the app did not pass it.
void NextOfferwallUnity_show(const char *placement, const char *defaultWall)
{
  [NextOfferwallLayer showWithPlacement:NextOfferwallUnityText(placement) defaultWall:NextOfferwallUnityText(defaultWall)];
}

}
