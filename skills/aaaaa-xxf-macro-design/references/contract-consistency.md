# 契约一致性：同一能力的多套实现

> 对象：一个能力域存在 1~N 套实现，且实现会按变体、渠道、宿主、版本切换。典型如播放器（media3 / bilibili）、支付（微信 / 支付宝 / 自有）、推送（厂商通道）、图片加载（Glide / Coil）、下载器。

前置：先按 `variability-analysis.md` 填变体矩阵，确认哪些能力进契约、哪些是"实现独有"；契约的版本与灰度见 `evolution.md`。跳过矩阵直接照抄某个实现的接口，是这套设计最常见的失败起点。

## 1. 什么才算"契约"

只写 `interface Player` 不算契约。契约是六件东西的合集，缺任何一件，两个实现就会在行为上分叉，而且分叉只会在线上被发现。

| 组成 | 说明 | 缺了会怎样 |
|---|---|---|
| 接口签名 | 方法、参数、返回值，全部是契约模型类型 | 实现各自加 `raw()` 逃生口，调用方开始强转 |
| 数据模型 | `MediaSource`、`PlayerConfig` 等输入模型 | 每个实现自己定义 config，绑定点即分叉 |
| 状态模型 | 状态机（Idle/Preparing/Ready/Playing/…） | 一个实现播放前发 Playing，另一个发 Ready，UI 逻辑按其中一个写 |
| 错误模型 | 统一 `ErrorCode`，禁止抛实现异常 | 上层 `catch (ExoPlaybackException)`，解耦当场失效 |
| 生命周期与线程 | 在哪个线程调用、回调在哪个线程、release 后调用如何 | 一个实现要求主线程，另一个允许任意线程，偶发崩溃 |
| 能力声明 | `Capability`，声明本实现支持什么 | 差异只能靠调用方 `is` 判断 |

判断标准很简单：**把实现模块从 classpath 里删掉，契约模块还能编译，调用方还能编译。** 两条都成立才算解耦。

## 2. 契约设计七条

1. **取交集，不取并集。** 契约能力是所有实现能力的交集（最大公约数），不是能力最强那个的镜像。bilibili 不支持 DRM、media3 支持：DRM 不是主流程能力，契约里就不要有 `setDrm`，只用 `Capability.drm` 声明，强行播放 DRM 源时返回统一的 `DRM_UNSUPPORTED`；倍速这类主流程需要的能力进契约，但必须配 `Capability.speed` 与显式降级。主流程与非主流程怎么分，见 `variability-analysis.md` §3。
2. **语义优先于方法名。** `seekTo` 要写明越界钳制、负值处理、非 Ready 状态下是排队还是丢弃。写不清就必然两套行为。
3. **实现无关。** 签名里出现 `ExoPlayer`、`ijkplayer`、`okhttp3`、`Activity`、`View` 一律不通过。
4. **能力外显。** 差异用 `Capability` 数据类声明，调用方 `if (capability.drm)` 决定 UI，而不是 `if (player is Media3Player)`。
5. **失败统一。** 统一 `ErrorCode` 枚举 + `Error` 状态/事件，禁止把三方异常类型漏出去。
6. **资源生命周期明确。** `prepare` 多次调用、`release` 幂等、`release` 后调用方法的行为都要写进契约。
7. **可测。** 契约必须能被 conformance 用例覆盖，覆盖不了说明语义没定清。

## 3. 落地结构（以播放器为例）

```text
:core:player-api          # 只有契约：接口、模型、错误、capability
:core:player-test         # testFixtures：conformance 用例集（不含实现）
:optional:player-media3   # 实现一，依赖 player-api
:optional:player-bili     # 实现二，依赖 player-api
:app                      # 绑定与选择：di/ 按 flavor 或远端开关二选一
```

依赖方向永远单向：`app → optional:* → core:player-api`。`core:player-api` 反向依赖任何实现即违规。

命名跟项目既有约定走：发布库按 `aaaaa-xxf-library-design-rule` 用 `-api` 承载契约；工程内业务模块按 `aaaaa-xxf-module-scaffold` 用 `player-provider` / `player-impl-*`。不要把 SPI 接口放进模块内的 `api/` 包——`aaaaa-xxf-coding-arch` 里那是 Retrofit ApiService 专用。

### 3.1 契约

