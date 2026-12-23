# HiDesk

HiDesk 是一款远程桌面软件，基于 [RustDesk](https://github.com/rustdesk/rustdesk) 1.5.5 修改。

HiDesk is a remote desktop app. It is a modified version of [RustDesk](https://github.com/rustdesk/rustdesk) 1.5.5 and is not affiliated with or endorsed by the RustDesk project.

> **安全提示**：不要把 ID 和密码告诉陌生人。客服、警察或银行不会要求你安装远程控制软件。

## 与 RustDesk 的主要区别 / Changes from RustDesk

- 名称、图标和应用标识改为 HiDesk / New name, icon and bundle identifier
- 内置 HiDesk 的 ID 服务器和公钥 / Built-in HiDesk ID server and public key
- 默认开启 UDP 打洞和 IPv6 直连 / UDP and IPv6 hole punching are on by default
- 暂时关闭账号、地址簿功能和 RustDesk 的更新检查 / Accounts, address book and RustDesk update checks are off
- `libs/hbb_common` 由子模块改为直接包含在本仓库（基于 [hbb_common](https://github.com/rustdesk/hbb_common) `4aa4ed26`）/ `libs/hbb_common` is included directly instead of as a submodule

## 构建 / Build

macOS 安装包由 GitHub Actions 的 `HiDesk macOS` 流程生成。其他构建说明见 [README-RustDesk.md](README-RustDesk.md)。

The `HiDesk macOS` GitHub Actions workflow builds the macOS installers. See [README-RustDesk.md](README-RustDesk.md) for other build instructions.

## 许可证 / License

[AGPL-3.0](LICENCE)。Copyright © Purslane Tech Pte. Ltd. (RustDesk) and HiDesk contributors.
