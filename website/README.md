# TauthH 官网

主仓库 `website/` 下的 Vue 3 + Vite 官网，包含首页与隐私政策页。仅包含公开产品介绍、使用帮助、隐私政策和网站素材，不包含应用源码或安装包。

## 本地开发

```bash
npm install
npm run dev
```

开发服务器默认地址为 `http://127.0.0.1:5173/`，可访问 `/` 与 `/privacy.html`。

## 构建

```bash
npm run build
npm run preview
```

构建产物输出到 `dist/`。

## 部署

Cloudflare Pages 直接连接主仓库：

- Root directory：`website`
- Build command：`npm ci && npm run build`
- Build output directory：`dist`

站内链接使用根路径，页面与资源从站点根目录提供。

## 内容约束

- 上架前保留状态提示，不显示不可用的下载链接。上架后用核实过的官方入口替换状态。
- 只提交可公开的图片。核对画面以及文件元数据，确认无真实账号、验证码、密钥、二维码、设备或个人标识。
