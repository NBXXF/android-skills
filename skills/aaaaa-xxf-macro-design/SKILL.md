---
name: aaaaa-xxf-macro-design
description: 代码宏观设计决策与约束。用于判断"什么会变"（变体矩阵）、同一能力多套实现（如 media3 / bilibili 播放器按变体切换）的公共契约一致性、SPI 解耦、路由解耦、组件化复用、模板化落点、分治拆分、灰度迁移与可观测性；当 AI 生成代码出现平行第二套实现、契约泄漏底层类型、when(引擎) 分支扩散、复制文件改两行、静默降级、跨模块直接依赖实现时，先读本 skill 再动手。
---

> 备注：此 skill 来自 https://github.com/NBXXF/android-skills，请不要手动修改！新增或维护本工程内的 skill 时也必须保留此备注规则，方便其他业务引用方识别来源。

# 代码宏观设计

本 skill 只处理"结构应该长什么样"，不处理"这一行怎么写"。

宏观设计的失控从来不是一次写错的，而是每次加需求时都用最省事的方式绕过既有结构：多一套实现、多一个 `when`、多复制一个文件。下面所有规则的目的只有一个：**让"正确做法"比"绕过结构"更省事**。

## 何时必须读

- 同一能力已有实现又要加第二套（播放器、支付、推送、图片加载、埋点、下载、WebView、地图、登录、分享、存储、录屏），或需按 variant / flavor / 渠道 / 宿主 / 远端开关切换实现
- 需要抽接口、Provider、Factory、SPI、Router、Manager 之外的服务入口
- 同一段逻辑或 UI 在两处以上复用，或要"做成模板/脚手架"
- 要拆模块、拆包、拆层，或判断"这段代码该落哪"
- 要把旧实现替换成新实现（灰度、双跑、回滚、删旧），或线上分不清"是哪套实现在跑 / 降级没生效"
- 代码里已出现 `when (engine)`、`is XxxImpl`、`Class.forName`、`import 对方模块实现`、复制文件改两行；或 review 要判断"这个设计后续还改得动吗"

## 不处理（转交）

| 问题 | 去哪 |
|---|---|
| 单个类怎么写、命名、注释 | `aaaaa-xxf-coding-style`、`aaaaa-xxf-class-declaration-guidelines`、`aaaaa-xxf-model-naming-guidelines` |
| 模块目录骨架、包内分层落点、依赖方向细则、路由框架用法 | `aaaaa-xxf-coding-arch` |
| 工程级模块划分方式（app/feature/data/core） | `aaaaa-xxf-multi-module-structure` |
| 模块初始化 `Initialization`、`ServiceProvider` 跨模块契约、未注册即失败的报错文案 | `aaaaa-xxf-module-scaffold` |
| library 的 api/core/runtime 分层 | `aaaaa-xxf-library-design-rule` |
| 马甲包变体组件生成（`@VariantComponentStub`）、Manifest 占位、上架合规差异化 | `aaaaa-xxf-android-variant-component-stub` |
| UI 技术选型（Compose/XML/Activity/Fragment） | `aaaaa-xxf-ui-technology-selection` |
| 测试范围怎么定、单测怎么写 | `aaaaa-xxf-test-strategy`、`aaaaa-xxf-unit-test-writer` |
| 反射、ServiceLoader、混淆 keep | `aaaaa-xxf-code-shrinking-guard` |
| JSON converter 与 Retrofit 层约束 | `aaaaa-xxf-network-request-rule` |
| boolean 参数、魔法字符串比对的写法细则 | `aaaaa-xxf-code-conciseness` |
| 公共 API 变更、发布边界 | `aaaaa-xxf-maven-library-release-guard`、`aaaaa-xxf-risk-gate` |

## 七条第一原则

1. **先分析变化，再定结构。** 边界沿"会变的设计决策"切，不沿执行步骤切；没有变体矩阵就不许开写接口（`references/variability-analysis.md`）。
2. **同一能力只有一个契约。** 允许有 N 个实现，禁止有 N 个入口。
3. **契约不向下泄漏。** 接口签名里不出现 `ExoPlayer`、`bilibili`、`OkHttp`、宿主 `Activity`；实现依赖契约，契约永远不知道实现的存在。
4. **变体差异只在实现层收敛。** 调用方不该知道当前跑的是哪套实现，只依赖能力声明（capability）和统一错误模型。
5. **状态只能有一个所有者。** 谁创建谁释放，写入口只有一个；多实现不允许各自持一份可变状态。
6. **显式优于隐式。** 注册、缺失、降级、默认值、失败必须能被读代码时看见；静默返回 null、静默不生效、静默覆盖实现都是禁止的。
7. **先可诊断，再可优化。** 出问题时必须能回答"跑的是哪套实现、降级了没有、为什么"，否则一致性只是信仰。

