// Visible attribution for pujie5200 + manual weather-address selector.
#import <UIKit/UIKit.h>
#import <CoreLocation/CoreLocation.h>
#import <objc/runtime.h>

extern void HFSetManualWeatherNames(NSArray *names, NSString *label);
extern NSArray *HFNMCPlaceResults(NSString *query, NSString *provinceHint);

static UIView *HFCreditCard = nil;
static UIButton *HFAddressButton = nil;
static UIButton *HFLogButton = nil;
static UIButton *HFAuthorButton = nil;
static __weak UITabBarController *HFCurrentTab = nil;

static NSString *HFShortPlace(NSString *s) {
    for (NSString *suffix in @[@"特别行政区", @"自治区", @"自治州", @"自治县", @"地区", @"新区", @"省", @"市", @"区", @"县"]) {
        if ([s hasSuffix:suffix] && s.length > suffix.length) return [s substringToIndex:s.length - suffix.length];
    }
    return s;
}

@interface HFManualWeatherHandler : NSObject
@property (nonatomic, strong) CLGeocoder *geocoder;
+ (instancetype)shared;
- (void)prompt;
- (void)submitAddress:(NSString *)text;
- (void)presentLocalResults:(NSArray *)rows;
- (void)exportLog;
- (void)openAuthorLink;
@end

static void HFCreditRefreshTitle(void) {
    NSString *label = [[NSUserDefaults standardUserDefaults] stringForKey:@"HFWeatherManualLabel"];
    NSString *title = label.length ? [NSString stringWithFormat:@"天气地址：%@（点击修改）", label] : @"天气地址：自动定位（点击手动选择）";
    [HFAddressButton setTitle:title forState:UIControlStateNormal];
}

