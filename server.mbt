///|
fn strip_query_string(raw_path : String) -> String {
  match raw_path.find("?") {
    Some(idx) => raw_path[:idx].to_owned()
    None => raw_path
  }
}

///|
async fn send_text_response(
  conn : @http.ServerConnection,
  code : Int32,
  reason : String,
  content_type : String,
  body_text : String,
) -> Unit {
  conn.send_response(
    code,
    reason,
    extra_headers=Map([(CaseInsensitiveString("Content-Type"), content_type)]),
  )
  conn.text.write(body_text)
  conn.end_response()
}

///|
/// Move temporary file to `dst_path`, falling back to streaming copy + unlink when
/// `UPLOAD_TMP_DIR` and `UPLOAD_DIR` reside on different filesystems (`EXDEV`).
async fn move_file_replace(src_path : String, dst_path : String) -> Unit {
  @fs.rename(src_path, dst_path, replace=true) catch {
    _ => {
      let reader = @fs.open(src_path, mode=ReadOnly)
      defer reader.close()
      let writer = @fs.create(dst_path, allow_existing=true, permission=0o644)
      defer writer.close()
      writer.write_reader(reader)
      @fs.remove(src_path)
    }
  }
}

///|
/// Bind HTTP server on `[::]:port` (dual-stack IPv4+IPv6, falling back to `0.0.0.0:port`),
/// automatically incrementing `port` when occupied unless `disable_auto_port` is enabled.
async fn bind_server_with_auto_port(
  initial_port : Int32,
  disable_auto_port : Bool,
) -> (@http.Server, Int32) {
  let mut candidate = initial_port
  for ;; {
    let dual_res : Result[@http.Server, Error] = try {
      let addr = @socket.Addr::parse("[::]:\{candidate}")
      Ok(Server(addr, dual_stack=true, reuse_addr=true))
    } catch {
      err => Err(err)
    }
    match dual_res {
      Ok(srv) => return (srv, candidate)
      Err(_) => {
        let ipv4_res : Result[@http.Server, Error] = try {
          let addr4 = @socket.Addr::parse("0.0.0.0:\{candidate}")
          Ok(Server(addr4, reuse_addr=true))
        } catch {
          err => Err(err)
        }
        match ipv4_res {
          Ok(srv) => return (srv, candidate)
          Err(err) =>
            if !disable_auto_port && candidate < 65535 {
              candidate += 1
              continue
            } else {
              raise err
            }
        }
      }
    }
  }
}

