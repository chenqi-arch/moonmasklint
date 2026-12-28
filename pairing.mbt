///|
/// Relative paths sharing a stem. Ambiguous groups keep all candidates.
pub(all) struct FileGroup {
  id : String
  images : Array[String]
  masks : Array[String]
}

///|
pub fn FileGroup::issues(self : FileGroup) -> Array[String] {
  let issues = []
  if self.images.is_empty() {
    issues.push("ORPHAN_MASK")
  }
  if self.masks.is_empty() {
    issues.push("MISSING_MASK")
  }
  if self.images.length() > 1 {
    issues.push("DUPLICATE_IMAGE")
  }
  if self.masks.length() > 1 {
    issues.push("DUPLICATE_MASK")
  }
  issues
}

///|
/// Match UTF-8 relative paths by exact stem, preserving subdirectories.
/// A mask suffix is removed once when present. No candidate wins a tie.
pub fn pair_files(
  images : ArrayView[String],
  masks : ArrayView[String],
  mask_suffix~ : String = "",
) -> Array[FileGroup] raise ConfigError {
  guard !mask_suffix.contains("/") &&
    !mask_suffix.contains("\\") &&
    !has_control(mask_suffix[:]) else {
    raise InvalidConfig("BAD_SUFFIX", 0)
  }
  let groups : Map[String, FileGroup] = Map([])
  for (paths, is_mask) in [(images, false), (masks, true)] {
    guard paths.length() <= MAX_SAMPLES else {
      raise InvalidConfig("TOO_MANY_SAMPLES", 0)
    }
    for path in paths {
      guard path.rev_split_once(".") is Some((raw, extension)) else {
        raise InvalidConfig("BAD_PATH", 0)
      }
      let ext = extension.to_lower()
      guard (ext == "png" || (!is_mask && (ext == "jpg" || ext == "jpeg"))) &&
        safe_relative_path(path[:]) else {
        raise InvalidConfig("BAD_PATH", 0)
      }
      let stem = if is_mask &&
        !mask_suffix.is_empty() &&
        raw.has_suffix(mask_suffix[:]) {
        raw[:raw.length() - mask_suffix.length()]
      } else {
        raw
      }
      let id = stem.to_owned()
      guard !id.is_empty() && id.trim() == stem && !id.has_suffix("/") else {
        raise InvalidConfig("BAD_SAMPLE_ID", 0)
      }
      let group = groups.get_or_init(id, () => { id, images: [], masks: [], })
      if is_mask {
        group.masks.push(path)
      } else {
        group.images.push(path)
      }
    }
  }
  guard !groups.is_empty() else { raise InvalidConfig("EMPTY_DATASET", 0) }
  guard groups.length() <= MAX_SAMPLES else {
    raise InvalidConfig("TOO_MANY_SAMPLES", 0)
  }
  let result = groups.values().collect()
  result.sort_by((a, b) => path_order(a.id, b.id))
  for group in result {
    group.images.sort_by(path_order)
    group.masks.sort_by(path_order)
  }
  result
}

///|
fn u16_be(data : BytesView, i : Int32) -> Int32 {
  data[i].to_int() * 256 + data[i + 1].to_int()
}

///|
/// Stored pixel geometry only. JPEG Exif rotation is deliberately not applied.
pub fn image_size(data : BytesView) -> (Int32, Int32) raise ConfigError {
  if data.length() >= 33 &&
    @png.is_signature(data) &&
    u32_be(data, 8) == 13L &&
    chunk_tag(data, 12, b"IHDR") {
    // Validate the dimension-bearing chunk before using it as ground truth.
    let mut crc = 0xffffffffU
    for byte in data[12:29] {
      crc = crc ^ byte.to_uint()
      for bit = 0; bit < 8; bit = bit + 1 {
        crc = if (crc & 1U) == 1U { (crc >> 1) ^ 0xedb88320U } else { crc >> 1 }
      }
    }
    guard (crc ^ 0xffffffffU).to_uint64() ==
      u32_be(data, 29).reinterpret_as_uint64() else {
      raise InvalidConfig("INVALID_IMAGE_HEADER", 0)
    }
    let w = u32_be(data, 16)
    let h = u32_be(data, 20)
    guard w <= MAX_SIDE.to_int64() &&
      h <= MAX_SIDE.to_int64() &&
      valid_dimensions(w.to_int(), h.to_int()) else {
      raise InvalidConfig("BAD_SIZE", 0)
    }
    return (w.to_int(), h.to_int())
  }
  guard data.length() >= 4 && u16_be(data, 0) == 0xffd8 else {
    raise InvalidConfig("INVALID_IMAGE_HEADER", 0)
  }
  let mut pos = 2
  while pos < data.length() && data[pos] == b'\xff' {
    while pos < data.length() && data[pos] == b'\xff' {
      pos += 1
    }
    guard data.length() - pos >= 3 else { break }
    let marker = data[pos].to_int()
    pos += 1
    if marker == 0xda || marker == 0xd9 || marker == 0 {
      break
    }
    let size = u16_be(data, pos)
    guard size >= 2 && size <= data.length() - pos else { break }
    if marker == 0xc0 || marker == 0xc1 || marker == 0xc2 {
      guard size >= 11 && size == 8 + 3 * data[pos + 7].to_int() else { break }
      let h = u16_be(data, pos + 3)
      let w = u16_be(data, pos + 5)
      guard valid_dimensions(w, h) else { raise InvalidConfig("BAD_SIZE", 0) }
      return (w, h)
    }
    pos += size
  }
  raise InvalidConfig("INVALID_IMAGE_HEADER", 0)
}

///|
// Use lexical UTF-16 order, independent of directory enumeration or key length.
fn path_order(a : String, b : String) -> Int32 {
  for i = 0; i < a.length() && i < b.length(); i = i + 1 {
    let diff = a.code_unit_at(i).to_int() - b.code_unit_at(i).to_int()
    if diff != 0 {
      return diff
    }
  }
  a.length() - b.length()
}
