//
//  FanqieAdBlock.m
//  番茄小说 (com.dragon.read) 去广告 dylib
//
//  运行时遍历 ObjC 类，按广告相关 selector 精确匹配并替换实现。
//  不硬编码类名：类名随版本变化时依旧生效。
//  只替换类自身实现的方法，不触碰继承链。
//
//  规则来源：longlonng/DragonAdBlock 从番茄小说 7.4.9 砸壳 IPA
//  的 __objc_methname 段实测提取的 40 条 selector（仅个人设备使用）。
//

#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <stdio.h>
#import <stdlib.h>
#import <string.h>

#ifndef FANQIE_ADBLOCK_DEFAULT_LEVEL
#define FANQIE_ADBLOCK_DEFAULT_LEVEL 1
#endif

typedef enum {
    FABReturnVoid = 0,
    FABReturnNO,
    FABReturnYES,
    FABReturnNil,
    FABReturnZero
} FABReturnKind;

typedef struct {
    const char *selector;
    FABReturnKind kind;
    int level;            // 1 = 安全（默认启用）；2 = 激进（返回 nil，可能崩溃）
} FABRule;

static const FABRule kRules[] = {
    // ---- 开屏广告：能否展示 ----
    { "canShowSplashInHostWithModel:",        FABReturnNO,   1 },
    { "canShowSplashWithModel:callback:",     FABReturnNO,   1 },
    { "canShowSemiRealtimeSplashWithModel:",  FABReturnNO,   1 },
    { "canAwesomeSplashShow",                 FABReturnNO,   1 },
    { "enableSplashShow",                     FABReturnNO,   1 },
    { "isBidSplashCanShow",                   FABReturnNO,   1 },

    // ---- 开屏广告：展示入口 ----
    { "displaySplashOnWindow:showType:isWarmStart:",  FABReturnVoid, 1 },
    { "displayOriginalSplashOnWindow:withModel:",     FABReturnVoid, 1 },
    { "displaySemiRealtimeSplashWithModel:reason:",   FABReturnVoid, 1 },
    { "displaySemiRealtimeSplashOnWindow:isWarmStart:", FABReturnVoid, 1 },
    { "displaySplashWithModel:finishReason:",         FABReturnVoid, 1 },

    // ---- 插屏 / 补丁广告 ----
    { "addInsertAdViewController:animated:completion:",        FABReturnVoid, 1 },
    { "addPatchAdViewController:animated:newStyle:completion:", FABReturnVoid, 1 },

    // ---- 开关类 ----
    { "enableInsertAd",                       FABReturnNO, 1 },
    { "enableInsertAd:",                      FABReturnVoid, 1 },
    { "enableMultiAdRequestInPlotTouchAd",    FABReturnNO, 1 },
    { "enableMultiAdRequestInReaderFlowAd",   FABReturnNO, 1 },
    { "enableFeedAd",                         FABReturnNO, 2 },
    { "enableHomePageFeedAd",                 FABReturnNO, 2 },

    // ---- 广告视图创建 / 获取 ----
    { "createFeedAdView",                                          FABReturnNil, 2 },
    { "createHomePageAdViewWithSeriesId:episodeIndex:cellMaterielData:", FABReturnNil, 2 },
    { "createChapterEndCommentAdCellWithModel:collectionContext:forSectionController:atIndex:", FABReturnNil, 2 },
    { "createParagraphCommentAdCellWithModel:collectionContext:forSectionController:atIndex:", FABReturnNil, 2 },
    { "getAdView",                                                 FABReturnNil, 2 },
    { "getAdViewWithAdData:",                                      FABReturnNil, 2 },
    { "getAdViewWithModel:delegate:",                              FABReturnNil, 2 },
    { "getBottomBannerAdViewWithData:lynxViewDelegate:",           FABReturnNil, 2 },
    { "getFullScreenAdViewWithSeriesId:episodeIndex:",             FABReturnNil, 2 },
    { "getEmptyFullScreenAdViewWithSeriesId:episodeIndex:",        FABReturnNil, 2 },
    { "getFeedCoinInspireAdView",                                  FABReturnNil, 2 },
    { "getCommentAdViewWithContentModel:",                         FABReturnNil, 2 },
    { "getCommentAdViewWithContentModel:isDarkMode:",              FABReturnNil, 2 },
    { "addAdView",                                                 FABReturnVoid, 2 },
    { "addInVideoPatchAdView",                                     FABReturnVoid, 2 },

    // ---- 激励视频 / 广告 Manager 工厂 ----
    { "createRewardedVideoWithParams:completion:",                 FABReturnNil, 2 },
    { "createRewardedVideoWithParams:delegate:completion:",        FABReturnNil, 2 },
    { "createAdManagerIfNeedWithUniqueId:",                        FABReturnNil, 2 },
    { "createAdShortVideoCommonAdManager",                         FABReturnNil, 2 },
    { "createMUnionAdLoadService",                                 FABReturnNil, 2 },
    { "createStoryAdManager",                                      FABReturnNil, 2 },
};

