///|
test "unreadable masks remain in a stable JSON report with input location" {
  let sample : Sample = {
    id: "quoted\"一",
    path: "labels/模板.png",
    width: 2,
    height: 2,
    line: 9,
  }
  let entries = [(sample, MaskReport::unavailable("MASK_READ_FAILED"))]
  let serialized = batch_json(entries[:]).stringify()
  assert_true(serialized.contains("\"status\":\"REVIEW\""))
  assert_true(serialized.contains("\"manifest_line\":9"))
  assert_true(serialized.contains("\"needs_review\":1"))
  assert_true(serialized.contains("\"width\":null"))
  assert_true(serialized.contains("\"issues\":[\"MASK_READ_FAILED\"]"))
  assert_eq(serialized, batch_json(entries[:]).stringify())
}
