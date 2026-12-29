///|
#derive(Eq)
pub(all) suberror ConfigError {
  InvalidPort(String)
  InvalidPathRegexp(String)
  CliError(String)
}

///|
pub impl Show for ConfigError with fn output(self, logger) {
  match self {
    InvalidPort(raw) =>
      logger.write_string("Invalid port number '\{raw}' (expected 1..65535)")
    InvalidPathRegexp(msg) =>
      logger.write_string("Invalid --path-regexp / PATH_REGEXP: \{msg}")
    CliError(msg) => logger.write_string(msg)
  }
}

///|
pub(all) struct ServerConfig {
  port : Int32
  disable_auto_port : Bool
  upload_dir : String
  upload_tmp_dir : String
  token : String?
  path_regexp_raw : String
  path_regexp : @regexp.Regexp
  max_file_size : Int64
  enable_folder_creation : Bool
  index_file : String?
}

///|
pub(all) enum ParseOutcome {
  Help(String)
  Version(String)
  Run(ServerConfig)
}

///|
pub const DEFAULT_PORT : Int32 = 8080

///|
pub const DEFAULT_MAX_FILE_SIZE_MB : Int32 = 200

///|
pub const DEFAULT_PATH_REGEXP : String = "^[a-zA-Z0-9/_-]*$"

///|
fn build_cli() -> @cac.CAC {
  let cli = @cac.new(name="http-server-upload")
  cli
  .command(
    "[uploadRootPath]",
    description="Zero-configuration command-line HTTP file upload server",
  )
  .option(
    "-p, --port <port>",
    "The port to listen on (env: PORT) [default: 8080]",
    option_type=String,
  )
  .option(
    "--dir, --upload-dir <dir>",
    "Upload destination directory; overrides uploadRootPath (env: UPLOAD_DIR)",
    option_type=String,
  )
  .option(
    "--tmp-dir, --upload-tmp-dir <dir>",
    "Temp directory for streaming uploads (env: UPLOAD_TMP_DIR)",
    option_type=String,
  )
  .option(
    "--max-size, --max-file-size <mb>",
    "Maximum allowed upload size in MiB (env: MAX_FILE_SIZE) [default: 200]",
    option_type=String,
  )
  .option(
    "--token <token>",
    "Optional token required on upload (env: TOKEN)",
    option_type=String,
  )
  .option(
    "--path-regexp <regexp>",
    "Regular expression to verify upload path (env: PATH_REGEXP)",
    option_type=String,
  )
  .option(
    "--disable-auto-port", "Disable automatic port increment if the port is unavailable (env: DISABLE_AUTO_PORT)",
  )
  .option(
    "--enable-folder-creation", "Automatically create missing target folders on upload (env: ENABLE_FOLDER_CREATION)",
  )
  .option(
    "--index-file <file>",
    "Use a custom HTML file as the index page (env: INDEX_FILE)",
    option_type=String,
  )
  .example("  $ http-server-upload")
  .example(
    "  $ http-server-upload --port 8080 --enable-folder-creation ./uploads",
  )
  .example("  $ http-server-upload --token my-secret --max-file-size 500")
  |> ignore
  cli
  .help(callback=fn(sections) {
    let out = sections.copy()
    out.push({
      title: Some("Environment Variables"),
      body: (
        #|  PORT, UPLOAD_DIR, UPLOAD_TMP_DIR, MAX_FILE_SIZE, TOKEN,
        #|  PATH_REGEXP, DISABLE_AUTO_PORT, ENABLE_FOLDER_CREATION, INDEX_FILE
        #|  CLI flags always take precedence over environment variables.
      ),
    })
    out
  })
  .version(VERSION, custom_flags="-V, --version")
  |> ignore
  cli
}

///|
pub fn help_text() -> String {
  let cli = build_cli()
  match (cli.parse(argv=["--help"], run=false) catch { _ => Help("") }) {
    Help(text) => text
    _ => ""
  }
}

///|
fn parse_env_bool(env : Map[String, String], key : String) -> Bool {
  match env.get(key) {
    Some(v) => {
      let trimmed = v.trim().to_owned().to_lower()
      trimmed != "" && trimmed != "0" && trimmed != "false"
    }
    None => false
  }
}

///|
fn non_empty_env(env : Map[String, String], key : String) -> String? {
  match env.get(key) {
    Some(v) => if v == "" { None } else { Some(v) }
    None => None
  }
}

///|
fn parse_port_value(raw : String) -> Int32 raise ConfigError {
  let trimmed = raw.trim().to_owned()
  let parsed = @string.parse_int(trimmed) catch { _ => raise InvalidPort(raw) }
  if parsed < 1 || parsed > 65535 {
    raise InvalidPort(raw)
  }
  parsed
}

