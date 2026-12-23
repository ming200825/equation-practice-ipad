# Go 题库接口

PostgreSQL 题库使用独立数据库，所有题库表都限定在 `equation_practice` schema 中。此前题库位于 UPay 数据库的独立 schema；2026-12-23 已连同 Go 服务迁往新的服务器。接口返回题目、表格、配图及加密答案，保持原生 App 的密码解锁格式和题号，因此已有笔迹可继续按原题号读取。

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

1.9 起旧全量接口固定为 ID 1–181，防止新增图片超过旧 App 的 16 MiB 缓存上限。当前线上总计 529 题；新客户端从 v2 目录获取后端分类，再通过单题接口按需下载，支持逐题离线缓存。新增分类与题目不需要更新客户端。分类标签与来源保存在独立 schema 的 `question_metadata` / `question_sources`，原有题目 ID 与密文不变。

新的管理导入命令 `-import-library /private/library-import.json` 接受 `{questions: [...], metadata: [...]}`。允许只迁移旧题元数据、追加新题或完全一致地重放，拒绝不同正文覆盖已有 ID；同一个来源 SHA-256 和原卷题号只能关联一个 ID，全部变更在同一事务内完成。`tools/build_library_import.py` 准备管理载荷；载荷、原卷、明文解析和备份均留在公开仓库外。首批 100 题的审校与生产回读见 [MATHEMATICS_IMPORT.md](../MATHEMATICS_IMPORT.md)。

答案保持 PBKDF2 + AES-GCM 密文，由 App 本地输入密码后解密，服务器不保存或接收查看密码。此限制用于练习；公开的题库密文可以被下载，不构成强访问控制。API 监听地址由私有 `LISTEN_ADDR` 配置指定。当前 Nginx 在 Docker 中，Go 服务只绑定其 Docker 网桥的主机地址，由 Nginx 提供 HTTPS 入口，不在公网网卡开放 API 端口。数据库连接保持在服务器本机。

## 独立部署

当前目标服务器为 AMD64 架构，域名 `m.tronenergy.uk`，与原 new-api 服务器分离。交叉编译：

```sh
CGO_ENABLED=0 GOOS=linux GOARCH=amd64 go build -trimpath -ldflags='-s -w' -o bin/equation-api .
```

`deploy/equation-practice.service` 是独立 systemd 服务模板，使用专属系统用户、只读文件系统、自动重启及开机启动，并等待 Docker 启动。当前 PostgreSQL 容器配置为 `unless-stopped`；Docker、API 服务与证书续期定时器都需要启用开机启动。`deploy/nginx-domain.conf.example` 示范当前容器化 Nginx 的域名配置；`deploy/nginx-location.conf.example` 保留给主机上运行 Nginx、API 绑定回环地址的部署。变更后必须先通过 `nginx -t` 再 reload。

服务名为 `equation-practice.service`；当前 API 为 `https://m.tronenergy.uk/equation-practice/`，域名根路径也支持 `/healthz`、`/api/v1/questions` 和 `/api/v2/catalog`。旧域名对应路径通过验证证书的 HTTPS 反向代理访问新服务器，已安装的 App 无需重装。旧版兼容快照为 181 题、18 类，原有 81 题与审校快照完全一致。ID 82–181 来自分式方程应用题，按内容并入原有类型，无法对应的单价及人均数量题保留新类型。该快照 JSON 约 14.3 MiB；新增题目使用 v2 目录和单题接口，分别检查目录页及单题大小，不扩大旧版快照。

迁移只导出原 `equation_practice` schema，恢复到新服务器的独立数据库，不复制 UPay 数据或修改其他项目。全部 529 道题、529 条分类资料及 450 条来源关联按完整记录校验，保留时间戳、题号和答案密文。数据库账号使用重新生成的随机密码，只保存在服务器私有配置与本机仓库外的受限目录。备份、校验报告、真实地址与连接配置不提交到 Git；原服务器的题库副本保留用于回退，后续录题只写入新数据库。
