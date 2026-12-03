//// The pages behind the links sent by email. A link only opens a page; the
//// state changes when the person acts on it, with a POST. So mail scanners
//// and link previews, which follow links with GET, confirm nothing.
////
//// The token travels in the URL fragment (`#token=`), which is never sent to
//// the server. The script reads it, drops it from the address bar and submits
//// it as JSON.

import gleam/bit_array
import gleam/crypto
import gleam/http/response
import wisp.{type Response}

/// GET /auth/confirm-email
pub fn confirm_email() -> Response {
  page(
    "Confirm your email",
    "<p id=\"status\">Press the button to confirm your email address.</p>
      <button id=\"submit\" type=\"button\">Confirm email</button>",
    script(
      "/auth/confirm-email",
      "({ token })",
      "Email confirmed. You can sign in now.",
    ),
  )
}

/// GET /auth/reset-password
pub fn reset_password() -> Response {
  page(
    "Reset your password",
    "<p id=\"status\">Choose a new password.</p>
      <p><label>New password <input id=\"password\" type=\"password\" autocomplete=\"new-password\" minlength=\"8\" required></label></p>
      <button id=\"submit\" type=\"button\">Reset password</button>",
    script(
      "/auth/reset-password",
      "({ token, new_password: document.getElementById(\"password\").value })",
      "Password changed. You can sign in now.",
    ),
  )
}

fn script(endpoint: String, body: String, done: String) -> String {
  "(() => {
  const read = (source) => new URLSearchParams(source).get(\"token\") || \"\";
  const token = read(location.hash.slice(1)) || read(location.search);
  history.replaceState(null, \"\", location.pathname);
  const status = document.getElementById(\"status\");
  const button = document.getElementById(\"submit\");
  button.addEventListener(\"click\", async () => {
    button.disabled = true;
    try {
      const response = await fetch(\"" <> endpoint <> "\", {
        method: \"POST\",
        headers: { \"content-type\": \"application/json\" },
        body: JSON.stringify(" <> body <> "),
      });
      const answer = await response.json().catch(() => ({}));
      if (response.ok) {
        status.textContent = \"" <> done <> "\";
      } else {
        status.textContent = answer.message || \"The link is invalid or has expired.\";
        button.disabled = false;
      }
    } catch (_) {
      status.textContent = \"The request failed. Try again.\";
      button.disabled = false;
    }
  });
})();"
}

/// The page allows nothing but its own inline script (by hash) and requests
/// to this origin.
fn page(title: String, content: String, script: String) -> Response {
  let script_hash =
    crypto.hash(crypto.Sha256, <<script:utf8>>) |> bit_array.base64_encode(True)
  wisp.html_response("<!doctype html>
<html lang=\"en\">
  <head>
    <meta charset=\"utf-8\">
    <meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">
    <meta name=\"referrer\" content=\"no-referrer\">
    <title>" <> title <> "</title>
  </head>
  <body>
    <main>
      <h1>" <> title <> "</h1>
      " <> content <> "
    </main>
    <script>" <> script <> "</script>
  </body>
</html>
", 200)
  |> response.set_header(
    "content-security-policy",
    "default-src 'none'; script-src 'sha256-"
      <> script_hash
      <> "'; connect-src 'self'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'",
  )
  |> response.set_header("cache-control", "no-store")
}
