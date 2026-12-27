#import "PSDERCoder.h"

@implementation PSDERTLV

- (instancetype)initWithTag:(uint8_t)tag value:(NSData *)value raw:(NSData *)raw {
    if ((self = [super init])) {
        _tag = tag;
        _value = [value copy];
        _raw = [raw copy];
    }
    return self;
}

@end

@implementation PSDERCoder

+ (NSData *)encodeLength:(NSUInteger)length {
    if (length < 0x80) {
        uint8_t b = (uint8_t)length;
        return [NSData dataWithBytes:&b length:1];
    }
    uint8_t bytes[9];
    NSUInteger n = 0;
    NSUInteger tmp = length;
    while (tmp > 0 && n < 8) {
        bytes[8 - n] = (uint8_t)(tmp & 0xFF);
        tmp >>= 8;
        n++;
    }
    bytes[8 - n] = (uint8_t)(0x80 | n);
    return [NSData dataWithBytes:&bytes[8 - n] length:n + 1];
}

+ (NSData *)encodeTag:(uint8_t)tag value:(NSData *)value {
    NSMutableData *out = [NSMutableData dataWithCapacity:value.length + 6];
    [out appendBytes:&tag length:1];
    [out appendData:[self encodeLength:value.length]];
    [out appendData:value];
    return out;
}

+ (NSData *)concat:(NSArray<NSData *> *)items {
    NSMutableData *body = [NSMutableData data];
    for (NSData *item in items) {
        [body appendData:item];
    }
    return body;
}

+ (NSData *)sequence:(NSArray<NSData *> *)items {
    return [self encodeTag:0x30 value:[self concat:items]];
}

+ (NSData *)set:(NSArray<NSData *> *)items {
    NSArray<NSData *> *sorted = [items sortedArrayUsingComparator:^NSComparisonResult(NSData *a, NSData *b) {
        NSUInteger minLen = MIN(a.length, b.length);
        int cmp = memcmp(a.bytes, b.bytes, minLen);
        if (cmp != 0) { return cmp < 0 ? NSOrderedAscending : NSOrderedDescending; }
        if (a.length == b.length) { return NSOrderedSame; }
        return a.length < b.length ? NSOrderedAscending : NSOrderedDescending;
    }];
    return [self encodeTag:0x31 value:[self concat:sorted]];
}

+ (NSData *)octetString:(NSData *)data {
    return [self encodeTag:0x04 value:data];
}

