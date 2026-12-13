# Spotify 社交后端 — 本地开发与 Sealos 公网部署指南

本服务为 Spotify iOS 社交系统的自建后端（Node.js + TypeScript + Fastify + WebSocket + PostgreSQL），提供：
- 云端账号注册 / 登录 / JWT + Refresh Token 轮换
- 关注与互相关注自动成好友 / 拉黑隔离
- GitHub 风格个人状态（Emoji + 文案 + 忙碌 + 自动清除）
- 好友间可见的实时正在播放状态（公开 / 仅互关好友 / 隐私 / 隐身模式）
- 互关好友实时私聊（文本 / 分享歌曲卡片 / 房间邀请卡片 / 输入中 / 已读回执 / 增量补拉）
- 一起听房间（6 位邀请码 / 毫秒级时钟同步 / 共享队列 / 房间聊天 / 房主自动交接）

---

## 一、本地 Mac 开发启动

本地已安装并配置 Homebrew PostgreSQL 16（数据库：`spotify_social`）。

```bash
# 1. 确保本地 PostgreSQL 16 正在运行
brew services start postgresql@16

# 2. 启动社交后端（端口 3100，支持模拟器 127.0.0.1 与同局域网真机）
cd /Users/dyyxs/项目/Spotify/Server
npm run build
npm start
# 或热重载开发模式：
# npm run dev
```

健康检查：
```bash
curl http://127.0.0.1:3100/health
# 返回：{"ok":true,"service":"spotify-social-server","time":...}
```

- **iOS 模拟器**：默认自动连接 `http://127.0.0.1:3100`
- **真机（同一 Wi-Fi）**：默认自动连接 `http://qiuyuwutongyeluoshideMacBook-Air.local:3100`（也可在 App 内「设置与隐私 → 云端社交服务器」改为 Mac 局域网 IP 如 `http://192.168.1.2:3100`）

---

## 二、部署到 Sealos（国内直连 HTTPS，支持微信 / 支付宝）

如需让真机在 5G / 异地网络下随时使用，推荐部署至 [Sealos 北京区 (bja.sealos.run)](https://bja.sealos.run)：

### 1. 创建 PostgreSQL 数据库
1. 登录 `https://bja.sealos.run`（支持微信扫码登录、微信/支付宝充值）。
2. 打开桌面 **「数据库 (Database)」** → 新建集群：
   - 类型：`postgresql`（16.x）
   - 规格：最低配（如 `0.2C / 256Mi / 1Gi` 即可满足个人及好友使用）
3. 创建完成后，进入数据库详情页复制 **内网连接地址**（形如 `postgresql://postgres:xxxx@db-postgresql.ns-xxx.svc:5432/postgres`）。

### 2. 构建并推送 Docker 镜像（或通过 GitHub Actions 自动构建）
本目录已提供多阶段构建的 `Dockerfile`（启动时自动执行 `001_initial_schema.sql` 建表迁移，无需手动跑 SQL）。

```bash
cd /Users/dyyxs/项目/Spotify/Server
# 构建 linux/amd64 镜像（Sealos 节点多为 x86_64）
docker buildx build --platform linux/amd64 -t ghcr.io/<你的用户名>/spotify-social-server:latest --push .
```

### 3. 在 Sealos 部署后端应用
1. 打开桌面 **「应用管理 (App Launchpad)」** → 新建应用：
   - 镜像名：`ghcr.io/<你的用户名>/spotify-social-server:latest`
   - 规格：`0.2C / 256Mi`（约几元/月）
   - 容器暴露端口：`3100`，**开启外网访问**（Sealos 自动分配 `https://xxx.bja.sealos.run` 并签发 SSL 证书，原生支持 `wss://` WebSocket！）
2. 添加环境变量：
   - `NODE_ENV=production`
   - `PORT=3100`
   - `HOST=0.0.0.0`
   - `DATABASE_URL=<第 1 步复制的 PostgreSQL 内网连接串>`
   - `JWT_SECRET=<随机 32 位以上强密钥>`
3. 点击部署，等待状态变为 `Running`，访问 `https://xxx.bja.sealos.run/health` 确认返回 `{"ok":true,...}`。

### 4. 在 iOS App 中切换为公网地址
打开 App → 左滑打开侧边抽屉 → **设置与隐私** → **云端社交服务器** → 填入 `https://xxx.bja.sealos.run` → 保存即可（App 会自动将 `https://` 映射为 `wss://` 建立实时 WebSocket 长连接）。
