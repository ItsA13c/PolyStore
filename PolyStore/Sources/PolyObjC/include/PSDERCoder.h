#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface PSDERTLV : NSObject
@property (nonatomic, readonly) uint8_t tag;
@property (nonatomic, readonly) NSData *value;
@property (nonatomic, readonly) NSData *raw;
- (instancetype)initWithTag:(uint8_t)tag value:(NSData *)value raw:(NSData *)raw;
@end

@interface PSDERCoder : NSObject

+ (NSData *)encodeLength:(NSUInteger)length;
+ (NSData *)encodeTag:(uint8_t)tag value:(NSData *)value;
+ (NSData *)sequence:(NSArray<NSData *> *)items;
+ (NSData *)set:(NSArray<NSData *> *)items;
+ (NSData *)octetString:(NSData *)data;
+ (NSData *)utf8String:(NSString *)string;
+ (NSData *)integer:(NSData *)bigEndianUnsigned;
+ (NSData *)oid:(NSArray<NSNumber *> *)arcs;
+ (NSData *)boolean:(BOOL)value;
+ (NSData *)nullValue;

/// Decodes a single DER TLV starting at offset. Returns nil on malformed input.
+ (nullable PSDERTLV *)readTLVFromData:(NSData *)data atOffset:(NSUInteger)offset nextOffset:(nullable NSUInteger *)nextOffset;

/// Decodes all child TLVs inside a constructed DER value.
+ (NSArray<PSDERTLV *> *)readChildrenOfData:(NSData *)data;

/// Encodes a flat plist dictionary into Apple's DER entitlements format (magic 0xFADE7172 payload).
+ (NSData *)encodeDEREntitlements:(NSDictionary<NSString *, id> *)entitlements;

@end

NS_ASSUME_NONNULL_END
