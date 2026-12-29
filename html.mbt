///|
fn html_text(value : String) -> String {
  value
  .replace_all(old="&", new="&amp;")
  .replace_all(old="<", new="&lt;")
  .replace_all(old=">", new="&gt;")
  .replace_all(old="\"", new="&quot;")
  .replace_all(old="'", new="&#39;")
}

///|
fn percent(n : Int64, d : Int64) -> String {
  if d == 0L {
    return "—"
  }
  let hundredths = (fraction(n, d) * 10000.0 + 0.5).to_int()
  "\{hundredths/100}.\{hundredths/10%10}\{hundredths%10}%"
}

///|
fn issue_name(code : String) -> String {
  match code {
    "ORPHAN_MASK" => "缺原图"
    "MISSING_MASK" => "缺掩膜"
    "DUPLICATE_IMAGE" => "原图同名冲突"
    "DUPLICATE_MASK" => "掩膜同名冲突"
    "REPEATED_IMAGE" => "原图内容重复"
    "INVALID_IMAGE_HEADER" => "原图文件头无效"
    "UNKNOWN_LABEL" => "类号越界"
    "SIZE_MISMATCH" => "尺寸不符"
    "ALL_IGNORED" => "全图忽略"
    "MASK_READ_FAILED" => "掩膜读取失败"
    "INVALID_PNG" => "掩膜损坏"
    "UNSUPPORTED_PNG" => "掩膜格式不支持"
    "MASK_LIMIT" => "掩膜超限"
    "IMAGE_LIMIT" => "原图超限"
    "BAD_SIZE" => "原图尺寸超限"
    _ => code
  }
}

