///|
let weekday_names : Array[String] = [
  "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat",
]

///|
let month_names : Array[String] = [
  "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
]

///|
fn pad2(n : Int32) -> String {
  if n < 10 {
    "0\{n}"
  } else {
    "\{n}"
  }
}

///|
fn pad4(n : Int64) -> String {
  if n < 10L {
    "000\{n}"
  } else if n < 100L {
    "00\{n}"
  } else if n < 1000L {
    "0\{n}"
  } else {
    "\{n}"
  }
}

///|
/// Format Unix epoch milliseconds into RFC 7231 / JS `Date.prototype.toUTCString()` format.
/// Pure MoonBit implementation compatible with both Native and Wasm targets.
pub fn format_utc_timestamp_ms(ms : UInt64) -> String {
  let total_secs = (ms / 1000UL).reinterpret_as_int64()
  let days = total_secs / 86400L
  let rem = total_secs % 86400L
  let hour = (rem / 3600L).to_int()
  let minute = (rem % 3600L / 60L).to_int()
  let second = (rem % 60L).to_int()

  // 1970-01-01 was Thursday (index 4 in Sun..Sat)
  let dow = ((days + 4L) % 7L).to_int()

  // Howard Hinnant's civil-from-days algorithm
  let z = days + 719468L
  let era = if z >= 0L { z / 146097L } else { (z - 146096L) / 146097L }
  let doe = (z - era * 146097L).to_int()
  let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365
  let y = yoe.to_int64() + era * 400L
  let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
  let mp = (5 * doy + 2) / 153
  let day = doy - (153 * mp + 2) / 5 + 1
  let month = if mp < 10 { mp + 3 } else { mp - 9 }
  let year = if month <= 2 { y + 1L } else { y }

  let dow_str = weekday_names[dow]
  let mon_str = month_names[month - 1]
  "\{dow_str}, \{pad2(day)} \{mon_str} \{pad4(year)} \{pad2(hour)}:\{pad2(minute)}:\{pad2(second)} GMT"
}

///|
/// Format current UTC timestamp in RFC 7231 / JS `Date.prototype.toUTCString()` format.
pub fn utc_now_string() -> String {
  format_utc_timestamp_ms(@env.now())
}
