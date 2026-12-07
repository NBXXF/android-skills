---
name: aaaaa-xxf-coding-arch
description: Android/Kotlin 模块架构强制规范。新增、维护或重构 Android library/app/demo 模块时必须遵守；明确单个模块工程目录、包内分层、UI 技术选型、依赖方向、强制路由导航（跳转页面、获取 Fragment 必须走路由，禁止反射）、公共 API、optional、聚合 libs 和 demo/sample 边界。
---

> 备注：此 skill 来自 https://github.com/NBXXF/android-skills，请不要手动修改！新增或维护本工程内的 skill 时也必须保留此备注规则，方便其他业务引用方识别来源。

# Android 模块架构约束

> 适用范围：新增模块、拆分模块、重构模块目录、跨层改动、维护可发布 library、公用 app/demo/sample 验证入口时必须遵守。

## 单模块工程结构

每个 Android 模块必须保持下面的工程骨架；缺少目录时先补齐再落代码。除非模块是纯 Gradle 聚合模块且没有源码，否则不得省略包内分层目录。

```text
{module}/
├── build.gradle
├── consumer-rules.pro              # 发布库按需提供
├── proguard-rules.pro              # app/demo 或需要混淆规则的库按需提供
└── src/
    ├── main/
    │   ├── AndroidManifest.xml
    │   ├── java/{package}/          # Kotlin 源码默认也放这里；已有 src/main/kotlin 时沿用
    │   │   ├── api/                 # Retrofit ApiService 接口定义
    │   │   ├── common/              # 当前模块内不属于一级分层的杂项代码
    │   │   ├── domain/
    │   │   │   ├── dto/             # 网络/跨进程/跨模块传输对象
    │   │   │   ├── po/              # 本地持久化对象
    │   │   │   ├── vo/              # 页面展示对象、UI State、UI Event
    │   │   │   └── mapper/          # DTO/PO/VO/DO 转换
    │   │   ├── repository/          # 数据读写：网络、数据库、缓存、文件、DataStore
    │   │   ├── service/             # 业务规则、跨 Repository 编排、领域状态流转
    │   │   ├── di/                  # DI 注册、路由注册、工厂、ServiceLocator 接入
    │   │   └── presentation/        # UI 层；当前无 UI 也保留该层级，后续页面统一落这里
    │   │       ├── page/            # Activity、Fragment、Dialog、Compose Screen
    │   │       ├── viewmodel/       # ViewModel、UI State、UI Event
    │   │       ├── adapter/         # RecyclerView/Pager Adapter、DiffCallback
    │   │       └── widget/          # 自定义 View、Compose 组件
    │   └── res/                     # layout、drawable、mipmap、values 等资源
    ├── test/java/{package}/         # 纯 JVM 单测
    └── androidTest/java/{package}/  # Instrumentation/UI 测试
```

## 分层职责

| 层 | 目录 | 职责 | 依赖方向 |
|---|---|---|---|
| api | `api/` | Retrofit ApiService 接口定义，只描述 HTTP 接口、请求方法、路径、参数和响应类型 | 依赖 domain/dto，不依赖 repository/service/presentation |
| common | `common/` | 当前模块内不属于 api/domain/repository/service/di/presentation 的杂项代码 | 不得承载业务主流程，不对外暴露公共 API |
| domain | `domain/` | `dto/po/vo/mapper`：传输对象、持久化对象、展示对象和模型转换 | 不依赖 UI；DTO/PO/VO 不依赖 repository/service |
| repository | `repository/` | 数据来源组合：网络、数据库、缓存、文件、DataStore | 依赖 api/domain/底层 SDK |
| service | `service/` | 业务规则与跨 repository 编排的唯一落点 | 依赖 repository/domain |
| di | `di/` | 模块内依赖注册、路由注册、工厂和可替换实现绑定 | 可依赖本模块其他层 |
| presentation | `presentation/` | Activity/Fragment/ViewModel/Adapter/View/Compose UI | 依赖 service/domain，不依赖 repository |
| res | `res/` | 资源文件；命名必须带模块语义前缀 | 被 presentation 或 Manifest 使用 |
| test | `test/` / `androidTest/` | 单测、集成测试、UI 测试 | 只验证公开行为和关键边界 |

## 强制规则

### 目录落点

- 新增 Kotlin 文件前必须先判断所属层级，并放入对应目录；不允许直接散落在 `{package}/` 根目录。
- 一个模块内不得自造 `core/`、`common/`、`base/`、`manager/`、`utils/` 等平行分层承载业务代码。
- 当前模块确实存在不属于一级分层的零散代码时，统一放入 `common/`，不得散落包根目录或另建平行目录。
- `common/` 只收纳当前模块内的适配、小型扩展、内部常量、临时兼容代码等杂项；一旦代码具备明确职责，必须迁回 api/domain/repository/service/di/presentation 对应层。
- 当前需求暂时用不到的层级也不得把职责挪到其他层；例如没有独立 service 时，不代表 ViewModel 可以直接访问 repository。
- 纯基础设施模块如果确实不适用 `presentation/service/repository`，必须只放与业务无关的能力，并在模块 skill 或任务说明中写明豁免原因。

