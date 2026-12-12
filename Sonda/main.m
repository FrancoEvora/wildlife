#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <Network/Network.h>
#import <arpa/inet.h>
#import <poll.h>
#import <unistd.h>
#import <errno.h>

static uint16_t checksum(const uint8_t *p, size_t length) {
    uint32_t sum = 0;
    for (size_t i = 0; i < length; i += 2) sum += (p[i] << 8) | p[i+1];
    while (sum >> 16) sum = (sum & 65535) + (sum >> 16);
    return (uint16_t)~sum;
}

static id probe(NSData *destination, unsigned index, int number, int *error) {
    const struct sockaddr *addr = destination.bytes;
    BOOL v4 = addr->sa_family == AF_INET;
    int fd = socket(addr->sa_family, SOCK_DGRAM, v4 ? IPPROTO_ICMP : IPPROTO_ICMPV6);
    if (fd < 0) { *error = errno; return NSNull.null; }
    id result = NSNull.null;
    if (setsockopt(fd, v4 ? IPPROTO_IP : IPPROTO_IPV6, v4 ? IP_BOUND_IF : IPV6_BOUND_IF,
                   &index, sizeof(index)) < 0) {
        *error = errno;
        close(fd);
        return result;
    }
    uint8_t packet[24] = {0};
    packet[0] = v4 ? 8 : 128;
    arc4random_buf(packet + 4, 2);
    packet[7] = number + 1;
    arc4random_buf(packet + 8, 16);
    if (v4) {
        uint16_t sum = checksum(packet, sizeof(packet));
        packet[2] = sum >> 8;
        packet[3] = sum & 255;
    }
    uint64_t start = clock_gettime_nsec_np(CLOCK_MONOTONIC);
    if (sendto(fd, packet, sizeof(packet), 0, addr, addr->sa_len) != sizeof(packet)) {
        *error = errno;
        close(fd);
        return result;
    }
    struct pollfd wait = {fd, POLLIN, 0};
    for (;;) {
        double left = 1000 - (clock_gettime_nsec_np(CLOCK_MONOTONIC) - start) / 1e6;
        if (left <= 0) break;
        int ready = poll(&wait, 1, (int)ceil(left));
        if (ready < 0 && errno == EINTR) continue;
        if (ready < 0) { *error = errno; break; }
        if (!ready || !(wait.revents & POLLIN)) break;
        uint8_t buf[2048];
        struct sockaddr_storage source = {0};
        socklen_t len = sizeof(source);
        ssize_t n = recvfrom(fd, buf, sizeof(buf), MSG_DONTWAIT, (struct sockaddr *)&source, &len);
        if (n < 0 && (errno == EAGAIN || errno == EINTR)) continue;
        if (n < 0) { *error = errno; break; }
        if (n < 24 || source.ss_family != addr->sa_family) continue;
        int ip = v4 ? 4 : 8;
        if (memcmp((uint8_t *)&source + ip, (const uint8_t *)addr + ip, v4 ? 4 : 16)) continue;
        int h = 0;
        if (v4 && (buf[0] >> 4) == 4) h = (buf[0] & 15) * 4;
        if (!v4 && (buf[0] >> 4) == 6) h = 40;
        if (n >= h+24 && buf[h] == (v4 ? 0 : 129) && !buf[h+1] &&
            !memcmp(buf+h+6, packet+6, 18)) {
            result = @((clock_gettime_nsec_np(CLOCK_MONOTONIC) - start) / 1e6);
            break;
        }
    }
    close(fd);
    return result;
}

@interface SondaAppDelegate : UIResponder <UIApplicationDelegate>
@end
@implementation SondaAppDelegate
- (BOOL)application:(UIApplication *)app didFinishLaunchingWithOptions:(NSDictionary *)options {
    return YES;
}
@end

@interface SondaSceneDelegate : UIResponder <UIWindowSceneDelegate, WKScriptMessageHandler, WKNavigationDelegate>
@property(nonatomic,strong) UIWindow *window;
@property(nonatomic,strong) WKWebView *web;
@property(nonatomic,strong) nw_path_monitor_t monitor;
@property(nonatomic,copy) NSData *gateway;
@property(nonatomic,copy) NSString *router;
@property(nonatomic,copy) NSString *status;
@property(nonatomic,copy) NSString *failure;
@property(nonatomic,strong) NSMutableArray *points;
@property(nonatomic) unsigned index;
@property(nonatomic) int wifi;
@property(nonatomic) NSInteger sequence;
@end

