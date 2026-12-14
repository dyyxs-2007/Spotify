# Spotify 社交后端 — Sealos 云端部署与本地开发记录

本服务为 Spotify iOS 社交系统的自建后端（Node.js 22 + TypeScript + Fastify + WebSocket + PostgreSQL 16），提供：
- 云端账号注册 / 登录 / JWT（Access 15m + Refresh 30d 轮换）+ 12 位恢复码重置密码 + 修改密码
- 自定义头像二进制存取（`POST/DELETE /api/users/me/avatar`，`GET /api/users/:id/avatar`）
- 关注与互相关注自动成好友 / 拉黑隔离
- GitHub 风格个人状态（Emoji + 文案 + 忙碌 + 自动清除）
- 好友间可见的实时正在播放状态（公开 / 仅互关好友 / 隐私 / 隐身模式）
- 互关好友实时私聊（文本 / 分享歌曲卡片 / 房间邀请卡片 / 输入中 / 已读回执 / `afterId` 增量补拉）
- 一起听房间（6 位邀请码 / `serverTimeMs` 毫秒级时钟同步 / 共享队列 / 房间聊天 / 房主自动交接）
- 网易云音乐接口容灾中继（`/netease/*`）

---

## 一、线上生产环境（Sealos 北京区 · 已部署）

- **公网地址**：`https://server-pysjgumj.sealosbja.site`（同一 3100 端口同时承载 HTTPS 与 `wss://.../ws`）
- **健康检查**：`GET https://server-pysjgumj.sealosbja.site/health`
- **Sealos 项目 ID**：`project-03021853b`
  - **应用容器**：`project-03021853b-njpxgfxx-server`（`0.5C / 512Mi`，单副本，暴露 `3100`）
  - **数据库**：`project-03021853b-njpxgfxx-pg`（PostgreSQL 16.4，`1C / 1Gi / 10Gi`，仅内网访问）
- **环境变量**（由平台管理注入）：
  - `DATABASE_URL`（数据库自动注入）
  - `JWT_ACCESS_SECRET` / `JWT_REFRESH_SECRET`（平台随机生成）
  - `NODE_ENV=production`、`PORT=3100`、`HOST=0.0.0.0`、`ACCESS_TOKEN_TTL=15m`、`REFRESH_TOKEN_TTL_DAYS=30`
- **自动建表迁移**：容器启动执行 `node dist/index.js`，先幂等运行 `dist/db/migrations/*.sql`（由 `schema_migrations` 记录版本），再监听 `0.0.0.0:3100`。
- **后续迭代上线**：本地改完 `Server/` 代码并跑通 `npm run build && npm test` 后，在 Sealos Agent 中通过 `ship_update` 一步更新至同一公网 URL。

### iOS 客户端配置
- [SPSocialAPIClient.m](../Spotify/Core/Social/SPSocialAPIClient.m) 已将默认服务器切换为 `https://server-pysjgumj.sealosbja.site`（自动把历史本地地址迁移至云端，同时仍支持在 App 内「设置 → 云端社交服务器」手动切回本地调试地址）。

---

## 二、本地 Mac 开发与自动化测试

本地通过 Homebrew 运行 PostgreSQL 16（开发库 `spotify_social`、测试库 `spotify_social_test`）：

```bash
# 1. 启动本地数据库
brew services start postgresql@16

# 2. 编译并运行 6 项全链路集成测试
cd /Users/dyyxs/项目/Spotify/Server
npm run build
npm test

# 3. 本地启动（监听 0.0.0.0:3100）
npm start
# 或热重载：
npm run dev
```
