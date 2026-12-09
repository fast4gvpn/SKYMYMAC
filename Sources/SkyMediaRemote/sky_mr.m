#import <Foundation/Foundation.h>
#import <dlfcn.h>

void sky_print_now_playing(void) {
    void *h = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_LAZY);
    if (!h) { printf("{}\n"); return; }
    void (*getInfo)(dispatch_queue_t, void (^)(NSDictionary *)) = dlsym(h, "MRMediaRemoteGetNowPlayingInfo");
    if (!getInfo) { printf("{}\n"); return; }

    __block NSDictionary *captured = nil;
    dispatch_semaphore_t sem = dispatch_semaphore_create(0);
    getInfo(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(NSDictionary *info) {
        captured = [info copy];
        dispatch_semaphore_signal(sem);
    });
    dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 1200 * NSEC_PER_MSEC));

    NSString *title = captured[@"kMRMediaRemoteNowPlayingInfoTitle"];
    if (![title isKindOfClass:[NSString class]] || title.length == 0) {
        printf("{}\n");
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
        out[@"artworkBase64"] = [art base64EncodedStringWithOptions:0];
    }

    NSData *json = [NSJSONSerialization dataWithJSONObject:out options:0 error:nil];
    if (json) {
        fwrite(json.bytes, 1, json.length, stdout);
        printf("\n");
    } else {
        printf("{}\n");
    }
}
