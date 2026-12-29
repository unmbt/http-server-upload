///|
#derive(Eq)
pub(all) suberror MultipartError {
  InvalidContentType(String)
  MissingBoundary
  HeaderTooLarge
  MalformedHeader(String)
  MaxFileSizeExceeded(Int64)
  UnexpectedEof
}

///|
pub impl Show for MultipartError with fn output(self, logger) {
  match self {
    InvalidContentType(ct) =>
      logger.write_string("Expected multipart/form-data, got '\{ct}'")
    MissingBoundary =>
      logger.write_string(
        "Missing multipart boundary parameter in Content-Type",
      )
    HeaderTooLarge =>
      logger.write_string("Multipart part header exceeds 16 KiB limit")
    MalformedHeader(msg) =>
      logger.write_string("Malformed multipart header: \{msg}")
    MaxFileSizeExceeded(limit) =>
      logger.write_string(
        "maxFileSize exceeded (\{limit} bytes maximum allowed)",
      )
    UnexpectedEof =>
      logger.write_string("Unexpected end of stream before closing boundary")
  }
}

///|
#derive(Eq, Debug)
pub(all) struct UploadedTempFile {
  field_name : String
  original_filename : String
  content_type : String
  temp_filepath : String
  size : Int64
}

///|
pub(all) struct ParsedForm {
  fields : Map[String, Array[String]]
  files : Map[String, Array[UploadedTempFile]]
  all_temp_files : Array[UploadedTempFile]
}

///|
pub fn ParsedForm::first_field(self : ParsedForm, name : String) -> String? {
  match self.fields.get(name) {
    Some(vals) => if vals.length() > 0 { Some(vals[0]) } else { None }
    None => None
  }
}

///|
pub fn ParsedForm::has_field(self : ParsedForm, name : String) -> Bool {
  match self.fields.get(name) {
    Some(vals) => vals.length() > 0
    None => false
  }
}

///|
pub fn ParsedForm::files_for(
  self : ParsedForm,
  name : String,
) -> Array[UploadedTempFile] {
  match self.files.get(name) {
    Some(list) => list
    None => []
  }
}

///|
/// Extract `boundary` token from `Content-Type: multipart/form-data; boundary=...`.
pub fn extract_boundary(content_type : String) -> String raise MultipartError {
  let lower = content_type.trim().to_owned().to_lower()
  if !lower.has_prefix("multipart/form-data") {
    raise InvalidContentType(content_type)
  }
  for raw_part in content_type.split(";") {
    let part = raw_part.trim().to_owned()
    match part.find("=") {
      Some(eq_idx) => {
        let k = part[:eq_idx].trim().to_owned().to_lower()
        if k == "boundary" {
          let mut v = part[eq_idx + 1:].trim().to_owned()
          if v.length() >= 2 && v.has_prefix("\"") && v.has_suffix("\"") {
            v = v[1:v.length() - 1].to_owned()
          }
          if v == "" {
            raise MissingBoundary
          }
          return v
        }
      }
      None => ()
    }
  }
  raise MissingBoundary
}

///|
priv struct PartHeader {
  name : String
  filename : String?
  content_type : String
}

///|
fn unquote_param(raw : String) -> String {
  let trimmed = raw.trim().to_owned()
  if trimmed.length() >= 2 &&
    trimmed.has_prefix("\"") &&
    trimmed.has_suffix("\"") {
    let inner = trimmed[1:trimmed.length() - 1].to_owned()
    inner.replace_all(old="\\\"", new="\"").replace_all(old="\\\\", new="\\")
  } else {
    trimmed
  }
}

///|
/// Split semicolon parameters while respecting quoted strings (e.g. `filename="a;b.txt"`).
fn split_header_params(line : String) -> Array[String] {
  let out : Array[String] = []
  let buf = StringBuilder()
  let mut in_quotes = false
  let mut escaped = false
  for ch in line {
    if escaped {
      buf.write_char(ch)
      escaped = false
      continue
    }
    if ch == '\\' && in_quotes {
      buf.write_char(ch)
      escaped = true
      continue
    }
    if ch == '"' {
      in_quotes = !in_quotes
      buf.write_char(ch)
      continue
    }
    if ch == ';' && !in_quotes {
      out.push(buf.to_string())
      buf.reset()
    } else {
      buf.write_char(ch)
    }
  }
  out.push(buf.to_string())
  out
}

