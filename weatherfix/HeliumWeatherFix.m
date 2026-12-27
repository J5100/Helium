// Helium weather token compatibility fix (payload for Helium 3.2.6 weather build).
// Loaded at launch; only exchanges existing Objective-C methods. No Swift/UI changes.
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <UIKit/UIKit.h>
#import <CoreLocation/CoreLocation.h>
#import <notify.h>
#include <stdio.h>

static void HFDiag(NSString *fmt, ...) {
    va_list ap; va_start(ap, fmt);
    NSString *msg = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    FILE *fp = fopen("/var/mobile/Library/Preferences/com.leemin.helium.hfdiag.log", "a");
    if (!fp) return;
    BOOL hud = [[[NSProcessInfo processInfo] arguments] containsObject:@"-hud"];
    time_t now = time(NULL); struct tm tmv; localtime_r(&now, &tmv);
    fprintf(fp, "%02d:%02d:%02d %s[%d] %s\n", tmv.tm_hour, tmv.tm_min, tmv.tm_sec, hud ? "HUD" : "APP", (int)getpid(), msg.UTF8String);
    fclose(fp);
}

static void HFExchangeClass(Class cls, SEL original, SEL replacement) {
    if (!cls) return;
    Method a = class_getClassMethod(cls, original);
    Method b = class_getClassMethod(cls, replacement);
    if (a && b) method_exchangeImplementations(a, b);
}

static void HFExchangeInstance(Class cls, SEL original, SEL replacement) {
    if (!cls) return;
    Method a = class_getInstanceMethod(cls, original);
    Method b = class_getInstanceMethod(cls, replacement);
    if (a && b) method_exchangeImplementations(a, b);
}

@interface WeatherUtils : NSObject
+ (NSString *)formatWeatherData:(NSDictionary *)data format:(NSString *)format;
@end

@interface WeatherUtils (HeliumWeatherFix)
+ (NSString *)hf_formatWeatherData:(NSDictionary *)data format:(NSString *)format;
@end

@implementation WeatherUtils (HeliumWeatherFix)
+ (NSString *)hf_formatWeatherData:(NSDictionary *)data format:(NSString *)format {
    // The built-in formatter implements {pp}/{pps} (amount) and {ppn}/{ppns}
    // (probability). Old help text and existing widgets use {pn}/{pns} for the
    // next-hour probability. Treat those two legacy spellings as aliases of
    // the probability tokens before handing the format to the original code.
    if ([format isKindOfClass:[NSString class]]) {
        format = [format stringByReplacingOccurrencesOfString:@"{pns}" withString:@"{ppns}"];
        format = [format stringByReplacingOccurrencesOfString:@"{pn}" withString:@"{ppn}"];
        id grade = data[@"precipitation_grade"];
        if ([grade isKindOfClass:[NSString class]]) {
            format = [format stringByReplacingOccurrencesOfString:@"{pg}" withString:grade];
        }
    }
    return [self hf_formatWeatherData:data format:format];
}
@end

@interface QWeather : NSObject
@property (nonatomic, strong) NSDictionary *hourly;
@property (nonatomic) BOOL useMetric;
@property (nonatomic) NSString *locale;
- (NSString *)precipitationNextHour:(BOOL)withSymbol;
- (NSString *)formatFloat:(double)f;
+ (NSMeasurementFormatter *)sharedNSMeasurementFormatter;
@end

@interface QWeather (HeliumWeatherFix)
- (NSString *)hf_precipitationNextHour:(BOOL)withSymbol;
@end

@implementation QWeather (HeliumWeatherFix)
- (NSString *)hf_precipitationNextHour:(BOOL)withSymbol {
    // Original code read QWeather's "pop" (probability, %) and wrapped it as
    // millimetres. QWeather's amount field is "precip" (mm). "pop" is already
    // consumed correctly by -precipitationPercentNextHour.
    if (self.hourly && [self.hourly[@"code"] isEqualToString:@"200"]) {
        NSArray *hourlyForecasts = self.hourly[@"hourly"];
        if ([hourlyForecasts isKindOfClass:[NSArray class]] && hourlyForecasts.count > 0) {
            id rawValue = [hourlyForecasts firstObject][@"precip"];
            if ([rawValue respondsToSelector:@selector(doubleValue)]) {
                NSMeasurement *measurement = [[NSMeasurement alloc] initWithDoubleValue:[rawValue doubleValue] unit:NSUnitLength.millimeters];
                measurement = [self useMetric] ? measurement : [measurement measurementByConvertingToUnit:NSUnitLength.inches];
                if (withSymbol) {
                    NSMeasurementFormatter *formatter = [[self class] sharedNSMeasurementFormatter];
                    formatter.locale = [[NSLocale alloc] initWithLocaleIdentifier:self.locale];
                    return [formatter stringFromMeasurement:measurement];
                }
                return [self formatFloat:measurement.doubleValue];
            }
        }
    }
    return @"--";
}
@end

