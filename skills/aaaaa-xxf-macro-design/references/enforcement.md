# 门禁：让规则真正能被拦住

> 一条规则如果只能靠人记得，它就不存在。宏观设计的规则要生效，需要三层约束同时在场；缺一层就会出现"规范写了三年，代码还是那套"。

| 层 | 拦什么 | 手段 | 缺失后果 |
|---|---|---|---|
| 文本门禁 | 能被 grep 识别的结构症状 | `scripts/macro-design-check.sh` | 平行实现、反射跳转、契约泄漏靠人肉 review |
| 结构门禁 | 依赖方向、模块边界 | Gradle 依赖断言 / CI 检查依赖树 | 契约模块偷偷依赖实现，编译不报错但解耦失效 |
| 行为门禁 | 多实现语义是否一致 | conformance 用例集 | 两套实现"都编译过"，行为不同 |

三层都到位，才叫"结构被约束"；只有文档，叫"结构被建议"。

## 1. 文本门禁

### 用法

```bash
# 在项目根执行
bash .agents/skills/aaaaa-xxf-macro-design/scripts/macro-design-check.sh --root .

# 存量项目首次接入：拍基线快照
bash .../macro-design-check.sh --root . --write-baseline --ratchet

# 只看某类问题
bash .../macro-design-check.sh --root . --only MD002

# 只扫本次改动（pre-commit 用），含未跟踪文件
bash .../macro-design-check.sh --root . --changed-only
bash .../macro-design-check.sh --root . --changed-only --base origin/main

# CI 严格模式：warning 也失败
bash .../macro-design-check.sh --root . --strict

# 看规则表
bash .../macro-design-check.sh --list-rules
```

参数：`--root`、`--config`、`--allow`、`--baseline`、`--strict`、`--only`、`--changed-only`、`--base`、`--write-baseline`、`--ratchet`、`--verbose`、`--list-rules`。退出码 `0` 通过、`1` 有 error（`--strict` 下含 warning，`--ratchet` 拒绝写入也是 1）、`2` 参数或配置错误。注意 exit 1 统计的是**新增**命中，不是全部命中。

### 配置文件（可选）

`--config <file>` 读 `KEY=VALUE`，只影响"怎么识别模块"，不改规则判定逻辑：

```text
CONTRACT_SUFFIX=-api -provider     # 契约模块后缀，空格分隔
IMPL_HINTS="media3 bili impl"      # 实现模块路径关键词
ENGINE_NAMES="Media3 Bili"         # 实现类型名前缀
ALLOW_FILE=config/macro-allow.txt  # 豁免清单位置
BASELINE_FILE=config/macro-baseline.txt
ROOT=.
```

| KEY | 默认值 | 作用 |
|---|---|---|
| `CONTRACT_SUFFIX` | `-api -provider` | 模块名以此结尾即契约模块；模块名含 `contract` 也算。`-api` 对应发布库分层（`aaaaa-xxf-library-design-rule`），`-provider` 对应工程内模块的契约层（`aaaaa-xxf-module-scaffold`） |
| `IMPL_HINTS` | `media3 bili ijk impl optional` | 模块名含任一关键词即实现模块 |
| `ENGINE_NAMES` | `Media3 Bili Ijk` | MD002 识别的实现类型名前缀；换成别的引擎（如 `Glide Coil`）时配置 |
| `ALLOW_FILE` / `BASELINE_FILE` | `<root>/.macro-design-*.txt` | 豁免清单 / 基线文件位置 |
| `ROOT` | `.` | 扫描根目录；命令行 `--root` 优先 |

约定：

- 值后面可以写行内注释（`#` 前要有空白），也可以给值加双引号；值内部不要写 ` #`。
- 配置里的相对路径以 `--root` 为基准，不是当前工作目录。
- 配置文件不存在、行格式非法、关键字段为空、显式指定的豁免文件不存在，一律 exit 2，不静默降级。
- 不配也能用，默认值适用于 `core/optional/feature` 与 `xxx-provider` / `xxx-impl` 结构。

### 全量 vs 增量

