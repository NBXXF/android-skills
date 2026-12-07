# 宏观设计劣化模式

> 这些模式有一个共同特征：**每一次单独看都"只改了一点"，合起来让结构不可维护。** AI 生成代码特别容易命中，因为它倾向局部满足需求、避免跨文件改动。

## 0. 识别信号

先跑门禁脚本（规则与模式的对应关系见 `enforcement.md` 的规则表）：

```bash
bash <skill>/scripts/macro-design-check.sh --root . --changed-only
```

没接门禁、想临时排查时，按模式速查：

```bash
# 平行第二套实现
grep -rnE "class .*(New[A-Z]|Manager2|Helper2|Impl2|Adapter2)" --include=*.kt .
# 变体感知扩散
grep -rnE "BuildConfig\.FLAVOR|when ?\(.*[Ee]ngine|is (Media3|Bili|Ijk)" --include=*.kt .
# 绕过路由
grep -rnE "Class\.forName|setClassName|Intent\(.*Activity::class" --include=*.kt .
# 契约泄漏实现
grep -rnE "fun raw\(\)|: ExoPlayer|okhttp3\.|: IjkMediaPlayer" --include=*.kt .
# 跨层 JSON 契约
grep -rnE "JSONObject|JSONArray" --include=*.kt service repository data
```

任一条命中都不是"顺手清理一下"的事，而是**结构性返工**，必须先停手确认方向。

## 1. 平行第二套实现

**症状**：已有 `PlayerManager`，新需求来了加 `BiliPlayerManager`，第三个需求加 `PlayerAdapter`。三套入口并存，调用方各用一个。

**根因**：加实现比改契约"改动小"，短期看是对的。

**修复**：定契约 → 旧实现改造为契约实现 → 新实现实现同一契约 → 调用方收敛 → 删旧入口。顺序不能反（见 `divide-and-conquer.md` §3）。

**注意**：不要为了"少改文件"让新实现继承旧实现类。继承会把旧类的实现细节变成新契约。马甲包的 `@VariantComponentStub` EXTENDS 空壳继承是另一回事——那是为了让原类不进包，见 `aaaaa-xxf-android-variant-component-stub`。

## 2. 契约泄漏底层类型

**症状**：`interface Player { fun exoPlayer(): ExoPlayer }`、`fun raw(): Any`、`PlayerConfig(media3Config: Media3Config)`。

**根因**：某些能力契约没覆盖，实现者图省事开逃生口。

**修复**：把缺失能力补进契约（用 capability 声明支持度），或明确"不支持"。逃生口一旦存在，一定会有调用方用它，解耦当场失效。

## 3. mode / flags 参数分流

**症状**：`play(mode: Int)`、`setFlags(FLAG_HW or FLAG_LOW_LATENCY)`、`load(url, type = 1|2|3)`。

**根因**：把"不同实现的行为差异"塞进一个方法，避免新增类型。

**修复**：按语义拆方法，差异用 capability 或 sealed config 表达；`Int` 常量枚举化。

## 4. 调用方感知变体

**症状**：`if (BuildConfig.FLAVOR == "bili")`、`when (engine)`、`if (player is Media3Player)` 出现在 ViewModel / UI / Service。

**根因**：变体判断在绑定点不好写，于是就近写。

**修复**：变体判断只允许出现在 `di/` 目录（DI 绑定、`Selector`、路由注册都放这里）与实现模块内部；其余位置改为读 capability 或统一错误码。

## 5. 复制文件改两行

**症状**：新增 `BiliPlayerActivity`，从 `PlayerActivity` 复制 800 行，改了 3 行 inflate 逻辑。

**根因**：抽公共骨架的即时成本高于复制。

**修复**：先抽骨架（base + 槽位），再让两份继承/委托。若确实要临时复制，必须在文件头写 `// TODO(deprecated: 复制自 XxxActivity, reason: <原因>, removeAfter: <版本或日期>)`，并在交付说明列为残余风险，不能默默留着（门禁 MD006 会检查 `removeAfter`）。

**例外**：马甲包用 `@VariantComponentStub` 的 COPY / COPY_EXCLUDE_HOST 模式生成组件，属于构建期受控生成（有索引、fail-closed 校验），不适用本条，见 `aaaaa-xxf-android-variant-component-stub`。

