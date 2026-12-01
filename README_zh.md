# Trove

Trove 是一款 macOS 原生的阿里云 OSS（对象存储）管理器。它提供连接管理、存储桶与对象浏览、上传 / 下载 / 删除、签名链接复制，以及面向 Agent 的只读 OSS 工具。

Trove 是 [Lode](https://github.com/CofficLab/Lode) 与 Wharf 的兄弟项目，沿用 Lumi 的 Kernel / Provider / Plugin 架构：内核负责生命周期与依赖装配，Provider 提供宿主能力，Plugin 实现对象存储功能。

📖 [中文版](README_zh.md) | [English](README.md)

[![Swift](https://img.shields.io/badge/Swift-6.0+-orange.svg)](https://swift.org)
[![macOS](https://img.shields.io/badge/macOS-14.0+-blue.svg)](https://developer.apple.com/macos/)
[![License](https://img.shields.io/badge/License-GPLv3-blue.svg)](LICENSE)

## 功能特性

- **连接管理** — 保存、编辑与切换 OSS 连接；AccessKey Secret 只存 macOS 钥匙串，数据目录仅保留 Endpoint 与 Key ID。
- **存储桶浏览** — 列出当前连接下可见的存储桶。
- **对象浏览** — 文件夹式导航、搜索与分页加载。
- **文件操作** — 上传、下载、删除（含目录递归删除）、复制签名链接。
- **Agent 工具** — 只读工具（`oss_list_buckets`、`oss_list_objects`、`oss_object_info`、`oss_presigned_url`），始终绑定界面当前选中的连接。

v0.1 使用 OSS V1 签名（HMAC-SHA1），仅支持 HTTPS。

## 结构

| 路径 | 说明 |
|------|------|
| `TroveApp/` | SwiftUI 应用入口与宿主清单：由共享 LumiFactory 装配引擎解释执行的组合根 |
| `Packages/PluginAliyunOSS/` | OSS 插件：客户端、签名、XML 解析、工作区界面、设置页、Agent 工具 |
| `project.yml` | XcodeGen 工程定义（`.xcodeproj` 由它生成，不作为手工维护的源头） |

共享能力（LumiFactory、LumiKernel、LumiProviders、LumiUI 等）通过 Swift Package 远端依赖引入，不在本仓库复制。`TroveApp/TroveHostManifest.swift` 只声明宿主差异：品牌身份、插件目录、存储 / 主题配置、App 域 Provider 与接线。

## 构建

环境要求：

- macOS 14 或更高版本
- Xcode 27.0 或更高版本
- [XcodeGen](https://github.com/yonaskolb/XcodeGen)（`brew install xcodegen`）

```sh
xcodegen generate
xcodebuild -project Trove.xcodeproj -scheme Trove -configuration Debug \
  -destination 'platform=macOS,arch=arm64' \
  ARCHS=arm64 ONLY_ACTIVE_ARCH=YES build
```

必须单架构构建：`generic/platform=macOS` 会同时编 arm64 与 x86_64，触发内嵌可执行文件的单架构校验。

## 测试

```sh
swift test --package-path Packages/PluginAliyunOSS
```

测试覆盖签名规范化、Key 编码、XML 解析与连接配置持久化。

## 许可证

GPLv3，见 [LICENSE](LICENSE)。
