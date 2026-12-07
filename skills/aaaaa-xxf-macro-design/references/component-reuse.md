# 组件化复用与模板性

> 两个问题常被混在一起：**复用**解决"同一件事不要写两遍"，**模板**解决"同一类事不要每次重新设计结构"。前者缺了会复制粘贴，后者缺了会每次长得都不一样。

## 1. 复用三档

| 档位 | 做法 | 何时用 | 代价 |
|---|---|---|---|
| 直接复用 | 调用同一个无业务语义的组件 | 输入输出完全一致 | 几乎为零 |
| 参数化复用 | 骨架固定，行为由槽位/策略注入 | 结构相同、内容或交互有差异 | 需要设计契约 |
| 复制 | 复制代码 | **禁止**，除非是明确的临时分流 | 后续每次修复要改 N 份，且必然漏 |

判据不是"像不像"，而是**变化原因**（怎么确定变化原因，见 `divide-and-conquer.md` §1 与 `variability-analysis.md` §2）：

- 两处代码长得像，但一处因为产品需求变、一处因为协议变 → 不合并，重复可接受
- 两处代码长得像，且永远一起变 → 必须合并，否则下次改动一定漏一处
- 已有组件差一点能用 → 优先扩展槽位，其次新增参数，最后才考虑新建组件

## 2. 组件分层与落点

| 层 | 特征 | 落点 | 是否允许知道业务 |
|---|---|---|---|
| 基础组件 | 无业务语义：按钮、空态、加载、间距、弹窗容器 | `core-ui` / `presentation/widget` | 不允许 |
| 通用业务组件 | 有业务语义但跨 feature 复用：视频卡片、用户头像组、订单状态条 | `feature-common` 或对应 `core` 的业务子包 | 允许，但输入必须是 UI model |
| 页面级组合 | 只服务一个流程 | 该 feature 内部 | 允许，不跨模块复用 |

**下沉规则**：

- 第二次出现 → 评估是否下沉（判断变化原因）
- 第三次出现或跨模块出现 → 必须下沉
- 下沉不改调用方语义：先抽出等价组件，再逐个替换调用方，最后删旧代码。禁止"新组件 + 旧代码"长期并存

## 3. 组件契约

组件对外只有三样东西：**输入 UI model、槽位、事件出口**。

```kotlin
// 输入是展示模型，不是 DTO，也不是一堆散参数
data class VideoCardUiModel(
    val coverUrl: String,
    val title: String,
    val durationText: String,
    val badge: BadgeUiModel? = null,
    val progress: Float? = null,          // null 表示不显示进度
)

@Composable
fun VideoCard(
    model: VideoCardUiModel,
    modifier: Modifier = Modifier,
    onClick: (videoId: String) -> Unit,
    // 槽位：把"变化的部分"交出去，而不是加一堆 boolean
    trailing: @Composable (RowScope.() -> Unit)? = null,
    overlay: @Composable (BoxScope.() -> Unit)? = null,
)
```

硬规则：

- 组件不接收 DTO、Entity、网络响应；转换在 `domain/mapper` 完成
- 组件不自己取数、不注入 Repository、不持有 ViewModel（页面级容器除外）
- 组件不直接跳转业务页面；点击通过回调抛给上层，由上层走路由
- 组件内禁止业务判断：`if (user.isVip)`、`if (order.status == PAID)` 属于业务，不属于组件
- 状态要么由外部传入，要么由组件内部自洽（如展开/收起）；不要两种混着来
- 事件单一出口：一个组件不要同时暴露 `onClick`、`onItemClick`、`onAction` 三套语义重叠的回调

### 反模式：boolean 参数爆炸

```kotlin
// 错：每加一个需求加一个开关，组合数是 2^n，且没人知道哪些组合合法
fun VideoCard(showBadge: Boolean, showProgress: Boolean, isNight: Boolean, isVip: Boolean, compact: Boolean)

// 对：用 sealed config 表达合法组合
sealed interface VideoCardStyle {
    data object Normal : VideoCardStyle
    data object Compact : VideoCardStyle
    data class Immersive(val showProgress: Boolean) : VideoCardStyle
}
fun VideoCard(model: VideoCardUiModel, style: VideoCardStyle = VideoCardStyle.Normal)
```

## 4. 什么叫做"好模板"

模板不是一段可以复制的代码，是**骨架 + 槽位 + 默认值 + 生成方式**。四件缺一件，复制出来的东西就会各长各的。

| 要素 | 作用 | 缺失后果 |
|---|---|---|
| 骨架 | 固定顺序的结构（目录、分层、生命周期、注册） | 每份复制结构不同，review 无从比对 |
| 槽位 | 明确哪些位置允许变（业务实现、文案、参数） | 复制者改到骨架里，模板失效 |
| 默认值 | 未填时的合法最小实现 | 复制者留空/留 TODO，半成品进主干 |
| 生成方式 | scaffold / 脚本 / 代码模板 / 注解生成 | 靠手工复制，遗漏注册与依赖 |

模板落点清单（本仓库语境）：

| 模板对象 | 内容 | 生成方式 |
|---|---|---|
| 新模块 | `build.gradle`、`AndroidManifest.xml`、包内分层目录、资源前缀、test 目录 | `aaaaa-xxf-module-scaffold` |
| 新页面 | Activity + Route + Screen + ViewModel + UiState/UiEvent + 路由注册 | 页面 scaffold |
| 新契约实现 | 契约接口实现骨架 + conformance 用例继承 + `di/` 注册 | 实现 scaffold |
| 新路由 | Args 模型（`build`/`of` 成对）+ 注册方法 | 路由 scaffold |
| 新数据源 | Repository + DataSource + DTO/Mapper + 缓存策略 | 数据 scaffold |

模板化的收益必须可量化，否则会被当成负担：**新增一个实现/页面的文件数从 N 降到 1，且注册不被遗漏。**

## 5. 模板演进

- 模板改了，要么一次性回填全部实例，要么显式冻结老实例并标注 `// 模板版本: v1（冻结，不再演进）`。
- 禁止仓库里长期并存"半套模板"：有的模块有 `di/`，有的没有；有的有 conformance 用例，有的没有。这会让"按模板来"变成不可执行的规范。
- 模板变更属于结构性变更，需要进 `aaaaa-xxf-code-reviewer`，并在交付说明里列出受影响实例清单。

## 6. 模板 ≠ 抽象

| | 模板 | 抽象 |
|---|---|---|
| 解决 | 重复的**固定结构** | 变化的**行为** |
| 手段 | 骨架 + 槽位 + 生成 | 接口 + 多实现 + 注入 |
| 失败形态 | 模板僵化，改一处要改全部实例 | 过度抽象，一层套一层没有实现 |
| 判断 | 结构会不会重复出现 | 行为会不会有多种实现 |

两者都需要，但不能互相替代：用模板去解决行为变化会得到一堆 `if`；用抽象去解决结构重复会得到一堆空实现。

## 7. 检查清单

- [ ] 这次复用的是直接复用、参数化复用，还是复制？复制有没有明确清理条件？
- [ ] 组件输入是 UI model 吗？有没有 DTO/Entity 穿透？
- [ ] 组件内有没有取数、导航、业务判断？
- [ ] 有没有用一串 boolean 表达模式？能否换成 sealed config 或槽位？
- [ ] 下沉落点对不对（core-ui / feature-common / feature 内部）？
- [ ] 这是模板还是抽象？方向有没有搞反？
- [ ] 模板是否包含骨架、槽位、默认值、生成方式四件？
- [ ] 模板改动是否回填了全部实例，或显式冻结？
