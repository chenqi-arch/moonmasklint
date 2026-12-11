///|
let small_gray : Bytes = b"\x89\x50\x4e\x47\x0d\x0a\x1a\x0a\x00\x00\x00\x0d\x49\x48\x44\x52\x00\x00\x00\x02\x00\x00\x00\x02\x08\x00\x00\x00\x00\x57\xdd\x52\xf8\x00\x00\x00\x0e\x49\x44\x41\x54\x78\xda\x63\x60\x60\x67\xf8\xcf\x08\x00\x02\x21\x01\x08\x5d\x92\x25\xf0\x00\x00\x00\x00\x49\x45\x4e\x44\xae\x42\x60\x82"

///|
test "one mask reports both a wrong size and a pixel outside the label policy" {
  let policy = LabelPolicy::parse("0,1", ignore="255")
  let report = audit_mask(small_gray[:], 4, 2, policy)
  assert_eq(report.width, Some(2))
  assert_eq(report.height, Some(2))
  assert_eq(report.issues, ["SIZE_MISMATCH", "UNKNOWN_LABEL"])
  assert_eq(report.ignored_pixels, 1)
  assert_eq(report.unknown_pixels, 1)
  guard report.first_unknown is Some(finding) else { abort("Missing pixel") }
  assert_eq((finding.row, finding.column, finding.label), (0, 1, 7))
  assert_eq(report.classes.map(item => (item.label, item.pixels)), [
    (0, 1),
    (1, 1),
  ])
}

///|
test "configured classes and ignored values partition every pixel" {
  let enabled = LabelPolicy::parse("0,1,7", ignore="255")
  let report = audit_mask(small_gray[:], 2, 2, enabled)
  assert_true(report.passed())
  assert_eq(report.ignored_pixels, 1)
  let without = audit_mask(small_gray[:], 2, 2, LabelPolicy::parse("0,1,7"))
  assert_eq(without.issues, ["UNKNOWN_LABEL"])
  guard without.first_unknown is Some(finding) else { abort("Missing pixel") }
  assert_eq((finding.row, finding.column, finding.label), (1, 0, 255))
}
