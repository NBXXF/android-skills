# 路由解耦：URI 即页面级契约

> 路由不是"跳转工具"，是**跨模块的页面级 SPI**：URI 是契约，注册是绑定，拦截器是中间件。跳转只是它最浅的用法。

## 1. 为什么必须走路由

| 直接跳转的问题 | 路由解决的问题 |
|---|---|
| `Intent(this, DetailActivity::class.java)` 让调用方依赖目标模块 | 调用方只依赖 URI 契约，不依赖目标类 |
| 目标模块换实现（变体、A/B、宿主不同页面）要改所有调用方 | 同一 URI 在不同 flavor 绑定不同页面 |
| 登录校验、权限、埋点、防抖散落在每个调用点 | 收敛到拦截器，一处生效 |
| 参数靠 `getStringExtra` 约定，改名即崩 | 参数模型 + 类型校验 |
| 结果靠 `onActivityResult` 手写常量 | 沿用框架统一的结果契约 |
| 反射/类名字符串跳转被混淆打断 | 注册表在编译期生成 |

## 2. URI 契约

URI 结构以项目全局路由表为准（`aaaaa-xxf-coding-arch` 默认 `scheme://模块/页面/{路径参数}`，用 query 参数也可以）。本 skill 不裁决路径参数还是 query，它约束的是契约语义：

```text
{scheme}://{module}/{page}[/{路径参数}][?{key}={value}]
示例（路径参数风格）：app://player/detail/{videoId}
示例（query 风格）：    app://user/profile?uid=456
```

规则：

- `scheme` 全工程唯一，不要一个模块一个 scheme
- `module` 与 Gradle 模块或业务域对齐，`page` 用名词短语，不用 `Activity`/`Fragment` 后缀
- 参数名全局统一（`videoId` 不要一处 `vid` 一处 `id`），跨页面语义相同的参数用同一个名字
- 禁止在 URI 里塞对象、JSON、base64；复杂入参用"id + 目标页自行取数"
- URI 常量不写裸字符串：引用契约处的 `const val`（与 `aaaaa-xxf-android-variant-component-stub` 的路由常量约定一致）
- 可选参数必须能被省略，必填参数缺失时走统一失败路径（见 §6）

## 3. 参数契约

每个可跳转目标一个 Args 模型：写入和解析成对出现在同一个类里，默认值只声明一次。

```kotlin
// feature/player/domain/dto/PlayerDetailArgs.kt —— 跨模块传输对象按 coding-arch 放 domain/dto；
// 需要被其他模块引用时，连同 URI 常量一起上提到契约模块（xxx-provider / xxx-api）
data class PlayerDetailArgs(
    val videoId: String,
    val from: String = DEFAULT_FROM,
    val autoPlay: Boolean = DEFAULT_AUTO_PLAY,
) {
    companion object {
        const val ROUTE = "app://player/detail"

        private const val KEY_VIDEO_ID = "videoId"
        private const val KEY_FROM = "from"
        private const val KEY_AUTO_PLAY = "autoPlay"
        private const val DEFAULT_FROM = "feed"
        private const val DEFAULT_AUTO_PLAY = false

        /** 目标页用 of(uri)，不手写 getQueryParameter。 */
        fun of(uri: Uri): PlayerDetailArgs {
            val videoId = uri.getQueryParameter(KEY_VIDEO_ID)
                ?: throw RouteException.MissingParam(ROUTE, KEY_VIDEO_ID)
            return PlayerDetailArgs(
                videoId = videoId,
                from = uri.getQueryParameter(KEY_FROM) ?: DEFAULT_FROM,
                autoPlay = uri.getQueryParameter(KEY_AUTO_PLAY)?.toBoolean() ?: DEFAULT_AUTO_PLAY,
            )
        }

        /** 调用方用 build(args)，不手拼字符串。 */
        fun build(args: PlayerDetailArgs): String = Uri.parse(ROUTE).buildUpon()
            .appendQueryParameter(KEY_VIDEO_ID, args.videoId)
            .appendQueryParameter(KEY_FROM, args.from)
            .appendQueryParameter(KEY_AUTO_PLAY, args.autoPlay.toString())
            .build().toString()
    }
}
```

要点：

- **写入和解析必须成对出现在同一个类里**，否则 key 会漂移
- 默认值只声明一次（companion 常量），构造与解析复用
- 必填缺失抛统一 `RouteException`，由路由框架转成可观测的失败，不静默进入页面再崩
- 用路径参数风格时解析改走框架的模板参数，规则相同

