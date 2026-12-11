---
name: aaaaa-xxf-coding-style
description: Android 项目的 Android/Kotlin/XML/Gradle 编码规范。修改 Kotlin、资源、Manifest、Gradle 或发布配置时必须遵守；新增模块或新增资源时必须声明模块资源前缀 `resourcePrefix`（平行互斥模块保持一致）；新增、修改或审查公共方法/API（尤其是 SDK/Maven 库/lib 库对外 API）时必须执行参数校验与错误信号规范；编写或审查 Kotlin 调用点时按命名参数规则执行（实参 ≥ 3 或同类型相邻必须命名）；新增、修改或审查业务日志时强制使用 com.xxf.log 的六个 lambda 扩展 API，禁止其他日志入口；语言选择先按 aaaaa-xxf-language-selection 执行。 UI 单行标题、读数、标签及网格文案默认识别 AutoFitText 并约束相邻操作让位。
---

> 备注：此 skill 来自 https://github.com/NBXXF/android-skills，请不要手动修改！新增或维护本工程内的 skill 时也必须保留此备注规则，方便其他业务引用方识别来源。

# Android 编码规范

## UI 文本选型（自动触发）

新增、修改或抽取 Compose UI 文本前，读取 `../aaaaa-xxf-ui-design-alignment/references/text-fit-policy.md`。设计未体现多行且属于标题、金额/数量/时间、只读手机号/账号、按钮/标签、格子/网格选项等单行语义，默认用现有 AutoFitText；不要等用户指出溢出。不以 `Text(maxLines = 1, overflow = Ellipsis)` 代替缩字和相邻控件让位。明确多行、正文、输入内容、禁止缩字按统一决策处理；依赖不可用或产品降级有冲突时再询问。

## Kotlin

- 优先遵循当前文件风格，不做无关格式化。
- 新增源码和触达 Java 维护时，先按 `aaaaa-xxf-language-selection` 执行：默认使用 Kotlin，必要时把触达 Java 类型转换为 `.kt`。
- 公共库 API 保持二进制和源码兼容；必须改签名时同步检查调用方、demo 和聚合 `libs`。
- 调用 Kotlin 函数/构造器时，实参 ≥ 3 个必须使用命名参数：`funa(a = x, b = y, c = z)`，防止参数错位和签名变更后静默传错位置；实参 < 3 但存在同类型相邻参数（两个 Boolean、两个 Int 等，错位不报错只出 bug）时也必须命名。
- 命名参数例外：Kotlin 调 Java 方法不支持命名参数，此时改用具名局部变量承接实参并在调用处保持一行一个；DSL/builder 链式调用、单参数函数、`operator`/`infix` 函数不强制；尾随 lambda 写在命名实参列表之后（`funa(a = x) { … }`），不受影响。
- 命名不应掩盖坏签名：**未发布或内部新增**的 API 若靠命名参数才能读明白，优先改签名（默认值、参数对象）。注意与上方二进制兼容条款联动：给已发布库的既有函数补默认值会改变 JVM 签名（旧编译产物调用直接 `NoSuchMethodError`），必须加 `@JvmOverloads` 并评估调用方；引入参数对象属破坏性签名变更，走弃用迁移流程，不得顺手改。
- Kotlin 目标为 JVM 1.8；不要引入需要更高语言级别或更高 minSdk 的 API。
- Android 生命周期对象不要泄漏 `Activity`/`Fragment`/`View`；异步回调必须考虑销毁态。
- UI、权限、文件、相机、图片、下载、网络相关改动必须考虑 Android 版本差异和运行时权限。
- 不把业务 demo 代码反向塞进基础库；demo/sample 只验证用法。

## 参数校验与错误信号（强制）

### 适用范围

- 新增、修改或审查公共方法/API 时必须执行本节；SDK、Maven 库、lib 库等对外发布的库 API 一律从严，不适用豁免。
- 目标：让使用者在编译期、运行期或结果层任一环节都能明显感知参数问题与错误，禁止把非法参数静默演化成错误行为。

### 参数校验（强制）

