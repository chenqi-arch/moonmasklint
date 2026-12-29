///|
/// A dataset item can describe a pairing failure without inventing geometry.
pub(all) struct DatasetItem {
  files : FileGroup
  line : Int32?
  expected : (Int32, Int32)?
  mask : MaskReport
  duplicate_image_of : String?
  duplicate_mask_of : String?
}

///|
pub fn dataset_items(
  entries : ArrayView[(Sample, MaskReport)],
) -> Array[DatasetItem] {
  let items = []
  for entry in entries {
    let (sample, mask) = entry
    items.push({
      files: { id: sample.id, images: [], masks: [sample.path], },
      expected: Some((sample.width, sample.height)),
      line: Some(sample.line),
      mask,
      duplicate_image_of: None,
      duplicate_mask_of: None,
    })
  }
  items
}

///|
pub(all) struct ClassTotal {
  label : Int32
  pixels : Int64
  samples : Int32
}

///|
pub(all) struct DatasetStats {
  samples : Int32
  decoded : Int32
  needs_review : Int32
  pixels : Int64
  ignored : Int64
  unknown : Int64
  classes : Array[ClassTotal]
  issues : Map[String, Int32]
  images_checked : Int32
  masks_checked : Int32
  repeated_images : Int32
  repeated_masks : Int32
}

///|
/// Count all decoded masks, including those needing review. Each class occurs
/// at most once per audit_mask result. Never average per-image percentages.
/// Pass the number of hashed images and masks, including repeats, for
/// directory scans. With no hashes, repeated counts are null in JSON.
pub fn summarize(
  items : ArrayView[DatasetItem],
  policy : LabelPolicy,
  images_checked~ : Int32 = 0,
  masks_checked~ : Int32 = 0,
) -> DatasetStats {
  let counts = FixedArray::make(256, 0L)
  let presence = FixedArray::make(256, 0)
  let issues : Map[String, Int32] = Map([])
  let mut decoded = 0
  let mut flagged = 0
  let mut pixels = 0L
  let mut ignored = 0L
  let mut unknown = 0L
  let mut repeated_images = 0
  let mut repeated_masks = 0
  for item in items {
    let report = item.mask
    if item.duplicate_image_of is Some(_) {
      repeated_images += 1
    }
    if item.duplicate_mask_of is Some(_) {
      repeated_masks += 1
    }
    if !report.passed() {
      flagged += 1
    }
    for issue in report.issues {
      issues[issue] = issues.get_or_default(issue, 0) + 1
    }
    if report.width is Some(w) && report.height is Some(h) {
      decoded += 1
      pixels += w.to_int64() * h.to_int64()
      ignored += report.ignored_pixels.to_int64()
      unknown += report.unknown_pixels.to_int64()
      for class_count in report.classes {
        let label = class_count.label
        if label >= 0 && label < 256 {
          counts[label] += class_count.pixels.to_int64()
          presence[label] += 1
        }
      }
    }
  }
  let classes = []
  for label, count in counts {
    if policy.is_class(label.to_byte()) || count > 0L {
      classes.push({ label, pixels: count, samples: presence[label], })
    }
  }
  {
    samples: items.length(),
    decoded,
    needs_review: flagged,
    pixels,
    ignored,
    unknown,
    classes,
    issues,
    images_checked,
    masks_checked,
    repeated_images,
    repeated_masks,
  }
}

///|
fn fraction(n : Int64, d : Int64) -> Double {
  if d == 0L {
    0.0
  } else {
    n.to_double() / d.to_double()
  }
}

///|
fn DatasetStats::duplicate_check(self : DatasetStats) -> String {
  if self.images_checked == 0 && self.masks_checked == 0 {
    "not_checked"
  } else if self.images_checked == self.samples &&
    self.masks_checked == self.samples {
    "complete"
  } else {
    "partial"
  }
}

///|
fn measured_duplicates(checked : Int32, repeated : Int32) -> Json {
  if checked == 0 {
    Json::null()
  } else {
    @json.to_json(repeated)
  }
}

///|
pub fn DatasetStats::to_json(self : DatasetStats) -> Json {
  let classes : Array[Json] = self.classes.map(c => {
    "label": @json.to_json(c.label),
    "pixels": Json::number(c.pixels.to_double()),
    "samples": @json.to_json(c.samples),
    "pixel_fraction": Json::number(fraction(c.pixels, self.pixels)),
  })
  {
    "samples": @json.to_json(self.samples),
    "decoded": @json.to_json(self.decoded),
    "needs_review": @json.to_json(self.needs_review),
    "review_fraction": Json::number(
      fraction(self.needs_review.to_int64(), self.samples.to_int64()),
    ),
    "pixels": Json::number(self.pixels.to_double()),
    "unknown_pixels": Json::number(self.unknown.to_double()),
    "ignored_pixels": Json::number(self.ignored.to_double()),
    "classes": Json::array(classes),
    "issues": @json.to_json(self.issues),
    "duplicate_check": Json::string(self.duplicate_check()),
    "images_checked": @json.to_json(self.images_checked),
    "masks_checked": @json.to_json(self.masks_checked),
    "repeated_images": measured_duplicates(
      self.images_checked,
      self.repeated_images,
    ),
    "repeated_masks": measured_duplicates(
      self.masks_checked,
      self.repeated_masks,
    ),
  }
}

///|
pub fn dataset_json(
  items : ArrayView[DatasetItem],
  stats : DatasetStats,
) -> Json {
  let rows : Array[Json] = []
  for item in items {
    let expected : Json = match item.expected {
      Some((w, h)) => { "width": @json.to_json(w), "height": @json.to_json(h) }
      None => Json::null()
    }
    rows.push({
      "sample_id": Json::string(item.files.id),
      "images": @json.to_json(item.files.images),
      "masks": @json.to_json(item.files.masks),
      "expected": expected,
      "manifest_line": optional_int(item.line),
      "duplicate_image_of": optional_id(item.duplicate_image_of),
      "duplicate_mask_of": optional_id(item.duplicate_mask_of),
      "mask": item.mask.to_json(),
    })
  }
  {
    "schema": Json::string("moonmasklint.dataset.v2"),
    "status": Json::string(
      if stats.needs_review == 0 {
        "PASS"
      } else {
        "REVIEW"
      },
    ),
    "summary": stats.to_json(),
    "results": Json::array(rows),
  }
}

///|
fn optional_id(id : String?) -> Json {
  match id {
    None => Json::null()
    Some(value) => Json::string(value)
  }
}