```kotlin
// :core:player-api
package com.xxf.player.api

/** 播放器统一契约；所有实现必须满足 references 里定义的语义，并用 PlayerContractTest 验证。 */
interface Player {
    /** 本实现能力声明，调用方据此决定 UI 与降级，禁止用 is 判断实现类型。 */
    val capability: Capability
    val state: StateFlow<State>
    val events: SharedFlow<Event>

    fun prepare(source: MediaSource, startPositionMs: Long = 0L)
    fun play()
    fun pause()

    /** 越界钳制到 [0, duration]；非 Ready 状态下仅记录目标位置，不抛异常。 */
    fun seekTo(positionMs: Long)

    /** capability.speed 为 false 时执行 no-op 并发出 Event.Unsupported。 */
    fun setSpeed(speed: Float)
    fun stop()

    /** 幂等；后续任何调用均 no-op。 */
    fun release()

    data class Capability(
        val hdr: Boolean = false,
        val speed: Boolean = false,
        val backgroundAudio: Boolean = false,
        val multiAudioTrack: Boolean = false,
        val drm: Boolean = false,
    )

    sealed interface State {
        data object Idle : State
        data class Preparing(val source: MediaSource) : State
        data class Ready(val durationMs: Long) : State
        data class Playing(val positionMs: Long) : State
        data class Paused(val positionMs: Long) : State
        data class Ended(val positionMs: Long) : State
        data class Error(val code: ErrorCode, val message: String?, val cause: Throwable?) : State
    }

    sealed interface Event {
        data object Unsupported : Event
        data class SeekCompleted(val positionMs: Long) : Event
        data class TrackChanged(val trackId: String) : Event
    }
}

data class MediaSource(
    val uri: String,
    val headers: Map<String, String> = emptyMap(),
    val mimeType: String? = null,
    val isLive: Boolean = false,
)

/** 实现无关的播放配置；实现专属参数不进这里，由实现在内部映射。 */
data class PlayerConfig(
    val preferredEngine: String,
    val loop: Boolean = false,
)

enum class ErrorCode { SOURCE_INVALID, DECODE_FAILED, NETWORK, DRM_UNSUPPORTED, UNSUPPORTED, INTERNAL }
```

### 3.2 工厂与绑定

```kotlin
// :core:player-api —— SPI 入口随契约一起定义
interface PlayerFactory {
    /** 实现标识（"media3" / "bili"），只用于 engine_id 上报与灰度，不参与业务分支。 */
    val engineId: String
    fun create(context: Context, config: PlayerConfig): Player
}
```

`engineId` 用 `String` 是因为引擎是开放集合（实现可插拔）；取值有限且确定时应按 `aaaaa-xxf-code-conciseness` 建模为枚举。

绑定点只有一处，放 `app/di/`。flavor 切换时，每个 flavor 源集各给一条绑定，调用方只依赖 `Player`：

```kotlin
// app/src/media3/java/.../di/PlayerModule.kt（flavor: engine=media3）
val playerModule = module {
    single<PlayerFactory> { Media3PlayerFactory() }
}

// app/src/bili/java/.../di/PlayerModule.kt（flavor: engine=bili）
val playerModule = module {
    single<PlayerFactory> { BiliPlayerFactory() }
}
```

注册写法沿用项目既有 DI 约定（本仓库默认 Koin / KPower DI，见 `aaaaa-xxf-module-scaffold`），不要为新能力引入第二套 DI 框架。

运行时切换（远端开关 / 灰度）收敛到 `app/di/` 里的同一个 `PlayerSelector`：两套实现同时在包内时用 qualifier 区分、由 `di/` 显式装配，禁止用反射或类名字符串发现实现。

```kotlin
// app/di/PlayerModule.kt —— 两套实现同时在包内
val playerModule = module {
    single<PlayerFactory>(named("media3")) { Media3PlayerFactory() }
    single<PlayerFactory>(named("bili")) { BiliPlayerFactory() }
    single<Player> {
        PlayerSelector(get(), getAll<PlayerFactory>(), ::reportEngineSelected)
            .select(config = PlayerConfig(preferredEngine = "media3"), remoteEngine = remotePlayerEngine())
    }
}
```

```kotlin
// app/di/PlayerSelector.kt —— 唯一运行时选择点；调用方拿到的永远是 Player，不拿选择权
class PlayerSelector(
    private val context: Context,
    private val factories: List<PlayerFactory>,        // 由 di/ 显式装配
    private val report: (EngineSelected) -> Unit,     // engine_id / fallback_reason 的唯一上报出口
) {
    fun select(config: PlayerConfig, remoteEngine: String?): Player {
        val registered = remoteEngine?.takeIf { id -> factories.any { it.engineId == id } }
        // 远端指定的实现不在包内：记录降级原因后退回默认实现，不静默，也不拿"第一个"兜底
        val fallbackReason = if (remoteEngine != null && registered == null) "remote_engine_unavailable" else null
        val factory = factories.firstOrNull { it.engineId == (registered ?: config.preferredEngine) }
            // 播放是必需能力：没有实现就立即失败；可选能力才允许 no-op（见 spi-design.md §5）
            ?: error("you must register PlayerFactory before selecting a player")
        report(EngineSelected(engineId = factory.engineId, fallbackReason = fallbackReason))
        return factory.create(context, config)
    }
}

data class EngineSelected(val engineId: String, val fallbackReason: String?)
```