///|
fn parse_max_size_bytes(raw : String) -> Int64 {
  let trimmed = raw.trim().to_owned()
  let mb = @string.parse_int(trimmed) catch { _ => DEFAULT_MAX_FILE_SIZE_MB }
  let effective_mb = if mb <= 0 { DEFAULT_MAX_FILE_SIZE_MB } else { mb }
  effective_mb.to_int64() * 1024L * 1024L
}

///|
/// Strip optional JS regex literal slashes `/pattern/` while normalizing `[a-zA-Z0-9-_/]`
/// into unambiguous RE2 character class `[a-zA-Z0-9/_-]`.
pub fn normalize_regexp_pattern(raw : String) -> String {
  let mut pattern = raw
  if pattern.length() >= 2 && pattern.has_prefix("/") && pattern.has_suffix("/") {
    pattern = pattern[1:pattern.length() - 1].to_owned()
  }
  pattern.replace_all(old="[a-zA-Z0-9-_/]", new="[a-zA-Z0-9/_-]")
}

///|
/// Parse CLI arguments (powered by `unmbt/cac`) and environment variables following strict precedence:
/// CLI flags (`--upload-dir`) > positional `uploadRootPath` > Environment Variables > Defaults.
pub fn parse_config(
  cli_args : Array[String],
  env : Map[String, String],
  cwd : String,
) -> ParseOutcome raise ConfigError {
  let cli = build_cli()
  let outcome = cli.parse(argv=cli_args, run=false) catch {
    err => raise CliError("\{err}")
  }
  match outcome {
    Help(text) => Help(text)
    Version(_) => Version(VERSION)
    Matched(ctx) => {
      let port : Int32 = match ctx.string("port") {
        Some(raw) => parse_port_value(raw)
        None =>
          match non_empty_env(env, "PORT") {
            Some(raw) => parse_port_value(raw)
            None => DEFAULT_PORT
          }
      }

      let disable_auto_port : Bool = match ctx.get("disableAutoPort") {
        Some(True) => true
        Some(False) => false
        _ => parse_env_bool(env, "DISABLE_AUTO_PORT")
      }

      let upload_dir : String = match ctx.string("uploadDir") {
        Some(dir) => dir
        None =>
          match ctx.arg("uploadRootPath") {
            Some(pos_dir) => pos_dir
            None =>
              match non_empty_env(env, "UPLOAD_DIR") {
                Some(dir) => dir
                None => cwd
              }
          }
      }

      let custom_tmp_dir : String? = match ctx.string("uploadTmpDir") {
        Some(val) => if val == "" { None } else { Some(val) }
        None => non_empty_env(env, "UPLOAD_TMP_DIR")
      }

      let token : String? = match ctx.string("token") {
        Some(val) => if val == "" { None } else { Some(val) }
        None => non_empty_env(env, "TOKEN")
      }

      let path_regexp_raw : String = match ctx.string("pathRegexp") {
        Some(re) => re
        None =>
          match non_empty_env(env, "PATH_REGEXP") {
            Some(re) => re
            None => DEFAULT_PATH_REGEXP
          }
      }

      let max_file_size : Int64 = match ctx.string("maxFileSize") {
        Some(raw) => parse_max_size_bytes(raw)
        None =>
          match non_empty_env(env, "MAX_FILE_SIZE") {
            Some(raw) => parse_max_size_bytes(raw)
            None => DEFAULT_MAX_FILE_SIZE_MB.to_int64() * 1024L * 1024L
          }
      }

      let enable_folder_creation : Bool = match
        ctx.get("enableFolderCreation") {
        Some(True) => true
        Some(False) => false
        _ => parse_env_bool(env, "ENABLE_FOLDER_CREATION")
      }

      let index_file : String? = match ctx.string("indexFile") {
        Some(val) => if val == "" { None } else { Some(val) }
        None => non_empty_env(env, "INDEX_FILE")
      }

      let normalized_pattern = normalize_regexp_pattern(path_regexp_raw)
      let path_regexp = @regexp.compile(normalized_pattern) catch {
        err => raise InvalidPathRegexp("\{err}")
      }

      let resolved_upload_dir = resolve_lexical_path(cwd, upload_dir)
      let resolved_tmp_dir = match custom_tmp_dir {
        Some(tmp) => resolve_lexical_path(cwd, tmp)
        None => resolved_upload_dir
      }

      Run({
        port,
        disable_auto_port,
        upload_dir: resolved_upload_dir,
        upload_tmp_dir: resolved_tmp_dir,
        token,
        path_regexp_raw: normalized_pattern,
        path_regexp,
        max_file_size,
        enable_folder_creation,
        index_file,
      })
    }
  }
}
