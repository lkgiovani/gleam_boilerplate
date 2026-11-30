import gleam/http
import gleam/string
import support/test_app.{field, send}
import wisp/simulate

pub fn health_is_always_ok_test() {
  let response =
    send(
      test_app.new_with_dependencies(up: False),
      simulate.request(http.Get, "/health"),
    )

  assert response.status == 200
  assert field(response, "status") == "healthy"
}

pub fn ready_when_the_database_answers_test() {
  let response = send(test_app.new(), simulate.request(http.Get, "/ready"))

  assert response.status == 200
  assert simulate.read_body(response)
    == "{\"status\":\"healthy\",\"components\":{\"database\":{\"status\":\"healthy\"},\"cache\":{\"status\":\"healthy\"}}}"
}

pub fn not_ready_when_the_database_is_down_test() {
  let response =
    send(
      test_app.new_with_dependencies(up: False),
      simulate.request(http.Get, "/ready"),
    )

  assert response.status == 503
  assert string.contains(simulate.read_body(response), "\"unhealthy\"")
}
