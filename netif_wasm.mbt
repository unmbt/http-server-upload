///|
/// Return the local access URL on Wasm targets where host network interface enumeration is unavailable.
pub fn list_network_urls(port : Int32) -> Array[String] {
  ["http://127.0.0.1:\{port}/"]
}
