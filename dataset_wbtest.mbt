///|
test "pairing uses the entire relative stem and never chooses between duplicates" {
  let images = ["z.jpg", "a/x.jpg", "a/x.png", "b/x.JPEG", "abc.png"]
  let masks = ["b/x_mask.PNG", "c.png", "a/x.png", "a/x_mask.png"]
  let groups = pair_files(images[:], masks[:], mask_suffix="_mask")
  assert_eq(groups.map(g => g.id).join(","), "a/x,abc,b/x,c,z")
  assert_eq(groups[0].issues().join(","), "DUPLICATE_IMAGE,DUPLICATE_MASK")
  assert_eq(groups[1].issues()[0], "MISSING_MASK")
  assert_true(groups[2].issues().is_empty())
  assert_eq(groups[3].issues()[0], "ORPHAN_MASK")
  assert_eq(groups[4].issues()[0], "MISSING_MASK")
}

///|
test "batch accounting uses 64-bit totals and excludes unavailable pixels" {
  let policy = LabelPolicy::parse("0,1")
  let sample : Sample = {
    id: "s",
    path: "s.png",
    width: 4096,
    height: 4096,
    line: 2,
  }
  let mask : MaskReport = {
    width: Some(4096),
    height: Some(4096),
    classes: [{ label: 0, pixels: 16777216, }],
    unknown_pixels: 0,
    ignored_pixels: 0,
    first_unknown: None,
    issues: [],
  }
  let rows = Array::make(256, (sample, mask))
  rows.push((sample, MaskReport::unavailable("INVALID_PNG")))
  let items = dataset_items(rows[:])
  let stats = summarize(items[:], policy)
  assert_eq(stats.pixels, 4294967296L)
  assert_eq(stats.classes[0].pixels, stats.pixels)
  assert_eq(stats.classes[1].samples, 0)
  assert_eq(stats.decoded, 256)
  assert_eq(stats.needs_review, 1)
  assert_true(stats.to_json().stringify().contains("4294967296"))
}

///|
test "HTML escapes external names and handles zero measured pixels" {
  let sample : Sample = {
    id: "<b>&\"'",
    path: "s.png",
    width: 1,
    height: 1,
    line: 2,
  }
  let rows = [(sample, MaskReport::unavailable("<script>"))]
  let items = dataset_items(rows[:])
  let stats = summarize(items[:], LabelPolicy::parse("0"))
  let html = dataset_html(items[:], stats)
  assert_true(html.contains("&lt;b&gt;&amp;&quot;&#39;"))
  assert_false(html.contains("<script>"))
  assert_false(html.contains("NaN"))
  assert_eq(stats.pixels, 0L)
}

///|
test "stored JPEG geometry skips metadata and rejects truncated marker lengths" {
  let jpeg = b"\xff\xd8\xff\xe1\x00\x04\xff\xc0\xff\xc2\x00\x0b\x08\x00\x05\x00\x0a\x01\x01\x11\x00"
  let (w, h) = image_size(jpeg[:])
  assert_eq(w, 10)
  assert_eq(h, 5)
  for i = 0; i < jpeg.length(); i = i + 1 {
    let rejected = try {
      ignore(image_size(jpeg[:i]))
      false
    } catch {
      _ => true
    }
    assert_true(rejected)
  }
  let (pw, ph) = image_size(small_indexed[:])
  assert_eq(pw, 2)
  assert_eq(ph, 1)
}

///|
test "missing hashes are unknown and partial coverage does not imply clean files" {
  let sample : Sample = {
    id: "a",
    path: "a.png",
    width: 1,
    height: 1,
    line: 2,
  }
  let rows = [(sample, MaskReport::unavailable("MASK_READ_FAILED"))]
  let items = dataset_items(rows[:])
  let policy = LabelPolicy::parse("0,1")
  let listed = summarize(items[:], policy)
  assert_eq(listed.duplicate_check(), "not_checked")
  assert_true(listed.to_json().stringify().contains("\"repeated_images\":null"))
  assert_true(dataset_html(items[:], listed).contains("重复掩膜 未检查"))
  let partial = summarize(items[:], policy, images_checked=1)
  assert_eq(partial.duplicate_check(), "partial")
  let text = partial.to_json().stringify()
  assert_true(text.contains("\"repeated_images\":0"))
  assert_true(text.contains("\"repeated_masks\":null"))
}

///|
test "repair rows preserve all ambiguous paths and remain a single row" {
  let group : FileGroup = {
    id: "=external",
    images: ["a,b.png", "dir/a\u2028b.jpg"],
    masks: [],
  }
  let items : Array[DatasetItem] = [
    {
      files: group,
      line: None,
      expected: None,
      mask: MaskReport::unavailable("MISSING_MASK"),
      duplicate_image_of: Some("+ref"),
      duplicate_mask_of: None,
    },
  ]
  let tsv = dataset_repair_tsv(items[:])
  let rows = tsv.split("\n").collect()
  assert_eq(rows.length(), 2)
  let cells = rows[1].split("\t").collect()
  assert_eq(cells.length(), 15)
  assert_eq(cells[0].to_owned(), "'=external")
  assert_eq(cells[11].to_owned(), "[\"a,b.png\",\"dir/a\\u2028b.jpg\"]")
  assert_eq(cells[12].to_owned(), "[]")
  assert_eq(cells[13].to_owned(), "'+ref")
}

///|
test "pairing and parsing enforce the same UTF-16 length for a nested ID" {
  let base = "层/" + "x".repeat(124) + "😀"
  for id in [base, base + "x"] {
    let paths = [id + ".png"]
    let accepted = try {
      ignore(pair_files(paths[:], paths[:]))
      true
    } catch {
      e => {
        assert_eq(e.code(), "BAD_SAMPLE_ID")
        false
      }
    }
    let parsed = try {
      ignore(
        parse_manifest(
          "sample_id\tmask_path\twidth\theight\n\{id}\t\{id}.png\t1\t1\n",
        ),
      )
      true
    } catch {
      e => {
        assert_eq(e.code(), "BAD_SAMPLE_ID")
        false
      }
    }
    assert_eq(accepted, parsed)
    assert_eq(accepted, id == base)
  }
}