- 对外 API 必须做参数校验：Kotlin 优先使用 `require` / `requireNotNull`（参数前置条件）、`check` / `checkNotNull`（状态前置条件）等顶层函数 fail-fast，失败立即抛出带明确信息的 `IllegalArgumentException` / `IllegalStateException`。
- 校验时机必须最早化：参数校验放在方法体第一件事；类不变量在 `init` 块中校验（构造期 fail-fast），不得等首次使用才暴露；多个校验先参数后状态。
- 校验信息必须可定位：写清参数名、非法值和期望条件，如 `require(count > 0) { "count 必须 > 0，实际为 $count" }`；禁止空 message。
- 能用类型系统表达的约束不留给运行期：非空用 `String` 而非 `String?`、范围/合法性优先用 value class、enum 或 sealed 类型约束。
- 公共 API 的 KDoc 必须声明参数约束与 `@throws`，让调用方在阅读签名时就能感知问题。
- 库对外抛出的异常必须语义明确：优先使用 Kotlin 标准前置条件异常或库自身定义的异常类型（必要时提供库级异常基类），禁止抛裸 `RuntimeException`、`Exception` 或把底层实现异常直接透传给调用方。
- 不得只靠 `if (x != null)` 内部悄悄修正参数；修复必须伴随显式文档或日志信号，不得静默吞掉。

### 错误表达（强制，三选一必须落地）

对外 API 遇到无法 fail-fast 前置、可能运行期失败的场景时，必须三选一：

1. **明确兜底值或状态**：提供安全默认值或可观测的状态字段，且必须在 KDoc 中明确声明“什么情况下返回兜底值”。
2. **明确的错误状态包装**：返回值用 `Result<T>` 或自定义 sealed 结果类型（如 `Success/Failure`）显式包装错误，禁止用 `null`、空集合、`-1`、`false` 等隐晦值掩盖失败。
3. **异步 API 优先用 Flow**：挂起/流式 API 优先返回 `Flow<T>`，让错误作为信号显式传播（`throw` 进入 flow 错误流，由调用方 `catch` 处理）；不得只打日志后返回默认值。

### Flow / 挂起函数补充规则（强制）

- **参数校验必须在调用时立即执行**：返回 `Flow` 的函数，其参数校验要在函数体（构建 flow 之前）完成；禁止把校验逻辑延迟到 `collect` 时才触发，导致调用方拿到 Flow 却察觉不到参数已非法。
- **不得吞掉 `CancellationException`**：挂起函数和 `Flow` 内部 catch 异常时必须重新抛出 `CancellationException`，否则会破坏协程取消信号；通用 `catch (e: Exception)` 必须先排除取消异常再处理业务错误。
- 库返回的 `Flow` 默认为冷流语义时，不得在库内提前 `catch` 隐藏错误；需要降级时用 `catch` + 显式兜底发射值并在 KDoc 声明。

### 兼容性约束（强制）

- 给已发布库的既有 API **新增参数校验属于行为变更**：原本被静默容忍的非法参数会开始抛异常，必须评估全部调用方影响，必要时走弃用与迁移流程；不得只因为“补校验是好事”就无预警收紧。
- 新增校验与错误包装不得破坏既有源码/二进制兼容要求（见上文“公共库 API 保持二进制和源码兼容”条款），破坏性收紧必须同步检查调用方、demo 和聚合 `libs`。

### 禁止事项

- 禁止空 `catch` 或 catch 后只打日志、吞异常、返回兜底值掩盖参数或运行错误，导致使用者无感知。
- 禁止对外 API 用 `!!` 或静默 `?:` 把非法参数“悄悄修正”成看似正常的输出。
- 禁止错误只体现在日志里：错误必须能通过异常、返回值状态包装或 Flow 信号三者之一被调用方感知。
- 禁止库 API 返回 `Unit` 且把失败完全藏在回调内部而不提供错误回调/状态通道。
- 禁止 catch `Exception` 时连 `CancellationException` 一起吞掉（破坏协程取消）；禁止在 `Flow` 的 `catch`/库内处理中把错误转换成静默默认行为而不留任何信号。

