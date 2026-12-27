#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface PSDeviceInfo : NSObject

+ (NSString *)deviceName;
+ (NSString *)modelIdentifier;
+ (NSString *)osVersion;
+ (BOOL)isPad;

/// Returns local IPv4 address of the primary Wi-Fi interface (e.g. en0), or nil if unavailable.
+ (nullable NSString *)wifiIPv4Address;

/// Lists active network interface names (e.g. en0, pdp_ip0, utun3).
+ (NSArray<NSString *> *)activeInterfaces;

/// Returns YES if a loopback VPN tunnel interface appears active (e.g. utun with 10.7.0.x or LocalDevVPN echo).
+ (BOOL)isLoopbackVPNConnected;

/// Performs a fast UDP loopback echo check against the given host (default 10.7.0.1).
+ (BOOL)probeLoopbackEchoAtHost:(NSString *)host timeoutMs:(int)timeoutMs;

@end

NS_ASSUME_NONNULL_END
