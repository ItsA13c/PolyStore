#import "PSZipArchive.h"
#include <sys/stat.h>
#include <zlib.h>

static uint16_t readLE16(const uint8_t *p) {
    return (uint16_t)p[0] | ((uint16_t)p[1] << 8);
}

static uint32_t readLE32(const uint8_t *p) {
    return (uint32_t)p[0] | ((uint32_t)p[1] << 8) | ((uint32_t)p[2] << 16) | ((uint32_t)p[3] << 24);
}

static void writeLE16(NSMutableData *d, uint16_t v) {
    uint8_t b[2] = {(uint8_t)(v & 0xFF), (uint8_t)((v >> 8) & 0xFF)};
    [d appendBytes:b length:2];
}

static void writeLE32(NSMutableData *d, uint32_t v) {
    uint8_t b[4] = {(uint8_t)(v & 0xFF), (uint8_t)((v >> 8) & 0xFF),
                    (uint8_t)((v >> 16) & 0xFF), (uint8_t)((v >> 24) & 0xFF)};
    [d appendBytes:b length:4];
}

static NSError *zipError(NSInteger code, NSString *msg) {
    return [NSError errorWithDomain:@"PolyStore.Zip" code:code userInfo:@{NSLocalizedDescriptionKey: msg}];
}

@implementation PSZipEntryInfo

- (instancetype)initWithName:(NSString *)name
            uncompressedSize:(uint64_t)uncompressedSize
              compressedSize:(uint64_t)compressedSize
                   posixMode:(uint16_t)posixMode
                 isDirectory:(BOOL)isDirectory {
    if ((self = [super init])) {
        _name = [name copy];
        _uncompressedSize = uncompressedSize;
        _compressedSize = compressedSize;
        _posixMode = posixMode;
        _isDirectory = isDirectory;
    }
    return self;
}

@end

@interface PSZipInternalEntry : NSObject
@property (nonatomic, strong) PSZipEntryInfo *info;
@property (nonatomic) uint16_t method;
@property (nonatomic) uint32_t crc32;
@property (nonatomic) uint64_t localHeaderOffset;
@end

@implementation PSZipInternalEntry
@end

@implementation PSZipArchive

+ (nullable NSArray<PSZipInternalEntry *> *)parseCentralDirectoryFromData:(NSData *)data error:(NSError **)error {
    if (data.length < 22) {
        if (error) { *error = zipError(1, @"ZIP file is too small."); }
        return nil;
    }
    const uint8_t *bytes = data.bytes;
    NSUInteger minPos = data.length > 65557 ? data.length - 65557 : 0;
    NSInteger eocdOffset = -1;
    for (NSInteger i = (NSInteger)data.length - 22; i >= (NSInteger)minPos; i--) {
        if (readLE32(bytes + i) == 0x06054B50) {
            eocdOffset = i;
            break;
        }
    }
    if (eocdOffset < 0) {
        if (error) { *error = zipError(2, @"ZIP end-of-central-directory record not found."); }
        return nil;
    }
    uint16_t count = readLE16(bytes + eocdOffset + 10);
    uint32_t cdOffset = readLE32(bytes + eocdOffset + 16);
    if (cdOffset >= data.length) {
        if (error) { *error = zipError(3, @"ZIP central directory offset out of bounds."); }
        return nil;
    }

    NSMutableArray<PSZipInternalEntry *> *entries = [NSMutableArray arrayWithCapacity:count];
    NSUInteger pos = cdOffset;
    for (uint16_t i = 0; i < count; i++) {
        if (pos + 46 > data.length || readLE32(bytes + pos) != 0x02014B50) {
            if (error) { *error = zipError(4, @"Malformed ZIP central directory entry."); }
            return nil;
        }
        uint16_t versionMadeBy = readLE16(bytes + pos + 4);
        uint16_t method = readLE16(bytes + pos + 10);
        uint32_t crc = readLE32(bytes + pos + 16);
        uint32_t compSize = readLE32(bytes + pos + 20);
        uint32_t uncompSize = readLE32(bytes + pos + 24);
        uint16_t nameLen = readLE16(bytes + pos + 28);
        uint16_t extraLen = readLE16(bytes + pos + 30);
        uint16_t commentLen = readLE16(bytes + pos + 32);
        uint32_t extAttr = readLE32(bytes + pos + 38);
        uint32_t localOff = readLE32(bytes + pos + 42);
        if (pos + 46 + nameLen + extraLen + commentLen > data.length) {
            if (error) { *error = zipError(5, @"Truncated ZIP entry metadata."); }
            return nil;
        }
        NSData *nameData = [data subdataWithRange:NSMakeRange(pos + 46, nameLen)];
        NSString *name = [[NSString alloc] initWithData:nameData encoding:NSUTF8StringEncoding] ?: @"";
        uint16_t mode = 0;
        if ((versionMadeBy >> 8) == 3) {
            mode = (uint16_t)((extAttr >> 16) & 0xFFFF);
        }
        BOOL isDir = [name hasSuffix:@"/"] || ((mode & S_IFMT) == S_IFDIR);
        PSZipInternalEntry *entry = [[PSZipInternalEntry alloc] init];
        entry.info = [[PSZipEntryInfo alloc] initWithName:name
                                         uncompressedSize:uncompSize
                                           compressedSize:compSize
                                                posixMode:mode
                                              isDirectory:isDir];
        entry.method = method;
        entry.crc32 = crc;
        entry.localHeaderOffset = localOff;
        [entries addObject:entry];
        pos += 46 + nameLen + extraLen + commentLen;
    }
    return entries;
}

