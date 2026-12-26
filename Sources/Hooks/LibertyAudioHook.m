#import <Foundation/Foundation.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>

// Forward declarations для Swift-классов из того же таргета YMLibertyTweak
@interface LibertyDatabase : NSObject
+ (instancetype)shared;
- (void)bootstrap;
- (NSURL * _Nullable)resolveAudioURLFor:(NSURL *)originalURL;
@end

@interface LibertyNetworkHook : NSObject
+ (void)install;
+ (NSArray<Class> *)injectProtocolClassInto:(NSArray<Class> * _Nullable)existing;
@end

@interface LibertyFloatingOverlay : NSObject
+ (instancetype)shared;
- (void)install;
@end

// MARK: - Вспомогательная функция безопасного swizzling

static void ymliberty_swizzleInstanceMethod(Class cls, SEL originalSelector, SEL swizzledSelector) {
    Method originalMethod = class_getInstanceMethod(cls, originalSelector);
    Method swizzledMethod = class_getInstanceMethod(cls, swizzledSelector);
    if (!originalMethod || !swizzledMethod) {
        return;
    }

    BOOL didAddMethod = class_addMethod(cls,
                                        originalSelector,
                                        method_getImplementation(swizzledMethod),
                                        method_getTypeEncoding(swizzledMethod));
    if (didAddMethod) {
        class_replaceMethod(cls,
                            swizzledSelector,
                            method_getImplementation(originalMethod),
                            method_getTypeEncoding(originalMethod));
    } else {
        method_exchangeImplementations(originalMethod, swizzledMethod);
    }
}

// MARK: - 1. Хук AVURLAsset (подмена аудиопотока перед воспроизведением)

@implementation AVURLAsset (YMLibertyHook)

- (instancetype)ymliberty_initWithURL:(NSURL *)URL options:(NSDictionary<NSString *, id> *)options {
    NSURL *targetURL = URL;
    if (URL != nil) {
        NSURL *replacement = [[LibertyDatabase shared] resolveAudioURLFor:URL];
        if (replacement != nil) {
            targetURL = replacement;
        }
    }
    return [self ymliberty_initWithURL:targetURL options:options];
}

@end

// MARK: - 2. Хук NSURLSessionConfiguration (инжект нашего URLProtocol в сессии Яндекса)

@implementation NSURLSessionConfiguration (YMLibertyHook)

- (NSArray<Class> *)ymliberty_protocolClasses {
    NSArray<Class> *existing = [self ymliberty_protocolClasses];
    return [LibertyNetworkHook injectProtocolClassInto:existing];
}

@end

// MARK: - 3. Хук NSFileManager (фикс краша AppMetrica при sideload без App Group)

@implementation NSFileManager (YMLibertyHook)

- (NSURL *)ymliberty_containerURLForSecurityApplicationGroupIdentifier:(NSString *)groupIdentifier {
    NSURL *url = [self ymliberty_containerURLForSecurityApplicationGroupIdentifier:groupIdentifier];
    if (url != nil) {
        return url;
    }

    // При переподписи через GBox / Sideloadly / AltStore у приложения нет оригинального App Group,
    // из-за чего AppMetrica получает nil и крашит +[NSURL fileURLWithPath:nil].
    // Отдаём безопасную папку внутри песочницы самого приложения.
    NSURL *appSupport = [[self URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask] firstObject];
    if (appSupport == nil) {
        appSupport = [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
    }
    NSString *safeName = groupIdentifier.length > 0 ? groupIdentifier : @"default_group";
    NSURL *fallbackDir = [[appSupport URLByAppendingPathComponent:@"YMLibertyAppGroups" isDirectory:YES]
                          URLByAppendingPathComponent:safeName isDirectory:YES];
    [self createDirectoryAtURL:fallbackDir withIntermediateDirectories:YES attributes:nil error:nil];
    return fallbackDir;
}

@end

// MARK: - Точка входа при загрузке YMLibertyTweak.dylib в процесс iOS

__attribute__((constructor))
static void YMLibertyTweakInit(void) {
    // Сразу (до старта AppMetrica) ставим фикс App Group, чтобы не было SIGABRT на fileURLWithPath:nil
    ymliberty_swizzleInstanceMethod([NSFileManager class],
                                    @selector(containerURLForSecurityApplicationGroupIdentifier:),
                                    @selector(ymliberty_containerURLForSecurityApplicationGroupIdentifier:));

    // Отложенная безопасная инициализация после старта UIApplicationMain,
    // чтобы не блокировать и не крашить dyld/Foundation при холодном запуске.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        @autoreleasepool {
            @try {
                // 1. Запускаем загрузку и кэширование баз
                [[LibertyDatabase shared] bootstrap];

                // 2. Регистрируем сетевой перехватчик
                [LibertyNetworkHook install];

                // 3. Swizzle NSURLSessionConfiguration.protocolClasses
                Class nsurlSessionConfigClass = NSClassFromString(@"__NSCFURLSessionConfiguration") ?: [NSURLSessionConfiguration class];
                ymliberty_swizzleInstanceMethod(nsurlSessionConfigClass,
                                                @selector(protocolClasses),
                                                @selector(ymliberty_protocolClasses));

                // 4. Swizzle AVURLAsset.initWithURL:options:
                ymliberty_swizzleInstanceMethod([AVURLAsset class],
                                                @selector(initWithURL:options:),
                                                @selector(ymliberty_initWithURL:options:));

                // 5. Подключаем плавающий значок настроек поверх UI
                [[LibertyFloatingOverlay shared] install];
            } @catch (NSException *exception) {
                NSLog(@"[YMLiberty] Init error: %@", exception);
            }
        }
    });
}
