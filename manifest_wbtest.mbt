///|
test "manifest handles Unicode, BOM, CRLF and a last line without newline" {
  let parsed = parse_manifest(
    "\uFEFFsample_id\tmask_path\twidth\theight\r\n巡检01\tmasks/坡道 一.png\t1920\t1080",
  )
  assert_eq(parsed.length(), 1)
  assert_eq(parsed[0].id, "巡检01")
  assert_eq(parsed[0].path, "masks/坡道 一.png")
  assert_eq(parsed[0].line, 2)
}

///|
test "row errors name the physical line and malformed paths fail early" {
  let header = "sample_id\tmask_path\twidth\theight\n"
  for
    (body, code, line) in [
      ("a\t../a.png\t3\t2", "BAD_PATH", 2),
      ("a\tmasks\\a.png\t3\t2", "BAD_PATH", 2),
      ("a\tx.png\t8192\t8192", "BAD_SIZE", 2),
      ("a\tx.png\t0\t1", "BAD_SIZE", 2),
      ("a\tx.png\t1\t1\n\na\tx.png\t1\t1", "BAD_ROW", 3),
      ("a\tx.png\t1\t1\na\ty.png\t1\t1", "DUPLICATE_SAMPLE", 3),
      ("", "EMPTY_MANIFEST", 0),
    ] {
    let result = try {
      ignore(parse_manifest(header + body))
      ("PASSED", 0)
    } catch {
      InvalidConfig(code, line) => (code, line)
    }
    assert_eq(result, (code, line))
  }
}

///|
fn unicode_manifest_at_size(byte_length : Int32) -> String {
  let header = "\uFEFFsample_id\tmask_path\twidth\theight\r\n"
  let row_budget = byte_length - (header.length() + 2)
  let per_row = row_budget / 1024
  let extra = row_budget % 1024
  let text = StringBuilder()
  text.write_string(header)
  for row in 0..<1024 {
    let prefix = row.to_string() + "\t"
    let suffix = ".png\t1\t1\n"
    // UTF-8 lengths are independent of the backend's String length.
    let fixed_path = "巡检🚆é"
    let budget = per_row + (if row < extra { 1 } else { 0 })
    let available = budget - prefix.length() - suffix.length() - 12
    text.write_string(prefix)
    text.write_string(fixed_path)
    text.write_string("图".repeat(available / 3))
    text.write_string("x".repeat(available % 3))
    text.write_string(suffix)
  }
  text.to_string()
}

///|
test "the manifest has the same inclusive UTF-8 byte ceiling on each backend" {
  let at_limit = unicode_manifest_at_size(MAX_MANIFEST_BYTES)
  assert_eq(@utf8.encode(at_limit[:]).length(), MAX_MANIFEST_BYTES)
  assert_eq(parse_manifest(at_limit).length(), 1024)
  let too_large = unicode_manifest_at_size(MAX_MANIFEST_BYTES + 1)
  assert_eq(@utf8.encode(too_large[:]).length(), MAX_MANIFEST_BYTES + 1)
  assert_true(too_large.length() < MAX_MANIFEST_BYTES)
  let verdict = try {
    ignore(parse_manifest(too_large))
    ("UNEXPECTED_PASS", 0)
  } catch {
    InvalidConfig(code, line) => (code, line)
  }
  assert_eq(verdict, ("MANIFEST_TOO_LARGE", 0))
}

///|
test "reject Unicode line separators in both text columns" {
  let header = "sample_id\tmask_path\twidth\theight\nok\tok.png\t1\t1\n"
  for mark in ["\u0085", "\u2028", "\u2029"] {
    for
      (row, expected) in [
        ("a\{mark}b\tx.png\t1\t1", "BAD_SAMPLE_ID"),
        ("a\tx\{mark}y.png\t1\t1", "BAD_PATH"),
      ] {
      let result = try {
        ignore(parse_manifest(header + row))
        ("PASSED", 0)
      } catch {
        InvalidConfig(code, line) => (code, line)
      }
      assert_eq(result, (expected, 3))
    }
  }
}
