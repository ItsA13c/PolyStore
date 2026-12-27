#import "PSMachOSigner.h"
#include <CommonCrypto/CommonDigest.h>

const uint32_t PSCSMagicRequirement       = 0xFADE0C00;
const uint32_t PSCSMagicRequirements      = 0xFADE0C01;
const uint32_t PSCSMagicCodeDirectory     = 0xFADE0C02;
const uint32_t PSCSMagicEmbeddedSignature = 0xFADE0CC0;
const uint32_t PSCSMagicEntitlements      = 0xFADE7171;
const uint32_t PSCSMagicDEREntitlements   = 0xFADE7172;
const uint32_t PSCSMagicBlobWrapper       = 0xFADE0B01;

static const uint32_t kPageShift = 14;
static const uint32_t kPageSize = (1u << kPageShift);
static const uint32_t kLC_CODE_SIGNATURE = 0x1D;
static const uint32_t kLC_SEGMENT_64 = 0x19;
static const uint32_t kMH_MAGIC_64 = 0xFEEDFACF;
static const uint32_t kMH_CIGAM_64 = 0xCFFAEDFE;
static const uint32_t kMH_MAGIC = 0xFEEDFACE;
static const uint32_t kMH_CIGAM = 0xCEFAEDFE;
static const uint32_t kFAT_MAGIC = 0xCAFEBABE;
static const uint32_t kFAT_CIGAM = 0xBEBAFECA;

static uint32_t readBE32(const uint8_t *p) {
    return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | (uint32_t)p[3];
}

static uint32_t readLE32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static uint64_t readLE64(const uint8_t *p) {
    return (uint64_t)readLE32(p) | ((uint64_t)readLE32(p + 4) << 32);
}

static void writeBE32(NSMutableData *d, uint32_t v) {
    uint8_t b[4] = {(uint8_t)(v >> 24), (uint8_t)((v >> 16) & 0xFF),
                    (uint8_t)((v >> 8) & 0xFF), (uint8_t)(v & 0xFF)};
    [d appendBytes:b length:4];
}

static void writeBE64(NSMutableData *d, uint64_t v) {
    writeBE32(d, (uint32_t)(v >> 32));
    writeBE32(d, (uint32_t)(v & 0xFFFFFFFF));
}

static void writeLE32At(NSMutableData *d, NSUInteger offset, uint32_t v) {
    uint8_t *p = (uint8_t *)d.mutableBytes + offset;
    p[0] = (uint8_t)(v & 0xFF);
    p[1] = (uint8_t)((v >> 8) & 0xFF);
    p[2] = (uint8_t)((v >> 16) & 0xFF);
    p[3] = (uint8_t)((v >> 24) & 0xFF);
}

static void writeLE64At(NSMutableData *d, NSUInteger offset, uint64_t v) {
    writeLE32At(d, offset, (uint32_t)(v & 0xFFFFFFFF));
    writeLE32At(d, offset + 4, (uint32_t)(v >> 32));
}