@interface HWeatherController : NSObject
@property (nonatomic) BOOL useFahrenheit;
- (NSDictionary *)weatherData:(double)fontSize;
- (NSString *)temperature:(BOOL)withSymbol;
- (NSString *)temperature;
- (NSString *)feelsLike:(BOOL)withSymbol;
- (NSString *)feelsLike;
- (NSString *)highDescription:(BOOL)withSymbol;
- (NSString *)highDescription;
- (NSString *)lowDescription:(BOOL)withSymbol;
- (NSString *)lowDescription;
- (NSString *)humidity:(BOOL)withSymbol;
- (NSString *)humidity;
- (NSString *)locationName;
- (NSString *)conditionsDescription;
- (NSString *)conditionsEmoji;
- (UIImage *)conditionsImage2:(double)fontSize;
- (UIImage *)conditionsImage;
- (NSString *)windSpeed:(BOOL)withUnit;
- (NSString *)windDirection:(BOOL)shortDescription;
- (NSString *)visibility:(BOOL)withUnit;
- (NSString *)precipitationNextHour:(BOOL)withSymbol;
- (NSString *)precipitationPast24Hours:(BOOL)withUnit;
- (NSString *)pressure:(BOOL)withUnit;
- (NSString *)pressure;
- (NSString *)UVIndex;
- (NSString *)airQualityIndex;
- (void)updateModel;
@end

// Live free source: China Meteorological Administration public weather site.
// Station is NOT hard-coded: the current city is read from Helium's location
// model, resolved through CMA autocomplete, and the returned station ID is used.
// If location resolution or the network fails, the original legacy values stay.
static NSDictionary *HFCMAData = nil;
static NSDate *HFCMALastAttempt = nil;
static NSString *HFCMALastPlace = nil;
static BOOL HFCMAFetching = NO;
static dispatch_queue_t HFCMAQueue = NULL;
static const NSTimeInterval HFCMAInterval = 120.0;
static NSArray *HFLocNames = nil;
static BOOL HFManualActive = NO;
static NSString *HFManualCode = nil;

static NSString *HFString(id v) {
    return [v isKindOfClass:[NSString class]] ? v : nil;
}

static id HFJSON(NSString *urlString) {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) return nil;
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:8.0];
    [req setValue:@"Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 Mobile/15E148" forHTTPHeaderField:@"User-Agent"];
    NSHTTPURLResponse *resp = nil;
    NSError *err = nil;
    NSData *data = [NSURLConnection sendSynchronousRequest:req returningResponse:&resp error:&err];
    if (!data || resp.statusCode != 200) return nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:&err];
    if ([obj isKindOfClass:[NSArray class]]) return obj;
    if ([obj isKindOfClass:[NSDictionary class]] && [obj[@"code"] intValue] == 0) return obj[@"data"];
    return nil;
}

