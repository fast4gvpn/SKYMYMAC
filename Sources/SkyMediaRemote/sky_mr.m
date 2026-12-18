#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <ImageIO/ImageIO.h>
#import <dlfcn.h>
#import <unistd.h>

static NSData *compress_artwork_thumbnail(NSData *rawData) {
    if (!rawData || rawData.length == 0) return nil;
    if (rawData.length <= 48 * 1024) return rawData;
    CGImageSourceRef src = CGImageSourceCreateWithData((__bridge CFDataRef)rawData, NULL);
    if (!src) return (rawData.length <= 128 * 1024) ? rawData : nil;
    NSDictionary *thumbOpts = @{
        (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
        (id)kCGImageSourceThumbnailMaxPixelSize: @256,
        (id)kCGImageSourceCreateThumbnailWithTransform: @YES
    };
    CGImageRef thumb = CGImageSourceCreateThumbnailAtIndex(src, 0, (__bridge CFDictionaryRef)thumbOpts);
    CFRelease(src);
    if (!thumb) return (rawData.length <= 128 * 1024) ? rawData : nil;

    NSMutableData *jpegOut = [NSMutableData data];
    CGImageDestinationRef dst = CGImageDestinationCreateWithData((__bridge CFMutableDataRef)jpegOut, CFSTR("public.jpeg"), 1, NULL);
    if (dst) {
        NSDictionary *encOpts = @{ (id)kCGImageDestinationLossyCompressionQuality: @0.72 };
        CGImageDestinationAddImage(dst, thumb, (__bridge CFDictionaryRef)encOpts);
        CGImageDestinationFinalize(dst);
        CFRelease(dst);
    }
    CGImageRelease(thumb);
    if (jpegOut.length > 0 && jpegOut.length <= 128 * 1024) return jpegOut;
    return nil;
}

static void emit_now_playing_json(void *mrHandle) {
    if (!mrHandle) { printf("{}\n"); fflush(stdout); return; }
    void (*getInfo)(dispatch_queue_t, void (^)(NSDictionary *)) = dlsym(mrHandle, "MRMediaRemoteGetNowPlayingInfo");
    if (!getInfo) { printf("{}\n"); fflush(stdout); return; }

    __block NSDictionary *captured = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    getInfo(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(NSDictionary *info) {
        captured = [info copy];
        dispatch_semaphore_signal(sem);
    });
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 900 * NSEC_PER_MSEC));

    NSString *title = captured[@"kMRMediaRemoteNowPlayingInfoTitle"];
    if (![title isKindOfClass:[NSString class]] || title.length == 0) {
        printf("{}\n");
        fflush(stdout);
        return;
    }

    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    out[@"title"] = title;
    if ([captured[@"kMRMediaRemoteNowPlayingInfoArtist"] isKindOfClass:[NSString class]])
        out[@"artist"] = captured[@"kMRMediaRemoteNowPlayingInfoArtist"];
    if ([captured[@"kMRMediaRemoteNowPlayingInfoAlbum"] isKindOfClass:[NSString class]])
        out[@"album"] = captured[@"kMRMediaRemoteNowPlayingInfoAlbum"];
    if ([captured[@"kMRMediaRemoteNowPlayingInfoDuration"] isKindOfClass:[NSNumber class]])
        out[@"duration"] = captured[@"kMRMediaRemoteNowPlayingInfoDuration"];
    if ([captured[@"kMRMediaRemoteNowPlayingInfoElapsedTime"] isKindOfClass:[NSNumber class]])
        out[@"elapsed"] = captured[@"kMRMediaRemoteNowPlayingInfoElapsedTime"];
    if ([captured[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"] isKindOfClass:[NSNumber class]])
        out[@"rate"] = captured[@"kMRMediaRemoteNowPlayingInfoPlaybackRate"];
    if ([captured[@"kMRMediaRemoteNowPlayingInfoTimestamp"] isKindOfClass:[NSDate class]])
        out[@"timestamp"] = @([(NSDate *)captured[@"kMRMediaRemoteNowPlayingInfoTimestamp"] timeIntervalSince1970]);

    NSData *art = captured[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
    if ([art isKindOfClass:[NSData class]] && art.length > 0) {
        NSData *compact = compress_artwork_thumbnail(art);
        if (compact.length > 0) {
            out[@"artworkBase64"] = [compact base64EncodedStringWithOptions:0];
        }
    }

    NSData *json = [NSJSONSerialization dataWithJSONObject:out options:0 error:nil];
    if (json) {
        fwrite(json.bytes, 1, json.length, stdout);
        printf("\n");
    } else {
        printf("{}\n");
    }
    fflush(stdout);
}

void sky_print_now_playing(void) {
    void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    emit_now_playing_json(h);
}

void sky_stream_now_playing(void) {
    @autoreleasepool {
        void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
        if (!h) { printf("{}\n"); fflush(stdout); return; }

        void (*regNotifs)(dispatch_queue_t) = dlsym(h, "MRMediaRemoteRegisterForNowPlayingNotifications");
        if (regNotifs) {
            regNotifs(dispatch_get_main_queue());
        }

        // Initial snapshot immediately
        emit_now_playing_json(h);

        __block dispatch_block_t pendingEmit = nil;
        dispatch_queue_t emitQueue = dispatch_queue_create("com.skymymac.mr.emit", DISPATCH_QUEUE_SERIAL);

        void (^scheduleEmit)(void) = ^{
            dispatch_async(emitQueue, ^{
                if (pendingEmit) {
                    dispatch_block_cancel(pendingEmit);
                }
                dispatch_block_t block = dispatch_block_create(0, ^{
                    emit_now_playing_json(h);
                });
                pendingEmit = block;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 45 * NSEC_PER_MSEC), emitQueue, block);
            });
        };

        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        NSArray<NSString *> *mrNames = @[
            @"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
            @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
            @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
            @"kMRMediaRemoteNowPlayingPlaybackQueueChangedNotification"
        ];
        for (NSString *name in mrNames) {
            [nc addObserverForName:name object:nil queue:nil usingBlock:^(__unused NSNotification *n) {
                scheduleEmit();
            }];
        }

        NSDistributedNotificationCenter *dnc = [NSDistributedNotificationCenter defaultCenter];
        for (NSString *name in @[@"com.spotify.client.PlaybackStateChanged", @"com.apple.Music.playerInfo"]) {
            [dnc addObserverForName:name object:nil queue:nil usingBlock:^(__unused NSNotification *n) {
                scheduleEmit();
            }];
        }

        // Exit cleanly if parent SkyMyMac process exits or crashes (prevents orphan perl processes)
        pid_t parentPid = getppid();
        if (parentPid > 1) {
            dispatch_source_t parentWatch = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, (uintptr_t)parentPid, DISPATCH_PROC_EXIT, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
            if (parentWatch) {
                dispatch_source_set_event_handler(parentWatch, ^{
                    _exit(0);
                });
                dispatch_resume(parentWatch);
            }
        }

        CFRunLoopRun();
    }
}