static BOOL fab_ret_NO(id self, SEL _cmd) { return NO; }
static BOOL fab_ret_YES(id self, SEL _cmd) { return YES; }
static void fab_ret_void(id self, SEL _cmd) { }
static id   fab_ret_nil(id self, SEL _cmd) { return nil; }
static long fab_ret_zero(id self, SEL _cmd) { return 0; }

static IMP fab_imp_for(FABReturnKind kind) {
    switch (kind) {
        case FABReturnNO:   return (IMP)fab_ret_NO;
        case FABReturnYES:  return (IMP)fab_ret_YES;
        case FABReturnNil:  return (IMP)fab_ret_nil;
        case FABReturnZero: return (IMP)fab_ret_zero;
        case FABReturnVoid:
        default:            return (IMP)fab_ret_void;
    }
}

static int fab_clamp_level(int v) {
    if (v < 1) return 1;
    if (v > 2) return 2;
    return v;
}

static int fab_read_level(void) {
    // 1) 环境变量（高级用法：FANQIE_ADBLOCK_LEVEL=2）
    const char *env = getenv("FANQIE_ADBLOCK_LEVEL");
    if (env && *env) {
        return fab_clamp_level(atoi(env));
    }

    // 2) 配置文件：优先应用沙盒，其次越狱设备公共目录
    NSArray<NSString *> *paths = @[
        [NSHomeDirectory() stringByAppendingPathComponent:@"Documents/FanqieAdBlock.level"],
        [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Application Support/FanqieAdBlock.level"],
        @"/var/mobile/Documents/FanqieAdBlock.level"
    ];
    for (NSString *path in paths) {
        FILE *fp = fopen(path.UTF8String, "r");
        if (!fp) continue;
        int v = 0;
        int n = fscanf(fp, "%d", &v);
        fclose(fp);
        if (n == 1) {
            return fab_clamp_level(v);
        }
    }
    return FANQIE_ADBLOCK_DEFAULT_LEVEL;
}

static void fab_patch_class(Class cls, int maxLevel, int *patchedCount) {
    if (!cls) return;
    unsigned int methodCount = 0;
    Method *methods = class_copyMethodList(cls, &methodCount);
    if (!methods) return;

    for (unsigned int i = 0; i < methodCount; i++) {
        SEL sel = method_getName(methods[i]);
        const char *name = sel_getName(sel);
        if (!name) continue;
        for (size_t r = 0; r < sizeof(kRules) / sizeof(kRules[0]); r++) {
            if (kRules[r].level > maxLevel) continue;
            if (strcmp(name, kRules[r].selector) != 0) continue;
            IMP oldImp = method_getImplementation(methods[i]);
            IMP newImp = fab_imp_for(kRules[r].kind);
            if (oldImp != newImp) {
                method_setImplementation(methods[i], newImp);
                (*patchedCount)++;
                NSLog(@"[FanqieAdBlock] patched %s [%s %s] (level=%d)",
                      class_isMetaClass(cls) ? "+" : "-",
                      class_getName(cls), name, kRules[r].level);
            }
            break;
        }
    }
    free(methods);
}

static void fab_install_hooks(int maxLevel) {
    int classCount = objc_getClassList(NULL, 0);
    if (classCount <= 0) {
        NSLog(@"[FanqieAdBlock] objc_getClassList returned %d", classCount);
        return;
    }
    Class *classes = (Class *)calloc((size_t)classCount, sizeof(Class));
    if (!classes) return;
    classCount = objc_getClassList(classes, classCount);

    int patched = 0;
    for (int i = 0; i < classCount; i++) {
        Class cls = classes[i];
        // 实例方法
        fab_patch_class(cls, maxLevel, &patched);
        // 类方法（metaclass 上直接实现的方法）
        Class meta = object_getClass(cls);
        if (meta && class_isMetaClass(meta)) {
            fab_patch_class(meta, maxLevel, &patched);
        }
    }
    free(classes);

    NSLog(@"[FanqieAdBlock] done: scanned %d classes, patched %d methods (maxLevel=%d, totalRules=%zu)",
          classCount, patched, maxLevel, sizeof(kRules) / sizeof(kRules[0]));
}

__attribute__((constructor))
static void fab_init(void) {
    @autoreleasepool {
        int level = fab_read_level();
        NSLog(@"[FanqieAdBlock] init, defaultLevel=%d activeLevel=%d", FANQIE_ADBLOCK_DEFAULT_LEVEL, level);
        fab_install_hooks(level);
    }
}