///|
fn parse_part_headers(raw_headers : String) -> PartHeader raise MultipartError {
  let mut field_name : String? = None
  let mut filename : String? = None
  let mut content_type = ""

  for raw_line in raw_headers.split("\r\n") {
    let line = raw_line.trim().to_owned()
    if line == "" {
      continue
    }
    guard line.find(":") is Some(colon_idx) else { raise MalformedHeader(line) }
    let h_name = line[:colon_idx].trim().to_owned().to_lower()
    let h_val = line[colon_idx + 1:].trim().to_owned()
    if h_name == "content-disposition" {
      let params = split_header_params(h_val)
      for p in params {
        match p.find("=") {
          Some(eq_idx) => {
            let pk = p[:eq_idx].trim().to_owned().to_lower()
            let pv = unquote_param(p[eq_idx + 1:].to_owned())
            if pk == "name" {
              field_name = Some(pv)
            } else if pk == "filename" {
              filename = Some(pv)
            }
          }
          None => ()
        }
      }
    } else if h_name == "content-type" {
      content_type = h_val
    }
  }

  match field_name {
    Some(name) => { name, filename, content_type, }
    None => raise MalformedHeader("Missing name in Content-Disposition")
  }
}

///|
fn find_subslice(
  haystack : Array[Byte],
  haystack_len : Int32,
  needle : Bytes,
  start_offset : Int32,
) -> Int32? {
  let n_len = needle.length()
  if n_len == 0 {
    return Some(start_offset)
  }
  if haystack_len - start_offset < n_len {
    return None
  }
  let first = needle[0]
  let limit = haystack_len - n_len
  let mut i = start_offset
  while i <= limit {
    if haystack[i] == first {
      let mut matched = true
      let mut j = 1
      while j < n_len {
        if haystack[i + j] != needle[j] {
          matched = false
          break
        }
        j += 1
      }
      if matched {
        return Some(i)
      }
    }
    i += 1
  }
  None
}

///|
fn slice_to_immutable_bytes(
  src : Array[Byte],
  start : Int32,
  len : Int32,
) -> Bytes {
  if len <= 0 {
    return b""
  }
  let out = FixedArray::make(len, b'\x00')
  for i in 0..<len {
    out[i] = src[start + i]
  }
  out.unsafe_reinterpret_as_bytes()
}

///|
fn consume_prefix(window : Array[Byte], count : Int32) -> Unit {
  if count <= 0 {
    return
  }
  let rem = window.length() - count
  for i in 0..<rem {
    window[i] = window[count + i]
  }
  window.truncate(rem)
}

///|
const MAX_PART_HEADER_BYTES : Int32 = 16384

///|
const MAX_TEXT_FIELD_BYTES : Int32 = 65536

///|
let temp_seq_counter : Ref[Int32] = Ref(0)

///|
fn next_temp_filepath(tmp_dir : String) -> String {
  let seq = temp_seq_counter.val + 1
  temp_seq_counter.val = seq
  let ts = @env.now()
  join_normalized(tmp_dir, ".hsu_upload_\{ts}_\{seq}.part")
}

///|
pub async fn cleanup_temp_files(
  files : Array[UploadedTempFile],
) -> Unit nocancel {
  @async.protect_from_cancel(() => {
    for f in files {
      @fs.remove(f.temp_filepath) catch {
        err =>
          @stdio.stderr.text.write(
            "Error removing temporary file! \{f.temp_filepath} \{err}\n",
          ) catch {
            _ => ()
          }
      }
    }
  }) catch {
    _ => ()
  }
}

///|
async fn fill_window_until(
  reader : &@io.BinaryReader,
  window : Array[Byte],
  eof_reached : Ref[Bool],
  min_len : Int32,
) -> Unit {
  while window.length() < min_len && !eof_reached.val {
    match reader.read() {
      None => eof_reached.val = true
      Some(chunk) =>
        for i in 0..<chunk.length() {
          window.push(chunk[i])
        }
    }
  }
}