### 3.3 一致性用例（核心机制）

```kotlin
// :core:player-test  —— 每个实现模块的 test 都继承它
abstract class PlayerContractTest {
    abstract fun newPlayer(): Player

    @Test fun `prepare then play reaches Playing`() = runTest { /* 状态序列断言 */ }
    @Test fun `seek beyond duration clamps to duration`() = runTest { /* … */ }
    @Test fun `seek to negative clamps to zero`() = runTest { /* … */ }
    @Test fun `release is idempotent and later calls are no-op`() = runTest { /* … */ }
    @Test fun `unsupported capability call is noop and emits Unsupported`() = runTest { /* … */ }
    @Test fun `error surfaces as Error state with unified code`() = runTest { /* … */ }
}
```

```kotlin
// :optional:player-media3/src/test
class Media3PlayerContractTest : PlayerContractTest() {
    override fun newPlayer(): Player = Media3PlayerFactory().create(context, PlayerConfig(preferredEngine = "media3"))
}

// :optional:player-bili/src/test
class BiliPlayerContractTest : PlayerContractTest() {
    override fun newPlayer(): Player = BiliPlayerFactory().create(context, PlayerConfig(preferredEngine = "bili"))
}
```

这套用例的价值不在"多测了几个方法"，而在**它把契约变成了可执行文档**：

- 新增契约行为：先加用例 → 两个实现同时报红 → 一起改绿。这条顺序不能反。
- 想偷偷改一个实现的行为：用例会挡下来。
- 新接入第三套实现：继承用例，红的地方就是它不合契约的地方，谈判有依据。

如果某实现确实无法满足某条用例，正确做法是**降级能力声明**（`capability.x = false`）并让用例按 capability 分支跳过，而不是在该实现里改成"另一种行为"。跳过必须在用例里显式标注理由。

## 4. 契约演进

| 变更 | 做法 |
|---|---|
| 增加可选行为 | 接口加带默认实现的方法，或在 `Event` 增加分支；同步加用例 |
| 增加可选能力 | `Capability` 加字段，默认 `false`，各实现按需声明 |
| 实现差异过大（语义都不同） | 不要合并。这是两个能力，分别定契约；强行合并会造出全 if 的假契约 |
| 破坏性变更 | 开 `PlayerV2`（或 `core:player-api:2.x`）并行存在，给迁移期，老契约标记 `@Deprecated` 并给出替换映射 |
| 删除实现 | 先确认无调用方、无路由/DI 引用，再删模块和 pom；不要把实现留在仓库里"备用" |

契约必须在 `PlayerFactory` 上暴露 `contractVersion`（上报字段名 `contract_version`），宿主启动时校验，避免"库升级了但实现是旧的"这种只在特定渠道复现的问题。

## 5. 常见错误对照

| 错误写法 | 为什么错 | 正确做法 |
|---|---|---|
| `fun raw(): Any` / `fun exoPlayer(): ExoPlayer` | 逃生口一旦存在，调用方一定用；解耦立刻失效 | 缺什么能力就补进契约，或明确"该能力不支持" |
| `if (player is Media3Player) player.setHdr()` | 变体感知扩散到业务层 | `if (player.capability.hdr)` |
| `play(mode: Int)`、`setFlags(FLAG_A or FLAG_B)` | 一个方法承载 N 种实现差异，分支会无限增长 | 拆成语义方法 + capability |
| 抛 `ExoPlaybackException` 给上层 | 上层被迫依赖实现类型 | 映射到 `ErrorCode` |
| 只给 media3 写单测 | bilibili 实现没人验证，问题在灰度后爆 | 共享 conformance suite |
| 两个实现各写一份 `PlayerConfig` | 绑定点要转换、字段会漂移 | config 属于契约模块 |
| 在 UI 里 `when (engine)` | 变体逻辑永久留在调用方 | 收敛到 `di/` 下的 `PlayerSelector` / DI 绑定 |

## 6. 交付时必须回答

1. 契约在哪个模块？六件（签名/模型/状态/错误/生命周期线程/能力）分别怎么定的？
2. 有几套实现，各自 `capability` 差在哪，差的部分如何降级？
3. 绑定点在哪一行？调用方有没有任何地方感知实现类型？
4. conformance 用例覆盖了哪些语义，两套实现是否同绿？哪条用例按 capability 跳过、理由是什么？
