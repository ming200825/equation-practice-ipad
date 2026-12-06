# Go 题库接口

PostgreSQL 与 UPay 使用同一个数据库，所有题库表都限定在 `equation_practice` schema 中。不修改 UPay 的表或代码。接口返回题目、表格、配图及加密答案，保持原生 App 的密码解锁格式和题号，因此已有笔迹可继续按原题号读取。

## 配置和导入

真实 `DATABASE_URL` 由进程环境提供，绝不能写进源码或提交到 Git。连接串中的用户名、密码需进行 URL 编码。生产配置放在仓库外，线上建议使用 `/etc/equation-practice/production.env`，权限 `0600`、属主 root；服务通过 systemd 读取。`.env.example` 只有占位符。

```sh
go test ./...
go vet ./...
go build -o bin/equation-api .
# 在私有部署环境中注入 DATABASE_URL 后运行，不把密码直接写在命令行里：
bin/equation-api -import ../EquationPractice/Resources/questions.json
EQUATION_DB_READBACK=1 go test -run TestDatabaseReadback -v
bin/equation-api
```

导入先完整校验题库，再在事务中创建独立 schema、建表和按稳定 ID 更新；重复导入安全，缺席题号不会自动删除。导入属于管理命令，HTTP 不提供写入接口。数据库连接池最多 4 条连接；HTTP 返回通用错误，避免将连接凭据暴露给客户端。数据库用户需要对独立 schema 的建表和读写权限。

## API

- `GET /healthz`：数据库连通检查。
- `GET /api/v1/questions`：按 ID 排序的旧版 181 题快照。
- `GET /api/v1/questions/{id}`：单题，未找到返回 404。
- `GET /api/v2/catalog?after=0&through=0&limit=100`：轻量分页文字目录，不包含题面图片或加密答案；返回 `items`、`next_after`、`through`、`total`。第一页的题号上界 `through` 继续传入后续页，直到 `next_after=0`。

1.9 起旧全量接口固定为 ID 1–181，防止新增图片超过旧 App 的 16 MiB 缓存上限。当前线上总计 479 题；新客户端从 v2 目录获取后端分类，再通过单题接口按需下载，支持逐题离线缓存。新增分类与题目不需要更新客户端。分类标签与来源保存在独立 schema 的 `question_metadata` / `question_sources`，原有题目 ID 与密文不变。

新的管理导入命令 `-import-library /private/library-import.json` 接受 `{questions: [...], metadata: [...]}`。允许只迁移旧题元数据、追加新题或完全一致地重放，拒绝不同正文覆盖已有 ID；同一个来源 SHA-256 和原卷题号只能关联一个 ID，全部变更在同一事务内完成。`tools/build_library_import.py` 准备管理载荷；载荷、原卷、明文解析和备份均留在公开仓库外。首批 100 题的审校与生产回读见 [MATHEMATICS_IMPORT.md](../MATHEMATICS_IMPORT.md)。

答案保持 PBKDF2 + AES-GCM 密文，由 App 本地输入密码后解密，服务器不保存或接收查看密码。此限制用于练习；公开的题库密文可以被下载，不构成强访问控制。服务仅绑定回环地址 `127.0.0.1:18082`，由已有 HTTPS 反向代理提供外部入口，不直接暴露数据库或裸 HTTP。

## 独立部署

目标是 `E:\P\Go\new-api` 的线上服务器，复用服务器而非现有服务的进程、端口或环境文件。交叉编译：

```sh
CGO_ENABLED=0 GOOS=linux GOARCH=arm64 go build -trimpath -ldflags='-s -w' -o bin/equation-api .
```

`deploy/equation-practice.service` 是独立 systemd 服务模板，使用专属系统用户、只读文件系统、自动重启及开机启动。`deploy/nginx-location.conf.example` 只示范新增 HTTPS 路径，需放在确认过的域名配置内，并在 `nginx -t` 成功后 reload。现有 new-api 服务不应停止或被覆盖。部署后应先确认本机健康检查、线上 HTTPS、题库 81 题及加密答案数据一致，再设置 iPad 使用的 API 地址。

已部署到 new-api 对应的 ARM64 服务器，SSH 使用 55555 端口。服务名为 `equation-practice.service`，开机启动；API 使用现有 HTTPS 入口 `https://www.vip-ai.cn/equation-practice/`。旧版兼容快照为 181 题、18 类，原有 81 题与审校快照完全一致。ID 82–181 来自分式方程应用题，按内容并入原有类型，无法对应的单价及人均数量题保留新类型。该快照 JSON 约 14.3 MiB；新增的有理数计算题使用 v2 目录和单题接口，分别检查目录页及单题大小，不扩大旧版快照。

线上 PostgreSQL 使用 `upay` 数据库、独立 `equation_practice` schema 和专用 `equation_practice_api` 账号。密码为单独生成的随机值，仅存于服务器私有配置与本机仓库外的受限目录；没有复用或提交支付项目的密码。已有 schema 由管理员先建立，应用账号无需数据库级 CREATE 权限。导入可使用预建 schema；如果 schema 尚不存在，执行管理导入的账号才需要创建 schema 的权限。