///|
/// Bounded-memory streaming `multipart/form-data` parser over `&@io.BinaryReader`.
/// Streams file parts directly into temporary files inside `tmp_dir` using a rolling window,
/// strictly enforces `max_file_size` on the fly, and guarantees temp file cleanup on any error.
pub async fn parse_multipart_stream(
  reader : &@io.BinaryReader,
  content_type : String,
  tmp_dir : String,
  max_file_size : Int64,
) -> ParsedForm {
  let boundary = extract_boundary(content_type)
  let open_delim = @utf8.encode("--" + boundary)
  let next_delim = @utf8.encode("\r\n--" + boundary)
  let header_sep = b"\r\n\r\n"

  let window : Array[Byte] = []
  let eof_reached : Ref[Bool] = Ref(false)

  let fields : Map[String, Array[String]] = Map([])
  let files : Map[String, Array[UploadedTempFile]] = Map([])
  let all_temp_files : Array[UploadedTempFile] = []
  let mut total_file_bytes : Int64 = 0L

  errdefer cleanup_temp_files(all_temp_files)

  // 1. Locate opening `--<boundary>`
  fill_window_until(reader, window, eof_reached, open_delim.length() + 4)
  let open_pos = match find_subslice(window, window.length(), open_delim, 0) {
    Some(p) => p
    None => raise UnexpectedEof
  }
  consume_prefix(window, open_pos + open_delim.length())
  fill_window_until(reader, window, eof_reached, 2)
  if window.length() < 2 {
    raise UnexpectedEof
  }
  // Empty multipart body `--<boundary>--`
  if window[0] == b'-' && window[1] == b'-' {
    return { fields, files, all_temp_files, }
  }
  if window[0] != b'\r' || window[1] != b'\n' {
    raise MalformedHeader("Expected CRLF after opening boundary")
  }
  consume_prefix(window, 2)

  // 2. Iterate over parts
  let mut finished = false
  while !finished {
    // Read part headers up to `\r\n\r\n`
    let mut hdr_end : Int32? = None
    while hdr_end is None {
      hdr_end = find_subslice(window, window.length(), header_sep, 0)
      if hdr_end is None {
        if window.length() > MAX_PART_HEADER_BYTES {
          raise HeaderTooLarge
        }
        if eof_reached.val {
          raise UnexpectedEof
        }
        let prev_len = window.length()
        fill_window_until(reader, window, eof_reached, prev_len + 1)
        if window.length() == prev_len {
          raise UnexpectedEof
        }
      }
    }
    let h_len = match hdr_end {
      Some(idx) => idx
      None => raise UnexpectedEof
    }
    let hdr_bytes = slice_to_immutable_bytes(window, 0, h_len)
    let hdr_str = @utf8.decode_lossy(hdr_bytes)
    let part_hdr = parse_part_headers(hdr_str)
    consume_prefix(window, h_len + 4)

    // Classify part matching formidable / http-server-upload semantics:
    // - `filename` present, non-empty, AND `Content-Type` present -> File upload
    // - `filename == Some("")` -> Empty browser `<input type="file">` (drain & ignore)
    // - No `filename` OR missing `Content-Type` -> Text field (triggers helpful hint if name=="uploads")
    let is_empty_file_input = match part_hdr.filename {
      Some(fname) => fname == ""
      None => false
    }
    let is_file_upload = match part_hdr.filename {
      Some(fname) => fname != "" && part_hdr.content_type != ""
      None => false
    }

    if is_file_upload {
      let orig_name = match part_hdr.filename {
        Some(n) => n
        None => ""
      }
      let temp_path = next_temp_filepath(tmp_dir)
      let out_file = @fs.create(temp_path, permission=0o600)
      let mut part_bytes : Int64 = 0L
      let mut part_closed = false
      errdefer {
        if !part_closed {
          out_file.close()
        }
        @fs.remove(temp_path) catch {
          _ => ()
        }
      }

      let keep_tail = next_delim.length() + 4
      let mut part_done = false
      while !part_done {
        match find_subslice(window, window.length(), next_delim, 0) {
          Some(pos) => {
            fill_window_until(
              reader,
              window,
              eof_reached,
              pos + next_delim.length() + 2,
            )
            if window.length() < pos + next_delim.length() + 2 {
              raise UnexpectedEof
            }
            let t0 = window[pos + next_delim.length()]
            let t1 = window[pos + next_delim.length() + 1]
            if (t0 == b'\r' && t1 == b'\n') || (t0 == b'-' && t1 == b'-') {
              total_file_bytes += pos.to_int64()
              part_bytes += pos.to_int64()
              if total_file_bytes > max_file_size {
                raise MaxFileSizeExceeded(max_file_size)
              }
              if pos > 0 {
                let chunk = slice_to_immutable_bytes(window, 0, pos)
                out_file.write(chunk)
              }
              out_file.close()
              part_closed = true
              let uploaded = UploadedTempFile::{
                field_name: part_hdr.name,
                original_filename: orig_name,
                content_type: part_hdr.content_type,
                temp_filepath: temp_path,
                size: part_bytes,
              }
              all_temp_files.push(uploaded)
              match files.get(part_hdr.name) {
                Some(arr) => arr.push(uploaded)
                None => files[part_hdr.name] = [uploaded]
              }
              consume_prefix(window, pos + next_delim.length() + 2)
              if t0 == b'-' && t1 == b'-' {
                finished = true
              }
              part_done = true
            } else {
              let flush_len = pos + 1
              total_file_bytes += flush_len.to_int64()
              part_bytes += flush_len.to_int64()
              if total_file_bytes > max_file_size {
                raise MaxFileSizeExceeded(max_file_size)
              }
              let chunk = slice_to_immutable_bytes(window, 0, flush_len)
              out_file.write(chunk)
              consume_prefix(window, flush_len)
            }
          }
          None => {
            if window.length() > keep_tail {
              let flush_len = window.length() - keep_tail
              total_file_bytes += flush_len.to_int64()
              part_bytes += flush_len.to_int64()
              if total_file_bytes > max_file_size {
                raise MaxFileSizeExceeded(max_file_size)
              }
              let chunk = slice_to_immutable_bytes(window, 0, flush_len)
              out_file.write(chunk)
              consume_prefix(window, flush_len)
            }
            if eof_reached.val {
              raise UnexpectedEof
            }
            let prev = window.length()
            fill_window_until(reader, window, eof_reached, prev + 1)
            if window.length() == prev && eof_reached.val {
              if find_subslice(window, window.length(), next_delim, 0) is None {
                raise UnexpectedEof
              }
            }
          }
        }
      }
    } else {
      let field_buf = Buffer()
      let mut field_len = 0
      let keep_tail = next_delim.length() + 4
      let mut part_done = false
      while !part_done {
        match find_subslice(window, window.length(), next_delim, 0) {
          Some(pos) => {
            fill_window_until(
              reader,
              window,
              eof_reached,
              pos + next_delim.length() + 2,
            )
            if window.length() < pos + next_delim.length() + 2 {
              raise UnexpectedEof
            }
            let t0 = window[pos + next_delim.length()]
            let t1 = window[pos + next_delim.length() + 1]
            if (t0 == b'\r' && t1 == b'\n') || (t0 == b'-' && t1 == b'-') {
              if !is_empty_file_input && pos > 0 {
                field_len += pos
                if field_len > MAX_TEXT_FIELD_BYTES {
                  raise MaxFileSizeExceeded(max_file_size)
                }
                let chunk = slice_to_immutable_bytes(window, 0, pos)
                field_buf.write_bytesview(chunk)
              }
              if !is_empty_file_input {
                let val_str = @utf8.decode_lossy(field_buf.to_bytes())
                match fields.get(part_hdr.name) {
                  Some(arr) => arr.push(val_str)
                  None => fields[part_hdr.name] = [val_str]
                }
              }
              consume_prefix(window, pos + next_delim.length() + 2)
              if t0 == b'-' && t1 == b'-' {
                finished = true
              }
              part_done = true
            } else {
              let flush_len = pos + 1
              if !is_empty_file_input {
                field_len += flush_len
                if field_len > MAX_TEXT_FIELD_BYTES {
                  raise MaxFileSizeExceeded(max_file_size)
                }
                let chunk = slice_to_immutable_bytes(window, 0, flush_len)
                field_buf.write_bytesview(chunk)
              }
              consume_prefix(window, flush_len)
            }
          }
          None => {
            if window.length() > keep_tail {
              let flush_len = window.length() - keep_tail
              if !is_empty_file_input {
                field_len += flush_len
                if field_len > MAX_TEXT_FIELD_BYTES {
                  raise MaxFileSizeExceeded(max_file_size)
                }
                let chunk = slice_to_immutable_bytes(window, 0, flush_len)
                field_buf.write_bytesview(chunk)
              }
              consume_prefix(window, flush_len)
            }
            if eof_reached.val {
              raise UnexpectedEof
            }
            let prev = window.length()
            fill_window_until(reader, window, eof_reached, prev + 1)
            if window.length() == prev && eof_reached.val {
              if find_subslice(window, window.length(), next_delim, 0) is None {
                raise UnexpectedEof
              }
            }
          }
        }
      }
    }
  }

  { fields, files, all_temp_files, }
}
