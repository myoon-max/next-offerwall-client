#import <Foundation/Foundation.h>
#import <React/RCTBridgeModule.h>

#ifdef RCT_NEW_ARCH_ENABLED
#import <NextOfferwallSpec/NextOfferwallSpec.h>

/// Passes the calls of the JavaScript side on to NEXT Offerwall Mediation for iOS. It decides nothing itself.
@interface RNNextOfferwall : NSObject <NativeNextOfferwallSpec>
@end
#else

/// Passes the calls of the JavaScript side on to NEXT Offerwall Mediation for iOS. It decides nothing itself.
@interface RNNextOfferwall : NSObject <RCTBridgeModule>
@end
#endif
