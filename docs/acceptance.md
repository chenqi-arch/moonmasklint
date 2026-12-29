# MoonMaskLint 可靠性测试与验收

在仓库根目录运行 README 的检查、构建和测试命令。库用两种目标验证，命令行验收直接执行构建出的 JS。仓库样例及常规 CI 测试均使用合成数据，文末另列真实数据复验步骤。

| 用例 | 通过条件 | 复现 |
| --- | --- | --- |
| 调色板索引保真 | 颜色相同的索引 0、1 分别计 2，255 在显式配置后忽略 2 个，退出 0。省略忽略配置时报告 `(0,2,255)`，退出 1。 | palette 场景 |
| 裁剪造成尺寸与类号异常 | 期望 4×2，实际 2×2，尺寸异常和第 0 行第 1 列的类号 7 同时报告，退出 1。 | crop 场景 |
| 区分全忽略与合法背景 | 一批中全 255 的图报告 `ALL_IGNORED`，全背景图正常，批次退出 1。 | void 场景 |
| 无效输入与输出 | 缺文件、截断、RGB、掩膜超限和越过真实调色板范围的像素分别出诊断，批次退出 1，标准输出保留全批 JSON。非法清单 UTF-8、重复 ID、越界相对路径或相互冲突的标签规则退出 2，诊断输出到标准错误。 | `tests/verify_cli.py` |
| 清单字节边界 | 用包含中文、表情与带重音字符的有效 TSV 验证边界。1 MiB 可以解析，多 1 字节时库与命令行都给出 `MANIFEST_TOO_LARGE`，CLI 退出 2。 | `manifest_wbtest.mbt`、`tests/verify_cli.py` |
| 文件身份复核 | 注入句柄身份和一次读取前后的文件元数据不一致。前者在请求像素字节前被拒绝，两者均记录 `MASK_INPUT_CHANGED`，返回 1，保留同批其他样本结果。 | `tests/verify_cli.py` |
| 独立像素核对 | 固定种子生成 512 张掩膜（灰度和索引各 256 张）。以原始像素列表为独立答案逐张对照每类计数、忽略数、尺寸、异常及首个非法坐标。应有 118 张通过、394 张需返修。JSON 和返修 TSV 各自重复运行两次，逐字节一致。 | `tests/verify_cli.py` |

```text
moon run --target js cmd/main -- lint examples/palette/manifest.tsv --classes 0,1 --ignore 255
moon run --target js cmd/main -- lint examples/crop/manifest.tsv --classes 0,1 --ignore 255
moon run --target js cmd/main -- lint examples/void/manifest.tsv --classes 0,1 --ignore 255
```

三条命令应依次返回 0、1、1。第二、第三条用于校验失败分支，与第一条独立运行。

## 终审复现

1. 在仓库根目录按 README 运行两种后端的检查、构建和测试，再执行 `python tests/verify_cli.py`。每个后端都必须零失败，命令行脚本应报告 512 张、394 条返修、36 次检查通过（原 23 次加 13 次 Unicode 检查）。数据使用固定种子生成，覆盖全忽略、合法标签、未知标签、尺寸不符及复合异常。
2. 脚本对照编码前的原始像素计算预期值，逐行比较返修表全部 11 列。核验通过批次只有表头、损坏或缺失的图像保留空测量值、无效清单无报告。另测 8192×2048 合法、再加一行超限，以及灰度附调色板、重复或晚到的调色板和文件尾多余字节。
3. `moon package --list` 后执行 `python tests/verify_consumer.py`，从打包归档创建临时工作区，在独立模块运行 README 的库示例。正式发布后运行 `python tests/verify_consumer.py --published` 从 Mooncakes 安装指定版本，两种后端的示例测试均须通过。

4. 对三种换行符 U+0085、U+2028、U+2029 分别放入样本 ID 和路径，两个命令均应在第 3 行拒绝清单，退出 2 且标准输出为空。普通中文记录应保持一行 11 列。直接构造的库记录会对换行符转义。
5. main 推送和拉取请求验证本地归档。正式发布后推送与版本一致的 v 标签，CI 额外执行 `python tests/verify_consumer.py --published`，在新模块安装线上包并核对版本、库与命令行源码、包声明、说明文档及许可证。也可以在 Actions 手动运行该流程复验已发布版本。

