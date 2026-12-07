# 远程公网免费部署指南（Vercel 免费托管 + 国内直连自定义域名）

本目录已适配 **Vercel Serverless**（`api/index.js` + `vercel.json` + Node.js `22.x`），**完全免费、不需要任何外币信用卡**，绑定一个便宜的自定义域名后即可在国内 5G / 家庭 Wi-Fi 直连使用（Mac 关机也能随时听）。

---

## 第 1 步：把代码推送到你的 GitHub 仓库

在终端执行（或者在 Xcode / Git 客户端里提交并 Push）：

```bash
cd /Users/dyyxs/项目/Spotify
git add LocalAPI Spotify .gitignore render.yaml
git commit -m "feat: add local & Vercel serverless Netease API + UI polish"
git push origin main
```

---

## 第 2 步：免费部署到 Vercel（免信用卡）

1. 打开 [vercel.com](https://vercel.com/)，点击 **Continue with GitHub** 直接登录（不会要求绑卡）。
2. 点击 **Add New... → Project**，在列表中找到你的 `Spotify` 仓库，点击 **Import**。
3. **关键设置（只需改这一项）**：
   - 找到 **Root Directory** → 点击 **Edit** → 选择 **`LocalAPI`** → Continue。
   - **Framework Preset** 保持 `Other`，其余全部默认。
4. 点击 **Deploy**，等待约 30–60 秒部署完成。
   - （可选）在项目 **Settings → Functions → Function Region** 里选离国内更近的区域（如 **Singapore (`sin1`)** 或 **Tokyo (`hnd1`)**），重新部署一次延迟更低。
5. 部署成功后，打开浏览器测试 `https://你的项目.vercel.app/toplist`（如果本机开着代理应能看到 JSON 返回）。

---

## 第 3 步：绑定一个便宜域名实现国内真机 5G 直连（无需备案）

因为 `*.vercel.app` 默认域名在国内直连会超时，绑一个自己的域名即可绕开：

1. **买一个首年 ¥8–¥15 的域名**（阿里云万网 / 腾讯云 DNSPod / 西部数码均支持微信、支付宝、银联，推荐 `.top` / `.xyz` / `.site`，不用 ICP 备案）。
2. 在 Vercel 项目页进入 **Settings → Domains**，输入一个二级域名（例如：`api.你的域名.top`），点击 **Add**。
3. 打开你买域名的控制台 → **DNS 解析管理**，添加一条 **CNAME** 记录：
   - **主机记录（Host）**：`api`
   - **记录类型（Type）**：`CNAME`
   - **记录值（Value）**：**`cname-china.vercel-dns.com`**（Vercel 官方国内优化接入点，不要填默认的 `cname.vercel-dns.com`）
4. 等 1–5 分钟 DNS 生效后，Vercel 会自动签发免费 HTTPS 证书，状态变为 **Valid Configuration**。
5. 在手机关闭 Wi-Fi（纯 5G 直连）用 Safari 打开 `https://api.你的域名.top/`，看到 `{"code":200,"status":"ok","service":"spotify-ncm-api"}` 即大功告成！

---

## 第 4 步：填进 Spotify App（或设为真机永久默认）

- **立即生效**：打开手机上的 Spotify App → **设置 → 当前音乐数据源 → 点「默认网易云 API」右侧的铅笔图标** → 输入 `https://api.你的域名.top` → **保存并切换**。
- **写进代码当真机永久默认**：把你的 `https://api.你的域名.top` 发给我，我直接帮你更新到 `SPNeteaseSession.m` 里。
