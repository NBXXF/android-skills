# SPI 设计：方向解耦与可插拔实现

> 一句话定义：**契约在稳定层，实现在易变层，稳定层永远不编译依赖易变层。**

SPI 不是"多写一个 interface"。判断是不是 SPI 只有一条：把实现模块从依赖里去掉，稳定层是否还能编译、还能跑（降级）？不能，那就只是内部接口。

## 1. 什么时候真的需要 SPI

满足任意两条才值得上 SPI：

- 稳定层（core / 契约模块 / 业务）不应知道具体实现（三方 SDK、按渠道不同的实现、宿主任意注入的实现）
- 实现存在多套，且会按 variant / 渠道 / 宿主 / 远端开关切换
- 实现是可选能力：没有它也要能启动、能降级
- 实现可能由业务方（下游 app）自己提供，而库无法预知

不满足时不要上 SPI。多一层抽象换来的是每次改行为要跳三层文件，这种成本会被后来的人用"直接在调用处 if"还回去。

## 2. 形态选型

| 形态 | 适用 | 代价 | 结论 |
|---|---|---|---|
| 契约 + `di/` 绑定（构造注入） | 同进程、编译期可确定实现集 | 需要 DI 容器或手写装配 | **默认首选** |
| 契约 + 运行时注册表（`Map<id, Factory>`） | 需要运行时可切换（灰度、远端配置、插件化） | 需要初始化时机管理 | 次选，注册表只能有一处 |
| `ServiceLoader` / 注解处理生成注册表 | 下游 app 提供实现、库不能反向依赖 | 依赖 META-INF 合并、需混淆 keep | 库/SDK 对外扩展点时用 |
| 路由 URI（页面级 SPI） | 跨模块取页面/Fragment、页面级变体 | 参数需序列化契约 | 见 `routing-design.md` |
| 字符串类名 + 反射 | —— | 混淆破坏、编译期无校验、崩溃在运行时 | **禁止**，除非框架内部并已配 keep |

选型只看一个问题：**谁在编译期知道谁**。下游知道上游 → 上游不能依赖下游 → 用 ServiceLoader 或注册表；同仓库内 → 直接用 DI 绑定。

## 3. 边界规则

SPI 接口放契约模块：发布库用 `-api` 层（`aaaaa-xxf-library-design-rule`），工程内业务模块用 `xxx-provider`（`aaaaa-xxf-module-scaffold`）。不要放模块内的 `api/` 包——`aaaaa-xxf-coding-arch` 里那是 Retrofit ApiService 专用。接口本身：

- 只依赖契约模型（`dto`/`vo` 风格的纯数据 + 契约异常枚举），不依赖实现模块任何类型
- 不出现实现专属配置对象。`Media3Config`、`WeChatPayConfig` 属实现，不进 SPI 签名
- 不出现宿主 `Activity`、`View`、`Fragment`、资源 id；需要上下文传 `Context` 或自建 `HostInfo` 模型
- 不暴露三方类型（`okhttp3.Call`、`ExoPlayer`、`IjkMediaPlayer` 等 impl 类；`Bitmap`、`Context` 等平台类型不在此列）
- 明确线程：在哪个线程调用、回调在哪个线程
- 明确生命周期：单例还是每次新建、初始化时机、`destroy` 语义
- 明确缺失行为：必需能力 fail-fast，可选能力返回 `Result`/`sealed` 模型；不返回裸 `null` 表示失败（见 §5）

方法粒度经验：**一个 SPI 一组动作，不要一个 SPI 一个方法**。`PlayerFactory` + `Player` 比 `createPlayer()`/`destroyPlayer()` 两个散方法稳定得多。

## 4. 注册与发现

### 4.1 DI 绑定（默认）

```kotlin
// core/player-api —— 契约（SPI 入口随契约定义）
interface PlayerFactory {
    val engineId: String
    fun create(context: Context, config: PlayerConfig): Player
}

// optional/player-media3 —— 实现模块只导出 Koin module，宿主负责安装
val playerMedia3Module = module {
    single<PlayerFactory> { Media3PlayerFactory() }
}

// app/di —— 唯一装配点：只聚合各实现导出的 module，不内嵌实现类
startKoin {
    modules(playerMedia3Module)
}
```

所有注册放 `di/`，禁止在 `service/`、`presentation/`、包根目录临时 `register()`。注册写法沿用项目既有 DI 约定（本仓库默认 Koin / KPower DI）；模块初始化走 `Initialization`、跨模块服务契约用 `ServiceProvider`、未注册时的报错文案，按 `aaaaa-xxf-module-scaffold` 执行。

### 4.2 ServiceLoader（对外扩展点）