static NSString *HFNormalizePlace(NSString *raw) {
    NSString *s = [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    for (NSString *suffix in @[@"特别行政区", @"自治区", @"自治州", @"自治县", @"地区", @"新区", @"省", @"市", @"区", @"县"]) {
        if ([s hasSuffix:suffix] && s.length > suffix.length) return [s substringToIndex:s.length - suffix.length];
    }
    return s;
}

static NSString *HFResolveNMCStation(NSArray *names) {
    // nmc.cn uses obfuscated codes (Shenzhen=AhpEU, not CMA 59493). Resolve
    // province -> city from the live NMC directory, never hard-code a city.
    id provinces = HFJSON(@"https://www.nmc.cn/rest/province/all");
    if (![provinces isKindOfClass:[NSArray class]] || [provinces count] == 0) return nil;
    NSMutableArray *provCities = [NSMutableArray array];
    NSMutableOrderedSet *ordered = [NSMutableOrderedSet orderedSet];
    for (id v in names) { NSString *n = HFString(v); if (n.length) [ordered addObject:HFNormalizePlace(n)]; }
    for (id p in provinces) {
        if (![p isKindOfClass:[NSDictionary class]]) continue;
        NSString *pname = HFString(p[@"name"]), *pcode = HFString(p[@"code"]);
        if (!pname.length || !pcode.length) continue;
        if ([ordered containsObject:HFNormalizePlace(pname)]) {
            id cities = HFJSON([NSString stringWithFormat:@"https://www.nmc.cn/rest/province/%@", pcode]);
            if ([cities isKindOfClass:[NSArray class]]) [provCities addObjectsFromArray:cities];
        }
    }
    if (provCities.count == 0) {
        // Location model may omit state/province right after HUD restart. Scan
        // the NMC city directory as a fallback instead of giving up.
        for (id p in provinces) {
            if (![p isKindOfClass:[NSDictionary class]]) continue;
            NSString *pcode = HFString(p[@"code"]);
            if (!pcode.length) continue;
            id cities = HFJSON([NSString stringWithFormat:@"https://www.nmc.cn/rest/province/%@", pcode]);
            if ([cities isKindOfClass:[NSArray class]]) [provCities addObjectsFromArray:cities];
        }
    }
    for (NSString *want in ordered) {
        for (id c in provCities) {
            if (![c isKindOfClass:[NSDictionary class]]) continue;
            NSString *cn = HFString(c[@"city"]), *code = HFString(c[@"code"]);
            if (code.length && cn.length && [HFNormalizePlace(cn) isEqualToString:want]) return code;
        }
    }
    return nil;
}

static void HFCMASchedule(HWeatherController *self) {
    if (!HFLocNames.count) return;
    NSArray *names = HFLocNames;
    NSString *placeKey = [names componentsJoinedByString:@"|"];
    @synchronized ([HWeatherController class]) {
        if (HFCMAFetching) { HFDiag(@"schedule skip fetching"); return; }
        if ([HFCMALastPlace isEqualToString:placeKey] && HFCMALastAttempt && -[HFCMALastAttempt timeIntervalSinceNow] < HFCMAInterval) return;
        if (![HFCMALastPlace isEqualToString:placeKey]) { HFDiag(@"CLEAR data oldPlace=%@ newPlace=%@", HFCMALastPlace ?: @"-", placeKey); HFCMAData = nil; }
        HFDiag(@"schedule START place=%@", placeKey); // moving: never show previous city's CMA data while resolving the new station
        HFCMAFetching = YES;
        HFCMALastAttempt = [NSDate date];
        HFCMALastPlace = [placeKey copy];
        if (!HFCMAQueue) HFCMAQueue = dispatch_queue_create("com.helium.weather.cma", DISPATCH_QUEUE_SERIAL);
    }
    NSArray *lookup = [names copy];
    dispatch_async(HFCMAQueue, ^{
        @autoreleasepool {
            NSString *manualStation = nil;
            @synchronized ([HWeatherController class]) { manualStation = HFManualCode; }
            NSString *station = manualStation.length ? manualStation : HFResolveNMCStation(lookup);
            HFDiag(@"fetch begin manualCode=%@ resolved=%@", manualStation ?: @"-", station ?: @"NIL");
            NSDictionary *result = nil;
            if (station) {
                id envelope = HFJSON([NSString stringWithFormat:@"https://www.nmc.cn/rest/weather?stationid=%@", station]);
                NSDictionary *real = [envelope isKindOfClass:[NSDictionary class]] ? envelope[@"real"] : nil;
                NSDictionary *rw = [real[@"weather"] isKindOfClass:[NSDictionary class]] ? real[@"weather"] : nil;
                NSNumber *temp = [rw isKindOfClass:[NSDictionary class]] ? rw[@"temperature"] : nil;
                if ([temp isKindOfClass:[NSNumber class]]) {
                    NSMutableDictionary *m = [NSMutableDictionary dictionary];
                    m[@"station"] = station;
                    m[@"temp"] = temp;
                    m[@"humidity"] = rw[@"humidity"] ?: @0;
                    m[@"feels"] = rw[@"feelst"] ?: temp;
                    NSDictionary *wind = [real[@"wind"] isKindOfClass:[NSDictionary class]] ? real[@"wind"] : nil;
                    m[@"windSpeed"] = wind[@"speed"] ?: @0;
                    m[@"windDirection"] = HFString(wind[@"direct"]) ?: @"";
                    if ([rw[@"airpressure"] doubleValue] > 800 && [rw[@"airpressure"] doubleValue] < 1200) m[@"pressure"] = rw[@"airpressure"];
                    id air = [envelope isKindOfClass:[NSDictionary class]] ? envelope[@"air"] : nil;
                    if ([air isKindOfClass:[NSDictionary class]] && [air[@"aqi"] doubleValue] > 0 && [air[@"aqi"] doubleValue] < 9999) m[@"aqi"] = air[@"aqi"];
                    id st = real[@"station"];
                    m[@"name"] = [st isKindOfClass:[NSDictionary class]] ? (HFString(st[@"city"]) ?: @"") : @"";
                    NSArray *chart = [envelope isKindOfClass:[NSDictionary class]] && [envelope[@"tempchart"] isKindOfClass:[NSArray class]] ? envelope[@"tempchart"] : nil;
                    NSDateFormatter *df = [[NSDateFormatter alloc] init]; df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]; df.dateFormat = @"yyyy/MM/dd";
                    NSString *today = [df stringFromDate:[NSDate date]];
                    NSInteger hour = [[NSCalendar currentCalendar] component:NSCalendarUnitHour fromDate:[NSDate date]];
                    BOOL night = (hour >= 18 || hour < 6);
                    for (id day in chart) {
                        if (![day isKindOfClass:[NSDictionary class]]) continue;
                        if ([HFNormalizePlace(HFString(day[@"time"]) ?: @"") isEqualToString:HFNormalizePlace(today)]) {
                            if ([day[@"max_temp"] doubleValue] != 0 && [day[@"max_temp"] doubleValue] != 9999) m[@"high"] = day[@"max_temp"];
                            if ([day[@"min_temp"] doubleValue] != 0 && [day[@"min_temp"] doubleValue] != 9999) m[@"low"] = day[@"min_temp"];
                            NSString *t = HFString(night ? day[@"night_text"] : day[@"day_text"]);
                            if (!t.length || [t isEqualToString:@"9999"]) t = HFString(night ? day[@"day_text"] : day[@"night_text"]);
                            if (t.length && ![t isEqualToString:@"9999"]) m[@"text"] = t;
                            NSString *dt = HFString(day[@"day_text"]), *nt = HFString(day[@"night_text"]);
                            NSArray *texts = @[dt ?: @"", nt ?: @""];
                            NSString *rain = @"无雨";
                            for (NSString *x in texts) if ([x containsString:@"雨"] || [x containsString:@"雪"] || [x containsString:@"雹"]) rain = x;
                            m[@"precipText"] = rain;
                            break;
                        }
                    }
                    result = [m copy];
                }
            }
            NSString *currentCode = nil, *currentPlace = nil;
            @synchronized ([HWeatherController class]) {
                currentCode = HFManualCode;
                currentPlace = [HFLocNames componentsJoinedByString:@"|"];
            }
            BOOL staleResponse = manualStation.length && (![manualStation isEqualToString:currentCode] || ![placeKey isEqualToString:currentPlace]);
            @synchronized ([HWeatherController class]) {
                if (result && !staleResponse) HFCMAData = result;
                HFCMAFetching = NO;
                HFDiag(@"fetch done ok=%@ station=%@ temp=%@ current=%@ stale=%@", result ? @"YES" : @"NO", station ?: @"-", result[@"temp"] ?: @"-", currentCode ?: @"-", staleResponse ? @"YES" : @"NO");
            }
            if (staleResponse) { dispatch_async(HFCMAQueue, ^{ HFCMASchedule(nil); }); return; }
            if (result) {
                @try {
                    [@{@"placeKey":placeKey ?: @"", @"data":result} writeToFile:@"/var/mobile/Library/Preferences/com.leemin.helium.hfweathercache.plist" atomically:YES];
                } @catch (__unused NSException *e) {}
            }
            if (result) {
                BOOL isHUD = [[[NSProcessInfo processInfo] arguments] containsObject:@"-hud"];
                HFDiag(@"app fetch ready, HUD will pick it up on its next tick; notification suppressed");
            } else {
                @synchronized ([HWeatherController class]) { HFCMALastAttempt = nil; }
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(5.0 * NSEC_PER_SEC)), dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{
                    if (HFCMALastPlace.length) HFCMASchedule(nil);
                });
            }
            NSLog(@"[HeliumWeatherFix] NMC place=%@ station=%@ temp=%@ hum=%@", placeKey, station ?: @"(nil)", result[@"temp"] ?: @"(nil)", result[@"humidity"] ?: @"(nil)");
        }
    });
}

