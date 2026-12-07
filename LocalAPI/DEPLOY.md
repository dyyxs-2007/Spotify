# 远程公网免费部署指南（Zeabur / Render）

本目录已预置 `Dockerfile` 与仓库根目录的 `render.yaml`，推送到你的 GitHub 仓库后即可一键部署，让真机在 5G / 家中 / 任何网络下都能直接访问（无需开 Mac、无需代理）。

## 方式 A：Zeabur（推荐，免休眠体验更流畅）

1. 先把当前改动推送到你的 GitHub 仓库（`origin`: `dyyxs-2007/Spotify`）。
2. 登录 [Zeabur](https://zeabur.com/)（直接用 GitHub 账号登录）。
3. 点击 **Create Project** → 选择离国内近的区域（如香港 / 新加坡 / 东京）→ **Add Service** → **Git** → 选择 `Spotify` 仓库。
4. 在服务配置中设置 **Root Directory** 为 `LocalAPI`（Zeabur 会自动识别 `Dockerfile` 并构建）。
5. 部署完成后，在 **Networking** 页面点击 **Generate Domain** 生成一个 `https://xxx.zeabur.app` 公网域名。
6. 在 App 内打开 **设置 → 当前音乐数据源 → 点默认网易云 API 右侧的编辑按钮**，粘贴该域名即可（也可以把域名发给我，直接写入真机默认地址）。

## 方式 B：Render（完全免费，支持 `render.yaml` Blueprint 一键导入）

1. 将当前改动推送到你的 GitHub 仓库。
2. 登录 [Render](https://render.com/)（用 GitHub 登录）。
3. 点击 **New +** → **Blueprint** → 选择 `Spotify` 仓库，Render 会自动读取根目录的 `render.yaml` 创建 `spotify-ncm-api` 服务（免费版新加坡节点）。
4. 等待约 2 分钟构建完成，复制顶部的 `https://spotify-ncm-api-xxxx.onrender.com` 地址。
5. 填入 App 设置页的 API 地址即可使用。

> 提示：Render 免费实例在 15 分钟无请求后会自动休眠，下次打开 App 首次加载可能需要等待 10~20 秒唤醒，唤醒后即恢复正常速度。