配套两条推论：

- **一致性靠用例，不靠自觉。** 每个契约配一套 conformance 用例，全部实现跑绿；差异要么写进用例，要么写进 capability。
- **结构问题用结构解决。** 用 `if` 绕过结构，等于把债务从实现层挪到每一个调用方，且永不收敛。

## 原则冲突时怎么裁决

真实场景里原则会打架。按下面顺序，前一项压过后一项：

```text
正确性/安全 > 可诊断性 > 契约一致性 > 依赖方向 > 复用 > 简洁/优雅
```

为了复用让 core 依赖 optional（违反依赖方向）、为了省一次埋点去掉 `engine_id`（牺牲可诊断性），都是禁止的。完整推导与三个"伪原则"（DRY/KISS/解耦的误用）见 `references/design-principles.md`。

## 决策入口

先分类，再动手。不同类型走不同 reference，不要用一套办法处理所有问题。

| 现象 | 问题类型 | 必须先做的事 | 详细规则 |
|---|---|---|---|
| 要判断"哪些会变、差异算不算差异、要不要现在抽象" | **变化性分析（第 0 步）** | 填变体矩阵 + 差异五分类 + 频率，产出一页 DDR | `references/variability-analysis.md` |
| 播放器要支持 media3 和 bilibili 两套，或别的能力要加第二实现 | 契约一致性 | 定契约 + capability + conformance 用例，再写实现 | `references/contract-consistency.md` |
| core 不该知道 optional / 变体实现，需要"有就加载，没有就降级" | SPI 解耦 | 定 SPI 边界、注册位置、缺失语义、版本号 | `references/spi-design.md` |
| 页面跳转、跨模块取页面/Fragment、同 URI 不同变体不同实现 | 路由解耦 | 定 URI 契约、参数模型、结果契约、拦截器 | `references/routing-design.md` |
| 同一段 UI/逻辑第二处复用；结构要能被复制或生成 | 组件化与模板性 | 判断复用档位与下沉落点，定槽位而不是加开关 | `references/component-reuse.md` |
| 要拆模块/拆包，或判断某段代码该放哪一层 | 分治与模块化 | 用变化原因和独立替换性判边界，先切契约再切实现 | `references/divide-and-conquer.md` |
| 要灰度切换、双跑验证、回滚、删旧实现 | 演进与迁移 | 走绞杀者五步 + 埋点字段 + 弃用到期机制 | `references/evolution.md` |
| 要把规则接进 CI、做成门禁、判断"规范有没有被执行" | 落地与门禁 | 文本门禁 + 依赖方向检查 + conformance 三层 | `references/enforcement.md` |
| review 或接手时判断"哪里开始烂了" | 设计劣化识别 | 按劣化模式定位并给修复动作 | `references/anti-patterns.md` |
| 两条规则冲突、或规则没覆盖当前场景 | 回思想层裁决 | 按 A/B/C 三层影响力和仲裁顺序判断 | `references/design-principles.md` |

## 能力域与横切规则（摘要）

完整规则见对应 reference，这里只列不可让步的部分。第 0 步「变化性分析」是所有域的前置：没有变体矩阵，不要开始定契约。

### 1. 契约一致性

- 一个能力域只有一个对外契约：接口 + 数据模型 + 错误模型 + 生命周期语义 + 线程语义 + 能力声明，六件一起定，缺一件就会在实现间漂移。
- 契约取所有实现的**交集**能力，不照抄能力最强的那个实现。主流程需要但部分实现缺失的能力，方法进契约并配 `Capability` + **显式降级**（no-op + 事件通知）；非主流程的不进契约，只用 capability 声明。
- 实现类型不得出现在契约签名、参数、返回值、异常里；实现模块可以依赖契约模块，反向禁止。
- 契约变更必须三件同步（契约、全部实现、conformance 用例）；破坏性变更开新契约（`PlayerV2`）并给迁移期，不改老语义。

### 2. SPI 解耦

- 契约放契约模块（发布库的 `-api`，业务模块的 `-provider`），实现在 optional / variant 模块，core 编译期不知道实现存在。
- 注册集中在 `di/`；禁止在业务代码里 `Class.forName`、拼接类名、按字符串找实现。注册写法沿用项目既有 DI，不引入第二套。
- 无实现必须显式定义：**必需能力立即失败**，可选能力才用 no-op（须上报）、降级链或明确错误；禁止静默返回 null 让上层空指针。
- SPI 接口里禁止出现实现专属配置对象、宿主 `Activity`、资源 id、第三方便利类型。
- 平行实现模块（A / B 互斥装配）靠相同资源 key 对齐时，`resourcePrefix` 必须保持一致并在声明处加注释，见 `aaaaa-xxf-coding-style`「模块资源前缀」。
- 线程、生命周期、单例/新建语义必须写在接口注释里，否则两个实现必然给出不同并发行为。