@interface HFWeatherLocation : NSObject <CLLocationManagerDelegate>
@property (nonatomic, strong) CLLocationManager *manager;
@property (nonatomic, strong) CLGeocoder *geocoder;
@property (nonatomic, strong) NSDate *lastGeocode;
@property (nonatomic, strong) CLLocation *lastGeocoded;
+ (instancetype)shared;
- (void)start;
@end

@implementation HFWeatherLocation
+ (instancetype)shared {
    static HFWeatherLocation *obj = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ obj = [[self alloc] init]; });
    return obj;
}
- (void)start {
    NSDictionary *savedManual = [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.leemin.helium.hfmanual.plist"];
    BOOL explicitAuto = [savedManual[@"auto"] boolValue];
    if (explicitAuto) {
        @synchronized ([HWeatherController class]) { HFManualActive = NO; HFManualCode = nil; HFLocNames = nil; }
    }
    NSArray *manual = [savedManual[@"names"] isKindOfClass:[NSArray class]] ? savedManual[@"names"] : nil;
    NSString *manualCode = [savedManual[@"code"] isKindOfClass:[NSString class]] ? savedManual[@"code"] : nil;
    if (!manual.count && !explicitAuto && !HFManualActive && !HFManualCode.length) {
        manual = [[NSUserDefaults standardUserDefaults] arrayForKey:@"HFWeatherManualNames"];
        manualCode = [[NSUserDefaults standardUserDefaults] stringForKey:@"HFWeatherManualCode"];
    }
    if ((!manual.count || !manualCode.length) && (HFManualActive || HFManualCode.length)) {
        HFDiag(@"manual file transiently unreadable, keep previous code=%@", HFManualCode ?: @"-");
        return;
    }
    if (manualCode.length && manual.count) {
        @synchronized ([HWeatherController class]) {
            HFManualActive = YES; HFManualCode = [manualCode copy];
            if (![HFLocNames isEqualToArray:manual]) HFLocNames = [manual copy];
        }
        NSDictionary *cache = [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.leemin.helium.hfweathercache.plist"];
        if ([cache[@"placeKey"] isEqual:manual.firstObject] && [cache[@"data"] isKindOfClass:[NSDictionary class]]) {
            @synchronized ([HWeatherController class]) { BOOL newPlace = ![HFCMALastPlace isEqual:manual.firstObject]; HFCMAData = cache[@"data"]; HFCMALastPlace = [manual.firstObject copy]; if (newPlace) HFCMALastAttempt = nil; }
        HFDiag(@"cache loaded key=%@ temp=%@", manual.firstObject, cache[@"data"][@"temp"]);
        }
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{ HFCMASchedule(nil); });
        return;
    }
    if ([manual isKindOfClass:[NSArray class]] && manual.count) {
        @synchronized ([HWeatherController class]) {
            HFManualActive = YES;
            if (![HFLocNames isEqualToArray:manual]) HFLocNames = [manual copy];
        }
        dispatch_async(dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_DEFAULT, 0), ^{ HFCMASchedule(nil); });
        return;
    }
    if (HFManualActive) { @synchronized ([HWeatherController class]) { HFManualActive = NO; HFLocNames = nil; } }
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.manager) {
            self.manager = [[CLLocationManager alloc] init];
            self.manager.delegate = self;
            self.manager.desiredAccuracy = kCLLocationAccuracyKilometer;
            self.manager.distanceFilter = 500;
            self.geocoder = [[CLGeocoder alloc] init];
        }
        if (self.manager.authorizationStatus == kCLAuthorizationStatusNotDetermined) [self.manager requestWhenInUseAuthorization];
        [self.manager startUpdatingLocation];
    });
}
- (void)locationManagerDidChangeAuthorization:(CLLocationManager *)manager {
    if (manager.authorizationStatus == kCLAuthorizationStatusAuthorizedWhenInUse || manager.authorizationStatus == kCLAuthorizationStatusAuthorizedAlways) [manager startUpdatingLocation];
}
- (void)locationManager:(CLLocationManager *)manager didUpdateLocations:(NSArray<CLLocation *> *)locations {
    CLLocation *loc = locations.lastObject;
    if (!loc) return;
    if (self.lastGeocode && -[self.lastGeocode timeIntervalSinceNow] < 120 && [loc distanceFromLocation:self.lastGeocoded] < 1500) return;
    if (self.geocoder.geocoding) return;
    self.lastGeocode = [NSDate date];
    self.lastGeocoded = loc;
    __weak HFWeatherLocation *weakSelf = self;
    [self.geocoder reverseGeocodeLocation:loc completionHandler:^(NSArray<CLPlacemark *> *placemarks, NSError *error) {
        CLPlacemark *p = placemarks.firstObject;
        if (!p) return;
        NSMutableArray *names = [NSMutableArray array];
        for (id v in @[p.administrativeArea ?: @"", p.locality ?: @"", p.subLocality ?: @"", p.name ?: @""]) {
            NSString *s = HFString(v);
            if (s.length && ![names containsObject:s]) [names addObject:s];
        }
        if (!names.count) return;
        @synchronized ([HWeatherController class]) { HFLocNames = [names copy]; }
        weakSelf.lastGeocode = [NSDate date];
        HFCMASchedule(nil);
    }];
}
@end

