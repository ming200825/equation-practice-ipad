# 题库导入记录

## 分式方程应用题100题

- 来源：`专题8.6 分式方程应用题100题（专项练习）.pdf`，88 页；题目位于第 1–21 页，解析位于第 21–87 页，第 88 页为空白。
- 原文件 SHA-256：`2c4ffbf07f8e8c131488ff7bba77ab4c58916521494d9e02057fa744b45fc600`。
- 数据库 ID 82–181，依次对应原卷第 1–100 题。原有 ID 1–81 完全保留。首次导入使用合集分类，2026-12-06 已按下表合并到内容类型。
- 题目与完整解析使用透明 PNG 保留分式、文字、表格、图片原始排版；解析使用 SVG 图片容器，兼容 1.7 的答案前景层。图片内嵌于题库 JSON，缓存后不依赖在线资源。
- 复制文本从 PDF 字形位置提取，横线分式还原为 `(分子)/(分母)`；第 72 题进货表、第 86 题图片对话另加经过核对的文字补充。
- 第 100 题原解析的两处笔误在解锁答案顶部明确标注：第（2）问【分析】的利润应为 1800 元；末尾进价计算应为 `1.8+0.7=2.5`。原卷图像保留供核对。

## 重新生成

安装 `tools/requirements.txt`，取得导入前的 API JSON 快照，并通过私有环境变量 `EQUATION_ANSWER_PASSWORD` 注入原有答案密码。不要把密码写入命令、源码或仓库文件。

```sh
python tools/import_pdf_questions.py --pdf /private/source.pdf \
  --base /private/online-before.json --output dist/pdf-fraction/generated \
  --notes tools/fraction-applications-notes.json \
  --copy-supplements tools/fraction-applications-copy.json \
  --categories tools/fraction-applications-categories.json
```

脚本核对连续的题目与答案序号、密码、复制文本字形、每份解析的加解密，以及 1.7 的题库大小限制。输出中的 `new-questions.json` 用于追加导入；`combined-questions.json` 仅用于校验。基准快照必须是追加前的状态，重建已有分类时必须沿用已分配的 ID，不能按最新最大 ID 再追加一遍。

`decrypted-answers.json`、裁切图片、原 PDF、数据库备份、线上配置均留在 Git 忽略目录或仓库外。生产导入前备份题库 schema 并核对 ID 无冲突，导入后逐项比较旧题与新增题、HTTP JSON 大小和加密答案。线上总数为 181；随 App 打包的首次离线快照仍为原有 81 题。

2026-12-05 已完成生产导入：181 题、17 类；HTTPS 返回 15,000,557 字节，低于当前 App 的 16 MiB 限制；数据库只读回归通过，原有 81 题逐项未变，新增 100 份解析全部通过加解密校验及错误密码拒绝校验。线上导入前备份位于服务器私有题库备份目录。未更改 App 版本、支付服务或其数据库表。

## 2026-12-06 内容分类合并

根据每题主要问题和最终目标逐题归类，不以题集名称或“分式方程”这一解法单独分组。一个题目使用一个主分类；预算附问不改变工程题主类，明确比较或设计方案的综合题归入方案选择。单纯求单价不误归利润，单纯人均数量不误归人员调配。

| 类型 | 新增题数 | 合并后题数 |
| --- | ---: | ---: |
| 类型3：调配问题 | 1 | 3 |
| 类型4：利润问题 | 22 | 30 |
| 类型5：行程问题 | 10 | 17 |
| 类型6：工程问题 | 28 | 33 |
| 类型15：方案选择问题 | 28 | 33 |
| 类型17：采购与单价问题（新增） | 10 | 10 |
| 类型18：人均数量问题（新增） | 1 | 1 |

其余原有类型保持原样，合计 181 题、18 类。逐题对应表和分类理由保存在 `tools/fraction-applications-categories.json`，其中使用的是原卷题号；App / 数据库题号为原卷题号加 81。

现有题库可使用下列命令准备分类变更。脚本检查源题号完整且无重复、数据库 ID 全部存在，并断言题面、复制文字、加密答案及 ID 未发生变化。生成数据属于本地工作产物，不能提交到公开仓库。

```sh
python tools/classify_questions.py --input /private/online-before.json \
  --categories tools/fraction-applications-categories.json \
  --output dist/reclassify-fraction/generated
```

生产操作先备份独立题库 schema，再在事务中核对旧分类并仅更新分类列。App 点击“更新题库”后相同分类自动合并显示，无需重新安装；ID 不变，已有笔迹继续沿用。

本次线上事务实际更新 100 条分类记录，HTTPS 回读与本地分类计划逐项一致。原有 81 题完整记录保持不变，全部 181 题的 ID、题面、复制文字和加密答案均未改变；响应大小 15,000,360 字节，仍在现有 App 缓存上限内。