| 场景 | 命令 | 耗时量级 |
|---|---|---|
| CI / 发布前 | `--root .`（全量） | 与仓库规模线性 |
| pre-commit | `--root . --changed-only` | 与本次改动线性 |
| 改完一个模块自查 | `--root . --only MD002` | 单规则 |
| 只看某个子目录 | `--root <子目录>` | 与子目录线性 |
| 非 git 环境 | `--root .`（`--changed-only` 自动退化为全量） | 同上 |

增量的语义是 `git diff --name-only --diff-filter=ACMR <base>` + `git ls-files --others`，即"已暂存 + 未暂存 + 未跟踪"。四条必须知道的规则：

1. **聚合规则不受增量影响**。`MD008` 判断的是"仓库里有没有一致性用例"，只扫变更文件永远判不出来，所以它固定用全量文件集。这类规则记在脚本的 `REPO_SCOPE_RULES` 里，新增聚合规则必须登记。
2. **删除的文件不参与扫描**，改名按新路径扫。
3. **增量不等于放行**。它只保证"本次改动没引入新违规"，存量违规仍要靠全量跑或基线收缩。
4. **`--base` 不存在时退化为"全部已跟踪文件"**并在 stderr 提示，宁多扫不漏扫；`--root` 指向子目录时路径按子目录相对输出，中文文件名不会被 git 的转义引号漏掉。

### 规则表

| 规则 | 级别 | 查什么 | 为什么会在意 |
|---|---|---|---|
| MD001 | warn | `NewXxx`、`XxxManager2`、`XxxHelper2`、`XxxImpl2`、`XxxAdapter2`、`XxxUtil2` | 平行第二套实现的起点 |
| MD002 | error | `BuildConfig.FLAVOR`、`when(engine)`、`is Media3Xxx`（引擎名由 `ENGINE_NAMES` 配置） | 变体感知扩散到业务层 |
| MD003 | error | 契约模块里的 `ExoPlayer`、`androidx.media3`、`okhttp3`、`BiliXxx`、`fun raw()` | 契约泄漏，解耦当场失效 |
| MD004 | error | `Class.forName`、`setClassName`、任意 `findFragmentByTag(` | 反射跳转在混淆/裁剪后必崩 |
| MD005 | warn | `di/`、`Selector`、`Provider`、`Factory`、`Registry` 里的 `return null` | 静默降级，上层以为成功 |
| MD006 | error | `TODO(deprecated` 缺 `removeAfter` | 新旧永久并存 |
| MD007 | warn | `service/`、`repository/`、`data/` 包里的 `JSONObject`、`JSONArray`、`org.json` | 跨层用字符串当契约，解析应交给 converter |
| MD008 | warn | 同一能力 ≥2 个实现模块时：无用例基类，或某实现未继承它，或实现无测试源集 | 一致性没有执行力 |
| MD010 | warn | 单个 `fun` ≥3 个 `Boolean` 参数 | boolean 爆炸，应用 sealed config |

### 判定边界（必须知道，否则会误伤）

- **MD002 只在实现模块与 `di/` 之外报错**。`optional/player-media3` 内部判断自己是合法的；`di/` 是唯一允许做变体选择的目录，`Selector` 也必须放在 `di/` 下，放在业务包里照样报；测试源集里断言具体实现类型是正常的，不报。
- **MD003 只在契约模块报错**。模块名以 `*-api` / `*-provider` 结尾或含 `contract` 才算契约模块；模块内的 `api/` 包不算（`aaaaa-xxf-coding-arch` 里那是 Retrofit ApiService 专用）。
- **MD005 只是提示**。`return null` 可能是合法的 nullable 返回，必须人看一眼；它抓的是"选择点返回 null 表示没有实现"这种写法。
- **MD008 是结构判定，不是覆盖率判定**。它按三条分支报：`abstract *ContractTest` 基类不存在（报在契约模块）；某实现模块有测试源集但没有引用任何基类（报在该实现）；某实现模块连测试源集都没有（报"无测试源集"，`test` / `androidTest` / `testFixtures` / flavor 专属源集都算）。它只对"同一能力出现 ≥2 个实现模块"生效，实现模块按去掉实现关键词后的能力名分组（`player-media3` / `player-bili` → `player`），所以单实现的 `xxx-impl` 不会被要求写 conformance 用例。它认不出"继承了但只 override 一半"，也认不出两套实现命名对不上的情况——这部分仍靠 review 点名。
- **MD010 只看 `fun` 的参数表**。主构造函数不查：数据模型带多个 `Boolean` 字段是正常的。
- **注释行不参与匹配**（行首 `//`、`*`、`/*`），字符串字面量里的关键字仍会命中。脚本不解析 Kotlin 语法。**误报优先改代码让它不歧义**，改不了再进豁免。

