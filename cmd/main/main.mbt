///|
priv suberror CliError {
  Usage
  Config(String, Int32)
}

///|
let usage : String =
  #|moon run --target js cmd/main -- (lint|repairs) MANIFEST.tsv --classes 0,1 [--ignore 255]
  #|lint: full JSON. repairs: TSV with only samples needing review.
  #|Exit 0: pass. Exit 1: masks need review (including unreadable or invalid PNGs).
  #|Exit 2: manifest (including UTF-8), configuration, or invocation error.

///|
fn read_policy(args : FixedArray[String]) -> @lint.LabelPolicy raise CliError {
  guard (args.length() == 4 || args.length() == 6) &&
    (args[0] == "lint" || args[0] == "repairs") else {
    raise Usage
  }
  let mut classes = None
  let mut ignored_id = None
  for index = 2; index < args.length(); index = index + 2 {
    let value = args[index + 1]
    match args[index] {
      "--classes" if classes is None => classes = Some(value)
      "--ignore" if ignored_id is None => ignored_id = Some(value)
      _ => raise Usage
    }
  }
  guard classes is Some(raw) else { raise Usage }
  @lint.LabelPolicy::parse(raw, ignore?=ignored_id) catch {
    error => raise Config(error.code(), error.line())
  }
}

///|
fn read_manifest(path : String) -> Array[@lint.Sample] raise CliError {
  let result = node_read(path, [], @lint.MAX_MANIFEST_BYTES)
  match result[0][0].to_int() {
    0 => ()
    2 => raise Config("MANIFEST_TOO_LARGE", 0)
    _ => raise Config("MANIFEST_READ_FAILED", 0)
  }
  let text = decode_utf8(result[1])
  guard text.has_prefix("+") else { raise Config("INVALID_UTF8", 0) }
  @lint.parse_manifest(text[1:].to_owned()) catch {
    error => raise Config(error.code(), error.line())
  }
}

///|
fn audit_sample(
  root : FixedArray[String],
  sample : @lint.Sample,
  policy : @lint.LabelPolicy,
) -> @lint.MaskReport {
  let result = node_read(sample.path, root, @lint.MAX_MASK_BYTES)
  match result[0][0].to_int() {
    0 => @lint.audit_mask(result[1][:], sample.width, sample.height, policy)
    2 => @lint.MaskReport::unavailable("MASK_LIMIT")
    3 => @lint.MaskReport::unavailable("MASK_OUTSIDE_ROOT")
    4 => @lint.MaskReport::unavailable("MASK_INPUT_CHANGED")
    _ => @lint.MaskReport::unavailable("MASK_READ_FAILED")
  }
}

///|
fn main {
  let args = node_args()
  if args.length() == 1 && args[0] == "--help" {
    println(usage)
    return
  }
  try {
    let policy = read_policy(args)
    let path = args[1]
    let root = node_mask_root(path)
    guard root.length() == 3 else { raise Config("MANIFEST_READ_FAILED", 0) }
    let entries = read_manifest(path).map(sample => {
      (sample, audit_sample(root, sample, policy))
    })
    if args[0] == "repairs" {
      println(@lint.repair_tsv(entries[:]))
    } else {
      println(@lint.batch_json(entries[:]).stringify())
    }
    node_exit(if entries.all(entry => entry.1.passed()) { 0 } else { 1 })
  } catch {
    Usage => {
      node_stderr("ERROR code=USAGE\n" + usage)
      node_exit(2)
    }
    Config(code, line) => {
      node_stderr("ERROR code=\{code} line=\{line}")
      node_exit(2)
    }
  }
}