static NSDictionary *HFCmacurrent(void) {
    @synchronized ([HWeatherController class]) { return HFCMAData; }
}

// Offline search over the bundled China administrative-division table.
// Each row already contains its NMC station code; no network is used here.
NSArray *HFNMCPlaceResults(NSString *query, NSString *provinceHint) {
    NSString *q = HFNormalizePlace(query ?: @"");
    if (q.length < 2) return @[];
    NSDictionary *all = [NSDictionary dictionaryWithContentsOfFile:[[NSBundle mainBundle] pathForResource:@"hf_places" ofType:@"plist"]];
    NSArray *cities = all[@"cities"], *districts = all[@"districts"];
    NSMutableArray *out = [NSMutableArray array];
    BOOL provinceExact = NO;
    for (NSDictionary *c in cities) { if ([HFNormalizePlace(c[@"p"] ?: @"") isEqualToString:q]) { provinceExact = YES; break; } }
    if (provinceExact) {
        for (NSDictionary *c in cities) if ([HFNormalizePlace(c[@"p"] ?: @"") isEqualToString:q]) [out addObject:@{@"title":c[@"label"], @"names":@[[@"code:" stringByAppendingString:c[@"code"]]], @"label":c[@"label"]}];
        return out;
    }
    BOOL cityFound = NO;
    for (NSDictionary *d in districts) if ([d[@"cn"] isEqualToString:q]) { cityFound = YES; [out addObject:@{@"title":d[@"label"], @"names":@[[@"code:" stringByAppendingString:d[@"code"]]], @"label":d[@"label"]}]; }
    if (cityFound) return out;
    for (NSDictionary *d in districts) {
        NSString *dn = d[@"n"] ?: @"";
        if ([dn isEqualToString:q] || (q.length >= 2 && ([dn rangeOfString:q].location != NSNotFound || (dn.length >= 2 && [q rangeOfString:dn].location != NSNotFound)))) {
            [out addObject:@{@"title":d[@"label"], @"names":@[[@"code:" stringByAppendingString:d[@"code"]]], @"label":d[@"label"]}];
        }
    }
    if (!out.count) for (NSDictionary *c in cities) {
        NSString *cn = c[@"n"] ?: @"";
        if ([cn isEqualToString:q] || [cn rangeOfString:q].location != NSNotFound) [out addObject:@{@"title":c[@"label"], @"names":@[[@"code:" stringByAppendingString:c[@"code"]]], @"label":c[@"label"]}];
    }
    return out;
}

