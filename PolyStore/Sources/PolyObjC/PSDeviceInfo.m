#import "PSDeviceInfo.h"
#include <arpa/inet.h>
#include <ifaddrs.h>
#include <net/if.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <sys/sysctl.h>
#include <sys/time.h>
#include <unistd.h>

#if TARGET_OS_IPHONE
#import <UIKit/UIKit.h>
#endif

@implementation PSDeviceInfo

+ (NSString *)deviceName {
#if TARGET_OS_IPHONE
    return [UIDevice currentDevice].name ?: @"iOS Device";
#else
    return [NSHost currentHost].localizedName ?: @"Mac";
#endif
}

+ (NSString *)modelIdentifier {
    size_t size = 0;
#if TARGET_OS_IPHONE
    const char *key = "hw.machine";
#else
    const char *key = "hw.model";
#endif
    if (sysctlbyname(key, NULL, &size, NULL, 0) != 0 || size == 0) {
        return @"Unknown";
    }
    char *buf = malloc(size);
    if (!buf) { return @"Unknown"; }
    NSString *result = @"Unknown";
    if (sysctlbyname(key, buf, &size, NULL, 0) == 0) {
        result = [NSString stringWithUTF8String:buf] ?: @"Unknown";
    }
    free(buf);
    return result;
}

+ (NSString *)osVersion {
    NSOperatingSystemVersion v = [NSProcessInfo processInfo].operatingSystemVersion;
    if (v.patchVersion > 0) {
        return [NSString stringWithFormat:@"%ld.%ld.%ld",
                (long)v.majorVersion, (long)v.minorVersion, (long)v.patchVersion];
    }
    return [NSString stringWithFormat:@"%ld.%ld",
            (long)v.majorVersion, (long)v.minorVersion];
}

+ (BOOL)isPad {
#if TARGET_OS_IPHONE
    return [UIDevice currentDevice].userInterfaceIdiom == UIUserInterfaceIdiomPad;
#else
    return NO;
#endif
}

+ (nullable NSString *)wifiIPv4Address {
    struct ifaddrs *interfaces = NULL;
    if (getifaddrs(&interfaces) != 0 || !interfaces) {
        return nil;
    }
    NSString *address = nil;
    for (struct ifaddrs *cur = interfaces; cur != NULL; cur = cur->ifa_next) {
        if (!cur->ifa_addr || cur->ifa_addr->sa_family != AF_INET) { continue; }
        if ((cur->ifa_flags & IFF_UP) == 0 || (cur->ifa_flags & IFF_LOOPBACK) != 0) { continue; }
        if (strcmp(cur->ifa_name, "en0") != 0) { continue; }
        char buf[INET_ADDRSTRLEN] = {0};
        struct sockaddr_in *sin = (struct sockaddr_in *)cur->ifa_addr;
        if (inet_ntop(AF_INET, &sin->sin_addr, buf, sizeof(buf))) {
            address = [NSString stringWithUTF8String:buf];
            break;
        }
    }
    freeifaddrs(interfaces);
    return address;
}

+ (NSArray<NSString *> *)activeInterfaces {
    struct ifaddrs *interfaces = NULL;
    if (getifaddrs(&interfaces) != 0 || !interfaces) {
        return @[];
    }
    NSMutableOrderedSet<NSString *> *names = [NSMutableOrderedSet orderedSet];
    for (struct ifaddrs *cur = interfaces; cur != NULL; cur = cur->ifa_next) {
        if (!cur->ifa_name || (cur->ifa_flags & IFF_UP) == 0) { continue; }
        NSString *name = [NSString stringWithUTF8String:cur->ifa_name];
        if (name.length > 0) {
            [names addObject:name];
        }
    }
    freeifaddrs(interfaces);
    return names.array;
}

+ (BOOL)isLoopbackVPNConnected {
    struct ifaddrs *interfaces = NULL;
    BOOL hasLoopbackSubnet = NO;
    if (getifaddrs(&interfaces) == 0 && interfaces) {
        for (struct ifaddrs *cur = interfaces; cur != NULL; cur = cur->ifa_next) {
            if (!cur->ifa_name || !cur->ifa_addr || cur->ifa_addr->sa_family != AF_INET) { continue; }
            if ((cur->ifa_flags & IFF_UP) == 0) { continue; }
            if (strncmp(cur->ifa_name, "utun", 4) == 0) {
                char buf[INET_ADDRSTRLEN] = {0};
                struct sockaddr_in *sin = (struct sockaddr_in *)cur->ifa_addr;
                if (inet_ntop(AF_INET, &sin->sin_addr, buf, sizeof(buf))) {
                    if (strncmp(buf, "10.7.", 5) == 0) {
                        hasLoopbackSubnet = YES;
                        break;
                    }
                }
            }
        }
        freeifaddrs(interfaces);
    }
    if (hasLoopbackSubnet) { return YES; }
    return [self probeLoopbackEchoAtHost:@"10.7.0.1" timeoutMs:350];
}

+ (BOOL)probeLoopbackEchoAtHost:(NSString *)host timeoutMs:(int)timeoutMs {
    int fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP);
    if (fd < 0) { return NO; }

    struct timeval tv;
    tv.tv_sec = timeoutMs / 1000;
    tv.tv_usec = (timeoutMs % 1000) * 1000;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));

    struct sockaddr_in local = {0};
    local.sin_family = AF_INET;
    local.sin_addr.s_addr = htonl(INADDR_ANY);
    local.sin_port = 0;
    if (bind(fd, (struct sockaddr *)&local, sizeof(local)) != 0) {
        close(fd);
        return NO;
    }

    socklen_t len = sizeof(local);
    if (getsockname(fd, (struct sockaddr *)&local, &len) != 0) {
        close(fd);
        return NO;
    }

    struct sockaddr_in target = {0};
    target.sin_family = AF_INET;
    target.sin_port = local.sin_port;
    if (inet_pton(AF_INET, host.UTF8String, &target.sin_addr) != 1) {
        close(fd);
        return NO;
    }

    uint8_t nonce[8] = {0x50, 0x4F, 0x4C, 0x59, 0x01, 0x02, 0x03, 0x04};
    ssize_t sent = sendto(fd, nonce, sizeof(nonce), 0, (struct sockaddr *)&target, sizeof(target));
    BOOL ok = NO;
    if (sent == (ssize_t)sizeof(nonce)) {
        uint8_t reply[16] = {0};
        ssize_t got = recvfrom(fd, reply, sizeof(reply), 0, NULL, NULL);
        if (got == (ssize_t)sizeof(nonce) && memcmp(nonce, reply, sizeof(nonce)) == 0) {
            ok = YES;
        }
    }
    close(fd);
    return ok;
}

@end
