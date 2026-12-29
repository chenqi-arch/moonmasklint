# MoonMaskLint

**MoonMaskLint · MoonBit 语义分割掩膜交付质检工具**

在训练或归档前逐批核对语义分割掩膜的尺寸、类号及忽略像素。可直接指定原图目录和掩膜目录，也可以导入已有清单。工具读取静态 8 位灰度及调色板 PNG 中保存的类号。

## 快速开始

安装 MoonBit 工具链和 Node.js 22.3 或以上版本。验收编译器由 CI 的 `moon version --all` 记录，本地验证版本为 `moonc v1.0.0-rc2+ca74ebe6d`。

```text
git clone https://github.com/chenqi-arch/moonmasklint.git
cd moonmasklint
moon update
moon run --target js cmd/main -- lint examples/palette/manifest.tsv --classes 0,1 --ignore 255
```

样例的调色板中 0、1、255 的显示颜色相同。报告中的类 0 与类 1 各有 2 个像素，忽略像素有 2 个，状态为 `PASS`。省略 `--ignore 255` 时，报告定位到首个未知值 255，坐标为第 0 行第 2 列。

## 两个目录直接质检

以下三条命令适用于 PowerShell 7.4+ 或 Bash。仓库中的交付示例故意保留问题，前两条均应退出 1。浏览器打开 `report.html` 即可查看分布并筛选需复核样本。第三条用完整配对的裁剪示例演示如何汇总已有清单。

```text
moon run --target js cmd/main -- scan examples/delivery/images examples/delivery/masks --mask-suffix _mask --classes 0,1 --ignore 255
moon run --target js cmd/main -- scan examples/delivery/images examples/delivery/masks --mask-suffix _mask --classes 0,1 --ignore 255 --format html > report.html
moon run --target js cmd/main -- summary examples/crop/manifest.tsv --classes 0,1
```

示例共 4 组。`lane` 通过，`missing` 缺掩膜，`orphan` 缺原图，`crop` 同时存在尺寸错误和非法标签。需复核 3 组，占 75%。两张可解码掩膜共有 10 个像素，类 0 占 5 个、类 1 占 3 个、忽略和未知各 1 个。已有清单还可将 `summary` 换成 `html` 导出离线报告。

### 配对与重复判定

- 两个独立目录递归扫描。原图支持 PNG 和 JPEG（SOF0、SOF1、SOF2），掩膜支持 PNG。按相对子目录和去掉末尾扩展名的文件名精确匹配，区分大小写，按 UTF-16 字典序输出。可选 `--mask-suffix _mask` 从掩膜名末尾去掉一次指定后缀，例如 `a/车.jpg` 对应 `a/车_mask.png`。同目录下 `车.png` 和 `车_mask.png` 同时命中会报冲突。
- 缺掩膜 `MISSING_MASK`、孤立掩膜 `ORPHAN_MASK`、多原图 `DUPLICATE_IMAGE`、多掩膜 `DUPLICATE_MASK` 均保留候选路径。仅对一一配对且能读取原图尺寸的样本解码掩膜。此处漏标指缺失文件，图内物体是否漏画需人工判断。
- `scan` 对成功读取的唯一候选原图及参与质检的掩膜分别按 SHA-256 查重，后出现的字节相同原图标记 `REPEATED_IMAGE`。相同掩膜可能是合法全背景，仅记录首次样本 ID。统计均按样本计，重复不扣除。重新压缩后的近似图不在查重范围内。
- `summary` 和 `html` 以清单为准，不遍历目录查重。`review_fraction` 分母为样本组数，每组只计一次。`pixel_fraction` 分母为所有已解码像素，含尺寸异常、忽略值和非法类号。分母为零时 JSON 比例为 0，网页显示横线。类别表包含零出现的合法类。HTML 不引入脚本或远程资源。
- 以原图文件头的存储宽高为准，检查 PNG 的 IHDR 校验值及 JPEG 段长度，不应用 EXIF 旋转或验证全部原图像素。原图与掩膜各限 24 MiB/文件，单边最多 8192 像素，每张最多 16,777,216 像素。每侧最多 4096 个候选、32768 个目录项，合并后最多 4096 组。目录重叠、内部符号链接、BMP/GIF/WebP/TIFF 或掩膜侧 JPEG 会报错。其他无关扩展名跳过。

### 直接导出目录返修表

交付验收时先扫描目录。以下示例预期退出 1，得到 3 条返修记录。标注人员修好后重跑相同命令，退出 0 且只有表头即表示本次检查通过。退出 2 代表输入或参数有误，不能据此收货。

~~~text
moon run --target js cmd/main -- scan examples/delivery/images examples/delivery/masks --mask-suffix _mask --classes 0,1 --ignore 255 --format repairs > directory-repairs.tsv
~~~