// Called from the Settings overlay after CLGeocoder resolved a typed address.
void HFSetManualWeatherNames(NSArray *names, NSString *label) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    if ([names isKindOfClass:[NSArray class]] && names.count) {
        NSString *code = nil;
        if (names.count == 1 && [names[0] isKindOfClass:[NSString class]] && [names[0] hasPrefix:@"code:"]) {
            code = [names[0] substringFromIndex:5];
            names = @[label ?: code];
        }
        [ud setObject:names forKey:@"HFWeatherManualNames"];
        [ud setObject:(label ?: @"手动地址") forKey:@"HFWeatherManualLabel"];
        if (code.length) [ud setObject:code forKey:@"HFWeatherManualCode"]; else [ud removeObjectForKey:@"HFWeatherManualCode"];
        [ud synchronize];
        NSMutableDictionary *disk = [@{@"names": names, @"label": label ?: @"手动地址"} mutableCopy];
        if (code.length) disk[@"code"] = code;
        [disk writeToFile:@"/var/mobile/Library/Preferences/com.leemin.helium.hfmanual.plist" atomically:YES];
        @synchronized ([HWeatherController class]) { HFManualActive = YES; HFManualCode = code; HFLocNames = [names copy]; HFCMALastPlace = nil; HFCMALastAttempt = nil; HFCMAData = nil; }
        HFDiag(@"SAVE code=%@ label=%@", code ?: @"-", label);
        HFCMASchedule(nil);
    } else {
        for (NSString *k in @[@"HFWeatherManualNames", @"HFWeatherManualLabel", @"HFWeatherManualCode"]) [ud removeObjectForKey:k];
        [ud synchronize];
        [@{@"auto": @YES} writeToFile:@"/var/mobile/Library/Preferences/com.leemin.helium.hfmanual.plist" atomically:YES];
        @synchronized ([HWeatherController class]) { HFManualActive = NO; HFManualCode = nil; HFLocNames = nil; HFCMALastPlace = nil; HFCMALastAttempt = nil; HFCMAData = nil; }
        [[HFWeatherLocation shared] start];
    }
    // Same Darwin notification Helium posts from its own Save button. Without
    // it the HUD waits for the widget's refresh interval (600s in this user's set).
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.leemin.helium.hfmanual.plist"];
    if (!saved[@"code"]) notify_post("com.leemin.notification.hud.reload");
}

@interface HWeatherController (HeliumWeatherFix)
- (NSDictionary *)hf_weatherData:(double)fontSize;
- (NSString *)hf_temperature:(BOOL)withSymbol;
- (NSString *)hf_feelsLike:(BOOL)withSymbol;
- (NSString *)hf_highDescription:(BOOL)withSymbol;
- (NSString *)hf_lowDescription:(BOOL)withSymbol;
- (NSString *)hf_humidity:(BOOL)withSymbol;
- (NSString *)hf_locationName;
- (NSString *)hf_conditionsDescription;
- (NSString *)hf_conditionsEmoji;
- (UIImage *)hf_conditionsImage2:(double)fontSize;
- (UIImage *)hf_conditionsImage;
- (NSString *)hf_windSpeed:(BOOL)withUnit;
- (NSString *)hf_windDirection:(BOOL)shortDescription;
- (NSString *)hf_visibility:(BOOL)withUnit;
- (NSString *)hf_precipitationNextHour:(BOOL)withSymbol;
- (NSString *)hf_precipitationPast24Hours:(BOOL)withUnit;
- (NSString *)hf_pressure:(BOOL)withUnit;
- (NSString *)hf_UVIndex;
- (NSString *)hf_airQualityIndex;
- (void)hf_updateModel;
@end

