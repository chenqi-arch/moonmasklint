///|
fn optional_int(value : Int32?) -> Json {
  match value {
    Some(number) => @json.to_json(number)
    None => Json::null()
  }
}

///|
pub fn MaskReport::to_json(self : MaskReport) -> Json {
  let classes : Array[Json] = self.classes.map(item => {
    "label": @json.to_json(item.label),
    "pixels": @json.to_json(item.pixels),
  })
  let first_unknown : Json = match self.first_unknown {
    None => Json::null()
    Some(pixel) =>
      {
        "row": @json.to_json(pixel.row),
        "column": @json.to_json(pixel.column),
        "label": @json.to_json(pixel.label),
      }
  }
  {
    "status": Json::string(if self.passed() { "PASS" } else { "REVIEW" }),
    "width": optional_int(self.width),
    "height": optional_int(self.height),
    "classes": Json::array(classes),
    "ignored_pixels": @json.to_json(self.ignored_pixels),
    "unknown_pixels": @json.to_json(self.unknown_pixels),
    "first_unknown": first_unknown,
    "issues": Json::array(self.issues.map(issue => Json::string(issue))),
  }
}

///|
/// A stable report in manifest order. Each sample appears exactly once.
pub fn batch_json(entries : ArrayView[(Sample, MaskReport)]) -> Json {
  let rows : Array[Json] = []
  let mut failed = 0
  for entry in entries {
    let (sample, report) = entry
    if !report.passed() {
      failed += 1
    }
    rows.push({
      "sample_id": Json::string(sample.id),
      "mask_path": Json::string(sample.path),
      "manifest_line": @json.to_json(sample.line),
      "expected_width": @json.to_json(sample.width),
      "expected_height": @json.to_json(sample.height),
      "mask": report.to_json(),
    })
  }
  {
    "schema": Json::string("moonmasklint.audit.v1"),
    "status": Json::string(if failed == 0 { "PASS" } else { "REVIEW" }),
    "samples": @json.to_json(entries.length()),
    "needs_review": @json.to_json(failed),
    "results": Json::array(rows),
  }
}