### 豁免纪律

默认读 `<root>/.macro-design-allow.txt`，一行一条：

```text
# 只允许 RULE + 路径 glob；第三列写理由，脚本忽略但人必须写
MD004 feature/legacy-webview/*   # 旧 WebView 容器只能用类名启动，2.30 下线
MD002 app/src/main/java/.../LegacyEnginePicker.kt  # 历史选择器，迁移中
```

规则：

- 豁免必须写理由和到期计划，没有理由的豁免等同删除规则。
- 豁免清单**只减不增**，新增必须在 review 里被质疑。
- 不要整目录豁免（如 `MD003 core/*`），那等于关掉规则。
- 显式指定的豁免文件不存在时脚本直接 exit 2：路径写错会让豁免静默失效，不能悄悄放宽门禁。

### 存量收敛：基线快照

存量项目第一次接门禁必然几百条违规。此时只有两条路会走歪：直接 `--strict` → 第一天就红，团队加 `--no-verify` 或批量豁免；给每条违规写豁免 → 豁免清单变垃圾桶，规则实质失效。

基线解决的是这个：**把当前违规拍成快照，之后只拦新增。**

```bash
# 首次接入：拍快照（生成 <root>/.macro-design-baseline.txt，提交进仓库）
bash .../macro-design-check.sh --root . --write-baseline --ratchet

# 日常/CI：普通模式。存量被抑制，新增照报并返回 1
bash .../macro-design-check.sh --root . --strict

# 清理一批之后：收缩基线，把成果锁死
bash .../macro-design-check.sh --root . --write-baseline --ratchet
```

写基线必须基于**全量扫描**：`--write-baseline` 与 `--only` 或 `--changed-only` 同用会直接 exit 2。否则没扫到的文件会从基线里消失，下次全量跑全部变成"新增"。

文件格式（不要手改，用脚本重算）：

```text
# macro-design-baseline — 存量违规快照（只减不增）
MD002	app/src/main/java/.../LegacyEnginePicker.kt	2
MD004	feature/legacy-webview/.../WebViewShell.kt	1
```

**豁免与基线不是一回事**，混用会让两套机制同时失效：

| | 豁免（allow.txt） | 基线（baseline.txt） |
|---|---|---|
| 谁批准的 | 人，必须写理由和到期计划 | 机器快照，不需要逐条理由 |
| 管什么 | 规则**不该适用**的地方（历史包袱、平台限制） | 规则适用但**暂时还不上**的存量 |
| 粒度 | `RULE + 路径 glob` | `RULE + 路径 + 条数` |
| 怎么变 | 只减不增，新增要 review 质疑 | 只减不增，用 `--ratchet` 重算 |
| 新增违规 | 拦不住（glob 内全放行） | **拦得住**（超出基线条数就报） |
| 典型误用 | 把"来不及改"写成豁免 | 把"规则不适用"塞进基线 |

三条纪律：

1. **基线文件必须提交进仓库**。放在本地等于没有基线，每个人看到的红不一样。也不要写进 `.gitignore`。
2. **只减不增**。`--ratchet` 会在任何条目增长时拒绝写入并返回 1；要接收新增，必须显式去掉 `--ratchet`，这个动作会在 diff 里留下痕迹。
3. **周期收缩**。修完一批就跑一次 `--ratchet`，否则基线腐烂：声明 5 条、实际只剩 1 条时，多出来的 4 条额度会静默吸收未来的 4 次违规。普通模式检测到"已消除"会提示收缩（`基线中 N 条已消除`），但只有你真的跑 `--ratchet` 才生效。

已知局限（诚实标注）：

