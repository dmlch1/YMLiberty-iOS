#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <Security/Security.h>
#import <objc/runtime.h>
#import <mach-o/dyld.h>
#import "fishhook.h"

// Forward declarations для Swift-классов из того же таргета YMLibertyTweak
@interface LibertyDatabase : NSObject
+ (instancetype)shared;
- (void)bootstrap;
- (NSURL * _Nullable)resolveAudioURLFor:(NSURL *)originalURL;
@end

@interface LibertyNetworkHook : NSObject
+ (void)install;
+ (NSArray<Class> *)injectProtocolClassInto:(NSArray<Class> * _Nullable)existing;
+ (BOOL)isBypassSession:(NSURLSessionConfiguration *)config;
@end

@interface LibertyFloatingOverlay : NSObject
+ (instancetype)shared;
- (void)install;
@end

static void ymliberty_appendLineToPath(NSString *logPath, NSData *data) {
    NSString *dir = [logPath stringByDeletingLastPathComponent];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nil];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:logPath];
    if (handle) {
        [handle seekToEndOfFile];
        [handle writeData:data];
        [handle closeFile];
    } else {
        [data writeToFile:logPath atomically:YES];
    }
}

static void ymliberty_sendRemoteLog(NSData *data, BOOL waitBriefly) {
    @try {
        NSString *urlString = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"YMLibertyLogURL"];
        if (urlString.length == 0) {
            return;
        }
        NSURL *url = [NSURL URLWithString:urlString];
        if (url == nil) {
            return;
        }

        NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:3.0];
        req.HTTPMethod = @"POST";
        [req setValue:@"text/plain; charset=utf-8" forHTTPHeaderField:@"Content-Type"];
        [req setValue:@"YMLiberty-iOS-BootLog" forHTTPHeaderField:@"User-Agent"];
        req.HTTPBody = data;

        NSURLSessionConfiguration *cfg = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        cfg.timeoutIntervalForRequest = 3.0;
        cfg.timeoutIntervalForResource = 3.0;
        objc_setAssociatedObject(cfg, @selector(ymliberty_protocolClasses), @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSURLSession *session = [NSURLSession sessionWithConfiguration:cfg];

        dispatch_semaphore_t sem = waitBriefly ? dispatch_semaphore_create(0) : NULL;
        NSURLSessionDataTask *task = [session dataTaskWithRequest:req
                                                completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
            if (sem) {
                dispatch_semaphore_signal(sem);
            }
            [session finishTasksAndInvalidate];
        }];
        [task resume];

        if (sem) {
            dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)));
        }
    } @catch (NSException *ignored) {
    }
}

void YMLibertyWriteBootLog(NSString *message) {
    @try {
        NSString *line = [NSString stringWithFormat:@"[%@] %@\n", [NSDate date], message];
        NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
        if (data == nil) {
            return;
        }
        // Пишем в Documents/ymliberty_boot.log (видно в приложении «Файлы» на iPhone)
        NSString *docsDir = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES).firstObject;
        if (docsDir.length > 0) {
            ymliberty_appendLineToPath([docsDir stringByAppendingPathComponent:@"ymliberty_boot.log"], data);
        }
        // Дублируем в Library/Caches/YMLiberty/boot.log
        NSString *cachesDir = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
        if (cachesDir.length > 0) {
            ymliberty_appendLineToPath([[cachesDir stringByAppendingPathComponent:@"YMLiberty"] stringByAppendingPathComponent:@"boot.log"], data);
        }
        // Если в Info.plist задан YMLibertyLogURL — отправляем лог POST-запросом на сервер
        BOOL isCrash = [message hasPrefix:@"[CRASH]"];
        ymliberty_sendRemoteLog(data, isCrash);
    } @catch (NSException *ignored) {
    }
}

static void ymliberty_writeBootLog(NSString *message) {
    YMLibertyWriteBootLog(message);
}

// MARK: - Вспомогательная функция безопасного swizzling