@implementation HFManualWeatherHandler
+ (instancetype)shared {
    static HFManualWeatherHandler *obj = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ obj = [[self alloc] init]; obj.geocoder = [[CLGeocoder alloc] init]; });
    return obj;
}
- (void)prompt {
    UITabBarController *tab = HFCurrentTab;
    UIWindow *window = tab.view.window ?: UIApplication.sharedApplication.keyWindow;
    UIViewController *vc = window.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if (!vc) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"搜索天气地址" message:@"输入城市、区县或街道，下一步选择搜索结果" preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.placeholder = @"例如：成都、深圳市龙岗区";
        textField.text = @"";
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"使用自动定位" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { [self submitAddress:@""]; }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"搜索" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) { [self submitAddress:alert.textFields.firstObject.text ?: @""]; }]];
    [vc presentViewController:alert animated:YES completion:nil];
}
- (void)submitAddress:(NSString *)text {
    NSString *query = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!query.length) {
        HFSetManualWeatherNames(nil, nil);
        HFCreditRefreshTitle();
        return;
    }
    NSArray *local = HFNMCPlaceResults(query, nil);
    if (local.count) { [self presentLocalResults:local]; return; }
    UIAlertController *none = [UIAlertController alertControllerWithTitle:@"未找到地址" message:@"请换一个更完整的城市或区县名再搜索" preferredStyle:UIAlertControllerStyleAlert];
    [none addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    UITabBarController *tabNow = HFCurrentTab;
    UIWindow *winNow = tabNow.view.window ?: UIApplication.sharedApplication.keyWindow;
    UIViewController *vcNow = winNow.rootViewController;
    while (vcNow.presentedViewController) vcNow = vcNow.presentedViewController;
    if (vcNow) [vcNow presentViewController:none animated:YES completion:nil];
    return;
    if (self.geocoder.geocoding) [self.geocoder cancelGeocode];
    [self.geocoder geocodeAddressString:query completionHandler:^(NSArray<CLPlacemark *> *placemarks, NSError *error) {
        NSString *hint = placemarks.firstObject.administrativeArea;
        NSArray *nmc = HFNMCPlaceResults(query, hint);
        NSMutableSet *geoNames = [NSMutableSet set];
        for (CLPlacemark *p in placemarks) for (NSString *v in @[p.locality ?: @"", p.subLocality ?: @"", p.name ?: @""]) if (v.length) [geoNames addObject:HFShortPlace(v)];
        NSMutableArray *all = [NSMutableArray array];
        for (NSDictionary *r in nmc) {
            NSArray *ns = r[@"names"]; NSString *last = ns.lastObject;
            if (last.length && ![geoNames containsObject:HFShortPlace(last)]) [all addObject:r];
        }
        for (CLPlacemark *p in placemarks) {
            NSMutableArray *parts = [NSMutableArray array];
            for (id v in @[p.administrativeArea ?: @"", p.locality ?: @"", p.subLocality ?: @"", p.name ?: @""]) {
                NSString *s = [v isKindOfClass:[NSString class]] ? v : @"";
                if (s.length && ![parts containsObject:s]) [parts addObject:s];
            }
            NSMutableArray *names = [NSMutableArray array];
            for (id v in @[p.administrativeArea ?: @"", p.locality ?: @"", p.subLocality ?: @"", p.name ?: @""]) {
                NSString *s = [v isKindOfClass:[NSString class]] ? v : @"";
                if (s.length && ![names containsObject:s]) [names addObject:s];
            }
            if (!names.count) continue;
            NSString *label = p.locality.length ? p.locality : query;
            if (p.subLocality.length && ![label isEqualToString:p.subLocality]) label = [NSString stringWithFormat:@"%@%@", label, p.subLocality];
            [all addObject:@{@"title":[parts componentsJoinedByString:@","], @"names":[names copy], @"label":label}];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            UITabBarController *tab = HFCurrentTab;
            UIWindow *window = tab.view.window ?: UIApplication.sharedApplication.keyWindow;
            UIViewController *vc = window.rootViewController;
            while (vc.presentedViewController) vc = vc.presentedViewController;
            if (!vc) return;
            NSMutableArray *unique = [NSMutableArray array];
            NSMutableSet *seen = [NSMutableSet set];
            for (NSDictionary *r in all) { NSString *t = r[@"title"]; if (t.length && ![seen containsObject:t]) { [seen addObject:t]; [unique addObject:r]; } }
            if (!unique.count) {
                UIAlertController *none = [UIAlertController alertControllerWithTitle:@"未找到地址" message:@"请换一个更完整的城市或区县名再搜索" preferredStyle:UIAlertControllerStyleAlert];
                [none addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
                [vc presentViewController:none animated:YES completion:nil];
                return;
            }
            UIAlertController *choice = [UIAlertController alertControllerWithTitle:@"选择地址" message:@"点选正确的地址后生效" preferredStyle:UIAlertControllerStyleActionSheet];
            for (NSDictionary *r in unique) {
                NSString *title = r[@"title"];
                [choice addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
                    HFSetManualWeatherNames(r[@"names"], r[@"label"]);
                    dispatch_async(dispatch_get_main_queue(), ^{ HFCreditRefreshTitle(); });
                }]];
            }
            [choice addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
            [vc presentViewController:choice animated:YES completion:nil];
        });
    }];
}

