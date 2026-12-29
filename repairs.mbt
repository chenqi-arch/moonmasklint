///|
// Keep untrusted text in one cell, even when a caller constructs Sample by hand.
fn repair_cell(value : String) -> String {
  let text = value.trim()
  let out = StringBuilder()
  if text.has_prefix("=") ||
    text.has_prefix("+") ||
    text.has_prefix("-") ||
    text.has_prefix("@") ||
    text.has_prefix("'") {
    out.write_char('\'')
  }
  for ch in value {
    match ch {
      '\t' => out.write_string("\\t")
      '\r' => out.write_string("\\r")
      '\n' => out.write_string("\\n")
      '\\' => out.write_string("\\\\")
      '"' => out.write_string("\\x22")
      '\u000B' => out.write_string("\\u000B")
      '\u000C' => out.write_string("\\u000C")
      '\u001C' => out.write_string("\\u001C")
      '\u001D' => out.write_string("\\u001D")
      '\u001E' => out.write_string("\\u001E")
      '\u0085' => out.write_string("\\u0085")
      '\u2028' => out.write_string("\\u2028")
      '\u2029' => out.write_string("\\u2029")
      _ => out.write_char(ch)
    }
  }
  out.to_string()
}

///|
fn repair_number(value : Int32?) -> String {
  match value {
    Some(number) => number.to_string()
    None => ""
  }
}

///|
let repair_header = "sample_id\tmanifest_line\tmask_path\tissues\texpected_width\texpected_height\twidth\theight\tfirst_row\tfirst_column\tfirst_label"

///|
fn repair_cells(
  id : String,
  line : Int32?,
  path : String,
  expected : (Int32, Int32)?,
  report : MaskReport,
) -> Array[String] {
  let cells = [
    repair_cell(id),
    repair_number(line),
    repair_cell(path),
    repair_cell(report.issues.join(",")),
  ]
  if expected is Some((w, h)) {
    cells.push(w.to_string())
    cells.push(h.to_string())
  } else {
    cells.push("")
    cells.push("")
  }
  cells.push(repair_number(report.width))
  cells.push(repair_number(report.height))
  match report.first_unknown {
    Some(pixel) => {
      cells.push(pixel.row.to_string())
      cells.push(pixel.column.to_string())
      cells.push(pixel.label.to_string())
    }
    None => {
      cells.push("")
      cells.push("")
      cells.push("")
    }
  }
  cells
}

///|
/// Return the original 11-column manifest repair list.
pub fn repair_tsv(entries : ArrayView[(Sample, MaskReport)]) -> String {
  let out = StringBuilder()
  out.write_string(repair_header)
  for entry in entries {
    let (sample, report) = entry
    if !report.passed() {
      let cells = repair_cells(
        sample.id,
        Some(sample.line),
        sample.path,
        Some((sample.width, sample.height)),
        report,
      )
      out.write_char('\n')
      out.write_string(cells.join("\t"))
    }
  }
  out.to_string()
}

///|
// Preserve every candidate as a JSON array in one TSV field, including
// filenames containing commas. JSON already escapes ASCII control codes.
fn candidate_cell(paths : Array[String]) -> String {
  let text = @json.to_json(paths).stringify()
  let out = StringBuilder()
  for ch in text {
    match ch {
      '\u0085' => out.write_string("\\u0085")
      '\u2028' => out.write_string("\\u2028")
      '\u2029' => out.write_string("\\u2029")
      _ => out.write_char(ch)
    }
  }
  out.to_string()
}

///|
/// One row per review group, even without a manifest or unique file pair.
pub fn dataset_repair_tsv(items : ArrayView[DatasetItem]) -> String {
  let out = StringBuilder()
  out.write_string(repair_header)
  out.write_string(
    "\timage_paths_json\tmask_paths_json\tduplicate_image_of\tduplicate_mask_of",
  )
  for item in items {
    if item.mask.passed() {
      continue
    }
    let group = item.files
    let path = if group.masks.length() == 1 { group.masks[0] } else { "" }
    let cells = repair_cells(
      group.id,
      item.line,
      path,
      item.expected,
      item.mask,
    )
    cells.push(candidate_cell(group.images))
    cells.push(candidate_cell(group.masks))
    cells.push(repair_cell(item.duplicate_image_of.unwrap_or("")))
    cells.push(repair_cell(item.duplicate_mask_of.unwrap_or("")))
    out.write_char('\n')
    out.write_string(cells.join("\t"))
  }
  out.to_string()
}