- **计数粒度是文件，不是行**。同一文件里"修掉一条 + 新增一条"净变化为 0，不会报。行号被刻意排除，否则每次格式化都会让基线全量漂移，最后没人看 diff。
- **无法区分"同一条违规换了位置"**。这是计数粒度换来的稳定性，属于有意的取舍。
- **首次接入直接 `--ratchet` 会放行**（没有可比对象），这是设计而非漏洞。

### 误报治理

新增规则先以 `warn` 跑一个版本，观察误报；稳定后再升 `error`。直接上 `error` 会导致团队第一件事就是加豁免，然后规则永久失效。

## 2. 结构门禁（依赖方向）

文本门禁查不出"契约模块依赖了实现模块"，这需要看依赖树。用 CI 检查比改 `build.gradle` 安全（不引入构建脚本风险）：

```bash
set -e
for contract in :core:player-api :core:pay-provider; do
  out="$(./gradlew -q "${contract}:dependencies" --configuration releaseRuntimeClasspath)"
  if printf '%s' "$out" | grep -Eq 'player-media3|player-bili|pay-impl'; then
    echo "违规：${contract} 依赖了实现模块，契约必须保持实现无关"
    exit 1
  fi
done
```

对应的依赖方向表（可作为 review 依据）：

| 模块类型 | 允许依赖 | 禁止依赖 |
|---|---|---|
| `*-api` / `*-provider` 契约 | 纯模型、基础工具 | 任何实现模块、三方 SDK、Android UI |
| 实现模块 | 契约、对应三方 SDK | 其他实现模块、feature |
| `core-*` 基础 | 其他 core、契约 | optional、feature、app |
| `feature-*` | core、契约、所需的 optional 实现（只消费，不做多实现选择） | 其他 feature 的内部实现 |
| `app` | 全部 | 反向被依赖 |

如果团队愿意改构建脚本，也可以在根 `build.gradle.kts` 里做表驱动校验；但那属于构建团队的边界，优先用 CI 方案。

## 3. 行为门禁（conformance）

文本门禁最多保证"没有明显违规写法"，保证不了"两套实现行为一致"。后者只有用例能证：

- 契约用例集放在 `core:xxx-test`（`testFixtures` 或独立测试模块），**不含实现**
- 每个实现模块的 test 继承它：`class BiliPlayerContractTest : PlayerContractTest()`
- CI 跑全量 `test` 时自然覆盖；`MD008` 能点名"哪个实现没继承"，但认不出"继承了只 override 一半"，review 仍需抽查
- 语义变更顺序固定：**先改用例 → 全部实现红 → 一起改绿**，禁止先改实现再补用例

## 4. CI 集成

GitHub Actions：

```yaml
- name: Macro design gate
  run: |
    bash .agents/skills/aaaaa-xxf-macro-design/scripts/macro-design-check.sh \
      --root . --strict
```

通用（Jenkins/GitLab/本地 hook）：

```bash
#!/usr/bin/env bash
set -e
ROOT="$(git rev-parse --show-toplevel)"
SCRIPT="$ROOT/.agents/skills/aaaaa-xxf-macro-design/scripts/macro-design-check.sh"
# 用 -f 而不是 -x：压缩包下载等场景会丢可执行位，-x 会让门禁被静默跳过
[ -f "$SCRIPT" ] || { echo "skip: macro-design-check 未安装"; exit 0; }
bash "$SCRIPT" --root "$ROOT"
```

pre-commit 用增量模式，只扫本次改动，成本与改动量成正比：

```yaml
- repo: local
  hooks:
    - id: macro-design
      name: macro design gate
      entry: bash .agents/skills/aaaaa-xxf-macro-design/scripts/macro-design-check.sh --root . --changed-only
      language: system
      pass_filenames: false   # 脚本自己问 git 要变更集，别依赖 hook 传参
```

直接写 `.git/hooks/pre-commit` 等价：

```bash
#!/usr/bin/env bash
ROOT="$(git rev-parse --show-toplevel)"
S="$ROOT/.agents/skills/aaaaa-xxf-macro-design/scripts/macro-design-check.sh"
[ -f "$S" ] || exit 0
bash "$S" --root "$ROOT" --changed-only || {
  echo "宏观设计门禁未通过：修结构或用 .macro-design-allow.txt 登记理由"; exit 1; }
```

