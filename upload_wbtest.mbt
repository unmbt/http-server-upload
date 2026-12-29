///|
test "config precedence: CLI overrides positional and env" {
  let env : Map[String, String] = {
    "PORT": "9000",
    "UPLOAD_DIR": "/env/uploads",
    "TOKEN": "env-secret",
    "MAX_FILE_SIZE": "50",
  }
  let args = [
    "./positional-dir", "--port=9090", "--upload-dir=/cli/uploads", "--token", "cli=secret=123",
    "--enable-folder-creation",
  ]
  let outcome = parse_config(args, env, "/work")
  guard outcome is Run(cfg) else { fail("expected Run outcome") }
  assert_eq(cfg.port, 9090)
  assert_eq(cfg.upload_dir, "/cli/uploads")
  assert_eq(cfg.upload_tmp_dir, "/cli/uploads")
  assert_eq(cfg.token, Some("cli=secret=123"))
  assert_eq(cfg.max_file_size, 50L * 1024L * 1024L)
  assert_eq(cfg.enable_folder_creation, true)
  assert_eq(cfg.disable_auto_port, false)
}

///|
test "config aliases, negation, help, version, and numeric token" {
  let env : Map[String, String] = {
    "ENABLE_FOLDER_CREATION": "true",
    "DISABLE_AUTO_PORT": "1",
  }
  let outcome = parse_config(
    [
      "-p", "8081", "--dir", "./uploads", "--tmp-dir", "./tmp", "--max-size", "128",
      "--token", "001234", "--no-enable-folder-creation", "--no-disable-auto-port",
    ],
    env,
    "/work",
  )
  guard outcome is Run(cfg) else { fail("expected Run outcome") }
  assert_eq(cfg.port, 8081)
  assert_eq(cfg.upload_dir, "/work/uploads")
  assert_eq(cfg.upload_tmp_dir, "/work/tmp")
  assert_eq(cfg.max_file_size, 128L * 1024L * 1024L)
  assert_eq(cfg.token, Some("001234"))
  assert_eq(cfg.enable_folder_creation, false)
  assert_eq(cfg.disable_auto_port, false)

  guard parse_config(["-V"], Map([]), "/work") is Version(ver) else {
    fail("expected Version outcome")
  }
  assert_eq(ver, VERSION)

  guard parse_config(["--help"], Map([]), "/work") is Help(help) else {
    fail("expected Help outcome")
  }
  assert_true(help.contains("http-server-upload"))
  assert_true(help.contains("--upload-dir"))
}

///|
test "utc timestamp formatting" {
  assert_eq(format_utc_timestamp_ms(0UL), "Thu, 01 Jan 1970 00:00:00 GMT")
  assert_eq(
    format_utc_timestamp_ms(1700000000000UL),
    "Tue, 14 Nov 2023 22:13:20 GMT",
  )
  assert_eq(
    format_utc_timestamp_ms(1709164800000UL),
    "Thu, 29 Feb 2024 00:00:00 GMT",
  )
}

///|
test "path security: POSIX & Windows filename sanitization and jail boundary" {
  assert_eq(sanitize_filename("../parent.txt"), Some("parent.txt"))
  assert_eq(sanitize_filename("sub/sub.txt"), Some("sub.txt"))
  assert_eq(
    sanitize_filename("C:\\Users\\evil\\payload.bin"),
    Some("payload.bin"),
  )
  assert_eq(sanitize_filename(".."), None)
  assert_eq(sanitize_filename(""), None)

  let root = "/srv/uploads"
  let inside_dir = resolve_lexical_path(root, "team_a/2026")
  assert_eq(inside_dir, "/srv/uploads/team_a/2026")
  assert_true(is_subpath_of(root, inside_dir, allow_equal=true))
  assert_true(!is_subpath_of(root, root, allow_equal=false))

  let escaped = resolve_lexical_path(root, "../../etc/passwd")
  assert_eq(escaped, "/etc/passwd")
  assert_true(!is_subpath_of(root, escaped, allow_equal=true))

  let sibling_prefix = "/srv/uploads_other/file.txt"
  assert_true(!is_subpath_of(root, sibling_prefix, allow_equal=false))

  let win_root = "D:\\project\\uploads"
  let win_sub = resolve_lexical_path(win_root, "sub\\nested")
  assert_eq(win_sub, "D:/project/uploads/sub/nested")
  assert_true(is_subpath_of("d:/project/uploads", win_sub, allow_equal=true))
}

///|
test "multipart boundary extraction and header parsing" {
  let b1 = extract_boundary(
    "multipart/form-data; boundary=------------------------d74496d66958873e",
  )
  assert_eq(b1, "------------------------d74496d66958873e")

  let b2 = extract_boundary(
    "Multipart/Form-Data; charset=utf-8; boundary=\"---moonbit-bound-42\"",
  )
  assert_eq(b2, "---moonbit-bound-42")

  let hdr = parse_part_headers(
    "Content-Disposition: form-data; name=\"uploads\"; filename=\"../semi;colon.bin\"\r\nContent-Type: application/octet-stream",
  )
  assert_eq(hdr.name, "uploads")
  assert_eq(hdr.filename, Some("../semi;colon.bin"))
  assert_eq(hdr.content_type, "application/octet-stream")
}

///|
async test "streaming multipart parser writes temp files and cleans up" {
  let tmp_dir = "_build/test_multipart_tmp"
  if !@fs.exists(tmp_dir) {
    @fs.mkdir(tmp_dir, permission=0o755, recursive=true)
  }
  let fixture_path = "\{tmp_dir}/raw_body.bin"
  let boundary = "----MoonBitBoundary7MA4YWxkTrZu0gW"
  let raw_body = "--" +
    boundary +
    "\r\n" +
    "Content-Disposition: form-data; name=\"token\"\r\n\r\n" +
    "secret-123\r\n" +
    "--" +
    boundary +
    "\r\n" +
    "Content-Disposition: form-data; name=\"path\"\r\n\r\n" +
    "docs/2026\r\n" +
    "--" +
    boundary +
    "\r\n" +
    "Content-Disposition: form-data; name=\"uploads\"; filename=\"../hello.txt\"\r\n" +
    "Content-Type: text/plain\r\n\r\n" +
    "Hello MoonBit!\r\n" +
    "--" +
    boundary +
    "--\r\n"

  @fs.write_binary(
    fixture_path,
    @utf8.encode(raw_body),
    create_mode=CreateOrTruncate,
  )
  let reader = @fs.open(fixture_path, mode=ReadOnly)
  let parsed = parse_multipart_stream(
    reader,
    "multipart/form-data; boundary=\{boundary}",
    tmp_dir,
    1024L * 1024L,
  )
  reader.close()

  assert_eq(parsed.first_field("token"), Some("secret-123"))
  assert_eq(parsed.first_field("path"), Some("docs/2026"))
  let uploaded = parsed.files_for("uploads")
  assert_eq(uploaded.length(), 1)
  assert_eq(uploaded[0].original_filename, "../hello.txt")
  let saved_text = @fs.read_text(uploaded[0].temp_filepath)
  assert_eq(saved_text, "Hello MoonBit!")

  cleanup_temp_files(parsed.all_temp_files)
  @fs.remove(tmp_dir, recursive=true)
}