### 执行与验证

1. 交付前自查本次触达的公共 API：每个可能失败的入口都能对应到“fail-fast 校验 / 兜底+文档 / 状态包装 / Flow 错误流”之一，缺失即视为未完成。
2. 公共 API 的参数边界与错误路径必须有单测覆盖：非法参数抛出预期异常、错误路径产生预期状态包装或 Flow 错误信号；按 `aaaaa-xxf-unit-test-writer` / `aaaaa-xxf-test-strategy` 执行。
3. 审查场景中发现无参数校验、错误被静默吞掉或吞掉 `CancellationException` 的对外 API，按交付阻断项处理，要求补齐后才能通过。

## 日志规范（强制）

### 适用范围与唯一入口

- 新增、修改、重构或审查业务日志时必须执行本节；覆盖 app、feature、data、业务组件及 demo/sample 的业务代码。
- **业务日志只能调用 `com.xxf.log` 包中 `LogUtilsKt.kt` 定义的 `logV`、`logD`、`logI`、`logW`、`logE`、`logJson` 六个 lambda 扩展函数。这是强制白名单，不是建议；任何非白名单日志调用均为交付阻断项。**
- API 事实来源为 `xxf_android/core/lib_log/src/main/java/com/xxf/log/LogUtilsKt.kt`。必须确认 import 和声明来源，不能仅凭函数同名认定合规。
- 依赖缺失时，必须核查目标工程的 version catalog、模块依赖和既有接入方式，接入 `lib_log` 后再调用；禁止编造依赖坐标、复制扩展函数、创建同名替代品或退回其他日志 API。
- 仅 `lib_log` 自身实现、专用日志适配层可因实现需要调用底层输出接口；不得把业务代码命名为“适配层”绕过白名单。全局日志配置只能由宿主统一初始化层管理，业务页面和业务组件不得修改全局配置或自行注册输出通道。

### API 白名单与调用方式

六个函数的共同签名为 `inline fun <reified T : Any> T.<方法名>(tag: String? = T::class.java.simpleName, noinline log: () -> Any)`，返回 `Unit`。

| What | Why | How |
| --- | --- | --- |
| `logV` | 必要的细粒度诊断 | `logV { "阶段=$stage" }`；禁止循环、逐帧、逐项刷屏 |
| `logD` | 开发排查 | `logD { "缓存命中=$cacheHit" }` |
| `logI` | 关键业务状态 | `logI { "同步完成，数量=$count" }` |
| `logW` | 可恢复异常或降级 | `logW { "缓存失效，切换远端读取" }` |
| `logE` | 操作失败及异常 | `logE { error }`；异常对象交给统一解析器处理 |
| `logJson` | 必要的结构化诊断 | `logJson { sanitizedSummary }`；传脱敏后的最小对象，由框架序列化；当前实现使用 INFO 级别 |

- 必须显式导入对应扩展，例如 `import com.xxf.log.logD`；禁止通过 import alias 隐藏入口来源。
- 必须在合适的类或对象接收者上调用；默认 Tag 是接收者静态类型 `T` 的简单类名。需要固定业务 Tag 时使用 `tag = "Sync"`，禁止用手机号、用户标识或请求内容作 Tag。
- 日志内容必须在 lambda 内构造。字符串拼接、对象摘要和必要序列化不得在调用前预计算；`logJson` 禁止先自行转成 JSON 字符串再传入。
- lambda 只允许构造诊断内容，禁止执行请求、数据库读写、状态修改等业务副作用；日志关闭后 lambda 可能不执行，业务行为不得依赖它。
- lambda 返回类型是非空 `Any`，可空内容必须显式提供安全兜底；禁止为打印日志使用 `!!`。

```kotlin
import com.xxf.log.logD
import com.xxf.log.logE
import com.xxf.log.logJson

private class SyncTask {
    fun execute(sync: () -> Int) {
        try {
            val count = sync()
            logD(tag = "Sync") { "同步完成，数量=$count" }
            logJson(tag = "Sync") { mapOf("count" to count) }
        } catch (error: Exception) {
            logE(tag = "Sync") { error }
            throw error
        }
    }
}
```

