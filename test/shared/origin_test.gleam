import shared/infra/http/origin

pub fn origins_are_normalized_test() {
  assert origin.of("HTTPS://App.Example.com:443/path?q=1")
    == Ok("https://app.example.com")
  assert origin.of("http://localhost:3000/x") == Ok("http://localhost:3000")
  assert origin.of("javascript:alert(1)") == Error(Nil)
  assert origin.of("https://user:pw@app.example.com/") == Error(Nil)
  assert origin.of("/relative") == Error(Nil)
}

pub fn a_url_is_allowed_only_on_a_listed_origin_test() {
  let allowed = ["https://app.example.com"]
  assert origin.allows(allowed, "https://app.example.com/billing/done")
  assert !origin.allows(allowed, "https://app.example.com.evil.io/")
  assert !origin.allows(allowed, "http://app.example.com/")
  assert !origin.allows(allowed, "//evil.io")
}

pub fn a_list_entry_must_be_an_origin_test() {
  assert origin.parse_list(" https://a.example , http://localhost:3000 ")
    == Ok(["https://a.example", "http://localhost:3000"])
  assert origin.parse_list("https://a.example/path")
    == Error("https://a.example/path")
}