## 0.2.0 目录与统计验收

执行 README 的构建与测试命令。Windows、Linux 和 macOS 的 CI 各自检查 Wasm、JS 普通及 Release 模式。保留 0.1.1 的 36 次 CLI 检查与 512 张对照。新脚本另做以下验收。

- `python tests/verify_dataset.py` 核对四组目录示例、重复内容和同名冲突、缺失文件、中文嵌套路径、清单回读、异常头、页面转义及复核比例。成功批次生成的清单可直接交给本版的 lint 和 repairs 命令。失败批次的 `manifest` 必须无标准输出。
- `moon build --target js --release --deny-warn` 后执行 `python tests/verify_dataset.py --release`。两种模式各自使用相同的四个固定种子、共 256 张图。其中 192 张合法、64 张随机截断。正序与倒序均按原始像素独立检查类别总量、出现张数、忽略和异常像素数、总像素守恒。字节损坏不会被计为有效图片。
- MoonBit 单元测试另覆盖 4,294,967,296 像素累计、缺少测量值时的比例、JPEG 截断、同名候选保留与脚本字符转义。

## 0.3.0 报告与返修验收

在普通和 Release 模式分别运行上述目录测试。两次都必须通过以下检查。

| 场景 | 验收条件 |
| --- | --- |
| 两个不同名称对应相同内容 | 目录查重状态为 complete，原图和掩膜各重复 1 张。清单状态为 not_checked，两项均为 null，HTML 明示未检查。替换重复原图后，目录计数为 0，合法重复掩膜不阻止通过。 |
| 异常同时出现 | 重复候选、孤立、缺失、坏图、全忽略、尺寸与类号异常共 6 组。目录查重状态为 partial。15 列返修表逐行对照 JSON 的问题代码与全部候选路径，正常批次仅有表头。 |
| 相对样本 ID | 英文文件名和含中文、表情的嵌套路径分别测 127、128、129 个 UTF-16 码元。前两者生成清单并回读成功，后者在扫描和清单生成时均退出 2，标准输出为空。 |

### 可选高分辨率测试

构建 JS Release 后运行 `python tests/verify_large.py`，默认 256 组，`--count 4096` 验证数量上限。每组有一张 2048×1024 灰度原图与一张同尺寸灰度或索引掩膜。逐张检查两个类各占一半，所有原图唯一，每 1024 张掩膜出现一次重复周期。4096 组应累计 8,589,934,592 像素，重复掩膜 3072 张，需复核 0 组。脚本计时包含 Node 启动、读图、查重和输出，不含合成数据准备。峰值为 Node 进程的最大驻留内存。条纹图易压缩，结果只代表该负载。此项单独运行，未计入 CI。

## 真实数据复现

从[宾夕法尼亚大学 Penn-Fudan 数据页](https://www.cis.upenn.edu/~jshi/ped_html/)下载原始 [PennFudanPed.zip](https://www.cis.upenn.edu/~jshi/ped_html/PennFudanPed.zip)。本仓库仅提供校验脚本，数据留在本机。引用 Wang、Shi、Song 和 Shen，Object Detection Combining Recognition and Segmentation，ACCV 2007。归档 SHA-256 为 `9095a9613c95586f1c7f2a327d454833d16e0f5e17e5f83d35027ffd315b48e2`。

```text
moon build --target js
python -m pip install Pillow
python tests/verify_pennfudan.py /path/to/PennFudanPed.zip
```

使用 PNGImages 的原图和 PedMasks 的 170 张原始掩膜。第一遍保留各图实例编号 0–8，仅检查编号保真。第二遍将非零编号合并为行人类 1，与背景 0 构成二类语义掩膜。两遍使用同一批原图。Pillow 离线读取原图宽高、原标注直方图，独立计算期望值，再与 CLI 逐样本、逐类和汇总比对。

本地复验两遍各 170 组、33,779,178 个像素，其中前景 5,822,482 个，背景 27,956,696 个，逐项相符。该结果验证文件配对、尺寸读取和编号计数。它不衡量人工标注质量，也不代表大规模生产环境性能。此项需单独下载数据，在常规 CI 之外运行。