### 依赖方向

- 单向依赖：`presentation → service → repository → api/domain`。
- 禁止 `Activity/Fragment/View/Adapter/Composable` 直接调用 `repository`、网络 SDK、数据库或文件存储。
- 禁止 `repository` 依赖 `presentation`、`ViewModel`、Android View 类型。
- Feature/模块之间不得直接依赖对方内部实现；跨模块能力通过 `di/` 注册的路由、服务入口或模块约定的公开协议获取，不能把 Retrofit ApiService 当业务公开入口。

### 业务逻辑归属

- 业务规则、权限组合、状态流转、多数据源编排、业务字段计算只能放 `service/`。
- `repository/` 只负责取数、存数、缓存和数据源选择，不做“是否允许”“如何展示”“下一步跳哪”的业务决策。
- 禁止用 `Manager`、`Tool`、`Utils`、`Helper`、`Handler`、`Processor`、`Center` 承载业务逻辑；出现这类命名时先判断是否应迁到 `service/`。
- 真正无业务含义的通用扩展和工具放基础模块或 `domain/mapper` 等明确位置，不塞进全局单例。

### 异步与回调

- 禁止网络层、数据层、业务层、UI 层之间用“层层回调”串起来传数据，尤其是 `api -> repository -> service -> viewmodel -> UI` 这种逐层嵌套 callback。
- 禁止把 `String` 类型的 JSON 当作跨层业务载体继续透传、继续回调、继续解析；网络响应、领域状态和页面状态都必须落到明确对象上。
- 跨层异步编排优先使用 RxJava 这类可组合流式 API，或当前模块既有的统一异步模型；不要为了省事新增多层匿名回调和回调地狱。
- 如果确实只能用回调，回调边界要收敛在单层，返回值必须是明确的 DTO/VO/Result 对象，不允许把原始 JSON 字符串直接抛给上层。

### 模型和数据

- 网络请求/响应对象放 `domain/dto/`，不要散落在 `api/` 或 `repository/`。
- 本地数据库、缓存、文件持久化对象放 `domain/po/`。
- 页面展示对象、UI State、UI Event 放 `domain/vo/`；不要直接把 DTO 给 UI 渲染。
- DTO、PO、VO、DO、BO 命名按 `aaaaa-xxf-model-naming-guidelines` 执行。
- 不同层模型优先显式转换，转换逻辑集中放 `domain/mapper/`。

### DI 与路由

- 依赖注入注册、工厂绑定、模块初始化注册统一放 `di/`。
- 模块路由注册、Router 表、路由到页面/服务的绑定也统一放 `di/`，不要放在 `api/`、`presentation/` 或包根目录。
- `api/` 只放 Retrofit ApiService，不放路由协议、Facade、Provider 或业务入口；具体注册和实现绑定由 `di/` 负责。
- 同一能力存在多套实现（如按变体切换播放器）或需要 SPI、路由契约设计时，先读 `aaaaa-xxf-macro-design`，不要在模块内自行造第二套入口。

### 强制路由导航

- 所有页面跳转（启动 Activity、startActivityForResult、展示 DialogFragment）和 Fragment 获取必须通过当前项目的路由框架按 URI 完成；不区分模块内外，模块内跳转也统一走路由。
- 目的：多模块解耦（调用方不依赖目标模块的类）、多变体（同一 URI 在不同 flavor/宿主可绑定不同实现）、统一拦截（登录、权限、埋点、防抖收敛在拦截器）、统一结果与失败处理。
- 禁止反射实现跳转或获取页面组件：`Class.forName`、字符串类名实例化、`Intent.setClassName`、按字符串 tag 查找业务 Fragment 等一律禁止；路由框架内部实现不受此限制。
- 路由 URI 按全局路由表统一规划（`scheme://模块/页面/{参数}`），注册集中放各模块 `di/`，不要在 UI 层散落硬编码跳转字符串。
- 项目已有路由框架时必须沿用既有框架，不得混入第二套路由；具体框架用法（KPower Router/di-android、ARouter、DRouter、Navigation）、拦截器与违规修正示例见 `references/routing.md`。

### UI 数据驱动

- UI 层不得硬编码业务集合：菜单、Tab、入口、Section、列表项、业务文案、图标、跳转 action 必须由 `service` 构建，`viewmodel` 暴露数据源，UI 循环渲染。
- 禁止在 UI 层写 `return 2`、固定多个入口按钮、按 `index == 0/1` 写业务分支。
- 固定布局骨架可以在 UI 层定义，但 cell、section、菜单项、入口数量必须来自数据源。

### UI 技术选型

