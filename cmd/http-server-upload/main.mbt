///|
fn main {
  let argv = @env.args()
  let cli_args : Array[String] = []
  for i in 1..<argv.length() {
    cli_args.push(argv[i])
  }
  let env_vars = @env.get_env_vars()
  let cwd = match @env.current_dir() {
    Some(dir) => dir
    None => "."
  }
  let outcome = @app.parse_config(cli_args, env_vars, cwd) catch {
    err => {
      @stdio.stderr.text.write("Error: \{err}\n") catch {
        _ => ()
      }
      @env.exit(1)
    }
  }
  match outcome {
    Help(text) => {
      @stdio.stdout.text.write("\{text}\n") catch {
        _ => ()
      }
      @env.exit(0)
    }
    Version(version) => {
      @stdio.stdout.text.write("\{version}\n") catch {
        _ => ()
      }
      @env.exit(0)
    }
    Run(config) => {
      @stdio.stdout.text.write("HTTP Server Upload\n") catch {
        _ => ()
      }
      @app.run_server(config)
    }
  }
}