## 4. 结果契约

跨页面结果沿用项目路由框架已有的结果类型（KPower Router 是 `RoutingResult` 与 `ActivityResult`），**不另造一套 `RouteResult` 平行类型**——那等于第二套路由。本 skill 约束的是结果里装什么：

| 约束 | 说明 |
|---|---|
| 成功 / 取消 / 失败必须可区分 | 用框架的结果分支或 `resultCode`，不要一个回调 + 魔法常量 |
| 业务 payload 是强类型模型 | 调用方与目标页共享同一个模型，约定唯一的 result key |
| 不传大对象 | 列表、图片、bitmap 一律不传，改传 id 由目标页取数 |
| 不手写 `onActivityResult` 常量 + `Bundle` 手取 | 框架没有结果能力时，用 URI 承载不了的部分走共享 `Store`/`Flow` |

```kotlin
// 结果 payload：强类型模型，调用方与目标页共享（放契约模块）
data class MediaSelected(val videoId: String, val positionMs: Long) : Parcelable
```

## 5. 注册与绑定

注册集中在各模块 `di/`（与 `aaaaa-xxf-coding-arch` 的"路由注册放 di/"一致），写法沿用项目既有路由框架：

```kotlin
// feature/player/di/PlayerRouteModule.kt —— 以 KPower Router 为例，其他框架见 coding-arch/references/routing.md
val playerRouteModule = module {
    routing {
        registerActivity<PlayerDetailActivity>(PlayerDetailArgs.ROUTE)
    }
}
```

- 一个 URI 只注册一次；重复注册视为错误（启动即报，别靠运行时覆盖）
- 优先使用注解/编译期生成注册表，避免手写大 map 与反射
- 变体绑定：同一 URI 在不同 flavor 的 `di/` 里绑定不同目标，调用方零改动

```text
:feature:player/src/media3/.../di/PlayerRouteModule.kt → PlayerDetailActivity（media3 版）
:feature:player/src/bili/.../di/PlayerRouteModule.kt   → BiliPlayerDetailActivity
```

- 路由表要能被静态导出（脚本生成一份 URI 清单），用于查冲突和查孤儿路由

## 6. 拦截器与失败路径

拦截器统一处理，框架已有拦截器与 fallback（如 KPower Router 的 `registerInterceptor` / `registerFallback`）就直接用：

| 拦截器 | 职责 |
|---|---|
| 登录 | 未登录 → 拉起登录 → 成功后继续原 URI（保留原始完整 URI，不要只保留 path） |
| 权限 | 无权限 → 提示/申请，拒绝则终止并记录 |
| 埋点 | 统一记录来源页、目标页、参数（脱敏） |
| 防抖 | 快速重复点击只放行一次 |
| 降级 | 目标未注册 → 提示 + 上报，禁止静默无事发生 |
| 灰度 | 按用户/渠道改写 URI 到实验页面 |

失败路径必须显式：`目标未注册`、`参数缺失`、`被拦截` 三种都要有可观测出口（日志 + 埋点 + 用户提示），不能"点了没反应"。

## 7. 禁止清单

- `Class.forName`、`Intent().setClassName(...)`、`ComponentName(字符串)` 跳转
- `Intent(context, 对方模块 Activity::class.java)`（模块内外都不允许，模块内也统一走 URI）
- `supportFragmentManager.findFragmentByTag("业务字符串")` 取业务 Fragment
- 手拼 URI 字符串、手写参数 key
- URI 里传对象、JSON、超长参数（超过 ~1KB 应考虑改传 id）
- 把路由调用散落在 Adapter、ViewHolder、Composable 的点击回调里各写一套拦截逻辑
- 同一个能力同时存在路由和直接 `Intent` 两条路径

框架选择：沿用项目既有路由框架（KPower Router/di-android、ARouter、DRouter、Navigation），不混入第二套。具体用法与拦截器示例见 `aaaaa-xxf-coding-arch` 的 `references/routing.md`。

## 8. 交付时必须回答

1. 新增/修改了哪些 URI？参数模型类在哪，`build`/`of` 是否成对？
2. 注册点在哪？是否与其它 URI 冲突？变体是否需要不同绑定？
3. 结果沿用框架的哪个类型？payload 是不是强类型模型，有没有塞大对象或 JSON？
4. 需要哪些拦截器？失败路径用户能看到什么？
5. 是否还有直接 `Intent`/反射跳转的残留（贴 grep 结果）？
