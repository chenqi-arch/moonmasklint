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