```kotlin
// :core:push-api
interface PushProvider {
    val providerId: String
    fun register(context: Context): Boolean
    fun token(): String?
}

// 稳定层只面向集合编程，不指名任何实现
class PushDispatcher(private val providers: List<PushProvider> = loadProviders()) {
    companion object {
        private fun loadProviders(): List<PushProvider> =
            ServiceLoader.load(PushProvider::class.java, PushProvider::class.java.classLoader).toList()
    }
}
```

约束：

- 实现模块提供 `META-INF/services/...PushProvider`，并保证多模块合并后条目不丢（AGP 打包会合并 `META-INF/services`，注意 `pickFirst` 冲突）
- `ServiceLoader` 加载失败必须被捕获并降级，不能让它把启动打断
- 必须配 keep 规则（`-keep class * implements com.xxf.push.api.PushProvider`），并进 `aaaaa-xxf-code-shrinking-guard` 门禁

### 4.3 运行时注册表

只在需要远端开关/灰度/插件化时使用。约束：注册表是**唯一**的变体判断点，且初始化为幂等；禁止业务模块随时 `register()` 覆盖已有实现（覆盖必须显式 `override = true` 并打日志）。

## 5. 缺失语义：先分必需还是可选

"没有实现"是最常见的线上事故来源，且它属于设计缺失，不属于异常处理。兜底方式取决于这个能力对宿主是不是必需：

| 能力性质 | 没有实现时 | 示例 |
|---|---|---|
| **必需能力**（缺了主流程就不可用） | **立即失败**：在访问点 fail-fast，报错文案指向缺失的类型 | 播放器、网络层 |
| 可选能力（缺了只是少一个功能） | 任选一种**可观测的**兜底，并写进契约注释（见下表） | 推送未接入、支付渠道未装 |

必需能力的 fail-fast 按 `aaaaa-xxf-module-scaffold` 的失败语义模板执行，不返回 `null`、不吞错、不用空集合蒙混：

```kotlin
val playerFactory: PlayerFactory
    get() = checkNotNull(getKoin().getOrNull<PlayerFactory>()) {
        "you must register PlayerFactory before selecting a player"
    }
```

可选能力的三种合法兜底：

| 兜底 | 语义 | 示例 |
|---|---|---|
| No-op 实现 | 调用不崩，功能不生效，但必须打日志或上报 `fallback_reason` | `NoopPushProvider`：注册返回 false，token 返回 null，上报 `fallback_reason=no_impl` |
| 降级链 | 依次尝试，全失败用默认；每一跳都上报降级原因 | 播放器 bili → media3 → 系统 `MediaPlayer` |
| 明确错误 | 返回 `Result.failure(ErrorCode.UNSUPPORTED)` | 支付渠道未接入 |

禁止：`getService() ?: null` 一路传上去，让最上层空指针；也禁止给可选能力在 `Application.onCreate` 里 `error("必须注册 XxxSPI")` 让宿主白屏——白屏只应出现在"必需能力被用到却没注册"这一种情况。

## 6. 版本与兼容

- 契约暴露 `contractVersion: Int`（上报字段名 `contract_version`），加载时校验，不匹配则走降级并上报
- 加方法用默认实现，避免下游实现全部编译失败
- 删除/改语义必须开新 SPI 名，不复用老名字
- 每个 SPI 在契约注释里维护变更记录（哪版加了什么、谁必须一起升级）

## 7. 反例与修复

| 反例 | 症状 | 修复 |
|---|---|---|
| `object PlayerHolder { var player: Player }` | 全局可变状态，多页面互相踩 | 由 DI 提供实例，作用域写清（Singleton/ViewModel） |
| `Class.forName("com.x.Media3Player")` | 混淆后崩溃、渠道缺类崩溃 | 改 DI 绑定或 ServiceLoader |
| SPI 签名里带 `Media3Config` | core 反向依赖 optional，解耦失败 | config 提为契约模型，实现内部自行映射 |
| 一个 SPI 十四个方法，各有 flags | 实现被迫空实现大半个接口 | 按能力拆多个小 SPI，或引入 capability |
| 注册散落在各 feature 的 `init()` | 初始化顺序不确定，偶发未注册 | 注册只允许在 `di/` |
| 两个 SPI 职责重叠（`ImageLoader` + `ImageEngine`） | 调用方不知该用哪个，两套都活着 | 合并为一个契约，另一个删除并迁移调用方 |

## 8. 交付时必须回答

1. SPI 契约在哪一层？稳定层是否能在缺少实现时编译并启动？
2. 注册点在哪？是否唯一？初始化时机？
3. 这个能力是必需还是可选？没有实现时的行为是什么（fail-fast / no-op / 降级链 / 明确错误），可观测吗？
4. 线程与生命周期语义写在哪？
5. 是否有反射/`ServiceLoader`？keep 规则和门禁是否已覆盖？