+ (nullable NSData *)extractEntry:(PSZipInternalEntry *)entry fromData:(NSData *)data error:(NSError **)error {
    const uint8_t *bytes = data.bytes;
    NSUInteger lfh = (NSUInteger)entry.localHeaderOffset;
    if (lfh + 30 > data.length || readLE32(bytes + lfh) != 0x04034B50) {
        if (error) { *error = zipError(6, @"Invalid local file header."); }
        return nil;
    }
    uint16_t nameLen = readLE16(bytes + lfh + 26);
    uint16_t extraLen = readLE16(bytes + lfh + 28);
    NSUInteger payloadOffset = lfh + 30 + nameLen + extraLen;
    if (payloadOffset + entry.info.compressedSize > data.length) {
        if (error) { *error = zipError(7, @"Truncated ZIP entry payload."); }
        return nil;
    }
    const uint8_t *payload = bytes + payloadOffset;
    if (entry.method == 0) {
        return [NSData dataWithBytes:payload length:(NSUInteger)entry.info.compressedSize];
    }
    if (entry.method == 8) {
        z_stream stream;
        memset(&stream, 0, sizeof(stream));
        stream.next_in = (Bytef *)payload;
        stream.avail_in = (uInt)entry.info.compressedSize;
        if (inflateInit2(&stream, -MAX_WBITS) != Z_OK) {
            if (error) { *error = zipError(8, @"Failed to initialize zlib inflater."); }
            return nil;
        }
        NSMutableData *out = [NSMutableData dataWithLength:(NSUInteger)MAX(entry.info.uncompressedSize, 64)];
        int status = Z_OK;
        while (status == Z_OK) {
            if (stream.total_out >= out.length) {
                [out increaseLengthBy:MAX(out.length / 2, 4096)];
            }
            stream.next_out = (Bytef *)out.mutableBytes + stream.total_out;
            stream.avail_out = (uInt)(out.length - stream.total_out);
            status = inflate(&stream, Z_NO_FLUSH);
        }
        inflateEnd(&stream);
        if (status != Z_STREAM_END) {
            if (error) { *error = zipError(9, @"Failed to decompress ZIP entry."); }
            return nil;
        }
        out.length = stream.total_out;
        return out;
    }
    if (error) { *error = zipError(10, [NSString stringWithFormat:@"Unsupported ZIP method: %u", entry.method]); }
    return nil;
}

