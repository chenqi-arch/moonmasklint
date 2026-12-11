///|
pub(all) struct LabelCount {
  label : Int32
  pixels : Int32
}

///|
pub(all) struct PixelFinding {
  row : Int32
  column : Int32
  label : Int32
}

///|
pub(all) struct MaskReport {
  width : Int32?
  height : Int32?
  classes : Array[LabelCount]
  ignored_pixels : Int32
  unknown_pixels : Int32
  first_unknown : PixelFinding?
  issues : Array[String]
}

///|
pub fn MaskReport::passed(self : MaskReport) -> Bool {
  self.issues.is_empty()
}

///|
/// Construct a report for a source that yielded no pixels.
pub fn MaskReport::unavailable(issue : String) -> MaskReport {
  {
    width: None,
    height: None,
    classes: [],
    ignored_pixels: 0,
    unknown_pixels: 0,
    first_unknown: None,
    issues: [issue],
  }
}

///|
/// Evaluate one mask. Coordinates are zero-based, in decoded image order.
pub fn audit_mask(
  input : BytesView,
  expected_width : Int32,
  expected_height : Int32,
  policy : LabelPolicy,
) -> MaskReport {
  if !valid_dimensions(expected_width, expected_height) {
    return MaskReport::unavailable("BAD_EXPECTED_SIZE")
  }
  let mask = decode_label_png(input) catch {
    error => return MaskReport::unavailable(error.code())
  }
  let counts = FixedArray::make(256, 0)
  let mut ignored = 0
  let mut unknown = 0
  let mut first_unknown = None
  for y = 0; y < mask.height; y = y + 1 {
    for x, label in mask.row(y) {
      if policy.is_class(label) {
        counts[label.to_int()] += 1
      } else if policy.is_ignored(label) {
        ignored += 1
      } else {
        if unknown == 0 {
          first_unknown = Some({ row: y, column: x, label: label.to_int(), })
        }
        unknown += 1
      }
    }
  }
  let issues = []
  if mask.width != expected_width || mask.height != expected_height {
    issues.push("SIZE_MISMATCH")
  }
  if unknown > 0 {
    issues.push("UNKNOWN_LABEL")
  }
  if ignored == mask.width * mask.height {
    issues.push("ALL_IGNORED")
  }
  let classes = []
  for id, count in counts {
    if count > 0 {
      classes.push({ label: id, pixels: count, })
    }
  }
  {
    width: Some(mask.width),
    height: Some(mask.height),
    classes,
    ignored_pixels: ignored,
    unknown_pixels: unknown,
    first_unknown,
    issues,
  }
}