+ (NSData *)utf8String:(NSString *)string {
    NSData *data = [string dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
    return [self encodeTag:0x0C value:data];
}

+ (NSData *)integer:(NSData *)bigEndianUnsigned {
    const uint8_t *p = bigEndianUnsigned.bytes;
    NSUInteger len = bigEndianUnsigned.length;
    while (len > 1 && p[0] == 0x00) {
        p++;
        len--;
    }
    NSMutableData *body = [NSMutableData dataWithCapacity:len + 1];
    if (len == 0) {
        uint8_t zero = 0;
        [body appendBytes:&zero length:1];
    } else {
        if ((p[0] & 0x80) != 0) {
            uint8_t pad = 0;
            [body appendBytes:&pad length:1];
        }
        [body appendBytes:p length:len];
    }
    return [self encodeTag:0x02 value:body];
}

+ (NSData *)oid:(NSArray<NSNumber *> *)arcs {
    if (arcs.count < 2) {
        return [self encodeTag:0x06 value:[NSData data]];
    }
    NSMutableData *body = [NSMutableData data];
    uint8_t first = (uint8_t)(arcs[0].unsignedLongLongValue * 40ULL + arcs[1].unsignedLongLongValue);
    [body appendBytes:&first length:1];
    for (NSUInteger i = 2; i < arcs.count; i++) {
        uint64_t val = arcs[i].unsignedLongLongValue;
        uint8_t tmp[10];
        NSUInteger n = 0;
        tmp[9 - n++] = (uint8_t)(val & 0x7F);
        val >>= 7;
        while (val > 0 && n < 10) {
            tmp[9 - n++] = (uint8_t)((val & 0x7F) | 0x80);
            val >>= 7;
        }
        [body appendBytes:&tmp[10 - n] length:n];
    }
    return [self encodeTag:0x06 value:body];
}

+ (NSData *)boolean:(BOOL)value {
    uint8_t b = value ? 0xFF : 0x00;
    return [self encodeTag:0x01 value:[NSData dataWithBytes:&b length:1]];
}

+ (NSData *)nullValue {
    return [self encodeTag:0x05 value:[NSData data]];
}

+ (nullable PSDERTLV *)readTLVFromData:(NSData *)data atOffset:(NSUInteger)offset nextOffset:(nullable NSUInteger *)nextOffset {
    if (offset + 2 > data.length) { return nil; }
    const uint8_t *bytes = data.bytes;
    uint8_t tag = bytes[offset];
    NSUInteger pos = offset + 1;
    uint8_t lenByte = bytes[pos++];
    NSUInteger length = 0;
    if ((lenByte & 0x80) == 0) {
        length = lenByte;
    } else {
        NSUInteger count = lenByte & 0x7F;
        if (count == 0 || count > 8 || pos + count > data.length) { return nil; }
        for (NSUInteger i = 0; i < count; i++) {
            length = (length << 8) | bytes[pos++];
        }
    }
    if (pos + length > data.length) { return nil; }
    NSData *val = [data subdataWithRange:NSMakeRange(pos, length)];
    NSData *raw = [data subdataWithRange:NSMakeRange(offset, (pos + length) - offset)];
    if (nextOffset) { *nextOffset = pos + length; }
    return [[PSDERTLV alloc] initWithTag:tag value:val raw:raw];
}

+ (NSArray<PSDERTLV *> *)readChildrenOfData:(NSData *)data {
    NSMutableArray<PSDERTLV *> *children = [NSMutableArray array];
    NSUInteger pos = 0;
    while (pos < data.length) {
        NSUInteger next = 0;
        PSDERTLV *tlv = [self readTLVFromData:data atOffset:pos nextOffset:&next];
        if (!tlv || next <= pos) { break; }
        [children addObject:tlv];
        pos = next;
    }
    return children;
}

+ (NSData *)encodeDEREntitlementValue:(id)value {
    if ([value isKindOfClass:[NSString class]]) {
        return [self utf8String:value];
    }
    if ([value isKindOfClass:[NSNumber class]]) {
        const char *t = [value objCType];
        if (t && (strcmp(t, @encode(BOOL)) == 0 || strcmp(t, "c") == 0)) {
            return [self boolean:[value boolValue]];
        }
        int64_t num = [value longLongValue];
        if (num < 0) {
            uint64_t u = (uint64_t)num;
            uint8_t buf[8];
            for (int i = 0; i < 8; i++) { buf[7 - i] = (uint8_t)(u & 0xFF); u >>= 8; }
            return [self encodeTag:0x02 value:[NSData dataWithBytes:buf length:8]];
        }
        uint64_t u = (uint64_t)num;
        uint8_t buf[8];
        for (int i = 0; i < 8; i++) { buf[7 - i] = (uint8_t)(u & 0xFF); u >>= 8; }
        return [self integer:[NSData dataWithBytes:buf length:8]];
    }
    if ([value isKindOfClass:[NSArray class]]) {
        NSMutableArray<NSData *> *items = [NSMutableArray array];
        for (id elem in (NSArray *)value) {
            [items addObject:[self encodeDEREntitlementValue:elem]];
        }
        return [self sequence:items];
    }
    if ([value isKindOfClass:[NSDictionary class]]) {
        return [self encodeDEREntitlementDict:value];
    }
    if ([value isKindOfClass:[NSData class]]) {
        return [self octetString:value];
    }
    return [self nullValue];
}

+ (NSData *)encodeDEREntitlementDict:(NSDictionary<NSString *, id> *)dict {
    NSArray<NSString *> *keys = [dict.allKeys sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
        NSData *da = [a dataUsingEncoding:NSUTF8StringEncoding];
        NSData *db = [b dataUsingEncoding:NSUTF8StringEncoding];
        if (da.length != db.length) {
            return da.length < db.length ? NSOrderedAscending : NSOrderedDescending;
        }
        return [a compare:b options:NSLiteralSearch];
    }];
    NSMutableArray<NSData *> *pairs = [NSMutableArray arrayWithCapacity:keys.count];
    for (NSString *k in keys) {
        NSData *pair = [self sequence:@[[self utf8String:k], [self encodeDEREntitlementValue:dict[k]]]];
        [pairs addObject:pair];
    }
    return [self set:pairs];
}

+ (NSData *)encodeDEREntitlements:(NSDictionary<NSString *, id> *)entitlements {
    NSData *version = [self integer:[NSData dataWithBytes:"\x01" length:1]];
    NSData *dictDER = [self encodeDEREntitlementDict:entitlements];
    // Apple DER entitlements envelope: [APPLICATION 16] { INTEGER 1, SET { ... } }
    NSMutableData *inner = [NSMutableData dataWithData:version];
    [inner appendData:dictDER];
    return [self encodeTag:0x70 value:inner];
}

@end