+ (nullable NSArray<PSZipEntryInfo *> *)listEntriesAtURL:(NSURL *)zipURL error:(NSError **)error {
    NSData *data = [NSData dataWithContentsOfURL:zipURL options:NSDataReadingMappedIfSafe error:error];
    if (!data) { return nil; }
    NSArray<PSZipInternalEntry *> *entries = [self parseCentralDirectoryFromData:data error:error];
    if (!entries) { return nil; }
    NSMutableArray<PSZipEntryInfo *> *infos = [NSMutableArray arrayWithCapacity:entries.count];
    for (PSZipInternalEntry *e in entries) {
        [infos addObject:e.info];
    }
    return infos;
}

+ (nullable NSData *)readEntryNamed:(NSString *)entryName fromURL:(NSURL *)zipURL error:(NSError **)error {
    NSData *data = [NSData dataWithContentsOfURL:zipURL options:NSDataReadingMappedIfSafe error:error];
    if (!data) { return nil; }
    NSArray<PSZipInternalEntry *> *entries = [self parseCentralDirectoryFromData:data error:error];
    if (!entries) { return nil; }
    for (PSZipInternalEntry *e in entries) {
        if ([e.info.name isEqualToString:entryName]) {
            return [self extractEntry:e fromData:data error:error];
        }
    }
    if (error) { *error = zipError(11, [NSString stringWithFormat:@"Entry not found: %@", entryName]); }
    return nil;
}

+ (BOOL)extractArchiveAtURL:(NSURL *)zipURL toDirectory:(NSURL *)destinationURL error:(NSError **)error {
    NSData *data = [NSData dataWithContentsOfURL:zipURL options:NSDataReadingMappedIfSafe error:error];
    if (!data) { return NO; }
    NSArray<PSZipInternalEntry *> *entries = [self parseCentralDirectoryFromData:data error:error];
    if (!entries) { return NO; }

    NSFileManager *fm = [NSFileManager defaultManager];
    if (![fm createDirectoryAtURL:destinationURL withIntermediateDirectories:YES attributes:nil error:error]) {
        return NO;
    }
    NSString *destRoot = destinationURL.URLByStandardizingPath.path;
    for (PSZipInternalEntry *e in entries) {
        if (e.info.name.length == 0 || [e.info.name hasPrefix:@"/"]) { continue; }
        NSURL *targetURL = [[destinationURL URLByAppendingPathComponent:e.info.name] URLByStandardizingPath];
        NSString *targetPath = targetURL.path;
        if (![targetPath isEqualToString:destRoot] && ![targetPath hasPrefix:[destRoot stringByAppendingString:@"/"]]) {
            if (error) { *error = zipError(12, @"Unsafe path inside ZIP archive."); }
            return NO;
        }
        if (e.info.isDirectory) {
            if (![fm createDirectoryAtURL:targetURL withIntermediateDirectories:YES attributes:nil error:error]) {
                return NO;
            }
            continue;
        }
        NSURL *parent = [targetURL URLByDeletingLastPathComponent];
        if (![fm createDirectoryAtURL:parent withIntermediateDirectories:YES attributes:nil error:error]) {
            return NO;
        }
        NSData *payload = [self extractEntry:e fromData:data error:error];
        if (!payload) { return NO; }
        if (![payload writeToURL:targetURL options:NSDataWritingAtomic error:error]) {
            return NO;
        }
        uint16_t perm = e.info.posixMode & 0777;
        if (perm != 0) {
            chmod(targetPath.fileSystemRepresentation, perm);
        }
    }
    return YES;
}

+ (nullable NSData *)deflateData:(NSData *)input {
    z_stream stream;
    memset(&stream, 0, sizeof(stream));
    if (deflateInit2(&stream, Z_DEFAULT_COMPRESSION, Z_DEFLATED, -MAX_WBITS, 8, Z_DEFAULT_STRATEGY) != Z_OK) {
        return nil;
    }
    NSMutableData *out = [NSMutableData dataWithLength:MAX((NSUInteger)deflateBound(&stream, input.length), 64)];
    stream.next_in = (Bytef *)input.bytes;
    stream.avail_in = (uInt)input.length;
    stream.next_out = (Bytef *)out.mutableBytes;
    stream.avail_out = (uInt)out.length;
    int status = deflate(&stream, Z_FINISH);
    deflateEnd(&stream);
    if (status != Z_STREAM_END) { return nil; }
    out.length = stream.total_out;
    return out;
}

