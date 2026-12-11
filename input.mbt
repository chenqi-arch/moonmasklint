///|
#derive(@debug.Debug)
pub suberror ConfigError {
  InvalidConfig(String, Int32)
}

///|
pub fn ConfigError::code(self : ConfigError) -> String {
  let InvalidConfig(code, _) = self
  code
}

///|
pub fn ConfigError::line(self : ConfigError) -> Int32 {
  let InvalidConfig(_, line) = self
  line
}

///|
fn decimal(
  raw : StringView,
  maximum : Int32,
  code : String,
  line : Int32,
) -> Int32 raise ConfigError {
  guard raw.length() > 0 && raw.length() <= 8 else {
    raise InvalidConfig(code, line)
  }
  let mut value = 0
  for char in raw {
    let digit = char.to_int() - '0'.to_int()
    guard digit >= 0 && digit <= 9 else { raise InvalidConfig(code, line) }
    value = value * 10 + digit
    guard value <= maximum else { raise InvalidConfig(code, line) }
  }
  value
}

///|
fn valid_dimensions(width : Int32, height : Int32) -> Bool {
  width > 0 &&
  height > 0 &&
  width <= MAX_SIDE &&
  height <= MAX_SIDE &&
  width * height <= MAX_PIXELS
}
