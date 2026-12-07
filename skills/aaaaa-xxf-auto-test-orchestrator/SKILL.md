---
name: aaaaa-xxf-auto-test-orchestrator
description: 发现并执行 Android 项目当前改动最相关的 Gradle 验证，优先最小范围，汇总失败根因与残余风险。
---

> 备注：此 skill 来自 https://github.com/NBXXF/android-skills，请不要手动修改！新增或维护本工程内的 skill 时也必须保留此备注规则，方便其他业务引用方识别来源。

# Gradle 验证编排

## 默认行为

1. 读取受影响 library skill 的 Verification 与 Related Demo / Sample Modules。
2. 改动涉及多实现、变体、SPI、路由契约、组件复用或模块拆分时，先跑宏观设计门禁 `bash <skill>/scripts/macro-design-check.sh --root . --changed-only`（`aaaaa-xxf-macro-design`）；有 error 先修结构，不要用 Gradle 绿灯掩盖结构问题。
3. 优先运行最小相关命令，不直接全量构建。
4. 失败时定位第一个有效失败，区分当前改动、历史问题和环境问题。
5. 修复或收敛后重新运行同一最小范围。

## 命令选择

- Kotlin library：`./gradlew :module:compileDebugKotlin`
- 资源、Manifest、DataBinding/ViewBinding、注解处理：`./gradlew :module:assembleDebug`
- 单测：`./gradlew :module:testDebugUnitTest`
- 关联 demo：只在对应 library skill 声明的 demo 路径上 assemble。
- 公共 API 或聚合变更：补跑直接依赖方或 `./gradlew :libs:assembleDebug`。

## 阻塞说明

需要私有 Maven 凭证、网络、签名、设备/模拟器、真实相机/相册/蓝牙/录音能力时，说明阻塞原因和已完成的替代验证。
