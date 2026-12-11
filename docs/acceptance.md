# MoonMaskLint 可靠性测试与验收

在仓库根目录运行 README 的检查、构建和测试命令。库用两种目标验证，命令行验收直接执行构建出的 JS。样例及测试数据均为人工构造。

| 用例 | 通过条件 | 复现 |
| --- | --- | --- |
| 调色板索引保真 | 颜色相同的索引 0、1 分别计 2，255 在显式配置后忽略 2 个，退出 0。省略忽略配置时报告 `(0,2,255)`，退出 1。 | palette 场景 |
| 裁剪造成尺寸与类号异常 | 期望 4×2，实际 2×2，尺寸异常和第 0 行第 1 列的类号 7 同时报告，退出 1。 | crop 场景 |
| 区分全忽略与合法背景 | 一批中全 255 的图报告 `ALL_IGNORED`，全背景图正常，批次退出 1。 | void 场景 |
| 无效输入与输出 | 缺文件、截断、RGB、掩膜超限和越过真实调色板范围的像素分别出诊断，批次退出 1，标准输出保留全批 JSON。非法清单 UTF-8、重复 ID、越界相对路径或相互冲突的标签规则退出 2，诊断输出到标准错误。 | `tests/verify_cli.py` |
| 清单字节边界 | 用包含中文、表情与带重音字符的有效 TSV 验证边界。1 MiB 可以解析，多 1 字节时库与命令行都给出 `MANIFEST_TOO_LARGE`，CLI 退出 2。 | `manifest_wbtest.mbt`、`tests/verify_cli.py` |
| 文件身份复核 | 注入句柄身份和一次读取前后的文件元数据不一致。前者在请求像素字节前被拒绝，两者均记录 `MASK_INPUT_CHANGED`，返回 1，保留同批其他样本结果。 | `tests/verify_cli.py` |
| 独立像素核对 | 固定种子生成 96 张灰度与索引掩膜。以原始像素列表为独立答案逐张对照每类计数、忽略数、尺寸、异常及首个非法坐标。两次 JSON 输出字节一致。 | `tests/verify_cli.py` |

```text
moon run --target js cmd/main -- lint examples/palette/manifest.tsv --classes 0,1 --ignore 255
moon run --target js cmd/main -- lint examples/crop/manifest.tsv --classes 0,1 --ignore 255
moon run --target js cmd/main -- lint examples/void/manifest.tsv --classes 0,1 --ignore 255
```

三条命令应依次返回 0、1、1。第二、第三条用于校验失败分支，与第一条独立运行。