static void ymliberty_swizzleInstanceMethod(Class cls, SEL originalSelector, SEL swizzledSelector) {
    if (!cls || !originalSelector || !swizzledSelector) {
        return;
    }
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
    @try {
        if (URL != nil) {
            NSURL *replacement = [[LibertyDatabase shared] resolveAudioURLFor:URL];
            if (replacement != nil) {
                targetURL = replacement;
            }
        }
    } @catch (NSException *exception) {
        ymliberty_writeBootLog([NSString stringWithFormat:@"AVURLAsset hook exception: %@", exception]);
    }
    return [self ymliberty_initWithURL:targetURL options:options];
}

@end

// MARK: - 2. Хук NSURLSessionConfiguration (безопасный инжект URLProtocol)

@implementation NSURLSessionConfiguration (YMLibertyHook)

- (NSArray<Class> *)ymliberty_protocolClasses {
    NSArray<Class> *existing = [self ymliberty_protocolClasses];
    @try {
        // Не трогаем background-сессии и наши внутренние bypass-сессии (предотвращает краши и рекурсию)
        if (self.identifier != nil) {
            return existing;
        }
        NSNumber *isRemoteLogBypass = objc_getAssociatedObject(self, @selector(ymliberty_protocolClasses));
        if (isRemoteLogBypass.boolValue || [LibertyNetworkHook isBypassSession:self]) {
            return existing;
        }
        return [LibertyNetworkHook injectProtocolClassInto:existing];
    } @catch (NSException *exception) {
        ymliberty_writeBootLog([NSString stringWithFormat:@"protocolClasses hook exception: %@", exception]);
        return existing;
    }
}

@end

// MARK: - 3. Хук NSFileManager (фикс краша AppMetrica при sideload без App Group)

@implementation NSFileManager (YMLibertyHook)

- (NSURL *)ymliberty_containerURLForSecurityApplicationGroupIdentifier:(NSString *)groupIdentifier {
    NSURL *url = [self ymliberty_containerURLForSecurityApplicationGroupIdentifier:groupIdentifier];
    if (url != nil) {
        return url;
    }

    @try {
        NSURL *appSupport = [[self URLsForDirectory:NSApplicationSupportDirectory inDomains:NSUserDomainMask] firstObject];
        if (appSupport == nil) {
            appSupport = [NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES];
        }
        NSString *safeName = groupIdentifier.length > 0 ? groupIdentifier : @"default_group";
        NSURL *fallbackDir = [[appSupport URLByAppendingPathComponent:@"YMLibertyAppGroups" isDirectory:YES]
                              URLByAppendingPathComponent:safeName isDirectory:YES];
        [self createDirectoryAtURL:fallbackDir withIntermediateDirectories:YES attributes:nil error:nil];
        return fallbackDir;
    } @catch (NSException *exception) {
        ymliberty_writeBootLog([NSString stringWithFormat:@"NSFileManager hook exception: %@", exception]);
        return nil;
    }
}

@end

// MARK: - Поздняя инициализация после полного старта UI

static void ymliberty_probeKeychain(void);

static void ymliberty_startRuntimeHooks(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            @autoreleasepool {
                @try {
                    ymliberty_writeBootLog(@"[3] Starting deferred runtime hooks");

                    // 1. Запускаем загрузку и кэширование баз
                    [[LibertyDatabase shared] bootstrap];
                    ymliberty_writeBootLog(@"[4] LibertyDatabase bootstrapped");

                    // 2. Регистрируем сетевой перехватчик
                    [LibertyNetworkHook install];

                    // 3. Swizzle NSURLSessionConfiguration.protocolClasses (только non-background и non-bypass)
                    Class nsurlSessionConfigClass = NSClassFromString(@"__NSCFURLSessionConfiguration") ?: [NSURLSessionConfiguration class];
                    ymliberty_swizzleInstanceMethod(nsurlSessionConfigClass,
                                                    @selector(protocolClasses),
                                                    @selector(ymliberty_protocolClasses));
                    ymliberty_writeBootLog(@"[5] Network hook installed");

                    // 4. Swizzle AVURLAsset.initWithURL:options:
                    ymliberty_swizzleInstanceMethod([AVURLAsset class],
                                                    @selector(initWithURL:options:),
                                                    @selector(ymliberty_initWithURL:options:));
                    ymliberty_writeBootLog(@"[6] AVURLAsset hook installed");

                    // 5. Подключаем плавающий значок настроек поверх UI
                    [[LibertyFloatingOverlay shared] install];
                    ymliberty_writeBootLog(@"[7] Floating overlay installed");

                    // 6. Диагностика Keychain Access Group для отладки Yandex ID Unauthorized
                    ymliberty_probeKeychain();
                } @catch (NSException *exception) {
                    ymliberty_writeBootLog([NSString stringWithFormat:@"Init error: %@", exception]);
                    NSLog(@"[YMLiberty] Init error: %@", exception);
                }
            }
        });
    });
}

