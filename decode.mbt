///|
#derive(@debug.Debug)
priv suberror DecodeError {
  InvalidPng
  UnsupportedPng
  MaskLimit
}

///|
fn DecodeError::code(self : DecodeError) -> String {
  match self {
    InvalidPng => "INVALID_PNG"
    UnsupportedPng => "UNSUPPORTED_PNG"
    MaskLimit => "MASK_LIMIT"
  }
}

///|
fn u32_be(input : BytesView, offset : Int32) -> Int64 {
  let mut value = 0L
  for i = 0; i < 4; i = i + 1 {
    value = value * 256L + input[offset + i].to_int().to_int64()
  }
  value
}

///|
fn chunk_tag(input : BytesView, offset : Int32, tag : Bytes) -> Bool {
  input[offset] == tag[0] &&
  input[offset + 1] == tag[1] &&
  input[offset + 2] == tag[2] &&
  input[offset + 3] == tag[3]
}

///|
fn palette_limit(input : BytesView) -> Int32 raise DecodeError {
  guard input.length() <= MAX_MASK_BYTES else { raise MaskLimit }
  guard input.length() >= 33 &&
    @png.is_signature(input) &&
    u32_be(input, 8) == 13L &&
    chunk_tag(input, 12, b"IHDR") else {
    raise InvalidPng
  }
  let width = u32_be(input, 16)
  let height = u32_be(input, 20)
  guard width > 0L && height > 0L else { raise InvalidPng }
  guard width <= MAX_SIDE.to_int64() &&
    height <= MAX_SIDE.to_int64() &&
    width * height <= MAX_PIXELS.to_int64() else {
    raise MaskLimit
  }
  guard input[24] == b'\x08' && (input[25] == b'\x00' || input[25] == b'\x03') else {
    raise UnsupportedPng
  }
  let indexed = input[25] == b'\x03'
  let mut entries = if indexed { 0 } else { 256 }
  let mut saw_data = false
  let mut offset = 8
  while input.length() - offset >= 12 {
    let length = u32_be(input, offset)
    guard length <= (input.length() - offset - 12).to_int64() else {
      raise InvalidPng
    }
    let tag_offset = offset + 4
    if chunk_tag(input, tag_offset, b"acTL") ||
      chunk_tag(input, tag_offset, b"fcTL") ||
      chunk_tag(input, tag_offset, b"fdAT") {
      raise UnsupportedPng
    }
    if chunk_tag(input, tag_offset, b"PLTE") {
      guard indexed && entries == 0 && !saw_data else { raise InvalidPng }
      guard length >= 3L && length <= 768L && length % 3L == 0L else {
        raise InvalidPng
      }
      entries = length.to_int() / 3
    }
    if chunk_tag(input, tag_offset, b"IDAT") {
      guard entries > 0 else { raise InvalidPng }
      saw_data = true
    }
    offset += length.to_int() + 12
    if chunk_tag(input, tag_offset, b"IEND") {
      guard length == 0L && offset == input.length() else { raise InvalidPng }
      guard saw_data else { raise InvalidPng }
      return entries
    }
  }
  raise InvalidPng
}

///|
fn decode_label_png(input : BytesView) -> @png.Image raise DecodeError {
  let entries = palette_limit(input)
  let image = @png.decode(input, max_output=MAX_PIXELS) catch {
    _ => raise InvalidPng
  }
  // The decoder intentionally preserves out-of-table palette indices too.
  if entries < 256 {
    for label in image.pixels {
      guard label.to_int() < entries else { raise InvalidPng }
    }
  }
  image
}
