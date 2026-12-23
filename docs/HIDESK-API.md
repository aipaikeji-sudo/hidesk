# HiDesk 账号接口规范 v1

客户端（Mac / 以后的 Windows）与网站 `https://hidesk.com.cn` 之间的唯一约定。
路径和字段名由客户端代码决定，**网站必须照此实现，不能改名**。

## 通用规则

- 根地址 `https://hidesk.com.cn`，全部在 `/api/` 下。直接返回结果，**不能 301/302 跳转**，不能返回网页。
- `POST` 的内容都是 JSON，但客户端**有时不带 `Content-Type: application/json`**。必须先读原始文本再解析 JSON。
- 登录后请求头为 `Authorization: Bearer <access_token>`。
- 除 `/api/sysinfo` 外都返回 JSON。未写明的多余字段一律忽略，不报错、不保存。
- 出错返回 `{"error":"给用户看的中文说明"}` 和对应状态码：400 参数错误，401 未登录或已失效，403 被封禁，429 太频繁，500 服务器错误。
- **401 会让客户端退出登录**，所以只在 token 无效、过期、被撤销或账号被封禁时返回；数据库故障返回 500。

## 1. 请求验证码 `POST /api/login`

```json
{"type":"account","username":"a@example.com","agreedTerms":true,
 "id":"123456789","uuid":"base64...","autoLogin":true,
 "deviceInfo":{"os":"macos","type":"client","name":"MacBook"}}
```

`username` 就是邮箱，没有密码。`agreedTerms` 不是 `true` 时返回 400。成功：

```json
{"type":"email_check","tfa_type":"email_check","secret":"随机凭据",
 "user":{"name":"a@example.com","email":"a@example.com"}}
```

- 发送 6 位数字验证码，10 分钟有效；同一邮箱 60 秒内只能发一次。
- `secret` 是本次登录的随机凭据，与邮箱、id、uuid 绑定，只能成功使用一次。
- 邮箱是否注册过，返回内容都一样；首次登录即注册。

## 2. 提交验证码 `POST /api/login`

```json
{"type":"email_code","username":"a@example.com","verificationCode":"123456",
 "secret":"上一步的凭据","id":"123456789","uuid":"base64...","autoLogin":true,
 "deviceInfo":{"os":"macos","type":"client","name":"MacBook"}}
```

```json
{"type":"access_token","access_token":"随机字符串","user":{用户对象}}
```

- 同一 `secret` 最多错 5 次，之后作废，需重新获取。
- 成功后把这台设备绑定到该账号，并写登录记录和同意记录。

用户对象（各接口相同）：

```json
{"name":"a@example.com","display_name":"昵称","avatar":"","email":"a@example.com",
 "note":"","status":1,"is_admin":false}
```

`name` 固定用邮箱，不能用昵称。`status`：1 正常，0 已封禁。`is_admin` 对客户端一律返回 `false`。

## 3. 当前用户 `POST /api/currentUser`

带 token，内容 `{"id":"...","uuid":"..."}`。成功直接返回用户对象（不要再包一层）。

## 4. 退出 `POST /api/logout`

带 token，内容同上。撤销当前 token，返回 `{}`。token 已失效也返回 `{}`。设备仍留在"我的设备"里。

## 5. 我的设备（GET，带 token）

查询参数 `current`（从 1 开始）、`pageSize`（最大 100），其余参数忽略。

- `GET /api/peers`

```json
{"total":1,"data":[{"id":"123456789","alias":"公司 Mac",
 "info":{"os":"macos / 26.1","device_name":"Mac-mini","username":""},
 "status":1,"user":"a@example.com","user_name":"a@example.com","note":""}]}
```

  只返回本人、未移除、未封禁的设备。`user_name` 必须与用户对象的 `name` 相同。`info.os` 必须以 `macos`、`windows` 或 `linux` 开头。

- `GET /api/users` → `{"total":1,"data":[用户对象]}`，只返回本人。
- `GET /api/device-group/accessible` → `{"total":0,"data":[]}`

## 6. 设备上报（不带 token）

客户端只在本机已登录时调用。

- `POST /api/sysinfo`

```json
{"id":"123456789","uuid":"base64...","version":"1.5.5","os":"macos / 26.1","hostname":"Mac-mini"}
```

  返回**纯文本** `SYSINFO_UPDATED`，不是 JSON，不带引号和换行。

- `POST /api/heartbeat`，约每 5 分钟一次，内容 `{"id":"...","uuid":"...","ver":1005005,"modified_at":0}`，返回 `{}`。

`id` 和 `uuid` 都与已绑定设备一致才更新名称、系统、版本和最后在线时间。不一致时**不新建、不提示**，仍返回同样的成功内容，避免被用来探测 ID。

## 7. 其他

- `GET /api/login-options` → `[]`
- `GET /api/health` → `{"ok":true,"api":1}`，用于检查接口是否可用。

## 数据表

| 表 | 用途和主要字段 |
| --- | --- |
| profiles | 用户 id、邮箱、昵称、plan（默认 free）、relay_minutes（默认 0）、状态 |
| devices | user_id、hidesk_id、uuid_hash、hostname、alias、os、version、last_seen_at、removed_at；`(hidesk_id, uuid_hash)` 唯一 |
| login_challenges | secret_hash、邮箱、hidesk_id、uuid_hash、错误次数、过期时间、使用时间 |
| client_tokens | user_id、device_id、token_hash、创建、最后使用、过期（90 天，使用时顺延）、撤销时间 |
| rate_limits | 限制类型、对象（邮箱或 IP 的哈希）、窗口开始时间、次数 |

另有原需求中的 user_roles、login_logs、consents、reports、bans、downloads、admin_logs。

规则：

- `secret`、`access_token` 用密码学安全随机数生成（至少 32 字节），数据库只存 SHA-256；`uuid` 也只存哈希。
- login_challenges、client_tokens、rate_limits 不允许浏览器端访问，只能由服务器端代码读写。
- 同一台设备（id 和 uuid 都相同）登录另一个账号时，归属转到新账号，旧账号对该设备的 token 撤销。
- 移除设备、退出所有设备、封禁用户或设备、注销账号时，立即撤销相应 token。
- 限频：发验证码每邮箱每小时 5 次、每 IP 每小时 20 次；上报接口每设备每分钟 10 次。
- 不收集连接密码、连接对象、画面、文件名和操作内容。

## 目前的边界

封禁只能阻止登录和使用"我的设备"。被封的 ID 仍能用 ID 和密码建立连接，
要在连接服务器（hbbs）上做检查后才能真正拦截。