///|
async fn handle_upload_post(
  request : @http.RequestHeader,
  conn : @http.ServerConnection,
  config : ServerConfig,
  upload_root_real : String,
  tmp_root_real : String,
) -> Unit {
  let content_type = match
    request.headers.get(CaseInsensitiveString("content-type")) {
    Some(ct) => ct
    None => ""
  }

  let form = parse_multipart_stream(
    conn,
    content_type,
    tmp_root_real,
    config.max_file_size,
  ) catch {
    err => {
      @stdio.stdout.text.write(
        "\{utc_now_string()} - Error parsing form data: \{err}\n",
      ) catch {
        _ => ()
      }
      send_text_response(
        conn,
        400,
        "Bad Request",
        "text/plain; charset=utf-8",
        "Error parsing form data! \{err}",
      )
      return
    }
  }

  // 1. Optional token authentication
  match config.token {
    Some(expected_token) =>
      if form.first_field("token") != Some(expected_token) {
        cleanup_temp_files(form.all_temp_files)
        send_text_response(
          conn, 401, "Unauthorized", "text/plain; charset=utf-8", "Wrong token!",
        )
        return
      }
    None => ()
  }

  // 2. Check uploaded files under `uploads`
  let uploaded_list = form.files_for("uploads")
  if uploaded_list.length() == 0 {
    cleanup_temp_files(form.all_temp_files)
    let msg = if form.has_field("uploads") {
      "No files uploaded! A field called \"uploads\" is preset but there was probably missing the \"Content-Type\" for it. Check the docs how to solve this."
    } else {
      "No files uploaded!"
    }
    send_text_response(
      conn, 400, "Bad Request", "text/plain; charset=utf-8", msg,
    )
    return
  }

  // 3. Validate optional `path` field (regex + lexical jail check BEFORE mkdir)
  let mut target_dir = upload_root_real
  match form.first_field("path") {
    Some(sub_path) =>
      if sub_path != "" {
        if !validate_subpath_regexp(config.path_regexp, sub_path) {
          cleanup_temp_files(form.all_temp_files)
          send_text_response(
            conn, 400, "Bad Request", "text/plain; charset=utf-8", "Invalid path!",
          )
          return
        }
        let candidate_dir = resolve_lexical_path(upload_root_real, sub_path)
        if !is_subpath_of(upload_root_real, candidate_dir, allow_equal=true) {
          cleanup_temp_files(form.all_temp_files)
          send_text_response(
            conn, 400, "Bad Request", "text/plain; charset=utf-8", "Invalid path!",
          )
          return
        }
        target_dir = candidate_dir
      }
    None => ()
  }

  // 4. Verify target directory existence or create recursively if enabled
  let dir_exists = @fs.exists(target_dir)
  if !dir_exists {
    if config.enable_folder_creation {
      @stdio.stdout.text.write(
        "Target path \{target_dir} does not exist, creating it\n",
      ) catch {
        _ => ()
      }
      @fs.mkdir(target_dir, permission=0o755, recursive=true) catch {
        err => {
          @stdio.stderr.text.write("Error creating target path! \{err}\n") catch {
            _ => ()
          }
          cleanup_temp_files(form.all_temp_files)
          send_text_response(
            conn,
            500,
            "Internal Server Error",
            "text/plain; charset=utf-8",
            "Error creating target path! \{err}",
          )
          return
        }
      }
    } else {
      cleanup_temp_files(form.all_temp_files)
      send_text_response(
        conn, 400, "Bad Request", "text/plain; charset=utf-8", "Path does not exist!",
      )
      return
    }
  } else {
    let kind = @fs.kind(target_dir) catch { _ => Unknown }
    if !(kind is Directory) {
      cleanup_temp_files(form.all_temp_files)
      send_text_response(
        conn, 400, "Bad Request", "text/plain; charset=utf-8", "Invalid path!",
      )
      return
    }
  }

  // Resolve symlinks on target directory to defeat symlink-escape traversal
  let target_dir_real = @fs.realpath(target_dir) catch { _ => target_dir }
  if !is_subpath_of(upload_root_real, target_dir_real, allow_equal=true) {
    cleanup_temp_files(form.all_temp_files)
    send_text_response(
      conn, 400, "Bad Request", "text/plain; charset=utf-8", "Invalid path!",
    )
    return
  }

  // 5. Move uploaded files into target_dir_real with strict filename & boundary checks
  let mut saved_count = 0
  for file in uploaded_list {
    guard sanitize_filename(file.original_filename) is Some(safe_name) else {
      @fs.remove(file.temp_filepath) catch {
        _ => ()
      }
      continue
    }
    let final_path = resolve_lexical_path(target_dir_real, safe_name)
    if !is_subpath_of(upload_root_real, final_path, allow_equal=false) {
      @stdio.stderr.text.write(
        "Error: File path \{final_path} is outside upload directory!\n",
      ) catch {
        _ => ()
      }
      @fs.remove(file.temp_filepath) catch {
        _ => ()
      }
      continue
    }
    let moved_ok = try {
      move_file_replace(file.temp_filepath, final_path)
      true
    } catch {
      err => {
        @stdio.stderr.text.write(
          "Error moving temporary file to target path! \{err}\n",
        ) catch {
          _ => ()
        }
        @fs.remove(file.temp_filepath) catch {
          _ => ()
        }
        false
      }
    }
    if moved_ok {
      @stdio.stdout.text.write(
        "\{utc_now_string()} - File uploaded \{final_path}\n",
      ) catch {
        _ => ()
      }
      saved_count += 1
    }
  }

  // Cleanup any non-`uploads` file parts that might have been sent alongside
  for f in form.all_temp_files {
    if f.field_name != "uploads" {
      @fs.remove(f.temp_filepath) catch {
        _ => ()
      }
    }
  }

  let reply_text = if saved_count > 1 {
    "\{saved_count} files uploaded!"
  } else {
    "File uploaded!"
  }
  send_text_response(conn, 200, "OK", "text/plain; charset=utf-8", reply_text)
}

///|
async fn handle_index_page(
  conn : @http.ServerConnection,
  config : ServerConfig,
) -> Unit {
  match config.index_file {
    Some(custom_path) => {
      let custom_html : String? = Some(@fs.read_text(custom_path)) catch {
        err => {
          @stdio.stderr.text.write("Error serving custom index file! \{err}\n") catch {
            _ => ()
          }
          None
        }
      }
      if custom_html is Some(html) {
        send_text_response(conn, 200, "OK", "text/html; charset=utf-8", html)
        return
      }
    }
    None => ()
  }
  let default_html = render_default_index_html(
    config.max_file_size,
    config.token is Some(_),
  )
  send_text_response(conn, 200, "OK", "text/html; charset=utf-8", default_html)
}

///|
/// Start the asynchronous HTTP upload server and run until interrupted.
pub async fn run_server(config : ServerConfig) -> Unit {
  if !@fs.exists(config.upload_dir) {
    @fs.mkdir(config.upload_dir, permission=0o755, recursive=true)
  }
  if !@fs.exists(config.upload_tmp_dir) {
    @fs.mkdir(config.upload_tmp_dir, permission=0o755, recursive=true)
  }
  let upload_root_real = @fs.realpath(config.upload_dir)
  let tmp_root_real = @fs.realpath(config.upload_tmp_dir)

  @stdio.stdout.text.write("Upload target dir is \{upload_root_real}\n")

  let (server, active_port) = bind_server_with_auto_port(
    config.port,
    config.disable_auto_port,
  )

  for url in list_network_urls(active_port) {
    @stdio.stdout.text.write("  \{url}\n")
  }
  @stdio.stdout.text.write("Hit CTRL-C to stop the server\n")

  server.run_forever(allow_failure=true, (request, conn) => {
    let route = strip_query_string(request.path)
    if request.meth is Post && route == "/upload" {
      handle_upload_post(request, conn, config, upload_root_real, tmp_root_real)
    } else {
      handle_index_page(conn, config)
    }
  })
}