### 禁止事项

- **禁止直接调用 `android.util.Log`、`android.util.Slog`、`println`、`print`、`System.out`、`System.err`、`Throwable.printStackTrace()` 等输出日志。**
- **禁止直接调用 `LogUtils.logV/logD/logI/logW/logE/logJson`、`Logger`、`AndroidLogger` 或其他底层输出实现。** 即使来自同一个 `lib_log`，也不能替代白名单扩展入口。
- **禁止业务代码使用 Timber、SLF4J、java.util.logging、第三方 Logger/LogUtils 等日志入口，禁止新增自建 Logger、包装函数、扩展或转发门面绕过白名单。** 既有包装层不是豁免理由。
- 禁止仅记录 `error.message`、`error.toString()` 或通过字符串插值替代异常对象，造成堆栈丢失；异常必须用 `logE { error }` 或按可恢复语义用 `logW { error }` 传入。异常内容也必须检查敏感信息，必要时先做安全处理并保留可用堆栈。
- 禁止用空 `catch` 或“只打日志”吞掉原本应传播、回调或展示的失败；替换日志入口不得改变原有错误处理语义。
- 禁止满篇打印、一步一打、重复记录同一异常；只保留能定位真实问题的关键入口、异常、边界状态与必要上下文，临时调试日志交付前必须删除。
- 禁止输出 token、cookie、Authorization、完整请求响应、手机号、邮箱、精确位置、完整文件路径等敏感信息；使用 `logJson` 不构成隐私豁免。
- 禁止在高频回调、主线程或大数据处理中构造昂贵日志；必须按 `aaaaa-xxf-android-performance-gate` 检查必要性、摘要、限频和惰性求值。
- 禁止为了“看见日志”在业务中强行开启输出。release 输出、脱敏和诊断开关按 `aaaaa-xxf-google-play-compliance-gate` 执行；发布库同时遵守 `aaaaa-xxf-maven-library-release-guard`，不得假定 lambda 或库内 `BuildConfig.DEBUG` 会自动关闭 release 日志。

### 执行与验证

1. 修改前确认目标工程实际依赖的 `com.xxf.log` 扩展声明和宿主初始化方式，禁止凭记忆增加不存在的重载或参数。
2. 本次触达的业务文件中发现非白名单日志调用，必须一并替换或删除无意义日志，保留必要上下文与原有业务语义；不得只规范新增行而放任同文件违规入口。
3. 交付前扫描本次触达的业务文件及其 import，检查全限定调用、静态导入、别名、自建包装、预计算日志和敏感数据；同名方法必须追踪到真实声明。可用以下命令初筛，命中项必须逐条判断，不能把正则无命中当作合规证明。

```bash
rg -n -g '*.kt' -g '*.java' \
  'android\.util\.(Log|Slog)|\b(Log|Slog|Timber|Logger|LogUtils|AndroidLogger)\s*\.|\b(print|println|printStackTrace)\s*\(|System\.(out|err)|org\.slf4j|java\.util\.logging|import .*\blog(V|D|I|W|E|Json)\b|fun .*\blog(V|D|I|W|E|Json)\b' \
  <本次触达的业务文件或目录>
```

4. 对实际业务源码改动运行最小相关编译验证，检查扩展 import、接收者和 lambda 返回类型；仅修改本规范时核对 API 源码与镜像一致性即可。
5. 最终说明日志入口替换范围、验证结果及未解决项。触达业务文件仍存在非白名单日志入口时必须明确标为交付阻断，不得宣称已符合规范；本规范不授权顺带改写无关模块或第三方源码。

## XML / 资源

- 修改资源名时检查所有引用、Manifest、style、layout、drawable、mipmap。
- 公共库资源命名保持模块前缀或明确语义，避免和宿主 app 冲突。
- UI 资源改动需要至少 assemble 对应模块或 demo。

### 模块资源前缀（强制）

#### 适用范围

- 新增 library 模块、给模块新增资源、给已有模块补资源前缀时执行；宿主 app 模块不强制。
- 覆盖模块内全部资源条目：strings / plurals / arrays / drawable / layout / color / dimen / style / attr 等。

