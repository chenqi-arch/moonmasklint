///|
test "a value is ignored only when configured" {
  let plain = LabelPolicy::parse("0,1")
  assert_true(plain.is_class(b'\x00'))
  assert_false(plain.is_ignored(b'\xff'))
  let specified = LabelPolicy::parse("0,1", ignore="255")
  assert_true(specified.is_ignored(b'\xff'))
  assert_false(specified.is_class(b'\xff'))
}

///|
test "duplicate, malformed and overlapping label rules are rejected" {
  for
    entry in [
      ("1,01", None, "DUPLICATE_CLASS"),
      ("", None, "BAD_CLASS"),
      ("256", None, "BAD_CLASS"),
      ("1,", None, "BAD_CLASS"),
      ("2", Some("2"), "IGNORE_IS_CLASS"),
      ("2", Some("-1"), "BAD_IGNORE"),
    ] {
    let (raw, ignored_id, expected) = entry
    let outcome = try {
      ignore(LabelPolicy::parse(raw, ignore?=ignored_id))
      "PASSED"
    } catch {
      InvalidConfig(code, _) => code
    }
    assert_eq(outcome, expected)
  }
}