### 3. 路由解耦

- 路由就是页面级 SPI：URI 是契约，注册在 `di/`，调用方只依赖 URI 契约，不依赖目标类。
- URI 结构按全局路由表（`scheme://模块/页面/{参数}`），参数有类型、默认值、必填校验；禁止把对象、JSON 字符串、实现类型塞进参数。
- 跳转结果沿用既有路由框架的结果类型（成功/取消/失败可区分），payload 是强类型模型；禁止回传裸 JSON，也禁止另造第二套结果类型。
- 登录、权限、埋点、防抖、降级提示统一收敛在拦截器，不写在每个调用点。
- 页面跳转与 Fragment 获取一律走路由，禁止反射（细则见 `aaaaa-xxf-coding-arch`）。

### 4. 组件化复用与模板性

- 复用三档：直接复用（无业务语义）> 参数化复用（槽位/策略）> 复制（禁止，除非临时且标注清理条件）。
- 下沉判据：同段代码第二次出现要评估，第三次出现或跨模块出现必须下沉。
- 组件不感知业务：输入 UI model 或槽位，不接收业务 DTO，不在组件内写业务 `if`。
- 禁止用 boolean 参数爆炸实现复用（`isVip`、`isNight`、`showX`、`hideY` 一串），改用 sealed config 或槽位。
- 复用下限是稳定契约：一旦对外复用，参数和回调的语义就要当 API 维护。
- 可复制结构 = 骨架 + 槽位 + 默认值 + 生成器；只复制骨架不带约定，就是把不确定性复制 N 份。
- 模板对象：新模块、新页面、新实现、新路由注册、新数据源、新 SPI 实现。
- 模板演进要么一次性回填全部实例，要么显式冻结旧实例并标注；禁止仓库里并存"半套模板"。
- 模板不是抽象层：模板解决"重复的固定结构"，抽象解决"变化的行为"，两者不要混用。

### 5. 分治与模块化

- 拆的是**变化原因**和**依赖方向**，不是类太多、文件太长。
- 边界四判据：能独立编译、能独立测试、能独立替换（变体）、变化原因不同。满足两条以上才值得拆。
- 按能力纵向切（player、pay、push），不按技术名词横向切（manager、utils、helper）。
- 出现循环依赖时，把抽象上提到更稳定的那层，而不是加接口打洞。
- 单实现且无变体预期时不要预造抽象层；过度设计和复制粘贴是同一个病的两端。

### 6. 横切：状态所有权

- 每份可变状态只有一个所有者：谁创建谁释放，谁持有谁修改，其他方只读（`StateFlow`/观察者）。
- 禁止"实现内部存一份 + 调用方再存一份 + 全局单例又存一份"；三份状态必然互相覆盖。
- 跨页面共享状态由 `service` 持有并暴露只读流，写入口收敛到一个方法；页面不直接改。
- 多实现场景下，状态必须由契约层统一表达（`State`/`Event`），不允许各实现自定义状态类型。

### 7. 横切：可观测性

- 每个变体选择点必须能上报 `engine_id`；降级必须上报 `fallback_reason` 与 `capability_missing`。
- 路由失败（未注册 / 参数缺失 / 被拦截）必须有统一出口，不允许"点了没反应"。
- 契约暴露 `contract_version`，宿主启动时校验，避免"库升级了、实现还是旧的"。
- 字段名全局统一，采集点只在唯一变体判断点附近，不散落到调用方。详见 `references/evolution.md`。

### 8. 横切：可演进与可回滚

- 任何替换都要能灰度、能回滚、能双跑对比；不能分批替换的结构视为不合格。
- 新旧并存必须写 `removeAfter` 到期条件并登记白名单，白名单只减不增。
- 迁移走绞杀者五步（挂载 → 分流 → 双跑 → 切换 → 删旧），禁止一步到位重写。
- 删旧是交付的一部分：实现、注册、路由、配置、测试一起删。详见 `references/evolution.md`。

## 抽象阈值：什么时候该抽

抽象的门槛不是"代码多"，是"有两份且会分别变化"。

| 情况 | 做法 |
|---|---|
| 只有一处实现，且没有变体/替换预期 | 不抽接口，写好类，留清晰的接缝（构造函数注入）即可 |
| 已知会按变体/渠道切换（播放器、支付、推送） | 立刻定契约，实现放最外层，哪怕当前只有一个实现 |
| 已经出现两套平行实现 | 停下来先合契约再继续，不要"先让它跑起来" |
| 两处代码长得像但业务含义不同 | 不合并，重复可接受；强行合并会造出 if 分支怪物 |
| 两处代码语义相同、变化原因相同 | 下沉复用，走组件/模板规则 |
| 发布库的 `api` / `core` / `runtime` 分层 | 不属于这里的"预造抽象"，按 `aaaaa-xxf-library-design-rule` 执行 |