- (void)presentLocalResults:(NSArray *)rows {
    UITabBarController *tab = HFCurrentTab;
    UIWindow *window = tab.view.window ?: UIApplication.sharedApplication.keyWindow;
    UIViewController *vc = window.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if (!vc) return;
    UIAlertController *choice = [UIAlertController alertControllerWithTitle:@"选择地址" message:@"本地行政区划，点选后生效" preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSDictionary *r in rows) {
        [choice addAction:[UIAlertAction actionWithTitle:r[@"title"] style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            HFSetManualWeatherNames(r[@"names"], r[@"label"]);
            dispatch_async(dispatch_get_main_queue(), ^{ HFCreditRefreshTitle(); });
        }]];
    }
    [choice addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [vc presentViewController:choice animated:YES completion:nil];
}
- (void)exportLog {
    NSString *text = [NSString stringWithContentsOfFile:@"/var/mobile/Library/Preferences/com.leemin.helium.hfdiag.log" encoding:NSUTF8StringEncoding error:nil];
    if (!text.length) text = @"暂无天气诊断日志";
    UITabBarController *tab = HFCurrentTab;
    UIWindow *window = tab.view.window ?: UIApplication.sharedApplication.keyWindow;
    UIViewController *vc = window.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    if (!vc) return;
    UIActivityViewController *share = [[UIActivityViewController alloc] initWithActivityItems:@[text] applicationActivities:nil];
    share.popoverPresentationController.sourceView = HFLogButton;
    [vc presentViewController:share animated:YES completion:nil];
}
- (void)openAuthorLink {
    NSURL *url = [NSURL URLWithString:@"https://github.com/pujie5200/Helium"];
    if (!url) return;
    [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
}
@end

static UILabel *HFFindLabel(UIView *v, NSString *text) {
    if ([v isKindOfClass:[UILabel class]] && [((UILabel *)v).text containsString:text]) return (UILabel *)v;
    for (UIView *sub in v.subviews) { UILabel *r = HFFindLabel(sub, text); if (r) return r; }
    return nil;
}

static void HFCreditLayout(UITabBarController *tab) {
    if (![tab isKindOfClass:[UITabBarController class]]) return;
    BOOL settings = (tab.selectedIndex == 2);
    if (!settings) { HFCreditCard.hidden = YES; HFAddressButton.hidden = YES; HFLogButton.hidden = YES; HFAuthorButton.hidden = YES; return; }
    HFCurrentTab = tab;
    if (!HFCreditCard) {
        UIView *card = [[UIView alloc] initWithFrame:CGRectZero];
        card.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        card.layer.cornerRadius = 12.0;
        card.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
        NSString *path = [[NSBundle mainBundle] pathForResource:@"pujie5200" ofType:@"png" inDirectory:@"credits"];
        UIImage *avatar = path ? [UIImage imageWithContentsOfFile:path] : [UIImage systemImageNamed:@"person.crop.circle.fill"];
        UIImageView *iv = [[UIImageView alloc] initWithImage:avatar];
        iv.frame = CGRectMake(14, 10, 44, 44);
        iv.contentMode = UIViewContentModeScaleAspectFill;
        iv.layer.cornerRadius = 22.0;
        iv.layer.masksToBounds = YES;
        [card addSubview:iv];
        UILabel *name = [[UILabel alloc] initWithFrame:CGRectMake(70, 8, 240, 24)];
        name.text = @"pujie5200";
        name.font = [UIFont systemFontOfSize:18.0 weight:UIFontWeightSemibold];
        name.textColor = [UIColor systemBlueColor];
        [card addSubview:name];
        UILabel *role = [[UILabel alloc] initWithFrame:CGRectMake(70, 32, 240, 22)];
        role.text = @"天气改版";
        role.font = [UIFont systemFontOfSize:14.0];
        role.textColor = [UIColor secondaryLabelColor];
        [card addSubview:role];
        HFCreditCard = card;
        [tab.view insertSubview:card aboveSubview:tab.tabBar];
    }
    if (!HFAddressButton) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        b.layer.cornerRadius = 12.0;
        b.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
        b.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 14);
        b.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
        [b addTarget:[HFManualWeatherHandler shared] action:@selector(prompt) forControlEvents:UIControlEventTouchUpInside];
        HFAddressButton = b;
        HFCreditRefreshTitle();
        [tab.view insertSubview:b aboveSubview:tab.tabBar];
    }
    if (!HFAuthorButton) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        b.layer.cornerRadius = 12.0;
        b.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.contentEdgeInsets = UIEdgeInsetsMake(0, 14, 0, 14);
        b.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
        [b setTitle:@"pujie5200/修改者/天气定位" forState:UIControlStateNormal];
        [b addTarget:[HFManualWeatherHandler shared] action:@selector(openAuthorLink) forControlEvents:UIControlEventTouchUpInside];
        HFAuthorButton = b;
        [tab.view insertSubview:b aboveSubview:tab.tabBar];
    }
    CGFloat bottom = CGRectGetMinY(tab.tabBar.frame);
    HFCreditCard.frame = CGRectMake(16.0, bottom - 72.0, CGRectGetWidth(tab.view.bounds) - 32.0, 64.0);
    HFCreditCard.hidden = YES; // floating attribution hid original authors; restored only by proper SwiftUI rebuild
    if (!HFLogButton) {
        UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
        b.backgroundColor = [UIColor secondarySystemGroupedBackgroundColor];
        b.layer.cornerRadius = 12.0;
        b.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
        [b setTitle:@"导出天气诊断日志" forState:UIControlStateNormal];
        [b addTarget:[HFManualWeatherHandler shared] action:@selector(exportLog) forControlEvents:UIControlEventTouchUpInside];
        HFLogButton = b;
        [tab.view insertSubview:b aboveSubview:tab.tabBar];
    }
    // Dock both weather controls above the tab bar so they never cover the
    // Weather Provider row or the settings below it.
    CGFloat totalWidth = CGRectGetWidth(tab.view.bounds) - 32.0;
    CGFloat gap = 6.0;
    CGFloat barHeight = 42.0;
    CGFloat barY = bottom - 8.0 - barHeight;
    CGFloat addressWidth = floor((totalWidth - gap) * 0.72);
    CGFloat authorHeight = 30.0;
    HFAuthorButton.titleLabel.adjustsFontSizeToFitWidth = YES;
    HFAuthorButton.titleLabel.minimumScaleFactor = 0.8;
    HFAuthorButton.frame = CGRectMake(16.0, barY - authorHeight - 4.0, totalWidth, authorHeight);
    HFAuthorButton.hidden = NO;
    HFAddressButton.titleLabel.adjustsFontSizeToFitWidth = YES;
    HFAddressButton.titleLabel.minimumScaleFactor = 0.65;
    HFAddressButton.contentEdgeInsets = UIEdgeInsetsMake(0, 8, 0, 8);
    HFAddressButton.frame = CGRectMake(16.0, barY, addressWidth, barHeight);
    HFAddressButton.hidden = NO;
    HFLogButton.titleLabel.adjustsFontSizeToFitWidth = YES;
    HFLogButton.titleLabel.minimumScaleFactor = 0.65;
    HFLogButton.contentEdgeInsets = UIEdgeInsetsMake(0, 8, 0, 8);
    HFLogButton.frame = CGRectMake(16.0 + addressWidth + gap, barY, totalWidth - addressWidth - gap, barHeight);
    HFLogButton.hidden = NO;
}

static void HFCreditExchange(SEL original, SEL replacement) {
    Method a = class_getInstanceMethod([UITabBarController class], original);
    Method b = class_getInstanceMethod([UITabBarController class], replacement);
    if (a && b) method_exchangeImplementations(a, b);
}

@interface UITabBarController (HeliumCreditFix)
- (void)hf_viewDidAppear:(BOOL)animated;
- (void)hf_setSelectedIndex:(NSUInteger)index;
@end

@implementation UITabBarController (HeliumCreditFix)
- (void)hf_viewDidAppear:(BOOL)animated {
    [self hf_viewDidAppear:animated];
    HFCreditLayout((UITabBarController *)self);
}
- (void)hf_setSelectedIndex:(NSUInteger)index {
    [self hf_setSelectedIndex:index];
    HFCreditLayout((UITabBarController *)self);
}
@end

__attribute__((constructor)) static void HeliumCreditInit(void) {
    @autoreleasepool {
        HFCreditExchange(@selector(viewDidAppear:), @selector(hf_viewDidAppear:));
        HFCreditExchange(@selector(setSelectedIndex:), @selector(hf_setSelectedIndex:));
    }
}