+ (BOOL)createArchiveFromDirectory:(NSURL *)sourceDirectory toURL:(NSURL *)outputURL error:(NSError **)error {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *rootPath = sourceDirectory.URLByStandardizingPath.path;
    NSDirectoryEnumerator<NSURL *> *enumerator = [fm enumeratorAtURL:sourceDirectory
                                          includingPropertiesForKeys:@[NSURLIsDirectoryKey]
                                                             options:0
                                                        errorHandler:nil];
    if (!enumerator) {
        if (error) { *error = zipError(13, @"Could not enumerate source directory."); }
        return NO;
    }

    NSMutableData *archive = [NSMutableData data];
    NSMutableData *central = [NSMutableData data];
    uint16_t entryCount = 0;

    for (NSURL *itemURL in enumerator) {
        NSNumber *isDirNum = nil;
        [itemURL getResourceValue:&isDirNum forKey:NSURLIsDirectoryKey error:nil];
        BOOL isDir = isDirNum.boolValue;
        NSString *itemPath = itemURL.URLByStandardizingPath.path;
        if (![itemPath hasPrefix:[rootPath stringByAppendingString:@"/"]]) { continue; }
        NSString *rel = [itemPath substringFromIndex:rootPath.length + 1];
        if (isDir) { rel = [rel stringByAppendingString:@"/"]; }
        NSData *nameData = [rel dataUsingEncoding:NSUTF8StringEncoding];
        if (!nameData) { continue; }

        struct stat st = {0};
        stat(itemPath.fileSystemRepresentation, &st);
        uint32_t extAttr = ((uint32_t)st.st_mode) << 16;

        NSData *raw = isDir ? [NSData data] : ([NSData dataWithContentsOfURL:itemURL] ?: [NSData data]);
        uLong crc = crc32(0L, Z_NULL, 0);
        if (raw.length > 0) {
            crc = crc32(crc, raw.bytes, (uInt)raw.length);
        }
        uint16_t method = 0;
        NSData *payload = raw;
        if (!isDir && raw.length > 64) {
            NSData *compressed = [self deflateData:raw];
            if (compressed && compressed.length < raw.length) {
                method = 8;
                payload = compressed;
            }
        }

        uint32_t localOffset = (uint32_t)archive.length;
        // Local file header
        writeLE32(archive, 0x04034B50);
        writeLE16(archive, 20);
        writeLE16(archive, 0x0800); // UTF-8
        writeLE16(archive, method);
        writeLE16(archive, 0);
        writeLE16(archive, 0);
        writeLE32(archive, (uint32_t)crc);
        writeLE32(archive, (uint32_t)payload.length);
        writeLE32(archive, (uint32_t)raw.length);
        writeLE16(archive, (uint16_t)nameData.length);
        writeLE16(archive, 0);
        [archive appendData:nameData];
        [archive appendData:payload];

        // Central directory header
        writeLE32(central, 0x02014B50);
        writeLE16(central, 0x031E); // Unix + v3.0
        writeLE16(central, 20);
        writeLE16(central, 0x0800);
        writeLE16(central, method);
        writeLE16(central, 0);
        writeLE16(central, 0);
        writeLE32(central, (uint32_t)crc);
        writeLE32(central, (uint32_t)payload.length);
        writeLE32(central, (uint32_t)raw.length);
        writeLE16(central, (uint16_t)nameData.length);
        writeLE16(central, 0);
        writeLE16(central, 0);
        writeLE16(central, 0);
        writeLE16(central, 0);
        writeLE32(central, extAttr);
        writeLE32(central, localOffset);
        [central appendData:nameData];
        entryCount++;
    }

    uint32_t cdOffset = (uint32_t)archive.length;
    [archive appendData:central];
    // End of central directory record
    writeLE32(archive, 0x06054B50);
    writeLE16(archive, 0);
    writeLE16(archive, 0);
    writeLE16(archive, entryCount);
    writeLE16(archive, entryCount);
    writeLE32(archive, (uint32_t)central.length);
    writeLE32(archive, cdOffset);
    writeLE16(archive, 0);

    return [archive writeToURL:outputURL options:NSDataWritingAtomic error:error];
}

@end