每个需复核样本占一行。前 11 列沿用清单返修表，目录模式没有清单行号，缺失或有多个候选时单个掩膜路径留空。新增的 `image_paths_json`、`mask_paths_json` 保留全部候选相对路径，按制表符分列后作为 JSON 数组读取。`duplicate_image_of`、`duplicate_mask_of` 给出首次出现的样本 ID。仅重复掩膜的正常样本不会进入返修表，可在 JSON 或 HTML 中查看。表格请按纯文本导入。

### 从 0.2.0 升级

- 目录和清单汇总 JSON 使用 `moonmasklint.dataset.v2`。`summary.duplicate_check` 表示查重范围。`complete` 表示每组的原图和掩膜都已计算摘要，`partial` 表示仅部分文件参与，`not_checked` 表示未检查。`images_checked` 和 `masks_checked` 是实际参与的文件数，含重复文件。
- `repeated_images` 和 `repeated_masks` 在对应文件未检查时为 `null`，有检查时为非负整数。读取方应先判断覆盖范围，不能把 `null` 当作零。MoonBit 调用者通过 `summarize` 的 `images_checked` 和 `masks_checked` 传入实际查重数量，默认均为零。
- `summary`、`html` 和原有 `repairs` 只针对清单内的掩膜。清单检查通过无法证明原图无重复或目录交付完整。`lint` 的 `moonmasklint.audit.v1` 和 `repairs` 的 11 列格式均保留。
- `scan`、`manifest` 和清单解析共用 128 个 UTF-16 码元的 ID 上限，计入相对子目录和分隔符。超长时请缩短目录名或文件名，工具不会截断 ID。完整 TSV 还需满足独立的 1 MiB 文件上限。

### 生成清单后检查掩膜

整理好一一对应的目录后执行以下命令，将 `images`、`masks` 替换为实际路径。清单必须放在掩膜根目录。输出请用全新文件名，重定向会提前截断已有文件。

```text
moon run --target js cmd/main -- manifest images masks --mask-suffix _mask > masks/manifest.tsv
moon run --target js cmd/main -- repairs masks/manifest.tsv --classes 0,1 --ignore 255 > repairs.tsv
```

`manifest` 读取原图尺寸并检查配对完整性，失败时退出 2，标准输出为空。可先运行 `scan` 查看全部冲突。生成的机器清单保留原始文件名，ID 最多 128 个 UTF-16 码元，表格软件中应将文本列按纯文本导入。掩膜内容由 `lint`、`repairs` 或 `scan` 检查。

## 输入和输出

清单是 UTF-8 TSV，表头四列为 `sample_id`、`mask_path`、`width`、`height`。宽高来自原图的导出元数据。样本 ID 和路径禁止嵌入 Unicode 换行符 U+0085、U+2028、U+2029，违规时报告所在行并退出 2。样本 ID 唯一，掩膜路径相对清单所在目录，用正斜线，扩展名为 PNG（大小写均可）。`--classes` 接受逗号分隔的 0 到 255 整数，`--ignore` 可指定一个与合法类号互斥的值。

掩膜支持静态 8 位灰度与调色板索引 PNG。索引必须指向文件中的调色板条目，颜色或透明度不参与类别判断。每张图最多 16,777,216 像素，单边最多 8192，编码文件最多 24 MiB。库和命令行的清单上限均为 1 MiB UTF‑8 字节和 4096 条记录，表头、BOM 和换行都计入字节数。

从受控目录审计，并保持目录和文件在本次运行期间稳定。共享数据可先放入只有本次操作方可修改的目录。命令行在读像素前复核实际路径和打开句柄的文件身份，目录或文件身份无法确认时将该样本标记为需复核。Linux 上可用 procfs 时也核验打开句柄所指文件的路径。其他平台以路径和文件身份复核为主，目录权限仍是访问边界。

`lint` 的标准输出为 JSON。样本顺序与清单一致，坐标从 0 开始，`manifest_line` 从 1 开始并包含表头。报告包含期望与实际尺寸、各类像素数、忽略数、非法标签数与首个位置。全忽略标记为 `ALL_IGNORED`，合法背景图可通过。

| 退出码 | 含义 |
| --- | --- |
| 0 | 全批样本通过。 |
| 1 | 至少一张掩膜需复核，包括缺文件、PNG 损坏或格式不支持、路径或文件身份异常以及质检不通过。`lint` 保留全批 JSON，`repairs` 只列出需复核的样本。 |
| 2 | 清单读取失败、超限、UTF-8 或 TSV 无效，或类别配置及命令用法有误。诊断输出到标准错误。 |

