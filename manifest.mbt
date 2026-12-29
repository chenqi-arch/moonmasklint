///|
pub(all) struct Sample {
  id : String
  path : String
  width : Int32
  height : Int32
  line : Int32
}

///|
fn has_control(text : StringView) -> Bool {
  for char in text {
    let code = char.to_int()
    if code < 32 ||
      code == 127 ||
      code == 0x85 ||
      code == 0x2028 ||
      code == 0x2029 ||
      code == 0xfeff {
      return true
    }
  }
  false
}

///|
fn valid_sample_id(id : StringView) -> Bool {
  id.length() <= 128 && !id.is_empty() && id.trim() == id && !has_control(id)
}

///|
fn safe_relative_path(path : StringView) -> Bool {
  if path.length() > 512 || has_control(path) {
    return false
  }
  for char in path {
    if char == '\\' ||
      char == ':' ||
      char == '*' ||
      char == '?' ||
      char == '"' ||
      char == '<' ||
      char == '>' ||
      char == '|' {
      return false
    }
  }
  for part in path.split("/") {
    if part.is_empty() || part.trim() != part || part.has_suffix(".") {
      return false
    }
  }
  true
}

///|
/// Parse UTF-8-decoded TSV text with a 1 MiB UTF-8 byte limit, keeping the
/// physical source line of each row. The size includes any BOM and line endings.
pub fn parse_manifest(text : String) -> Array[Sample] raise ConfigError {
  guard text.length() <= MAX_MANIFEST_BYTES &&
    @utf8.encode(text[:]).length() <= MAX_MANIFEST_BYTES else {
    raise InvalidConfig("MANIFEST_TOO_LARGE", 0)
  }
  let samples : Array[Sample] = []
  let ids : Map[String, Bool] = Map([])
  let mut line = 0
  let mut offset = 0
  for raw in text.split("\n") {
    line += 1
    offset += raw.length()
    let lf = offset < text.length()
    if lf {
      offset += 1
    } else if raw.is_empty() && line > 1 {
      break
    }
    let row = if lf && raw.has_suffix("\r") {
      raw[:raw.length() - 1]
    } else {
      raw
    }
    if line == 1 {
      let header = if row.has_prefix("\uFEFF") { row[1:] } else { row }
      guard header == "sample_id\tmask_path\twidth\theight"[:] else {
        raise InvalidConfig("BAD_HEADER", line)
      }
      continue
    }
    guard samples.length() < MAX_SAMPLES else {
      raise InvalidConfig("TOO_MANY_SAMPLES", line)
    }
    let fields = row.split("\t").collect()
    guard fields.length() == 4 else { raise InvalidConfig("BAD_ROW", line) }
    let id = fields[0]
    guard valid_sample_id(id) else {
      raise InvalidConfig("BAD_SAMPLE_ID", line)
    }
    let name = id.to_owned()
    guard !ids.contains(name) else {
      raise InvalidConfig("DUPLICATE_SAMPLE", line)
    }
    guard fields[1].to_lower().has_suffix(".png") &&
      safe_relative_path(fields[1]) else {
      raise InvalidConfig("BAD_PATH", line)
    }
    let width = decimal(fields[2], MAX_SIDE, "BAD_SIZE", line)
    let height = decimal(fields[3], MAX_SIDE, "BAD_SIZE", line)
    guard valid_dimensions(width, height) else {
      raise InvalidConfig("BAD_SIZE", line)
    }
    samples.push({ id: name, path: fields[1].to_owned(), width, height, line, })
    ids[name] = true
  }
  guard !samples.is_empty() else { raise InvalidConfig("EMPTY_MANIFEST", 0) }
  samples
}
