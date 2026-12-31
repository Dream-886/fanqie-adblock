# FanqieAdBlock

番茄小说（`com.dragon.read`）iOS 去广告 dylib，arm64，iOS 15+。

## 原理

dylib 加载时遍历 ObjC 类（包括元类上的类方法），按 40 条广告相关 selector 精确匹配并替换实现：

- 不硬编码类名，类改名后仍然生效；只改类自身实现的方法，不动继承链。
- 两级开关：
  - **safe**（默认 level 1，17 条）：开屏判断/展示、插屏/补丁广告、部分开关，只返回 NO / void。
  - **full**（默认 level 2，40 条）：再加上信息流广告视图创建、激励视频/广告 Manager 工厂（返回 nil，个别版本可能崩溃，需要真机试）。
- 运行时可用配置覆盖默认级别：
  - 在 App 沙盒 `Documents/FanqieAdBlock.level` 放内容为 `1` 或 `2` 的文件；
  - 或越狱设备 `/var/mobile/Documents/FanqieAdBlock.level`；
  - 或环境变量 `FANQIE_ADBLOCK_LEVEL=1|2`。
- 日志前缀 `[FanqieAdBlock]`：可看到加载级别、patch 了哪些类/方法、总命中数。

selector 清单参考 [longlonng/DragonAdBlock](https://github.com/longlonng/DragonAdBlock) 对番茄小说 7.4.9 砸壳 IPA 的实测提取结果。

## 构建

GitHub Actions（`macos-latest`）自动用 `xcrun --sdk iphoneos clang` 编译，`ldid -S` 伪签名，artifact 上传：

- `FanqieAdBlock-safe.dylib`
- `FanqieAdBlock-full.dylib`

本地有 Mac 时执行 `./build.sh` 即可。

## 使用

把 dylib 注入番茄小说后，重启 App，在日志里确认出现：

```
[FanqieAdBlock] init, defaultLevel=2 activeLevel=2
[FanqieAdBlock] patched - [ClassName selector] (level=1)
[FanqieAdBlock] done: scanned N classes, patched M methods (maxLevel=2, totalRules=40)
```

注入方式取决于你的设备：TrollStore / TrollFools、LiveContainer 的 Tweaks（需用 LC 证书重签 dylib）、ESign/轻松签注入已签名的 IPA 等。

## 已知限制

- 只处理 Objective-C 广告入口；服务端下发、Swift/KMP 驱动的广告位可能仍需后续适配。
- `full` 版部分规则返回 nil，如遇闪退请改用 `safe` 版，或把 `FanqieAdBlock.level` 设为 `1`。
- 激励视频（看广告领金币/免费章节）在 `full` 版会失效。
- 仅供个人设备自用，可能违反 App 用户协议。
