///|
/// Render the built-in HTML5 upload page with client-side file selection & size checks,
/// matching the exact form field names (`uploads`, `path`, optional `token`) of `http-server-upload`.
pub fn render_default_index_html(
  max_file_size : Int64,
  require_token : Bool,
) -> String {
  let max_mb = max_file_size / (1024L * 1024L)
  let token_input = if require_token {
    "  Token: <input type=\"text\" name=\"token\" value=\"\"><br />\n"
  } else {
    ""
  }
  "<!DOCTYPE html>\n" +
  "<html lang=\"en\">\n" +
  "<head>\n" +
  "  <meta charset=\"utf-8\" />\n" +
  "  <meta name=\"viewport\" content=\"width=device-width, initial-scale=1.0\" />\n" +
  "  <title>http-server-upload</title>\n" +
  "</head>\n" +
  "<body>\n" +
  "<form action=\"upload\" method=\"post\" enctype=\"multipart/form-data\" onsubmit=\"let totalSize=0, files=document.getElementById('fileinput').files; for (let file of files){totalSize+=file.size} if(files.length){return (totalSize<\{max_file_size})?true:(alert(`Cannot upload. Input files ${(totalSize/1024/1024).toFixed(2)} MB exceed \{max_mb} MB limit.`),false) }else{alert('No file selected.');return false}\">\n" +
  "  Files: <input id=\"fileinput\" type=\"file\" name=\"uploads\" multiple=\"multiple\"><br />\n" +
  "  Upload path: <input type=\"text\" name=\"path\" value=\"\"><br />\n" +
  token_input +
  "  <input type=\"submit\" value=\"Upload!\">\n" +
  "</form>\n" +
  "</body>\n" +
  "</html>"
}