@implementation HWeatherController (HeliumWeatherFix)
- (NSDictionary *)hf_weatherData:(double)fontSize {
    [[HFWeatherLocation shared] start];
    HFCMASchedule(nil);
    NSDictionary *cma = HFCmacurrent();
    HFDiag(@"render manual=%@ names=%@ data=%@ temp=%@", HFManualCode ?: @"-", [HFLocNames componentsJoinedByString:@"|"], cma ? @"YES" : @"NO", cma[@"temp"] ?: @"-");
    NSMutableDictionary *data = [NSMutableDictionary dictionary];
    data[@"conditions"] = [self conditionsDescription];
    data[@"conditions_image"] = [self conditionsImage2:fontSize];
    data[@"conditions_image2"] = [self conditionsImage];
    data[@"conditions_emoji"] = [self conditionsEmoji];
    data[@"location"] = [self locationName];
    data[@"temperature"] = [self temperature];
    data[@"temperature_with_symbol"] = [self temperature:YES];
    data[@"low_temperature"] = [self lowDescription];
    data[@"low_temperature_with_symbol"] = [self lowDescription:YES];
    data[@"high_temperature"] = [self highDescription];
    data[@"high_temperature_with_symbol"] = [self highDescription:YES];
    data[@"feels_like"] = [self feelsLike];
    data[@"feels_like_with_symbol"] = [self feelsLike:YES];
    data[@"wind_speed"] = [self windSpeed:NO];
    data[@"wind_speed_with_unit"] = [self windSpeed:YES];
    data[@"wind_direction"] = [self windDirection:NO];
    data[@"wind_direction_short"] = [self windDirection:YES];
    data[@"humidity"] = [self humidity];
    data[@"humidity_with_symbol"] = [self humidity:YES];
    data[@"visibility"] = @"--";
    data[@"visibility_with_unit"] = @"--";
    data[@"uv_index"] = @"--";
    data[@"aqi"] = [self airQualityIndex];
    data[@"pressure"] = [self pressure];
    data[@"pressure_with_unit"] = [self pressure:YES];
    data[@"precipitation_next_hour"] = @"--";
    data[@"precipitation_next_hour_with_symbol"] = @"--";
    data[@"precipitation_percent_next_hour"] = @"--";
    data[@"precipitation_percent_next_hour_with_symbol"] = @"--";
    data[@"precipitation_24h"] = @"--";
    data[@"precipitation_24h_with_unit"] = @"--";
    data[@"precipitation_grade"] = cma[@"precipText"] ?: @"--";
    return [data copy];
}

- (NSString *)hf_formatTemperature:(double)c withSymbol:(BOOL)withSymbol {
    if (self.useFahrenheit) c = c * 9.0 / 5.0 + 32.0;
    return withSymbol ? [NSString stringWithFormat:@"%.0f°", c] : [NSString stringWithFormat:@"%.0f", c];
}

- (NSString *)hf_temperature:(BOOL)withSymbol {
    NSDictionary *c = HFCmacurrent();
    if (c) return [self hf_formatTemperature:[c[@"temp"] doubleValue] withSymbol:withSymbol];
    return @"--";
}

- (NSString *)hf_feelsLike:(BOOL)withSymbol {
    NSDictionary *c = HFCmacurrent();
    if (c) return [self hf_formatTemperature:[c[@"feels"] doubleValue] withSymbol:withSymbol];
    return @"--";
}

- (NSString *)hf_highDescription:(BOOL)withSymbol {
    NSDictionary *c = HFCmacurrent();
    if (c && c[@"high"]) return [self hf_formatTemperature:[c[@"high"] doubleValue] withSymbol:withSymbol];
    return @"--";
}

- (NSString *)hf_lowDescription:(BOOL)withSymbol {
    NSDictionary *c = HFCmacurrent();
    if (c && c[@"low"]) return [self hf_formatTemperature:[c[@"low"] doubleValue] withSymbol:withSymbol];
    return @"--";
}

- (NSString *)hf_humidity:(BOOL)withSymbol {
    NSDictionary *c = HFCmacurrent();
    if (c) {
        double h = [c[@"humidity"] doubleValue];
        return withSymbol ? [NSString stringWithFormat:@"%.0f%%", h] : [NSString stringWithFormat:@"%.0f", h];
    }
    return @"--";
}

- (NSString *)hf_locationName {
    NSDictionary *c = HFCmacurrent();
    if (c && [c[@"name"] length]) return c[@"name"];
    return @"--";
}

- (void)hf_updateModel {
    [[HFWeatherLocation shared] start];
    HFCMASchedule(nil);
}

- (NSString *)hf_conditionsDescription {
    NSDictionary *c = HFCmacurrent();
    if (c && [c[@"text"] length]) return c[@"text"];
    return @"--";
}

- (NSString *)hf_conditionsEmoji {
    NSDictionary *c = HFCmacurrent();
    if (c && [c[@"text"] length]) {
        NSString *t = c[@"text"];
        if ([t containsString:@"雷"]) return @"⛈️";
        if ([t containsString:@"雪"] || [t containsString:@"雹"]) return @"🌨️";
        if ([t containsString:@"雨"]) return @"🌧️";
        if ([t containsString:@"雾"] || [t containsString:@"霾"]) return @"🌫️";
        if ([t containsString:@"沙"] || [t containsString:@"尘"]) return @"🌪️";
        if ([t containsString:@"阴"]) return @"☁️";
        if ([t containsString:@"云"]) return @"⛅️";
        NSInteger hour = [[NSCalendar currentCalendar] component:NSCalendarUnitHour fromDate:[NSDate date]];
        return (hour >= 18 || hour < 6) ? @"🌙" : @"☀️";
    }
    return @"⏳";
}