注意两点：`pass_filenames: false` 是必须的（hook 传的是绝对路径列表，脚本要的是 git 变更集，且必须包含未跟踪文件）；pre-commit 里只跑增量，**全量留给 CI**，否则本地提交会随仓库变大而变慢，最终被人 `--no-verify` 绕过。

分支策略建议：先在"新增代码"上 `--strict`，存量用基线收敛、规则确实不适用的地方才进豁免清单，逐步收缩——不要一次性全仓 `error`，否则门禁会被绕过。

定期收缩基线（每周或每个迭代末跑一次，把收缩结果提 MR）：

```yaml
# .github/workflows/macro-baseline-ratchet.yml
on:
  schedule: [{ cron: '0 2 * * 1' }]
jobs:
  ratchet:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Shrink baseline
        run: |
          bash .agents/skills/aaaaa-xxf-macro-design/scripts/macro-design-check.sh \
            --root . --write-baseline --ratchet
      - name: Open PR if changed
        run: |
          git diff --quiet .macro-design-baseline.txt && exit 0
          git config user.name  "macro-design-bot"
          git config user.email "bot@example.com"
          git checkout -b chore/macro-baseline-ratchet
          git commit -am "chore: shrink macro-design baseline"
          git push -u origin chore/macro-baseline-ratchet
```

不做这一步的后果是可量化的：基线声明 5 条、实际只剩 1 条时，那 4 条额度会静默吸收今后 4 次新违规，且没有任何输出提示"这笔额度用掉了"。

## 5. 结构健康度快照（5 个数字）

每月记一次，看趋势比看绝对值有意义：

```bash
# 1. 契约/实现比（粗略代理：有源码的模块数 vs 契约模块数）
ls -d */src 2>/dev/null | wc -l
find . -type d \( -name '*-api' -o -name '*-provider' \) -not -path '*/build/*' | wc -l

# 2. 变体分支数（取规则行的条数；被基线抑制的不在其中）
bash .../macro-design-check.sh --root . --only MD002 | grep -c '^\[MD002'

# 3. 待删旧标记
grep -rn "TODO(deprecated" --include=*.kt . | wc -l

# 4. 单次改动半径（平均每次提交触及文件数 = 前一个数 / 后一个数）
git log --since=30.days --pretty=format: --name-only | grep -c .
git log --since=30.days --oneline | wc -l

# 5. release 构建时长
./gradlew :app:assembleRelease --profile | tail -5
```

读数含义：

- 改动半径上升 → 结构在退化，先看是否出现平行实现
- 待删旧标记上升 → 迁移没有收尾
- 契约/实现比失衡（1:0 或 1:8）→ 前者过度设计或拆分未完成，后者契约可能太窄
- 构建时长随模块数超线性上升 → 拆分维度可能错了

## 6. 脚本管不到的部分

不要指望门禁替代 review。下面这些只能靠人：

| 判断 | 为什么脚本做不到 | 靠什么 |
|---|---|---|
| 契约是否取了交集 | 需要理解业务语义 | 变体矩阵 + review |
| 两实现行为是否一致 | 需要执行 | conformance 用例 |
| 该不该抽象 | 需要判断"会不会变" | 变体矩阵 + 频率 |
| 状态是否有多个所有者 | 需要跨文件追踪写入 | review + 单一写入口约定 |
| 命名是否表达职责 | 需要语义判断 | naming-guidelines + review |
| 模板是否真的被复用 | 需要看生成方式 | 交付说明 + 抽查 |

## 7. 加一条新规则

1. 从 `anti-patterns.md` 里挑一个**反复发生**的劣化模式
2. 判断它能否被文本识别：能 → 加 `warn`；不能 → 写进 SKILL.md 检查清单
3. 判断它是**逐文件**还是**聚合**（要看全仓才能下结论）：聚合规则必须登记进脚本的 `REPO_SCOPE_RULES`，否则增量模式下永远不触发
4. `warn` 跑一个版本，统计误报；误报高就改模式，不要加豁免
5. 稳定后升 `error`，并同步更新本文件的规则表、脚本的 `--list-rules` 与 `KNOWN_RULES`
6. 规则总数控制在 12 条以内：门禁的价值在"必过"，不在"全覆盖"