///|
/// Standalone UTF-8 report. All external strings are escaped as text.
/// No scripts, file URLs, embedded input images or network dependencies.
pub fn dataset_html(
  items : ArrayView[DatasetItem],
  stats : DatasetStats,
) -> String {
  let page = StringBuilder()
  page.write_string(
    (
      #|<!doctype html><html lang="zh-CN"><head><meta charset="utf-8">
      #|<meta name="viewport" content="width=device-width,initial-scale=1">
      #|<meta http-equiv="Content-Security-Policy" content="default-src 'none';style-src 'unsafe-inline';base-uri 'none'">
      #|<title>MoonMaskLint · 掩膜质检报告</title>
      #|<style>
      #|*{box-sizing:border-box}body{margin:0;background:#f5f7f7;color:#153437;font:15px/1.6 system-ui,"Microsoft YaHei",sans-serif}
      #|main{max-width:1190px;margin:auto;padding:36px 4vw 80px}header{display:flex;align-items:center;justify-content:space-between;border-bottom:2px solid #193f41;padding-bottom:16px}
      #|strong{letter-spacing:.04em}h1{font-size:clamp(23px,4vw,36px);margin:0}h2{font-size:19px;margin:26px 0 10px}
      #|section{display:grid;grid-template-columns:repeat(auto-fit,minmax(135px,1fr));gap:16px;margin-top:20px}
      #|b{font-size:26px;display:block;font-variant-numeric:tabular-nums}small,p{color:#526969}small{display:block;font-size:13px}
      #|article{overflow:auto;border:1px solid #d9e2e1;border-radius:9px;background:white}
      #|table{width:100%;border-collapse:collapse;font-variant-numeric:tabular-nums}td,th{padding:11px 14px;text-align:left;border-bottom:1px solid #e1e9e9;vertical-align:top;overflow-wrap:anywhere}
      #|th{white-space:nowrap;background:#e6efee}tr:last-child td{border:0}progress{width:100%;accent-color:#087b71;min-width:110px}
      #|.warn{color:#ac4017}.ok{color:#076756}.tags{display:flex;flex-wrap:wrap;gap:9px}.tags span{background:#faeadf;border-radius:5px;padding:4px 10px}
      #|#only:checked~article .pass{display:none}input{accent-color:#087b71}label{cursor:pointer}#only~article{margin-top:12px}#only~article table{min-width:740px}
      #|@media print{body{background:white}main{padding:0}article{overflow:visible}tr{break-inside:avoid}#only~article table{min-width:0;font-size:10px}td,th{padding:4px}}
      #|</style></head><body><main><header><h1>掩膜质检报告</h1><strong>MoonMaskLint</strong></header><section>
    ),
  )
  let scope = match stats.duplicate_check() {
    "complete" => "查重完成"
    "partial" => "部分查重，仅统计已检查文件"
    _ => "未检查重复文件，通过仅代表已执行的检查"
  }
  let rate = percent(stats.needs_review.to_int64(), stats.samples.to_int64())
  let passed = stats.samples - stats.needs_review
  page.write_string(
    "<div>样本数<b>\{stats.samples}</b></div><div>通过<b class=ok>\{passed}</b></div><div>需复核<b class=warn>\{stats.needs_review}</b></div><div>复核比例<b>\{rate}</b></div><div>已解码<b>\{stats.decoded}</b></div></section>",
  )
  let image_result = if stats.images_checked == 0 {
    "重复原图 未检查"
  } else {
    "重复原图 \{stats.repeated_images} 张（已查 \{stats.images_checked} 张）"
  }
  let mask_result = if stats.masks_checked == 0 {
    "重复掩膜 未检查"
  } else {
    "重复掩膜 \{stats.repeated_masks} 张（已查 \{stats.masks_checked} 张）"
  }
  page.write_string(
    "<p><strong>\{scope}</strong> · \{image_result}，\{mask_result}。</p>",
  )
  if stats.needs_review > 0 {
    page.write_string("<h2>异常分布</h2><div class=tags>")
    let keys = stats.issues.keys().collect()
    keys.sort()
    for key in keys {
      let count = stats.issues.get_or_default(key, 0)
      page.write_string(
        "<span>\{html_text(issue_name(key))} · \{count}</span>",
      )
    }
    page.write_string(
      "</div><small>同一样本可能有多个问题，复核数按样本去重。</small>",
    )
  }
  page.write_string(
    "<h2>类别分布</h2><p>按已解码的 \{stats.pixels} 个像素计算，含忽略 \{stats.ignored} 个、未知 \{stats.unknown} 个。</p>",
  )
  page.write_string(
    "<article><table><thead><tr><th>类号</th><th>出现张数</th><th>像素数</th><th>像素占比</th><th>分布</th></tr></thead><tbody>",
  )
  for c in stats.classes {
    let ratio = percent(c.pixels, stats.pixels)
    let value = fraction(c.pixels, stats.pixels)
    page.write_string(
      "<tr><td>\{c.label}</td><td>\{c.samples}</td><td>\{c.pixels}</td><td>\{ratio}</td><td><progress value='\{value}' max='1'>\{ratio}</progress></td></tr>",
    )
  }
  page.write_string(
    "</tbody></table></article><h2>样本明细</h2><input id=only type=checkbox><label for=only>只看需复核样本</label><article><table><thead><tr><th>样本 / 清单行</th><th>原图与掩膜路径</th><th>期望 → 实际</th><th>检查结果</th><th>首个异常像素（从 0 起）</th></tr></thead><tbody>",
  )
  for item in items {
    let mask = item.mask
    let state = if mask.passed() { "pass" } else { "review" }
    page.write_string("<tr class=\{state}><td>\{html_text(item.files.id)}")
    if item.line is Some(n) {
      page.write_string("<small>第 \{n} 行</small>")
    }
    page.write_string("</td><td>")
    for path in item.files.images {
      page.write_string("<small>原图 · \{html_text(path)}</small>")
    }
    for path in item.files.masks {
      page.write_string("<small>掩膜 · \{html_text(path)}</small>")
    }
    page.write_string("</td><td>")
    if item.expected is Some((w, h)) {
      page.write_string("\{w}×\{h} → ")
    }
    if mask.width is Some(w) && mask.height is Some(h) {
      page.write_string("\{w}×\{h}")
    } else {
      page.write_string("—")
    }
    page.write_string("</td><td>")
    if mask.passed() {
      page.write_string("<span class=ok>通过</span>")
    }
    for code in mask.issues {
      page.write_string("<div class=warn>\{html_text(issue_name(code))}</div>")
    }
    if item.duplicate_image_of is Some(id) {
      page.write_string("<small>原图同 \{html_text(id)}</small>")
    }
    if item.duplicate_mask_of is Some(id) {
      page.write_string("<small>掩膜同 \{html_text(id)}</small>")
    }
    page.write_string("</td><td>")
    if mask.first_unknown is Some(pos) {
      page.write_string(
        "行 \{pos.row} · 列 \{pos.column}<small>类号 \{pos.label}，共 \{mask.unknown_pixels} 个未知像素</small>",
      )
    } else {
      page.write_string("—")
    }
    page.write_string("</td></tr>")
  }
  page.write_string("</tbody></table></article></main></body></html>")
  page.to_string()
}
