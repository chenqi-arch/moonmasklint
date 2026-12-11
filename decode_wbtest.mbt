///|
let small_indexed : Bytes = b"\x89\x50\x4e\x47\x0d\x0a\x1a\x0a\x00\x00\x00\x0d\x49\x48\x44\x52\x00\x00\x00\x02\x00\x00\x00\x01\x08\x03\x00\x00\x00\xc3\xfc\x8f\xb8\x00\x00\x00\x06\x50\x4c\x54\x45\x0c\x22\x38\x0c\x22\x38\xda\x91\xd2\x44\x00\x00\x00\x0b\x49\x44\x41\x54\x78\xda\x63\x60\x60\x04\x00\x00\x04\x00\x02\x2c\xde\x48\xad\x00\x00\x00\x00\x49\x45\x4e\x44\xae\x42\x60\x82"

///|
test "indexed masks keep original IDs when their palette colors are identical" {
  let image = decode_label_png(small_indexed[:])
  assert_eq(image.width, 2)
  assert_eq(image.height, 1)
  assert_eq(image.row(0)[0].to_int(), 0)
  assert_eq(image.row(0)[1].to_int(), 1)
}

///|
test "truncation and corrupt CRC cannot yield valid labels" {
  for
    input in [
      small_indexed[:small_indexed.length() - 1],
      (small_indexed[:small_indexed.length() - 1].to_owned() + b"\xff")[:],
    ] {
    let result = try {
      ignore(decode_label_png(input))
      "PASSED"
    } catch {
      error => error.code()
    }
    assert_eq(result, "INVALID_PNG")
  }
}
