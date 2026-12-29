///|
/// Convert all backslashes `\` to forward slashes `/` for uniform cross-platform path operations.
pub fn normalize_slashes(path : String) -> String {
  path.replace_all(old="\\", new="/")
}

///|
fn is_windows_drive_root(prefix : String) -> Bool {
  let chars = prefix.to_array()
  if chars.length() != 2 {
    return false
  }
  let c0 = chars[0]
  let c1 = chars[1]
  let is_alpha = (c0 >= 'a' && c0 <= 'z') || (c0 >= 'A' && c0 <= 'Z')
  is_alpha && c1 == ':'
}

///|
fn split_root_and_segments(norm_path : String) -> (String, Array[String]) {
  let mut root = ""
  let mut rest = norm_path
  if norm_path.length() >= 3 &&
    is_windows_drive_root(norm_path[:2].to_owned()) &&
    norm_path[2:3].to_owned() == "/" {
    root = norm_path[:2].to_owned().to_upper() + "/"
    rest = norm_path[3:].to_owned()
  } else if norm_path.length() == 2 && is_windows_drive_root(norm_path) {
    root = norm_path.to_upper() + "/"
    rest = ""
  } else if norm_path.has_prefix("/") {
    root = "/"
    rest = norm_path[1:].to_owned()
  }

  let stack : Array[String] = []
  for raw_seg in rest.split("/") {
    let seg = raw_seg.to_owned()
    if seg == "" || seg == "." {
      continue
    }
    if seg == ".." {
      if stack.length() > 0 && stack[stack.length() - 1] != ".." {
        let _ = stack.pop()
      } else if root == "" {
        stack.push("..")
      }
    } else {
      stack.push(seg)
    }
  }
  (root, stack)
}

///|
fn format_rooted_path(root : String, segments : Array[String]) -> String {
  if segments.length() == 0 {
    return if root == "" { "." } else { root }
  }
  let joined = segments.join("/")
  if root == "" {
    joined
  } else {
    root + joined
  }
}

///|
/// Lexically resolve `target` against `base_dir` (similar to Node's `path.resolve(base_dir, target)`),
/// collapsing `.` and `..` segments across both POSIX and Windows paths.
pub fn resolve_lexical_path(base_dir : String, target : String) -> String {
  let norm_target = normalize_slashes(target)
  let (t_root, t_segs) = split_root_and_segments(norm_target)
  if t_root != "" {
    return format_rooted_path(t_root, t_segs)
  }
  let norm_base = normalize_slashes(base_dir)
  let combined = if norm_base == "" || norm_base == "." {
    norm_target
  } else if norm_target == "" || norm_target == "." {
    norm_base
  } else if norm_base.has_suffix("/") {
    norm_base + norm_target
  } else {
    norm_base + "/" + norm_target
  }
  let (root, segs) = split_root_and_segments(combined)
  format_rooted_path(root, segs)
}

///|
pub fn join_normalized(base : String, child : String) -> String {
  let b = normalize_slashes(base)
  let c = normalize_slashes(child)
  if b.has_suffix("/") {
    b + c
  } else {
    b + "/" + c
  }
}

///|
fn canonical_compare_key(abs_path : String) -> String {
  let (root, segs) = split_root_and_segments(normalize_slashes(abs_path))
  format_rooted_path(root, segs)
}

///|
/// Verify that `candidate_abs` stays inside `upload_root_abs`.
/// - When `allow_equal=true` (directory check), `candidate == root` is permitted.
/// - When `allow_equal=false` (target file check, matching `newPath.startsWith(uploadDir + path.sep)`),
///   `candidate` must be strictly underneath `upload_root_abs`.
pub fn is_subpath_of(
  upload_root_abs : String,
  candidate_abs : String,
  allow_equal~ : Bool,
) -> Bool {
  let root_key = canonical_compare_key(upload_root_abs)
  let cand_key = canonical_compare_key(candidate_abs)
  if cand_key == root_key {
    return allow_equal
  }
  let prefix = if root_key.has_suffix("/") { root_key } else { root_key + "/" }
  cand_key.has_prefix(prefix)
}

///|
/// Strip all directory prefixes (`/` and `\`) from an uploaded `filename`,
/// rejecting empty names, `.`, `..`, and control characters (NUL/CR/LF).
pub fn sanitize_filename(raw_filename : String) -> String? {
  let norm = normalize_slashes(raw_filename)
  let base = match norm.rev_find("/") {
    Some(idx) => norm[idx + 1:].to_owned()
    None => norm
  }
  if base == "" || base == "." || base == ".." {
    return None
  }
  for ch in base {
    if ch == '\u{00}' || ch == '\r' || ch == '\n' {
      return None
    }
  }
  Some(base)
}

///|
/// Validate `path` form field against compiled `--path-regexp` / `PATH_REGEXP`.
pub fn validate_subpath_regexp(
  regexp : @regexp.Regexp,
  sub_path : String,
) -> Bool {
  regexp.execute(sub_path).matched()
}