static void writeReqString(NSMutableData *d, NSString *s) {
    NSData *utf8 = [s dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
    writeBE32(d, (uint32_t)utf8.length);
    [d appendData:utf8];
    NSUInteger pad = (4 - (utf8.length % 4)) % 4;
    if (pad > 0) {
        uint8_t zeros[4] = {0};
        [d appendBytes:zeros length:pad];
    }
}

@implementation PSMachOSliceInfo

- (instancetype)initWithCPUType:(uint32_t)cpuType
                     cpuSubtype:(uint32_t)cpuSubtype
                         offset:(uint64_t)offset
                           size:(uint64_t)size
                        is64Bit:(BOOL)is64Bit
               hasCodeSignature:(BOOL)hasCodeSignature
             detectedJITProfile:(NSString *)detectedJITProfile {
    if ((self = [super init])) {
        _cpuType = cpuType;
        _cpuSubtype = cpuSubtype;
        _offset = offset;
        _size = size;
        _is64Bit = is64Bit;
        _hasCodeSignature = hasCodeSignature;
        _detectedJITProfile = [detectedJITProfile copy];
    }
    return self;
}

@end

@implementation PSMachOSigner

+ (NSData *)sha256:(NSData *)data {
    uint8_t digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(data.bytes, (CC_LONG)data.length, digest);
    return [NSData dataWithBytes:digest length:CC_SHA256_DIGEST_LENGTH];
}

+ (NSData *)cdhashForCodeDirectory:(NSData *)codeDirectory {
    NSData *full = [self sha256:codeDirectory];
    return [full subdataWithRange:NSMakeRange(0, 20)];
}

+ (BOOL)isMachOData:(NSData *)data {
    if (data.length < 4) { return NO; }
    uint32_t magic = readLE32(data.bytes);
    return magic == kMH_MAGIC_64 || magic == kMH_CIGAM_64 ||
           magic == kMH_MAGIC || magic == kMH_CIGAM ||
           magic == kFAT_MAGIC || magic == kFAT_CIGAM;
}

+ (NSString *)detectJITProfileInData:(NSData *)data {
    static const uint8_t kUniversal[4] = {0xA0, 0x01, 0x3E, 0xD4}; // brk #0xf00d
    static const uint8_t kLegacy[4]    = {0x20, 0x0D, 0x20, 0xD4}; // brk #0x69
    NSData *uData = [NSData dataWithBytes:kUniversal length:4];
    NSData *lData = [NSData dataWithBytes:kLegacy length:4];
    if ([data rangeOfData:uData options:0 range:NSMakeRange(0, data.length)].location != NSNotFound) {
        return @"universal";
    }
    if ([data rangeOfData:lData options:0 range:NSMakeRange(0, data.length)].location != NSNotFound) {
        return @"legacy";
    }
    return @"";
}

+ (BOOL)sliceHasCodeSignature:(NSData *)slice is64Bit:(BOOL)is64Bit {
    NSUInteger headerSize = is64Bit ? 32 : 28;
    if (slice.length < headerSize) { return NO; }
    const uint8_t *bytes = slice.bytes;
    uint32_t ncmds = readLE32(bytes + 16);
    uint32_t sizeofcmds = readLE32(bytes + 20);
    NSUInteger pos = headerSize;
    NSUInteger end = MIN(slice.length, headerSize + sizeofcmds);
    for (uint32_t i = 0; i < ncmds && pos + 8 <= end; i++) {
        uint32_t cmd = readLE32(bytes + pos);
        uint32_t cmdsize = readLE32(bytes + pos + 4);
        if (cmdsize < 8 || pos + cmdsize > end) { break; }
        if (cmd == kLC_CODE_SIGNATURE) { return YES; }
        pos += cmdsize;
    }
    return NO;
}

+ (NSArray<PSMachOSliceInfo *> *)inspectSlicesInData:(NSData *)data {
    if (data.length < 28) { return @[]; }
    const uint8_t *bytes = data.bytes;
    uint32_t beMagic = readBE32(bytes);
    if (beMagic == kFAT_MAGIC) {
        uint32_t nfat = readBE32(bytes + 4);
        NSMutableArray<PSMachOSliceInfo *> *slices = [NSMutableArray array];
        for (uint32_t i = 0; i < nfat && 8 + (i + 1) * 20 <= data.length; i++) {
            const uint8_t *arch = bytes + 8 + i * 20;
            uint32_t cpuType = readBE32(arch);
            uint32_t cpuSub = readBE32(arch + 4);
            uint32_t off = readBE32(arch + 8);
            uint32_t size = readBE32(arch + 12);
            if ((uint64_t)off + size > data.length) { continue; }
            NSData *slice = [data subdataWithRange:NSMakeRange(off, size)];
            BOOL is64 = (cpuType & 0x01000000) != 0;
            [slices addObject:[[PSMachOSliceInfo alloc] initWithCPUType:cpuType
                                                             cpuSubtype:cpuSub
                                                                 offset:off
                                                                   size:size
                                                                is64Bit:is64
                                                       hasCodeSignature:[self sliceHasCodeSignature:slice is64Bit:is64]
                                                     detectedJITProfile:[self detectJITProfileInData:slice]]];
        }
        return slices;
    }
    uint32_t leMagic = readLE32(bytes);
    if (leMagic == kMH_MAGIC_64 || leMagic == kMH_MAGIC) {
        BOOL is64 = (leMagic == kMH_MAGIC_64);
        uint32_t cpuType = readLE32(bytes + 4);
        uint32_t cpuSub = readLE32(bytes + 8);
        return @[[[PSMachOSliceInfo alloc] initWithCPUType:cpuType
                                                cpuSubtype:cpuSub
                                                    offset:0
                                                      size:data.length
                                                   is64Bit:is64
                                          hasCodeSignature:[self sliceHasCodeSignature:data is64Bit:is64]
                                        detectedJITProfile:[self detectJITProfileInData:data]]];
    }
    return @[];
}

+ (nullable NSData *)buildCodeDirectoryForSlice:(NSData *)sliceData
                                     identifier:(NSString *)identifier
                                         teamID:(NSString *)teamID
                                infoPlistDigest:(nullable NSData *)infoPlistDigest
                                   reqDigest:(nullable NSData *)reqDigest
                               resourcesDigest:(nullable NSData *)resourcesDigest
                            entitlementsDigest:(nullable NSData *)entitlementsDigest
                         derEntitlementsDigest:(nullable NSData *)derEntitlementsDigest
                                          flags:(uint32_t)flags {
    NSData *identData = [identifier dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
    NSData *teamData = [teamID dataUsingEncoding:NSUTF8StringEncoding] ?: [NSData data];
    uint32_t codeLimit = (uint32_t)sliceData.length;
    uint32_t nCodeSlots = (codeLimit + kPageSize - 1) / kPageSize;
    uint32_t nSpecialSlots = 0;
    if (derEntitlementsDigest) { nSpecialSlots = 7; }
    else if (entitlementsDigest) { nSpecialSlots = 5; }
    else if (resourcesDigest) { nSpecialSlots = 3; }
    else if (reqDigest) { nSpecialSlots = 2; }
    else if (infoPlistDigest) { nSpecialSlots = 1; }

    // CodeDirectory v0x20400 fixed header = 88 bytes
    uint32_t headerSize = 88;
    uint32_t identOffset = headerSize;
    uint32_t teamOffset = identOffset + (uint32_t)identData.length + 1;
    uint32_t hashOffset = teamOffset + (teamData.length > 0 ? (uint32_t)teamData.length + 1 : 0) + (nSpecialSlots * CC_SHA256_DIGEST_LENGTH);
    uint32_t totalLen = hashOffset + (nCodeSlots * CC_SHA256_DIGEST_LENGTH);

    NSMutableData *cd = [NSMutableData dataWithCapacity:totalLen];
    writeBE32(cd, PSCSMagicCodeDirectory);
    writeBE32(cd, totalLen);
    writeBE32(cd, 0x00020400); // version
    writeBE32(cd, flags);
    writeBE32(cd, hashOffset);
    writeBE32(cd, identOffset);
    writeBE32(cd, nSpecialSlots);
    writeBE32(cd, nCodeSlots);
    writeBE32(cd, codeLimit);
    uint8_t hashMeta[4] = {CC_SHA256_DIGEST_LENGTH, 2 /* SHA-256 */, 0, kPageShift};
    [cd appendBytes:hashMeta length:4];
    writeBE32(cd, 0); // spare2
    writeBE32(cd, 0); // scatterOffset
    writeBE32(cd, teamData.length > 0 ? teamOffset : 0);
    writeBE32(cd, 0); // spare3
    writeBE64(cd, 0); // codeLimit64
    writeBE64(cd, 0); // execSegBase
    writeBE64(cd, 0); // execSegLimit
    writeBE64(cd, 0); // execSegFlags

    [cd appendData:identData];
    uint8_t nul = 0;
    [cd appendBytes:&nul length:1];
    if (teamData.length > 0) {
        [cd appendData:teamData];
        [cd appendBytes:&nul length:1];
    }

    uint8_t zeroHash[CC_SHA256_DIGEST_LENGTH] = {0};
    for (int slot = (int)nSpecialSlots; slot >= 1; slot--) {
        NSData *digest = nil;
        if (slot == 1) { digest = infoPlistDigest; }
        else if (slot == 2) { digest = reqDigest; }
        else if (slot == 3) { digest = resourcesDigest; }
        else if (slot == 5) { digest = entitlementsDigest; }
        else if (slot == 7) { digest = derEntitlementsDigest; }
        if (digest && digest.length == CC_SHA256_DIGEST_LENGTH) {
            [cd appendData:digest];
        } else {
            [cd appendBytes:zeroHash length:CC_SHA256_DIGEST_LENGTH];
        }
    }

    const uint8_t *raw = sliceData.bytes;
    for (uint32_t page = 0; page < nCodeSlots; page++) {
        uint32_t start = page * kPageSize;
        uint32_t len = MIN(kPageSize, codeLimit - start);
        uint8_t digest[CC_SHA256_DIGEST_LENGTH];
        CC_SHA256(raw + start, (CC_LONG)len, digest);
        [cd appendBytes:digest length:CC_SHA256_DIGEST_LENGTH];
    }
    return cd;
}

+ (NSData *)buildRequirementsBlobForIdentifier:(NSString *)identifier teamID:(nullable NSString *)teamID {
    NSMutableData *expr = [NSMutableData data];
    if (teamID.length > 0) {
        // opAnd(opIdent(identifier), opCertFieldGeneric(subject.OU, teamID))
        writeBE32(expr, 6); // opAnd
        writeBE32(expr, 2); // opIdent
        writeReqString(expr, identifier);
        writeBE32(expr, 14); // opCertField
        writeBE32(expr, 0);  // leaf cert
        writeReqString(expr, @"subject.OU");
        writeBE32(expr, 1);  // matchEqual
        writeReqString(expr, teamID);
    } else {
        writeBE32(expr, 2); // opIdent
        writeReqString(expr, identifier);
    }

    NSMutableData *req = [NSMutableData data];
    writeBE32(req, PSCSMagicRequirement);
    writeBE32(req, (uint32_t)(12 + expr.length));
    writeBE32(req, 1); // kind = kSecRequirementTypeExpr
    [req appendData:expr];

    NSMutableData *reqs = [NSMutableData data];
    writeBE32(reqs, PSCSMagicRequirements);
    writeBE32(reqs, (uint32_t)(20 + req.length));
    writeBE32(reqs, 1);  // count = 1
    writeBE32(reqs, 3);  // type = kSecDesignatedRequirementType
    writeBE32(reqs, 20); // offset
    [reqs appendData:req];
    return reqs;
}

+ (NSData *)buildSuperBlobWithSlots:(NSDictionary<NSNumber *, NSData *> *)slots {
    NSArray<NSNumber *> *sortedKeys = [slots.allKeys sortedArrayUsingSelector:@selector(compare:)];
    uint32_t count = (uint32_t)sortedKeys.count;
    uint32_t headerLen = 12 + count * 8;
    NSMutableData *index = [NSMutableData dataWithCapacity:count * 8];
    NSMutableData *body = [NSMutableData data];
    uint32_t offset = headerLen;
    for (NSNumber *key in sortedKeys) {
        NSData *blob = slots[key];
        writeBE32(index, key.unsignedIntValue);
        writeBE32(index, offset);
        [body appendData:blob];
        offset += (uint32_t)blob.length;
    }
    NSMutableData *superBlob = [NSMutableData dataWithCapacity:offset];
    writeBE32(superBlob, PSCSMagicEmbeddedSignature);
    writeBE32(superBlob, offset);
    writeBE32(superBlob, count);
    [superBlob appendData:index];
    [superBlob appendData:body];
    return superBlob;
}

+ (nullable NSData *)embedSuperBlob:(NSData *)superBlob intoThinMachO64:(NSData *)machOData error:(NSError **)error {
    if (machOData.length < 32 || readLE32(machOData.bytes) != kMH_MAGIC_64) {
        if (error) {
            *error = [NSError errorWithDomain:@"PolyStore.MachO" code:1
                                     userInfo:@{NSLocalizedDescriptionKey: @"Expected 64-bit thin Mach-O binary."}];
        }
        return nil;
    }
    NSMutableData *out = [machOData mutableCopy];
    const uint8_t *bytes = out.bytes;
    uint32_t ncmds = readLE32(bytes + 16);
    uint32_t sizeofcmds = readLE32(bytes + 20);
    NSUInteger pos = 32;
    NSUInteger end = MIN(out.length, 32 + sizeofcmds);
    NSInteger sigCmdPos = -1;
    uint32_t sigDataOff = 0;
    NSInteger linkeditPos = -1;

    for (uint32_t i = 0; i < ncmds && pos + 8 <= end; i++) {
        uint32_t cmd = readLE32(bytes + pos);
        uint32_t cmdsize = readLE32(bytes + pos + 4);
        if (cmdsize < 8 || pos + cmdsize > end) { break; }
        if (cmd == kLC_CODE_SIGNATURE && cmdsize >= 16) {
            sigCmdPos = (NSInteger)pos;
            sigDataOff = readLE32(bytes + pos + 8);
        } else if (cmd == kLC_SEGMENT_64 && cmdsize >= 72) {
            if (strncmp((const char *)(bytes + pos + 8), "__LINKEDIT", 10) == 0) {
                linkeditPos = (NSInteger)pos;
            }
        }
        pos += cmdsize;
    }

    if (sigCmdPos < 0) {
        if (error) {
            *error = [NSError errorWithDomain:@"PolyStore.MachO" code:2
                                     userInfo:@{NSLocalizedDescriptionKey: @"Mach-O binary has no LC_CODE_SIGNATURE slot to replace."}];
        }
        return nil;
    }

    uint32_t alignedOff = (sigDataOff + 15u) & ~15u;
    if (alignedOff > out.length) {
        alignedOff = (uint32_t)((out.length + 15u) & ~15u);
    }
    if (out.length < alignedOff) {
        [out increaseLengthBy:alignedOff - out.length];
    } else {
        out.length = alignedOff;
    }
    [out appendData:superBlob];
    writeLE32At(out, (NSUInteger)sigCmdPos + 8, alignedOff);
    writeLE32At(out, (NSUInteger)sigCmdPos + 12, (uint32_t)superBlob.length);

    if (linkeditPos >= 0) {
        uint64_t fileoff = readLE64(out.bytes + linkeditPos + 40);
        uint64_t newFileSize = (uint64_t)out.length - fileoff;
        uint64_t newVMSize = ((newFileSize + 0x3FFFULL) & ~0x3FFFULL);
        writeLE64At(out, (NSUInteger)linkeditPos + 32, newVMSize);
        writeLE64At(out, (NSUInteger)linkeditPos + 48, newFileSize);
    }
    return out;
}

@end
