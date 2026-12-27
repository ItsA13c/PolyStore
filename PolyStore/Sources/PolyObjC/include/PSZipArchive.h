#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface PSZipEntryInfo : NSObject
@property (nonatomic, readonly) NSString *name;
@property (nonatomic, readonly) uint64_t uncompressedSize;
@property (nonatomic, readonly) uint64_t compressedSize;
@property (nonatomic, readonly) uint16_t posixMode;
@property (nonatomic, readonly) BOOL isDirectory;
- (instancetype)initWithName:(NSString *)name
            uncompressedSize:(uint64_t)uncompressedSize
              compressedSize:(uint64_t)compressedSize
                   posixMode:(uint16_t)posixMode
                 isDirectory:(BOOL)isDirectory;
@end

@interface PSZipArchive : NSObject

/// Lists central directory entries without extracting.
+ (nullable NSArray<PSZipEntryInfo *> *)listEntriesAtURL:(NSURL *)zipURL error:(NSError **)error;

/// Extracts a single entry into memory by exact path.
+ (nullable NSData *)readEntryNamed:(NSString *)entryName fromURL:(NSURL *)zipURL error:(NSError **)error;

/// Extracts entire archive to destinationURL, preserving POSIX permissions and blocking path traversal.
+ (BOOL)extractArchiveAtURL:(NSURL *)zipURL toDirectory:(NSURL *)destinationURL error:(NSError **)error;

/// Creates a ZIP archive from sourceDirectory into outputURL using zlib deflate (stored for tiny/media files).
+ (BOOL)createArchiveFromDirectory:(NSURL *)sourceDirectory toURL:(NSURL *)outputURL error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