- 新增页面、弹窗、空态、列表、表单、设置页、详情页等 UI，默认使用 `Activity + Jetpack Compose` 实现。
- 新增页面入口默认落在 Activity，布局通过 `setContent { ... }` 直接写 Compose；不要为了套 XML 或 Fragment 模板而新增 Fragment。
- 不再新增 `res/layout/*.xml` 来写普通页面布局；不要用 XML layout + `findViewById`、XML layout + ViewBinding、XML layout + DataBinding 作为新 UI 默认方案。
- 不新增 DataBinding、ViewBinding、RecyclerView Adapter 或传统 ViewHolder 来承载新 UI 主路径；列表优先使用 Compose `LazyColumn`、`LazyVerticalGrid` 等。
- `AndroidManifest.xml`、`values.xml`、`drawable`、`navigation`、`provider_paths` 等非布局 XML 不属于本规则禁止范围，但不要把页面结构写进 layout XML。
- Activity 只负责入口、依赖获取、系统回调和 `setContent`；Route 负责连接 `ViewModel`、收集状态、处理一次性事件和导航动作；Screen 只接收 UI state 和回调。
- 子组件放在局部 composable 或 `presentation/widget`，不要把整个页面塞进一个巨大 composable。
- 模块没有 Compose 配置时，只补当前页面所需的最小依赖；不要顺手升级全仓 Compose、Kotlin 或 AGP，除非任务明确要求。
- 触达遗留 XML/View 页面时，默认优先评估迁移到 Compose；如果旧页面面积大、风险高或排期不允许，可以只做最小 XML 修复，但最终说明要写明为什么暂不迁移。
- 系统强约束只能用 RemoteViews、AppWidget、通知自定义布局、输入法、三方 SDK 传统 View、地图、相机、播放器、WebView 等场景可以例外；能用 Compose 表达的页面结构仍然用 Compose 表达。
- 项目已有强制的单 Activity + Compose Navigation 架构时，新增页面应作为 Compose destination 接入，而不是额外新增 Activity。
- 实现 Compose UI 时继续按 `aaaaa-xxf-ui-design-alignment` 做设计对齐、动态内容、Insets、字体缩放和多机型适配。

### 模块边界

- 只有可发布 library 模块建立 installable skill；demo/app/sample 只作为验证入口写入对应 library skill。
- 核心库不得依赖 `optional/*`；可选能力通过 optional library 单独发布。
- `libs` 是核心聚合库；新增/移除核心发布库时检查 `libs/build.gradle`。
- demo/sample 不反向成为 library 的依赖，也不定义公共 API。

### Gradle 依赖

- 公共 API 暴露的类型才使用 `api`。
- 内部实现使用 `implementation`。
- 宿主可选能力、三方 SDK、图片引擎、MLKit、FFmpeg、微信 SDK 等优先 `compileOnly`。
- 禁止为了 demo 方便把 optional 或 sample 依赖塞进核心库。

### 发布边界

- 发布库必须保持 `publishVersion`、`publishGroup`、`moduleName` 和 `publish_maven.gradle` 路径正确。
- 变更 Maven 坐标、依赖暴露、Manifest provider、资源名前缀时必须进入 `aaaaa-xxf-risk-gate`。

## 新增或重构模块检查清单

- [ ] 模块根目录包含 `build.gradle`、`src/main/AndroidManifest.xml`、源码包、`res/`、测试目录？
- [ ] 包内分层目录符合 `api / common / domain(dto/po/vo/mapper) / repository / service / di / presentation`？
- [ ] 新增文件没有散落在包根目录，也没有自造平行分层绕过标准目录？
- [ ] 不属于一级分层的当前模块杂项已统一放入 `common/`，且没有承载业务主流程？
- [ ] 依赖方向保持 `presentation → service → repository → api/domain`，无反向依赖和跨层跳跃？
- [ ] 业务逻辑全部落在 `service/`，没有用 Manager/Tool/Utils/Helper 等承载业务？
- [ ] DTO/PO/VO/Mapper 分别放在 `domain/dto`、`domain/po`、`domain/vo`、`domain/mapper`，展示模型和 UI State 未直接复用网络 DTO？
- [ ] DI 注册和路由注册都放在 `di/`，未散落到 `api/`、`presentation/` 或包根目录？
- [ ] 页面跳转和 Fragment 获取全部走路由 URI，未跨模块直接 `Intent(目标类)`、直接构造目标 Fragment，也没有 `Class.forName`、`setClassName` 等反射式跳转？
- [ ] UI 集合和业务内容由 Service/ViewModel 数据驱动，未写死条目数量、索引分支或固定入口？
- [ ] 新 UI 默认使用 Activity + Compose 或项目既有 Compose Navigation，未新增普通 `res/layout/*.xml`？
- [ ] Activity 只做入口和生命周期处理，页面状态由 ViewModel/UI state 驱动，Compose Screen 不直接承载业务取数？
- [ ] 如保留或修改遗留 XML/View，是否说明了暂不迁移到 Compose 的原因和边界？
- [ ] 跨模块调用通过 `di/` 注册的路由、服务入口或模块公开协议完成，未把 Retrofit ApiService 当业务入口，也未 import 对方内部实现？
- [ ] Gradle 的 `api`、`implementation`、`compileOnly` 使用符合依赖暴露边界？
- [ ] 发布库同步检查 `libs`、`publish_maven.gradle`、Manifest、资源名前缀和风险门禁？