#### 规则（强制）

| What | Why | How |
| --- | --- | --- |
| library 模块声明 `android { resourcePrefix = "xxx_" }` | 合并进宿主后所有模块共享同一个资源命名空间，没有前缀容易同名互相覆盖，也难区分来源 | 前缀用模块简写名：小写 + 下划线结尾 |
| 新增资源名一律带前缀 | lint 的 `ResourceName` 是 fatal 级，命中即构建失败 | 新增资源后跑 `:<module>:lintDebug` |
| 平行互斥模块用同一个前缀 | 两边靠相同资源 key 对齐，前缀不同必然有一边不合规 | 取两者共同的简写，并在声明处加注释说明 |

1. 前缀取**模块简写名**，不要用完整模块路径，也不要造只有自己看得懂的缩写（如 `mp_`）：
   - 单个模块：用它的简写（如 `xxx_`）。
   - 同一业务域拆出的一组模块（`xxx-provider` / `xxx-biz` / `xxx-ui`）：统一用它们**共同的域简写**（如 `xxx_`），再接业务语义（`xxx_foo_title`）。
2. `resourcePrefix` 不会给已有资源改名，只负责检查；只查资源条目名，values 的文件名不在检查范围。
3. **平行方案要保持一致**：A / B 两个模块平行互斥、靠相同的资源 key 对齐时，两者的 `resourcePrefix` 必须相同，一方独有的资源也沿用同一个前缀；声明处必须加注释写明原因，避免后人当成笔误"修正"：

    ```kotlin
    android {
        // 与 :xxx-ui-b 平行互斥：两边资源 key 必须一致，
        // resourcePrefix 故意保持相同，不要改成各自的模块名。
        resourcePrefix = "xxx_"
    }
    ```

#### 禁止事项

- 禁止只加 `resourcePrefix` 而不改存量资源名：`ResourceName` 是 fatal 级（AGP 8.2 的 lint 32.1.1 核实，`lintDebug` 与 release 默认执行的 `lintVitalRelease` 命中都会失败），会直接挡住构建。
- 禁止平行模块各用各的前缀。
- 禁止改到不属于自己的同名资源：宿主或别的模块可能有同名 key，改名前先全仓 grep 确认归属。

#### 执行与验证（给已有模块补前缀）

1. 盘点模块内全部资源：values 的键 + 文件型资源（drawable / layout 等）。
2. 全仓 grep 引用：`R.string.xxx`、带别名的 `CommonR.string.xxx`、Manifest 的 `@string/xxx`、XML 内的 `@drawable/xxx`。
3. 改名：文件型资源用 `git mv` 保留历史，同步改第 2 步找到的全部引用。
4. 加 `resourcePrefix`，平行模块按规则第 3 条写注释。
5. 验证：

    ```bash
    ./gradlew :<module>:assembleDebug :<module>:lintDebug
    grep -c 'id="ResourceName"' <module>/build/reports/lint-results-debug.xml
    ```

    结果必须为 0；拿不准门禁是否生效时，临时放一个不带前缀的资源确认 lint 会报，再删除。

## Gradle

- 现有工程使用 AGP 8.2.2、Kotlin Gradle Plugin 1.9.24、Java 8 目标。
- 发布库通常包含：
  - `ext.publishVersion = rootProject.xxfVersion`
  - `ext.publishGroup = rootProject.xxfGroup`
  - `ext.moduleName = project.name`
  - `apply from: '../publish_maven.gradle'` 或按目录层级调整路径
- 对外依赖用 `api` 需谨慎；只有公共 API 暴露该类型时才使用。内部实现优先 `implementation`，可选宿主能力优先 `compileOnly`。
- 不提交本地凭证、签名文件、私有 token、机器路径。

## 仓库约束

- `settings.gradle` 是模块启用事实来源。
- `libs` 是聚合库，变更核心库依赖时检查是否需要同步 `libs/build.gradle`。
- `optional/*` 是可选能力，避免让核心库强依赖可选库。
