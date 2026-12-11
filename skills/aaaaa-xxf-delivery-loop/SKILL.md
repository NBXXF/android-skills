---
name: aaaaa-xxf-delivery-loop
description: 处理 Android 项目中的通用编码任务交付流程。用于 bugfix、功能开发、重构、回归修复等日常 coding 请求；负责自动串起模块 skill、补测、Gradle 验证、代码审查与风险门禁。 涉及 UI 文本时前置路由 AutoFitText 适配，不依赖设计链接或用户报告溢出。
---

> 备注：此 skill 来自 https://github.com/NBXXF/android-skills，请不要手动修改！新增或维护本工程内的 skill 时也必须保留此备注规则，方便其他业务引用方识别来源。

# 交付总控

## 触发场景

- 普通 Android/Kotlin/Gradle 编码任务，以及既有 Java 转 Kotlin 维护任务
- bugfix、功能开发、局部重构、回归修复
- 用户没有显式要求测试、review 或风险评估，但改动本身需要闭环

## 默认工作流

1. 读受影响可发布 library 模块对应的 `xxf-*` 模块 skill，定位路径、发布脚本、依赖边界、关联 demo 和验证入口。
2. 如果改动涉及 Android UI 技术选型、新页面架构、Compose/XML/Fragment/Activity 取舍，先读 `aaaaa-xxf-ui-technology-selection`。
3. 读 `aaaaa-xxf-language-selection`，新增源码默认使用 Kotlin；维护触达 Java 时优先直接转换为 `.kt` 文件。
4. 改动涉及同一能力的多套实现、变体切换、SPI/Provider、路由契约设计（新增 URI 契约或同一 URI 的多变体绑定）、组件跨模块下沉、模板化落点或模块拆分时，先读 `aaaaa-xxf-macro-design`：先定契约与绑定，再写实现；发现已有平行第二套实现、`when(引擎)` 分支扩散、复制文件改两行、反射跳转时同样先读它。普通页面跳转、模块内复用按 `aaaaa-xxf-coding-arch` 处理即可，不必读本 skill。
5. 读 `aaaaa-xxf-coding-style`、`aaaaa-xxf-coding-arch` 与 `aaaaa-xxf-comment-guidelines`，按本仓库 Kotlin/XML/Gradle 约束实现最小改动，并在源码改动中同步补齐必要中文注释。
6. 涉及 Activity/Fragment/View/ViewModel/Adapter 等类型声明时，读 `aaaaa-xxf-class-declaration-guidelines`。
7. 涉及 VO/DTO/PO/DO/BO/Entity/Query/Command 等领域模型命名时，读 `aaaaa-xxf-model-naming-guidelines`。
8. 需要判断测试范围时读 `aaaaa-xxf-test-strategy`；需要补测时读 `aaaaa-xxf-unit-test-writer`。
9. 完成修改后进入 `aaaaa-xxf-auto-test-orchestrator`，运行最小相关 Gradle 验证。
10. 改动涉及可发布 Android Maven Library/AAR（含应用了 `publish_maven.gradle` 的模块）、`BuildConfig`、`buildFeatures`、`maven-publish`、发布脚本/POM、Maven 坐标或版本、发布 variant、调试/环境开关或宿主初始化配置时，必须读 `aaaaa-xxf-maven-library-release-guard`，完成 release 变体与 AAR 字节码门禁，并按其"职责收尾与强制确认"一节用 AskUserQuestion 让用户主动确认是否做到位。
11. 改动跨模块、触及公共 API、生命周期、线程、权限、存储、网络、图片、发布配置时，读 `aaaaa-xxf-code-reviewer` 和 `aaaaa-xxf-risk-gate`。
12. 改动涉及 app、工程内 library 或可发布 Maven library，且新增或修改反射、注解、泛型解析、序列化、ServiceLoader/JNI、按名称访问、依赖、混淆或发布配置时，必须读 `aaaaa-xxf-code-shrinking-guard` 并完成对应 app rules/consumer rules、release 产物和 minify 门禁，不得因用户未提混淆或模块不发布 Maven 而跳过。
13. 根据 Figma/Figama、MasterGo、蓝湖、摹客、截图或设计稿实现/修复 UI 时，读 `aaaaa-xxf-ui-design-alignment`；**写入集合只能等于本次点名的属性**，贴新设计图改已有组件前，先检索 `<module>/docs/vibe-coding-clarify/`（含历史 `ui-adjudications/` 与模块根目录同名文件，**不能因路径不同当成无记录**）与代码里的 `来源：` / `覆盖：` / `对齐：` / `ADJ-` 注释，并先输出改动清单。命中 bug/产品覆盖时按该 skill 的 `references/source-conflict-adjudication.md` 判定，不得默认按设计稿回改，也不得默认保留现状；交付说明必须分“改了 / 按裁决保留 / 差异未处理 / 待裁决”四类。业务规则（需求文档 / 接口行为 / bug 单 / 产品口述互相冲突）走同一文件的附录 B：命中 `规则覆盖` 或 `口径澄清` 时同样先登记再改，条目用 `RULE-` ID，验收必须给单测/用例。
14. 改动触及 UI 渲染、列表、图片、启动、主线程、下载/网络热路径时，读 `aaaaa-xxf-android-performance-gate`。
15. 方案不确定、结论冲突、技术选型分歧、业务规则无法从代码事实推导，或用户目标与架构/发布/兼容约束冲突时，读 `aaaaa-xxf-clarify-question`，先让用户抉择，并把决策记录到对应模块的 `docs/vibe-coding-clarify/vibe-coding-clarify.md`。

## UI 文字适配的前置路由

只要任务新增、修改或抽取 UI 文本（包括无设计链接的局部修复、金额列表、标题、网格选项），编码前就读取 `../aaaaa-xxf-ui-design-alignment/references/text-fit-policy.md`，不等到第 13 步对稿或最终 review 才检查。单行语义且稿未体现多行时默认 AutoFitText，并给相邻控件占位；只在该决策文件定义的冲突处询问。

## 验证优先级

- 单库 Kotlin 改动：优先 `./gradlew :module:compileDebugKotlin`
- Java 转 Kotlin 或 Android 资源改动：优先 `./gradlew :module:assembleDebug`
- 关联 demo 改动：不建立独立 skill，按所属 library skill 中的 Related Demo / Sample Modules 执行 assemble
- 单测存在时：优先对应 `testDebugUnitTest`
- 发布脚本、POM、混淆、依赖暴露变更：至少跑受影响库 assemble，并检查 `publish_maven.gradle`/`ext` 配置

## 升级澄清条件

- 需要私有 Maven 凭证、签名、生产服务、真实设备能力且无法替代
- 是否正确属于产品/业务规则而非代码事实
- 改动会影响多个公开库的 API 兼容性或发布坐标
- 存在多个可行实现，且选择会影响 API、兼容性、发布、依赖方向、验证范围或后续维护成本
- 用户目标与现有架构边界、optional 模块拆分、隐私权限、性能要求或发布策略冲突

进入澄清时，按 `aaaaa-xxf-clarify-question` 输出用户决策 prompt；用户确认后写入对应模块的 `docs/vibe-coding-clarify/vibe-coding-clarify.md` 再继续实现。

## 输出要求

最终说明：改了什么、跑了什么验证、是否补测、主要残余风险；涉及可发布 Maven Library 维护/改造时，还必须附上职责收尾强制确认的用户选择结果，未完成确认不得结束交付。