MoonBit 库入口为 `LabelPolicy::parse`、`parse_manifest`、`audit_mask` 和 `batch_json`。调用方可以传入已读取的 PNG 字节，库核心可单独在 Wasm 上使用。

## 交给标注人员的返修清单

在仓库根目录执行以下命令。示例故意包含裁剪错误，预期退出 1。使用 PowerShell 7.4+ 或 Bash 可直接将标准输出保存为 UTF-8 文件。

```text
moon run --target js cmd/main -- repairs examples/crop/manifest.tsv --classes 0,1 --ignore 255 > repairs.tsv
```

打开 `repairs.tsv`，按制表符分列。`crop-01` 对应原清单第 2 行，期望 4×2、实为 2×2。`SIZE_MISMATCH,UNKNOWN_LABEL` 表示需要重新导出正确尺寸，并核对第 0 行第 1 列的类号 7。修好后重跑，全部通过时仅有表头，退出 0。清单或参数错误时退出 2，输出文件不可作为通过凭据。输出请使用独立新文件，以免重定向覆盖原始数据。

每个异常样本按清单顺序列一次，未读到的尺寸和不存在的坐标留空。为便于表格导入，文本开头的 `= + - @ '` 会加单引号前缀，反斜线写为 `\\`，双引号写为 `\x22`。直接用库构造的记录也会转义上述分隔符及其他拆行控制符，确保每条返修记录占一行。需要原始 ID 和完整统计时使用 `lint`。工具按清单给出的尺寸和类别规则核对，语义是否标对仍需人工确认。

## 在 MoonBit 项目中调用

在已有模块根目录运行 `moon add chenqi-arch/moonmasklint@0.3.0`。命令行需要 Node.js，库可直接用于 Wasm 和 JS。在使用方的 `moon.pkg` 中导入以下包。

```moon.pkg
import {
  "chenqi-arch/moonmasklint" @lint,
  "moonbitlang/core/encoding/base64",
} for "test"

supported_targets = "wasm + js"
```

将下面的测试保存为 `delivery_test.mbt`，运行 `moon test --target wasm` 或 `moon test --target js`。内嵌数据来自仓库的裁剪样例，替换成自己的 PNG 字节即可。

```mbt
///|
test "find crop errors and build the repair row" {
  let image = @base64.decode(
    "iVBORw0KGgoAAAANSUhEUgAAAAIAAAACCAAAAABX3VL4AAAADklEQVR42mNgYGdgZAAAACQACcrWhPoAAAAASUVORK5CYII=",
  )
  let samples = @lint.parse_manifest(
    "sample_id\tmask_path\twidth\theight\ncrop-01\tsmall.png\t4\t2\n",
  )
  let sample = samples[0]
  let policy = @lint.LabelPolicy::parse("0,1", ignore="255")
  let mask = @lint.audit_mask(image[:], sample.width, sample.height, policy)
  let rows = [(sample, mask)]
  assert_false(mask.passed())
  let items = @lint.dataset_items(rows[:])
  let stats = @lint.summarize(items[:], policy)
  assert_eq(stats.needs_review, 1)
  assert_eq(stats.pixels, 4L)
  assert_true(stats.to_json().stringify().contains("\"repeated_images\":null"))
  assert_true(@lint.dataset_html(items[:], stats).contains("未检查"))
  assert_true(@lint.dataset_repair_tsv(items[:]).contains("SIZE_MISMATCH"))
  assert_true(@lint.dataset_html(items[:], stats).contains("crop-01"))
  assert_true(@lint.repair_tsv(rows[:]).has_suffix(
    "\ncrop-01\t2\tsmall.png\tSIZE_MISMATCH,UNKNOWN_LABEL\t4\t2\t2\t2\t0\t1\t7",
  ))
}
```

## 可靠性测试

命令行验收使用 Python 3.10+ 标准库。

```text
moon fmt --check
moon check --target wasm --deny-warn
moon build --target wasm --deny-warn
moon test --target wasm --deny-warn
moon check --target js --deny-warn
moon build --target js --deny-warn
moon test --target js --deny-warn
python3 tests/verify_cli.py
python3 tests/verify_dataset.py
```

Windows 可使用 `python tests/verify_cli.py`。三套清单样例、目录交付样例、真实数据复验及成功和失败条件见 [验收说明](docs/acceptance.md)。`scripts/generate_examples.py` 可重建提交的合成输入。

## 开源说明

采用 [Apache-2.0](LICENSE)。标签规则、清单、质检与报告独立实现，PNG 解码使用 Apache-2.0 的 [gaato/png 0.1.3](https://mooncakes.io/docs/gaato/png@0.1.3) 依赖。
