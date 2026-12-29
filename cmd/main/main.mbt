///|
priv suberror CliError {
  Usage
  Config(String, Int32)
}

///|
let usage : String =
  #|moon run --target js cmd/main -- (lint|repairs) MANIFEST.tsv --classes 0,1 [--ignore 255]
  #|lint: full JSON. repairs: TSV with only samples needing review.
  #|summary or html MANIFEST.tsv --classes 0,1 [--ignore 255]
  #|scan IMAGES MASKS --classes 0,1 [--ignore 255] [--mask-suffix _mask] [--format json|html|repairs]
  #|manifest IMAGES MASKS [--mask-suffix _mask] > MASKS/manifest.tsv
  #|Exit 0: pass. Exit 1: masks need review (including unreadable or invalid PNGs).
  #|Exit 2: manifest (including UTF-8), configuration, or invocation error.

///|
priv struct Options {
  policy : @lint.LabelPolicy
  suffix : String
  html : Bool
  repairs : Bool
}

///|
fn parse_options(args : FixedArray[String]) -> Options raise CliError {
  guard args.length() >= 2 else { raise Usage }
  guard !args[1].is_empty() else { raise Usage }
  let directories = args[0] == "scan" || args[0] == "manifest"
  let start = if directories { 3 } else { 2 }
  guard args.length() >= start && (args.length() - start) % 2 == 0 else {
    raise Usage
  }
  guard directories || ["lint", "repairs", "summary", "html"].contains(args[0]) else {
    raise Usage
  }
  if directories && args[2].is_empty() {
    raise Usage
  }
  let mut classes = None
  let mut ignored_id = None
  let mut suffix = None
  let mut format = None
  for index = start; index < args.length(); index = index + 2 {
    let value = args[index + 1]
    match args[index] {
      "--classes" if classes is None && args[0] != "manifest" =>
        classes = Some(value)
      "--ignore" if ignored_id is None && args[0] != "manifest" =>
        ignored_id = Some(value)
      "--mask-suffix" if directories && suffix is None && !value.is_empty() =>
        suffix = Some(value)
      "--format" if args[0] == "scan" &&
        format is None &&
        ["html", "json", "repairs"].contains(value) => format = Some(value)
      _ => raise Usage
    }
  }
  if args[0] == "manifest" {
    classes = Some("0")
  }
  guard classes is Some(raw) else { raise Usage }
  let policy = @lint.LabelPolicy::parse(raw, ignore?=ignored_id) catch {
    error => raise Config(error.code(), error.line())
  }
  {
    policy,
    suffix: suffix.unwrap_or(""),
    repairs: format == Some("repairs"),
    html: args[0] == "html" || format == Some("html"),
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
  read_report(result, sample.width, sample.height, policy)
}

///|
fn read_report(
  result : FixedArray[Bytes],
  width : Int32,
  height : Int32,
  policy : @lint.LabelPolicy,
) -> @lint.MaskReport {
  match result[0][0].to_int() {
    0 => @lint.audit_mask(result[1][:], width, height, policy)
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
    let options = parse_options(args)
    if args[0] == "scan" || args[0] == "manifest" {
      scan(args[1], args[2], options, args[0] == "manifest")
      return
    }
    let path = args[1]
    let root = node_root(path, false)
    guard root.length() == 3 else { raise Config("MANIFEST_READ_FAILED", 0) }
    let entries = read_manifest(path).map(sample => {
      (sample, audit_sample(root, sample, options.policy))
    })
    if args[0] == "summary" || options.html {
      let items = @lint.dataset_items(entries[:])
      print_dataset(items, options)
      return
    }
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
      if code == "BAD_SAMPLE_ID" && (args[0] == "scan" || args[0] == "manifest") {
        node_stderr(
          "Check the relative stem including subdirectories: nonempty, trimmed, at most 128 UTF-16 code units.",
        )
      }
      node_exit(2)
    }
  }
}
