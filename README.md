# PanSou（飞牛 fnOS / 观影三件套轻度二改定制版）

本项目基于开源网盘搜索项目 [fish2018/pansou](https://github.com/fish2018/pansou) 进行轻度二次开发与容器化封装，专为 **飞牛 fnOS / NAS 观影自动化三件套**（**PanSou** × [CloudSaver](https://github.com/CVngineer/cloudsaver) × [TaoSync](https://github.com/CVngineer/taosync)）提供稳定、可控的本地网盘与 Gying 资源检索服务。

> 完整的三件套全链路联动部署教程请参阅主入口仓库：[CVngineer/cloudsaver — 观影三件套配置与部署手册](https://github.com/CVngineer/cloudsaver/blob/main/docs/%E8%A7%82%E5%BD%B1%E4%B8%89%E4%BB%B6%E5%A5%97%E9%85%8D%E7%BD%AE%E4%B8%8E%E9%83%A8%E7%BD%B2%E6%89%8B%E5%86%8C.md)

---

## 一、核心二改与封装特性

1. **内置 `/admin` 可视化管理后台与首次安全初始化**
   - 首次启动自动在 `/app/data/cache/admin_setup_token` 生成一次性管理员初始化令牌，在本地完成管理员密码创建后自动失效，避免默认弱口令暴露风险。
2. **Gying 账号集中托管与秘密边界隔离**
   - 支持在 PanSou `/admin` 面板中绑定并测试 Gying 站点登录凭据、自定义作品返回上限、单作品分享链接上限以及网盘/磁力过滤类型。
   - **安全隔离**：CloudSaver 仅通过公开搜索接口 `POST /api/search` 获取检索结果，无需也不接触 Gying 账号密码、Cookie 或 PanSou 管理员会话。
3. **搜索来源允许列表（后台强管控）**
   - 管理员可在后台统一启用/禁用 `gying` 及其他插件与频道来源；公开游客搜索页面与 CloudSaver API 均严格受后台保存的来源白名单控制。
4. **定制 Vue 搜索前端与双路进程守护**
   - 内置定制版 Vue 搜索前端与 Nginx 反向代理，容器入口脚本（[`docker/start.sh`](./docker/start.sh)）对后端进程与 Nginx 进行联合生命周期托管与就绪探测，配合双端点健康检查（[`docker/healthcheck.sh`](./docker/healthcheck.sh)）保障服务高可用。

---

## 二、快速部署（离线镜像版）

### 1. 下载并导入镜像

前往本项目 [Releases](https://github.com/CVngineer/pansou/releases) 下载 `pansou-flynas-custom-2026.11.14-amd64.tar`：

- **归档文件名**：`pansou-flynas-custom-2026.11.14-amd64.tar`
- **镜像标签**：`pansou-flynas-custom:2026.11.14-amd64`
- **适用架构**：`linux/amd64`
- **SHA256**：`11559e33f79459fae4f8f01ee479250b8a39287752ce45f531fcc6eedd91b820`

在飞牛 fnOS / NAS Docker 界面选择“导入镜像”，或在终端运行：

```bash
docker load -i pansou-flynas-custom-2026.11.14-amd64.tar
```

### 2. 启动容器

使用本仓库提供的 [`docker-compose.yml`](./docker-compose.yml) 启动：

```bash
docker compose up -d
```

- **游客搜索入口**：`http://<NAS-IP>:8088/`
- **管理后台入口**：`http://<NAS-IP>:8088/admin`
- **健康检查接口**：`http://<NAS-IP>:8088/api/health`
- **持久化目录**：`/app/data`（存放管理员凭据、Gying 登录态、插件配置与日志，升级时请直接复用原目录，**切勿公开或随意清空**）

---

## 三、首次初始化与对接 CloudSaver

### 1. 初始化管理员

首次打开 `http://<NAS-IP>:8088/admin` 时，在宿主机终端执行以下命令读取一次性初始化令牌：

```bash
docker exec pansou cat /app/data/cache/admin_setup_token
```

将令牌填入管理页并设置强管理员密码，完成后一次性令牌自动失效。

### 2. 绑定 Gying 账号与开启来源

1. 登录 `/admin` 后，在 **Gying 配置面板** 填入有效的 Gying 站点地址与账号凭据，按需设置作品与分享链接返回上限，点击测试搜索确认可正常返回夸克/磁力结果后保存。
2. 打开 **搜索来源**，确认勾选启用 `gying` 插件（及您需要的其他来源）并保存。

### 3. 对接 CloudSaver

在 CloudSaver 的 **设置 → 项目配置 → Pansou 本地搜索** 中：
- 开启 `Pansou`；
- **Pansou API 地址**填写服务**根地址**（不要在末尾拼接 `/api/search`）：
  - 若与 CloudSaver 处于同一自定义 Docker 网络（推荐）：填 `http://pansou:80`
  - 若通过宿主机局域网端口访问：填 `http://<NAS-LAN-IP>:8088`
- 若未额外开启 PanSou API Bearer 认证，`Pansou Bearer Token` 留空即可。

---

## 四、观影三件套关联项目

- **[CVngineer/cloudsaver](https://github.com/CVngineer/cloudsaver)**：基于 v0.2.5 重度重构的网盘搜索、订阅追新、夸克离线与自动化联动中心（含三件套一键 `docker-compose.yml` 与完整部署手册）
- **[CVngineer/pansou](https://github.com/CVngineer/pansou)**：飞牛 fnOS 定制二改版 PanSou（含 `/admin` 管理后台与 Gying 搜索源接入）
- **[CVngineer/taosync](https://github.com/CVngineer/taosync)**：支持受控 Webhook 外部触发的 TaoSync 同步服务

---

## 五、开源协议与致谢

- 上游原项目：[fish2018/pansou](https://github.com/fish2018/pansou)
- 开源许可证：遵循上游项目的 **[MIT License](./LICENSE)** 开源。