- (UIImage *)hf_conditionsImage2:(double)fontSize {
    NSDictionary *c = HFCmacurrent();
    if (c && [c[@"text"] length]) {
        NSString *t = c[@"text"]; NSString *name = @"cloud.sun.fill";
        if ([t containsString:@"雷"]) name = @"cloud.bolt.rain.fill";
        else if ([t containsString:@"雪"] || [t containsString:@"雹"]) name = @"cloud.snow.fill";
        else if ([t containsString:@"雨"]) name = @"cloud.rain.fill";
        else if ([t containsString:@"雾"] || [t containsString:@"霾"]) name = @"cloud.fog.fill";
        else if ([t containsString:@"阴"]) name = @"cloud.fill";
        else if ([t containsString:@"晴"]) { NSInteger h = [[NSCalendar currentCalendar] component:NSCalendarUnitHour fromDate:[NSDate date]]; name = (h >= 18 || h < 6) ? @"moon.fill" : @"sun.max.fill"; }
        return [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:fontSize]];
    }
    return [UIImage systemImageNamed:@"questionmark.circle.fill" withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:fontSize]];
}

- (UIImage *)hf_conditionsImage {
    return [self hf_conditionsImage2:20.0];
}

- (NSString *)hf_windSpeed:(BOOL)withUnit {
    NSDictionary *c = HFCmacurrent();
    if (!c) return @"--";
    double v = [c[@"windSpeed"] doubleValue];
    return withUnit ? [NSString stringWithFormat:@"%.1f米/秒", v] : [NSString stringWithFormat:@"%.1f", v];
}

- (NSString *)hf_windDirection:(BOOL)shortDescription {
    NSDictionary *c = HFCmacurrent();
    NSString *d = c[@"windDirection"];
    if ([d isKindOfClass:[NSString class]] && d.length) return shortDescription ? [d stringByReplacingOccurrencesOfString:@"风" withString:@""] : d;
    return @"--";
}

// NMC has no visibility / UV / 24h total. Unavailable values are explicit.
- (NSString *)hf_visibility:(BOOL)withUnit { return @"--"; }
- (NSString *)hf_precipitationPast24Hours:(BOOL)withUnit { return @"--"; }
- (NSString *)hf_UVIndex { return @"--"; }
- (NSString *)hf_airQualityIndex {
    NSDictionary *c = HFCmacurrent();
    if (c && c[@"aqi"]) return [NSString stringWithFormat:@"%.0f", [c[@"aqi"] doubleValue]];
    return @"--";
}

- (NSString *)hf_pressure:(BOOL)withUnit {
    NSDictionary *c = HFCmacurrent();
    if (!c || !c[@"pressure"]) return @"--";
    double v = [c[@"pressure"] doubleValue];
    return withUnit ? [NSString stringWithFormat:@"%.0f百帕", v] : [NSString stringWithFormat:@"%.0f", v];
}
@end

__attribute__((constructor))
static void HeliumWeatherFixInit(void) {
    @autoreleasepool {
        HFExchangeClass(objc_getClass("WeatherUtils"),
                        @selector(formatWeatherData:format:),
                        @selector(hf_formatWeatherData:format:));
        HFExchangeInstance(objc_getClass("HWeatherController"),
                           @selector(weatherData:),
                           @selector(hf_weatherData:));
        Class hwc = objc_getClass("HWeatherController");
        HFExchangeInstance(hwc, @selector(temperature:), @selector(hf_temperature:));
        HFExchangeInstance(hwc, @selector(feelsLike:), @selector(hf_feelsLike:));
        HFExchangeInstance(hwc, @selector(highDescription:), @selector(hf_highDescription:));
        HFExchangeInstance(hwc, @selector(lowDescription:), @selector(hf_lowDescription:));
        HFExchangeInstance(hwc, @selector(humidity:), @selector(hf_humidity:));
        HFExchangeInstance(hwc, @selector(locationName), @selector(hf_locationName));
        HFExchangeInstance(hwc, @selector(conditionsDescription), @selector(hf_conditionsDescription));
        HFExchangeInstance(hwc, @selector(conditionsEmoji), @selector(hf_conditionsEmoji));
        HFExchangeInstance(hwc, @selector(conditionsImage2:), @selector(hf_conditionsImage2:));
        HFExchangeInstance(hwc, @selector(conditionsImage), @selector(hf_conditionsImage));
        HFExchangeInstance(hwc, @selector(windSpeed:), @selector(hf_windSpeed:));
        HFExchangeInstance(hwc, @selector(windDirection:), @selector(hf_windDirection:));
        HFExchangeInstance(hwc, @selector(visibility:), @selector(hf_visibility:));
        HFExchangeInstance(hwc, @selector(precipitationPast24Hours:), @selector(hf_precipitationPast24Hours:));
        HFExchangeInstance(hwc, @selector(pressure:), @selector(hf_pressure:));
        HFExchangeInstance(hwc, @selector(UVIndex), @selector(hf_UVIndex));
        HFExchangeInstance(hwc, @selector(airQualityIndex), @selector(hf_airQualityIndex));
        HFExchangeInstance(hwc, @selector(updateModel), @selector(hf_updateModel));
        HFExchangeInstance(objc_getClass("QWeather"),
                           @selector(precipitationNextHour:),
                           @selector(hf_precipitationNextHour:));
        NSLog(@"[HeliumWeatherFix] loaded (format aliases + precipitation fields + dynamic CMA source)");
    }
}