## 6. 跨模块直接依赖实现

**症状**：`import com.xxf.player.impl.Media3Player`、`fun setPlayer(player: Media3Player)`、Gradle 里 `implementation project(':optional:player-bili')` 出现在 core。

**根因**：省一次抽象。

**修复**：只依赖契约模块；需要能力就补契约；需要配置就提为契约模型。

## 7. 反射 / 类名字符串跳转

**症状**：`Class.forName("com.x.DetailActivity")`、`Intent().setClassName(pkg, "…")`、`findFragmentByTag("business_tag")`。

**根因**：想避开模块间源码依赖。

**修复**：改用路由 URI 注册（`routing-design.md`）或 SPI。反射方案在混淆、渠道裁剪、类重命名下必崩，且编译期无任何校验。

## 8. 全局单例承载可变状态

**症状**：`object PlayerHolder { var current: Player? }`、`object UserManager`、`GlobalState.isLogin`。

**根因**：跨层传参麻烦。

**修复**：由 DI 提供实例，作用域明确（Singleton / ViewModel / Activity）；跨页面共享状态用 `Flow`/`StateFlow` 暴露只读视图，写入口收敛到一个 service。

## 9. 契约单边修改

**症状**：给 media3 实现加了 `setHdr()`，bilibili 实现没加；或契约加了方法，某个实现返回 `TODO()`。

**根因**：没有强制机制，只靠"我记得"。

**修复**：conformance 用例集 + 契约里的新方法在某个实现中用 `TODO()` 糊弄的，视同没写完，不允许合入（这一条脚本不查，靠 review 点名）。契约变更必须三件同步：契约、全部实现、用例。

## 10. 过度抽象

**症状**：`AbstractPlayerFactoryProviderStrategy`、为"以后可能换"造的接口 + 单实现、三层空抽象。

**根因**：把"设计"等同于"抽象"。

**修复**：只有"已知会变"才抽象（有变体、有替换计划、有第二实现）。单一实现且无变体预期时，用清晰的构造注入留接缝即可。

**例外**：发布库按 `aaaaa-xxf-library-design-rule` 拆出的 `api`（接口）+ `runtime`（单实现）不算过度抽象——那是发布边界，不是变体预留。判据是有没有空实现、调用方是否被迫多绕几层，而不是"接口比实现多几个"。

## 11. JSON 字符串当跨层契约

**症状**：`fun onClick(data: String)`，上层再 `JSONObject(data)` 解析；repository 把原始响应字符串往上抛。

**根因**：省一次建模。

**修复**：跨层一律用模型对象；解析只发生在网络边界一次（Retrofit converter、协议层的 interceptor / adapter），repository 及以上不出现 `JSONObject`。细则见 `aaaaa-xxf-network-request-rule`。

## 12. 组件 boolean 爆炸 / 组件内业务

**症状**：`VideoCard(showBadge, showProgress, isNight, isVip, compact)`；组件里 `if (user.isVip) showGold()`。

**根因**：按需求逐个加开关最省事。

**修复**：sealed style / 槽位；业务判断移到上层，组件只渲染 UI model（`component-reuse.md` §3）。

## 13. 结构问题的错误解法对照

| 遇到 | 错误解法 | 正确解法 |
|---|---|---|
| 两套实现行为不一致 | 在调用方加 `if` 兼容 | 把差异写进契约语义 + 用例 |
| 参数越传越多 | 加一个 `Bundle`/`Map<String, Any>` | 定义 Args 模型 |
| 模块循环依赖 | 加接口打洞 | 上提共同抽象或合并模块 |
| 页面要复用但内容不同 | 复制页面 | 抽骨架 + 槽位 |
| 变体差异 | `when (flavor)` 散落 | 收敛到 `di/` 绑定点 |
| 初始化顺序问题 | 各处 `init()` 互相等待 | 单一初始化入口 + 显式依赖 |

## 14. 返工顺序（不要边改边加功能）

1. 冻结新功能，只做结构修复
2. 写契约（含语义注释与 capability）
3. 补 conformance 用例（此时两套实现都红，正常）
4. 逐个实现改绿
5. 调用方收敛，删旧入口
6. 跑验证 + review，再恢复功能开发

边修结构边加功能，结果是两套都改一半，最终谁也不敢删。
