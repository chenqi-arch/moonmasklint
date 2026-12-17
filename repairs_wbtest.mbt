///|
test "repair list omits passing masks and retains simultaneous findings" {
  let policy = LabelPolicy::parse("0")
  let samples = parse_manifest(
    "sample_id\tmask_path\twidth\theight\nok\ta.png\t2\t1\n坏图\tb.png\t3\t1\n",
  )
  let ok = audit_mask(small_indexed[:], 2, 1, LabelPolicy::parse("0,1"))
  let bad = audit_mask(small_indexed[:], 3, 1, policy)
  let good = [(samples[0], ok)]
  let mixed = [(samples[0], ok), (samples[1], bad)]
  let header = repair_tsv(good[:])
  assert_false(header.contains("\n"))
  assert_eq(
    repair_tsv(mixed[:]),
    header +
    "\n坏图\t3\tb.png\tSIZE_MISMATCH,UNKNOWN_LABEL\t3\t1\t2\t1\t0\t1\t1",
  )
}

///|
test "unreadable samples preserve columns and escape spreadsheet-sensitive text" {
  let sample : Sample = {
    id: "=1+1",
    path: "@a.png",
    width: 1,
    height: 2,
    line: 4,
  }
  let entries = [(sample, MaskReport::unavailable("MASK_READ_FAILED"))]
  assert_true(
    repair_tsv(entries[:]).has_suffix(
      "\n'=1+1\t4\t'@a.png\tMASK_READ_FAILED\t1\t2\t\t\t\t\t",
    ),
  )
  assert_eq(repair_cell("a\tb\nc\r\"\\d"), "a\\tb\\nc\\r\\x22\\\\d")
}

///|
test "manual samples and issues cannot introduce extra TSV records" {
  let sample : Sample = {
    id: "a\u0085b",
    path: "c\u2028d.png",
    width: 1,
    height: 1,
    line: 2,
  }
  let entries = [(sample, MaskReport::unavailable("a\u2029b"))]
  assert_true(
    repair_tsv(entries[:]).contains(
      "\na\\u0085b\t2\tc\\u2028d.png\ta\\u2029b\t",
    ),
  )
  assert_eq(
    repair_cell("\u000B\u000C\u001C\u001D\u001E"),
    "\\u000B\\u000C\\u001C\\u001D\\u001E",
  )
}
