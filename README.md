# MoonMaskLint

**MoonMaskLint · MoonBit 语义分割掩膜交付质检工具**

在训练或归档前逐批核对语义分割掩膜的尺寸、类号及忽略像素。客户端提供原图尺寸清单和类别规则，工具处理静态 8 位灰度及调色板 PNG。

## 快速开始

安装 MoonBit 工具链和 Node.js 22.3 或以上版本。验收编译器由 CI 的 `moon version --all` 记录，本地验证版本为 `moonc v1.0.0-rc2+ca74ebe6d`。

```text
git clone https://github.com/chenqi-arch/moonmasklint.git
cd moonmasklint
moon update
moon run --target js cmd/main -- lint examples/palette/manifest.tsv --classes 0,1 --ignore 255
```

样例的调色板中 0、1、255 的显示颜色相同。报告中的类 0 与类 1 各有 2 个像素，忽略像素有 2 个，状态为 `PASS`。省略 `--ignore 255` 时，报告定位到首个未知值 255，坐标为第 0 行第 2 列。

## 输入和输出

清单是 UTF-8 TSV，表头四列为 `sample_id`、`mask_path`、`width`、`height`。宽高来自原图的导出元数据。样本 ID 唯一，掩膜路径相对清单所在目录，用正斜线，后缀为小写 `.png`。读取时会复核文件解析后的实际位置。`--classes` 接受逗号分隔的 0 到 255 整数，`--ignore` 可指定一个与合法类号互斥的值。

掩膜支持静态 8 位灰度与调色板索引 PNG。索引必须指向文件中的调色板条目，颜色或透明度不参与类别判断。每张图最多 16,777,216 像素，单边最多 8192，编码文件最多 24 MiB。清单最多 1 MiB、4096 条记录。

标准输出为 JSON。样本顺序与清单一致，坐标从 0 开始，`manifest_line` 从 1 开始并包含表头。报告包含期望与实际尺寸、各类像素数、忽略数、非法标签数与首个位置。全忽略标记为 `ALL_IGNORED`，合法背景图可通过。

| 退出码 | 含义 |
| --- | --- |
| 0 | 全批样本通过。 |
| 1 | 样本需复核，报告保留全批结果。 |
| 2 | 清单、编码、配置或用法无效，诊断输出到标准错误。 |

MoonBit 库入口为 `LabelPolicy::parse`、`parse_manifest`、`audit_mask` 和 `batch_json`。调用方可以传入已读取的 PNG 字节，库核心可单独在 Wasm 上使用。

## 可靠性测试

```text
moon fmt --check
moon check --target wasm --deny-warn
moon build --target wasm --deny-warn
moon test --target wasm --deny-warn
moon check --target js --deny-warn
moon build --target js --deny-warn
moon test --target js --deny-warn
python3 tests/verify_cli.py
```

Windows 可使用 `python tests/verify_cli.py`。三套样例及成功和失败条件见 [验收说明](docs/acceptance.md)。`scripts/generate_examples.py` 可重建提交的合成输入。

## 开源说明

采用 [Apache-2.0](LICENSE)。标签规则、清单、质检与报告独立实现，PNG 解码使用 Apache-2.0 的 [gaato/png 0.1.3](https://mooncakes.io/docs/gaato/png@0.1.3) 依赖。