@implementation SondaSceneDelegate
- (void)scene:(UIScene *)scene willConnectToSession:(UISceneSession *)session options:(UISceneConnectionOptions *)options {
    self.wifi = -1;
    self.points = [NSMutableArray array];
    self.status = @"idle";
    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    UIViewController *vc = [UIViewController new];
    self.window.rootViewController = vc;
    self.window.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    WKWebViewConfiguration *configuration = [WKWebViewConfiguration new];
    [configuration.userContentController addScriptMessageHandler:self name:@"meter"];
    self.web = [[WKWebView alloc] initWithFrame:CGRectZero configuration:configuration];
    self.web.navigationDelegate = self;
    self.web.opaque = NO;
    self.web.backgroundColor = UIColor.blackColor;
    self.web.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    vc.view = self.web;
    [self.window makeKeyAndVisible];
    [self loadPage];
}
- (void)loadPage {
    NSURL *page = [NSBundle.mainBundle URLForResource:@"index" withExtension:@"html"];
    if (page) [self.web loadFileURL:page allowingReadAccessToURL:page.URLByDeletingLastPathComponent];
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)webView {
    [self loadPage];
}
- (void)sceneDidDisconnect:(UIScene *)scene {
    self.sequence++;
    if (self.monitor) nw_path_monitor_cancel(self.monitor);
    self.monitor = nil;
    [self.web.configuration.userContentController removeScriptMessageHandlerForName:@"meter"];
    self.web = nil;
    self.window = nil;
}
- (void)sceneDidEnterBackground:(UIScene *)scene {
    if ([self.status isEqual:@"running"]) [self reset:@"paused"];
}
- (void)notify {
    NSDictionary *state = @{@"wifi":@(self.wifi), @"router":self.router ?: @"",
        @"status":self.status, @"error":self.failure ?: @"", @"seq":@(self.sequence), @"points":self.points};
    NSData *json = [NSJSONSerialization dataWithJSONObject:state options:0 error:nil];
    NSString *data = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
    [self.web evaluateJavaScript:[NSString stringWithFormat:@"window.sondaUpdate?.(%@)",data] completionHandler:nil];
}
- (void)reset:(NSString *)reason {
    self.sequence++;
    [self.points removeAllObjects];
    self.failure = reason;
    self.status = reason ? @"error" : @"idle";
    [self notify];
}
- (void)updatePath:(nw_path_t)path {
    BOOL connected = nw_path_get_status(path) == nw_path_status_satisfied;
    __block unsigned idx = 0;
    __block NSData *gateway = nil;
    if (connected) {
        nw_path_enumerate_interfaces(path, ^bool(nw_interface_t item) {
            if (nw_interface_get_type(item) != nw_interface_type_wifi) return true;
            idx = nw_interface_get_index(item);
            return false;
        });
        nw_path_enumerate_gateways(path, ^bool(nw_endpoint_t ep) {
            if (nw_endpoint_get_type(ep) != nw_endpoint_type_address) return true;
            const struct sockaddr *addr = nw_endpoint_get_address(ep);
            if (!addr) return true;
            if (addr->sa_family == AF_INET && addr->sa_len == sizeof(struct sockaddr_in)) {
                gateway = [NSData dataWithBytes:addr length:addr->sa_len];
                return false;
            }
            if (addr->sa_family == AF_INET6 && addr->sa_len == sizeof(struct sockaddr_in6)) {
                struct sockaddr_in6 ip6 = *(const struct sockaddr_in6 *)addr;
                if (IN6_IS_ADDR_LINKLOCAL(&ip6.sin6_addr) && !ip6.sin6_scope_id) ip6.sin6_scope_id = idx;
                gateway = [NSData dataWithBytes:&ip6 length:sizeof(ip6)];
            }
            return true;
        });
    }
    BOOL changed = self.wifi != connected || self.index != idx ||
        (self.gateway != gateway && ![self.gateway isEqual:gateway]);
    self.gateway = gateway;
    self.index = idx;
    self.wifi = connected;
    self.router = nil;
    if (gateway && idx) {
        const struct sockaddr *addr = gateway.bytes;
        char text[INET6_ADDRSTRLEN] = {0};
        const void *ip = (const uint8_t *)addr + (addr->sa_family == AF_INET ? 4 : 8);
        if (inet_ntop(addr->sa_family,ip,text,sizeof(text))) self.router = [NSString stringWithUTF8String:text];
    }
    if (changed && [self.status isEqual:@"running"]) [self reset:@"changed"];
    else if (changed) [self reset:nil];
    else [self notify];
}
- (void)startMonitor {
    if (self.monitor) return;
    self.monitor = nw_path_monitor_create_with_type(nw_interface_type_wifi);
    if (!self.monitor) { [self reset:@"route"]; return; }
    nw_path_monitor_set_queue(self.monitor, dispatch_get_main_queue());
    __weak typeof(self) weakSelf = self;
    nw_path_monitor_set_update_handler(self.monitor, ^(nw_path_t path) {
        [weakSelf updatePath:path];
    });
    nw_path_monitor_start(self.monitor);
}
- (void)sendProbe {
    NSInteger generation = self.sequence;
    NSData *address = self.gateway;
    unsigned idx = self.index;
    int number = (int)self.points.count;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,number ? 350*NSEC_PER_MSEC : 0),dispatch_get_main_queue(),^{
        if (generation != self.sequence) return;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED,0),^{
            int err = 0;
            id value = probe(address,idx,number,&err);
            dispatch_async(dispatch_get_main_queue(),^{
                if (generation != self.sequence) return;
                if (err) { [self reset:(err == EPERM || err == EACCES) ? @"permission" : @"route"]; return; }
                [self.points addObject:value];
                if (self.points.count >= 12) self.status = @"done";
                [self notify];
                if ([self.status isEqual:@"running"]) [self sendProbe];
            });
        });
    });
}
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)msg {
    if (!msg.frameInfo.mainFrame || ![msg.body isKindOfClass:NSString.class]) return;
    NSString *action = msg.body;
    NSUserDefaults *prefs = NSUserDefaults.standardUserDefaults;
    if ([action isEqual:@"history"]) {
        NSString *history = [prefs stringForKey:@"SondaHistory"] ?: @"[]";
        NSString *base64 = [[history dataUsingEncoding:NSUTF8StringEncoding] base64EncodedStringWithOptions:0];
        [self.web evaluateJavaScript:[NSString stringWithFormat:@"window.sondaHistory('%@')",base64] completionHandler:nil];
    } else if ([action hasPrefix:@"save|"]) {
        [prefs setObject:[action substringFromIndex:5] forKey:@"SondaHistory"];
    } else if ([action isEqual:@"state"]) {
        [self notify];
        [self startMonitor];
    } else if ([action isEqual:@"stop"]) {
        [self reset:nil];
    } else if ([action isEqual:@"start"] && ![self.status isEqual:@"running"]) {
        if (!self.gateway || !self.index) { [self reset:@"gateway"]; return; }
        self.sequence++;
        [self.points removeAllObjects];
        self.failure = nil;
        self.status = @"running";
        [self notify];
        [self sendProbe];
    }
}
#if TARGET_OS_SIMULATOR
- (void)webView:(WKWebView *)webView didFinishNavigation:(WKNavigation *)navigation {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3*NSEC_PER_SEC),dispatch_get_main_queue(),^{
        NSString *js = @"(()=>{if(!historyReady||last.wifi===-1)return false;tab('radar');const ok=!document.getElementById('panel-radar').hidden && document.querySelectorAll('#directions button').length===4;tab('medir');return ok;})()";
        [webView evaluateJavaScript:js completionHandler:^(id result,NSError *error){
            if ([result boolValue]) [@"OK" writeToFile:[NSHomeDirectory() stringByAppendingPathComponent:@"Documents/ready"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
            else NSLog(@"Sonda smoke failed %@",error);
        }];
    });
}
#endif
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass(SondaAppDelegate.class));
    }
}
