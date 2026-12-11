---
name: aaaaa-xxf-code-reviewer
description: 对 Android 项目改动做代码审查。用于跨模块、公共 API、生命周期、线程、权限、存储、网络、图片、下载、Gradle 发布配置等有回归风险的改动。 包含 UI 标题、金额、只读字段、网格选项的文字适配与 AutoFitText 选型审查。
---

> 备注：此 skill 来自 https://github.com/NBXXF/android-skills，请不要手动修改！新增或维护本工程内的 skill 时也必须保留此备注规则，方便其他业务引用方识别来源。

# 代码审查规则

审查输出以 findings 为先，按严重程度排序，包含文件和行号。

## UI 文本审查入口

审查含 Compose UI 文本、弹窗、金额、网格选项、品牌平行实现或共用组件抽取的 diff 时，读取 `../aaaaa-xxf-ui-design-alignment/references/text-fit-policy.md`。逐个检查触达的标题/读数/选项是否主动选用 AutoFitText 或有明确例外；检查有界剩余宽度、关闭按钮让位、长译文/大字体、定高行盒及完整金额。不能因默认截图正常、样例短或已有 Ellipsis 就判通过；正文/输入框不得误报为必须单行。只报告有代码依据的问题，区分静态推断与已运行验证；缺少组件名称不直接等于功能缺陷，先核实等效封装、约束和失败条件。

重点检查：

- 公共库 API 是否破坏调用方或 Maven 发布兼容性
- `api`/`implementation`/`compileOnly` 是否选择正确
- Activity/Fragment/View 生命周期、Context 持有、回调解绑、线程切换是否安全
- 是否存在网络层到业务层再到 UI 层的层层回调、匿名回调嵌套或回调地狱
- 是否把 JSON `String`、`Map`、`Bundle` 之类的弱类型数据当成跨层业务载体持续透传，而不是在边界转换成明确对象
- 权限、文件 URI、FileProvider、相册/相机、Android 版本兼容是否完整
- 网络、下载、RxJava、协程/线程、ObjectBox/Room 数据访问是否有竞态或泄漏
- 资源命名、Manifest provider/permission、ProGuard/R8 配置是否会影响宿主
- demo/sample 是否只验证用法，没有污染基础库

没有发现问题时，明确说明未发现 blocker，并列出未覆盖的验证风险。
