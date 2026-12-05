# 题库导入记录

## 分式方程应用题100题

- 来源：`专题8.6 分式方程应用题100题（专项练习）.pdf`，88 页；题目位于第 1–21 页，解析位于第 21–87 页，第 88 页为空白。
- 原文件 SHA-256：`2c4ffbf07f8e8c131488ff7bba77ab4c58916521494d9e02057fa744b45fc600`。
- 分类：`分式方程应用题100题`；数据库 ID 82–181，依次对应原卷第 1–100 题。原有 ID 1–81 完全保留。
- 题目与完整解析使用透明 PNG 保留分式、文字、表格、图片原始排版；解析使用 SVG 图片容器，兼容 1.7 的答案前景层。图片内嵌于题库 JSON，缓存后不依赖在线资源。
- 复制文本从 PDF 字形位置提取，横线分式还原为 `(分子)/(分母)`；第 72 题进货表、第 86 题图片对话另加经过核对的文字补充。
- 第 100 题原解析的两处笔误在解锁答案顶部明确标注：第（2）问【分析】的利润应为 1800 元；末尾进价计算应为 `1.8+0.7=2.5`。原卷图像保留供核对。

## 重新生成

安装 `tools/requirements.txt`，取得导入前的 API JSON 快照，并通过私有环境变量 `EQUATION_ANSWER_PASSWORD` 注入原有答案密码。不要把密码写入命令、源码或仓库文件。

```sh
python tools/import_pdf_questions.py --pdf /private/source.pdf \
  --base /private/online-before.json --output dist/pdf-fraction/generated \
  --notes tools/fraction-applications-notes.json \
  --copy-supplements tools/fraction-applications-copy.json
```

脚本核对连续的题目与答案序号、密码、复制文本字形、每份解析的加解密，以及 1.7 的题库大小限制。输出中的 `new-questions.json` 用于追加导入；`combined-questions.json` 仅用于校验。基准快照必须是追加前的状态，重建已有分类时必须沿用已分配的 ID，不能按最新最大 ID 再追加一遍。

`decrypted-answers.json`、裁切图片、原 PDF、数据库备份、线上配置均留在 Git 忽略目录或仓库外。生产导入前备份题库 schema 并核对 ID 无冲突，导入后逐项比较旧题与新增题、HTTP JSON 大小和加密答案。线上总数为 181；随 App 打包的首次离线快照仍为原有 81 题。

2026-12-05 已完成生产导入：181 题、17 类；HTTPS 返回 15,000,557 字节，低于当前 App 的 16 MiB 限制；数据库只读回归通过，原有 81 题逐项未变，新增 100 份解析全部通过加解密校验及错误密码拒绝校验。线上导入前备份位于服务器私有题库备份目录。未更改 App 版本、支付服务或其数据库表。
