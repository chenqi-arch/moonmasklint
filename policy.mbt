///|
priv enum LabelRole {
  Unknown
  Class
  Ignore
}

///|
/// Opaque policy. Construction goes through parse to validate every label.
struct LabelPolicy {
  roles : FixedArray[LabelRole]
}

///|
/// Parse comma-separated byte-sized class IDs and an optional ignore ID.
pub fn LabelPolicy::parse(
  classes : String,
  ignore? : String,
) -> LabelPolicy raise ConfigError {
  let roles = FixedArray::make(256, Unknown)
  for part in classes.split(",") {
    let id = decimal(part, 255, "BAD_CLASS", 0)
    guard roles[id] is Unknown else {
      raise InvalidConfig("DUPLICATE_CLASS", 0)
    }
    roles[id] = Class
  }
  match ignore {
    Some(raw) => {
      let id = decimal(raw[:], 255, "BAD_IGNORE", 0)
      guard roles[id] is Unknown else {
        raise InvalidConfig("IGNORE_IS_CLASS", 0)
      }
      roles[id] = Ignore
    }
    None => ()
  }
  { roles, }
}

///|
pub fn LabelPolicy::is_class(self : LabelPolicy, label : Byte) -> Bool {
  self.roles[label.to_int()] is Class
}

///|
pub fn LabelPolicy::is_ignored(self : LabelPolicy, label : Byte) -> Bool {
  self.roles[label.to_int()] is Ignore
}
