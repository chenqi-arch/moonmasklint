///|
fn print_dataset(
  items : Array[@lint.DatasetItem],
  options : Options,
  images_checked~ : Int32 = 0,
  masks_checked~ : Int32 = 0,
) -> Unit {
  let stats = @lint.summarize(
    items[:],
    options.policy,
    images_checked~,
    masks_checked~,
  )
  if options.repairs {
    println(@lint.dataset_repair_tsv(items[:]))
  } else if options.html {
    println(@lint.dataset_html(items[:], stats))
  } else {
    println(@lint.dataset_json(items[:], stats).stringify())
  }
  node_exit(if stats.needs_review == 0 { 0 } else { 1 })
}

///|
fn inventory(root : String, masks : Bool) -> Array[String] raise CliError {
  let paths = list_files(root, masks, @lint.MAX_SAMPLES)
  guard paths[0] == "" else { raise Config(paths[0], 0) }
  let result = []
  for i = 1; i < paths.length(); i = i + 1 {
    result.push(paths[i])
  }
  result
}

///|
fn remember(seen : Map[String, String], bytes : Bytes, id : String) -> String? {
  let key = file_digest(bytes)
  let first = seen.get(key)
  if first is None {
    seen[key] = id
  }
  first
}

///|
fn scan(
  images : String,
  masks : String,
  options : Options,
  manifest : Bool,
) -> Unit raise CliError {
  let source = node_root(images, true)
  let labels = node_root(masks, true)
  guard source.length() == 3 && labels.length() == 3 else {
    raise Config("DIRECTORY_READ_FAILED", 0)
  }
  guard !roots_overlap(source[0], labels[0]) else {
    raise Config("OVERLAPPING_ROOTS", 0)
  }
  let originals = inventory(source[0], false)
  let files = inventory(labels[0], true)
  let groups = @lint.pair_files(
    originals[:],
    files[:],
    mask_suffix=options.suffix,
  ) catch {
    error => raise Config(error.code(), error.line())
  }
  let items : Array[@lint.DatasetItem] = []
  let lines = ["sample_id\tmask_path\twidth\theight"]
  let mut images_checked = 0
  let mut masks_checked = 0
  let image_hashes = Map([])
  let mask_hashes = Map([])
  for index, group in groups {
    let issues = group.issues()
    let mut expected = None
    let mut duplicate_image_of = None
    let mut duplicate_mask_of = None
    if group.images.length() == 1 {
      let image = node_read(group.images[0], source, @lint.MAX_MASK_BYTES)
      match image[0][0].to_int() {
        0 => {
          expected = Some(@lint.image_size(image[1][:])) catch {
            error => {
              issues.push(error.code())
              None
            }
          }
          if !manifest {
            images_checked += 1
            duplicate_image_of = remember(image_hashes, image[1], group.id)
            if duplicate_image_of is Some(_) {
              issues.push("REPEATED_IMAGE")
            }
          }
        }
        2 => issues.push("IMAGE_LIMIT")
        4 => issues.push("IMAGE_INPUT_CHANGED")
        _ => issues.push("IMAGE_READ_FAILED")
      }
    }
    if manifest {
      guard issues.is_empty() && expected is Some((w, h)) else {
        raise Config(issues.join(","), index + 2)
      }
      lines.push("\{group.id}\t\{group.masks[0]}\t\{w}\t\{h}")
      continue
    }
    let mask = if expected is Some((w, h)) && group.masks.length() == 1 {
      let input = node_read(group.masks[0], labels, @lint.MAX_MASK_BYTES)
      if input[0][0].to_int() == 0 {
        masks_checked += 1
        duplicate_mask_of = remember(mask_hashes, input[1], group.id)
      }
      let report = read_report(input, w, h, options.policy)
      { ..report, issues: issues + report.issues, }
    } else {
      { ..@lint.MaskReport::unavailable("UNPAIRED"), issues, }
    }
    items.push({
      files: group,
      line: None,
      expected,
      mask,
      duplicate_image_of,
      duplicate_mask_of,
    })
  }
  if manifest {
    let text = lines.join("\n")
    // Include println's final LF when checking the public parser's byte budget.
    ignore(@lint.parse_manifest(text + "\n")) catch {
      error => raise Config(error.code(), error.line())
    }
    println(text)
  } else {
    print_dataset(items, options, images_checked~, masks_checked~)
  }
}
