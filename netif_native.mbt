///|
extern "C" fn ffi_list_network_urls_utf8(port : Int32) -> Bytes = "hsu_list_network_urls_utf8"

///|
/// Enumerate active IPv4 & IPv6 network interface URLs (`http://<ip>:<port>/`) via native OS APIs.
pub fn list_network_urls(port : Int32) -> Array[String] {
  let raw = @utf8.decode_lossy(ffi_list_network_urls_utf8(port))
  let urls : Array[String] = []
  for line in raw.split("\n") {
    let trimmed = line.trim().to_owned()
    if trimmed != "" {
      urls.push(trimmed)
    }
  }
  if urls.length() == 0 {
    urls.push("http://127.0.0.1:\{port}/")
  }
  urls
}