// MARK: - Точка входа при загрузке YMLibertyTweak.dylib в процесс iOS

static void ymliberty_probeKeychain(void) {
    @try {
        NSString *svc = @"com.ymliberty.kc.probe";
        NSString *acct = @"probe";
        NSDictionary *delQ = @{
            (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
            (__bridge id)kSecAttrService: svc,
            (__bridge id)kSecAttrAccount: acct
        };
        SecItemDelete((__bridge CFDictionaryRef)delQ);

        NSDictionary *addQ = @{
            (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
            (__bridge id)kSecAttrService: svc,
            (__bridge id)kSecAttrAccount: acct,
            (__bridge id)kSecValueData: [@"ok" dataUsingEncoding:NSUTF8StringEncoding],
            (__bridge id)kSecReturnAttributes: @YES
        };
        CFTypeRef result = NULL;
        OSStatus addStatus = SecItemAdd((__bridge CFDictionaryRef)addQ, &result);
        NSString *agrp = @"<none>";
        if (addStatus == errSecSuccess && result != NULL) {
            NSDictionary *attrs = (__bridge_transfer NSDictionary *)result;
            id rawAgrp = attrs[(__bridge id)kSecAttrAccessGroup];
            if ([rawAgrp isKindOfClass:[NSString class]]) {
                agrp = rawAgrp;
            }
        }
        SecItemDelete((__bridge CFDictionaryRef)delQ);

        // Проверяем, доступна ли группа ru.yandex.mobile.auth с текущим Team ID
        NSString *teamPrefix = @"";
        NSRange dotRange = [agrp rangeOfString:@"."];
        if (dotRange.location != NSNotFound) {
            teamPrefix = [agrp substringToIndex:dotRange.location];
        }
        NSString *authGroup = teamPrefix.length > 0
            ? [NSString stringWithFormat:@"%@.ru.yandex.mobile.auth", teamPrefix]
            : @"ru.yandex.mobile.auth";
        NSDictionary *authProbeQ = @{
            (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
            (__bridge id)kSecAttrService: svc,
            (__bridge id)kSecAttrAccount: acct,
            (__bridge id)kSecAttrAccessGroup: authGroup
        };
        OSStatus authStatus = SecItemCopyMatching((__bridge CFDictionaryRef)authProbeQ, NULL);

        // Также проверяем оригинальный app-group и bundle id
        NSString *bundleID = [[NSBundle mainBundle] bundleIdentifier] ?: @"<nil>";
        NSURL *origGrp = [[NSFileManager defaultManager] containerURLForSecurityApplicationGroupIdentifier:@"group.ru.yandex.mobile.music"];
        ymliberty_writeBootLog([NSString stringWithFormat:@"[KEYCHAIN] bundle=%@ default_agrp=%@ add_status=%d auth_group=%@ auth_status=%d orig_appgrp=%@",
                                bundleID, agrp, (int)addStatus, authGroup, (int)authStatus, origGrp.lastPathComponent ?: @"<nil>"]);
    } @catch (NSException *exception) {
        ymliberty_writeBootLog([NSString stringWithFormat:@"[KEYCHAIN] probe error: %@", exception]);
    }
}

static NSUncaughtExceptionHandler *gPrevExceptionHandler = NULL;

static void ymliberty_uncaughtExceptionHandler(NSException *exception) {
    ymliberty_writeBootLog([NSString stringWithFormat:@"[CRASH] %@: %@\n%@",
                            exception.name,
                            exception.reason,
                            [exception.callStackSymbols componentsJoinedByString:@"\n"]]);
    if (gPrevExceptionHandler) {
        gPrevExceptionHandler(exception);
    }
}

// MARK: - Keychain Access Group Fix (SecItem* через fishhook для sideloaded Yandex ID)

static OSStatus (*orig_SecItemAdd)(CFDictionaryRef, CFTypeRef *) = NULL;
static OSStatus (*orig_SecItemCopyMatching)(CFDictionaryRef, CFTypeRef *) = NULL;
static OSStatus (*orig_SecItemUpdate)(CFDictionaryRef, CFDictionaryRef) = NULL;
static OSStatus (*orig_SecItemDelete)(CFDictionaryRef) = NULL;
static int gKeychainFixCount = 0;

static CFDictionaryRef ymliberty_stripAccessGroup(CFDictionaryRef query) {
    if (query == NULL) {
        return NULL;
    }
    NSDictionary *dict = (__bridge NSDictionary *)query;
    if (dict[(__bridge id)kSecAttrAccessGroup] == nil) {
        return NULL;
    }
    NSMutableDictionary *copy = [dict mutableCopy];
    [copy removeObjectForKey:(__bridge id)kSecAttrAccessGroup];
    return (__bridge_retained CFDictionaryRef)copy;
}

static void ymliberty_noteKeychainFix(const char *op) {
    int count = ++gKeychainFixCount;
    if (count <= 5 || count % 25 == 0) {
        ymliberty_writeBootLog([NSString stringWithFormat:@"[KEYCHAIN_FIX] %s rescued -34018 (total=%d)", op, count]);
    }
}

static OSStatus ymliberty_SecItemAdd(CFDictionaryRef attributes, CFTypeRef *result) {
    OSStatus (*fn)(CFDictionaryRef, CFTypeRef *) = orig_SecItemAdd ?: SecItemAdd;
    OSStatus status = fn(attributes, result);
    if (status == errSecMissingEntitlement) {
        CFDictionaryRef fixed = ymliberty_stripAccessGroup(attributes);
        if (fixed != NULL) {
            status = fn(fixed, result);
            CFRelease(fixed);
            ymliberty_noteKeychainFix("SecItemAdd");
        }
    }
    return status;
}

static OSStatus ymliberty_SecItemCopyMatching(CFDictionaryRef query, CFTypeRef *result) {
    OSStatus (*fn)(CFDictionaryRef, CFTypeRef *) = orig_SecItemCopyMatching ?: SecItemCopyMatching;
    OSStatus status = fn(query, result);
    if (status == errSecMissingEntitlement) {
        CFDictionaryRef fixed = ymliberty_stripAccessGroup(query);
        if (fixed != NULL) {
            status = fn(fixed, result);
            CFRelease(fixed);
            ymliberty_noteKeychainFix("SecItemCopyMatching");
        }
    }
    return status;
}

static OSStatus ymliberty_SecItemUpdate(CFDictionaryRef query, CFDictionaryRef attributesToUpdate) {
    OSStatus (*fn)(CFDictionaryRef, CFDictionaryRef) = orig_SecItemUpdate ?: SecItemUpdate;
    OSStatus status = fn(query, attributesToUpdate);
    if (status == errSecMissingEntitlement) {
        CFDictionaryRef fixedQuery = ymliberty_stripAccessGroup(query);
        CFDictionaryRef fixedAttrs = ymliberty_stripAccessGroup(attributesToUpdate);
        if (fixedQuery != NULL || fixedAttrs != NULL) {
            status = fn(fixedQuery ?: query, fixedAttrs ?: attributesToUpdate);
            if (fixedQuery != NULL) CFRelease(fixedQuery);
            if (fixedAttrs != NULL) CFRelease(fixedAttrs);
            ymliberty_noteKeychainFix("SecItemUpdate");
        }
    }
    return status;
}

static OSStatus ymliberty_SecItemDelete(CFDictionaryRef query) {
    OSStatus (*fn)(CFDictionaryRef) = orig_SecItemDelete ?: SecItemDelete;
    OSStatus status = fn(query);
    if (status == errSecMissingEntitlement) {
        CFDictionaryRef fixed = ymliberty_stripAccessGroup(query);
        if (fixed != NULL) {
            status = fn(fixed);
            CFRelease(fixed);
            ymliberty_noteKeychainFix("SecItemDelete");
        }
    }
    return status;
}

static void ymliberty_installKeychainFix(void) {
    @try {
        struct rebinding rebindings[4] = {
            { "SecItemAdd", (void *)ymliberty_SecItemAdd, (void **)&orig_SecItemAdd },
            { "SecItemCopyMatching", (void *)ymliberty_SecItemCopyMatching, (void **)&orig_SecItemCopyMatching },
            { "SecItemUpdate", (void *)ymliberty_SecItemUpdate, (void **)&orig_SecItemUpdate },
            { "SecItemDelete", (void *)ymliberty_SecItemDelete, (void **)&orig_SecItemDelete }
        };
        const struct mach_header *mainHeader = _dyld_get_image_header(0);
        intptr_t mainSlide = _dyld_get_image_vmaddr_slide(0);
        if (mainHeader != NULL) {
            int rc = rebind_symbols_image((void *)mainHeader, mainSlide, rebindings, 4);
            ymliberty_writeBootLog([NSString stringWithFormat:@"[KEYCHAIN_FIX] rebind_symbols_image rc=%d origAdd=%d origCopy=%d",
                                    rc, orig_SecItemAdd != NULL, orig_SecItemCopyMatching != NULL]);
        }
    } @catch (NSException *exception) {
        ymliberty_writeBootLog([NSString stringWithFormat:@"[KEYCHAIN_FIX] install error: %@", exception]);
    }
}

__attribute__((constructor))
static void YMLibertyTweakInit(void) {
    ymliberty_writeBootLog(@"[1] Constructor entered (build with KeychainFix + Documents boot.log)");

    static dispatch_once_t ctorOnce;
    dispatch_once(&ctorOnce, ^{
        // 0. Сразу фиксим Keychain Access Groups (-34018 -> default wildcard agrp) для Yandex ID
        ymliberty_installKeychainFix();

        // 1. Сразу (до старта AppMetrica) ставим фикс App Group, чтобы не было SIGABRT на fileURLWithPath:nil
        @try {
            ymliberty_swizzleInstanceMethod([NSFileManager class],
                                            @selector(containerURLForSecurityApplicationGroupIdentifier:),
                                            @selector(ymliberty_containerURLForSecurityApplicationGroupIdentifier:));
            ymliberty_writeBootLog(@"[2] NSFileManager App Group fallback installed");
        } @catch (NSException *exception) {
            ymliberty_writeBootLog([NSString stringWithFormat:@"NSFileManager swizzle error: %@", exception]);
        }

        // Перехват необработанных Obj-C исключений — пишем причину и стек в Documents/ymliberty_boot.log перед вылетом
        @try {
            gPrevExceptionHandler = NSGetUncaughtExceptionHandler();
            NSSetUncaughtExceptionHandler(&ymliberty_uncaughtExceptionHandler);
        } @catch (NSException *ignored) {
        }

        // Остальные хуки включаем только после того, как приложение реально стало активным
        __block id observer = nil;
        observer = [[NSNotificationCenter defaultCenter]
                    addObserverForName:UIApplicationDidBecomeActiveNotification
                    object:nil
                    queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification * _Nonnull note) {
            if (observer) {
                [[NSNotificationCenter defaultCenter] removeObserver:observer];
                observer = nil;
            }
            ymliberty_startRuntimeHooks();
        }];
    });
}
