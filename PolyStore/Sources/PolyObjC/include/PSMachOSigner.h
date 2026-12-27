#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

FOUNDATION_EXPORT const uint32_t PSCSMagicRequirement;
FOUNDATION_EXPORT const uint32_t PSCSMagicRequirements;
FOUNDATION_EXPORT const uint32_t PSCSMagicCodeDirectory;
FOUNDATION_EXPORT const uint32_t PSCSMagicEmbeddedSignature;
FOUNDATION_EXPORT const uint32_t PSCSMagicEntitlements;
FOUNDATION_EXPORT const uint32_t PSCSMagicDEREntitlements;
FOUNDATION_EXPORT const uint32_t PSCSMagicBlobWrapper;

@interface PSMachOSliceInfo : NSObject
@property (nonatomic, readonly) uint32_t cpuType;
@property (nonatomic, readonly) uint32_t cpuSubtype;
@property (nonatomic, readonly) uint64_t offset;
@property (nonatomic, readonly) uint64_t size;
@property (nonatomic, readonly) BOOL is64Bit;
@property (nonatomic, readonly) BOOL hasCodeSignature;
@property (nonatomic, readonly) NSString *detectedJITProfile;
- (instancetype)initWithCPUType:(uint32_t)cpuType
                     cpuSubtype:(uint32_t)cpuSubtype
                         offset:(uint64_t)offset
                           size:(uint64_t)size
                        is64Bit:(BOOL)is64Bit
               hasCodeSignature:(BOOL)hasCodeSignature
             detectedJITProfile:(NSString *)detectedJITProfile;
@end

@interface PSMachOSigner : NSObject

/// Checks whether the given data begins with a thin or fat Mach-O magic.
+ (BOOL)isMachOData:(NSData *)data;

/// Inspects slices inside a thin or fat Mach-O binary, including embedded JIT instruction hints.
+ (NSArray<PSMachOSliceInfo *> *)inspectSlicesInData:(NSData *)data;

/// Builds a CodeDirectory v0x20400 (SHA-256, 16 KiB pages) for a thin 64-bit Mach-O slice.
+ (nullable NSData *)buildCodeDirectoryForSlice:(NSData *)sliceData
                                     identifier:(NSString *)identifier
                                         teamID:(NSString *)teamID
                                infoPlistDigest:(nullable NSData *)infoPlistDigest
                                   reqDigest:(nullable NSData *)reqDigest
                               resourcesDigest:(nullable NSData *)resourcesDigest
                            entitlementsDigest:(nullable NSData *)entitlementsDigest
                         derEntitlementsDigest:(nullable NSData *)derEntitlementsDigest
                                          flags:(uint32_t)flags;

/// Builds a minimal Apple designated requirement blob matching identifier and optional certificate OU (teamID).
+ (NSData *)buildRequirementsBlobForIdentifier:(NSString *)identifier teamID:(nullable NSString *)teamID;

/// Wraps slots [(slotType, blobData)] into an embedded SuperBlob (0xFADE0CC0).
+ (NSData *)buildSuperBlobWithSlots:(NSDictionary<NSNumber *, NSData *> *)slots;

/// Computes SHA-256 digest of data.
+ (NSData *)sha256:(NSData *)data;

/// Computes the 20-byte truncated SHA-256 cdhash for a CodeDirectory blob.
+ (NSData *)cdhashForCodeDirectory:(NSData *)codeDirectory;

/// Detects JIT script requirement ("universal", "legacy", or "") from arm64 brk instructions in a binary.
+ (NSString *)detectJITProfileInData:(NSData *)data;

/// Replaces or inspects existing embedded LC_CODE_SIGNATURE on a thin 64-bit Mach-O file with a new SuperBlob.
+ (nullable NSData *)embedSuperBlob:(NSData *)superBlob intoThinMachO64:(NSData *)machOData error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