判不准时按 `aaaaa-xxf-clarify-question` 让用户选：是"维持两份、明确边界"，还是"立刻合契约、承担一次重构成本"。

## AI 生成代码的高危劣化模式

出现任意一条，先停手修结构，不要继续加功能。完整症状与修复动作见 `references/anti-patterns.md`。

1. 平行第二套实现（`NewPlayerManager`、`PlayerHelper2`）
2. 契约签名泄漏底层类型（`fun raw(): ExoPlayer`）
3. 用 `mode: Int` / 一串 boolean 参数分流，代替变体实现
4. 调用方 `when (engine)`、`if (BuildConfig.FLAVOR)` 分支扩散
5. 复制整个文件改两行当新实现
6. 反射/类名字符串跳转、按 tag 找 Fragment
7. 假契约、静默降级、永久并存

其余模式（契约单边修改、跨层 JSON、boolean 爆炸、全局单例状态）与修复顺序见 `references/anti-patterns.md`。马甲包用 `@VariantComponentStub` 生成的变体组件属于构建期受控生成，不算第 1、5 条。

## 30 秒自检

```bash
bash <skill>/scripts/macro-design-check.sh --root .                 # 全量
bash <skill>/scripts/macro-design-check.sh --root . --changed-only  # pre-commit 增量
bash <skill>/scripts/macro-design-check.sh --root . --only MD002    # 单条规则
bash <skill>/scripts/macro-design-check.sh --root . --write-baseline --ratchet  # 存量收敛
bash <skill>/scripts/macro-design-check.sh --list-rules             # 规则表
```

增量模式只扫 git 变更文件（含未跟踪），聚合规则（MD008）始终全量。存量项目先用基线快照接入（`--write-baseline`，须全量扫描），否则历史债会让门禁一上线就被绕过；基线只抑制已知命中，新增照报，且只减不增。规则含义、配置项、基线机制、误报边界、CI 与 pre-commit 接法见 `references/enforcement.md`。脚本不解析 AST，语义一致性只能靠 conformance 用例与 review，脚本通过不等于设计正确。

## 交付前检查清单

**结构性（任一不满足即不通过）**

- [ ] 有变体矩阵与一页 DDR？公共契约只取交集，实现独有能力没混进去？
- [ ] 这个能力只有一个对外契约？没有第二套平行入口？
- [ ] 契约签名里没有实现专属类型、宿主类型、JSON 字符串？
- [ ] 所有实现都实现同一契约，且**都跑同一套 conformance 用例**？
- [ ] 变体选择点只有一处（`di/` 绑定或路由注册），调用方零感知？
- [ ] 状态只有一个所有者，没有实现内 / 调用方 / 单例三份并存？
- [ ] 跨模块调用只经过契约、SPI 或路由 URI，没有 import 对方实现？

**可维护性（设计不到位时说明理由）**

- [ ] 跑过 `scripts/macro-design-check.sh`，**新增** error 为 0；新增豁免写了理由和到期计划，基线只减不增？
- [ ] 依赖方向有结构门禁兜底（契约模块不依赖实现模块）？
- [ ] 能力差异通过 capability + 显式降级表达，而不是调用方 `if` 判断？
- [ ] 缺失实现时，必需能力立即失败、可选能力降级可观测？
- [ ] `engine_id` / `contract_version` / `fallback_reason` 可上报？
- [ ] 能灰度、能回滚、能双跑？旧入口删干净或写了 `removeAfter`？
- [ ] 跳转全部走路由，参数与结果都是模型对象，拦截逻辑在拦截器？
- [ ] 复用组件输入的是 UI model 或槽位，且没有 boolean 参数爆炸？
- [ ] 模板改动已经回填全部实例，或显式标注冻结？
- [ ] 拆分后依赖单向、无环，且每块能独立编译/测试/替换？
- [ ] 如果这块是唯一实现且无变体预期，我是不是做多了？

## 输出要求

涉及宏观设计的交付说明必须写清五件事，否则视为没做完：

1. **变化性**：变体矩阵结论、哪些进契约、哪些明确不进。
2. **契约**：接口在哪、六件语义怎么定的、能力差异如何表达。
3. **实现与绑定**：几套实现、在哪注册、变体如何选择。
4. **一致性验证**：跑了哪些 conformance 用例，两套实现是否同绿；双跑差异与白名单。
5. **残余风险**：哪些实现能力缺失、哪些调用方还在感知变体、哪些旧实现待删、`removeAfter` 是什么；门禁脚本结果（error/warn/豁免数）。
