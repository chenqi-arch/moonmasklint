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
/// Return a header and one row per rejected sample, without a trailing newline.
/// Positions are zero-based. Missing measurements are empty, never inferred.
pub fn repair_tsv(entries : ArrayView[(Sample, MaskReport)]) -> String {
  let out = StringBuilder()
  out.write_string(
    "sample_id\tmanifest_line\tmask_path\tissues\texpected_width\texpected_height\twidth\theight\tfirst_row\tfirst_column\tfirst_label",
  )
  for entry in entries {
    let (sample, report) = entry
    if report.passed() {
      continue
    }
    let cells = [
      repair_cell(sample.id),
      sample.line.to_string(),
      repair_cell(sample.path),
      repair_cell(report.issues.join(",")),
      sample.width.to_string(),
      sample.height.to_string(),
      repair_number(report.width),
      repair_number(report.height),
    ]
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
    out.write_char('\n')
    out.write_string(cells.join("\t"))
  }
  out.to_string()
}
