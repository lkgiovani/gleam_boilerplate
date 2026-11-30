import gleam/list
import gleam/string
import simplifile

const pure_stdlib = [
  "gleam/bit_array", "gleam/bool", "gleam/crypto", "gleam/dict", "gleam/float",
  "gleam/int", "gleam/list", "gleam/option", "gleam/order", "gleam/result",
  "gleam/string", "gleam/time/calendar", "gleam/time/duration",
  "gleam/time/timestamp",
]

type SourceFile {
  SourceFile(module: String, imports: List(String))
}

pub fn shared_never_imports_modules_or_the_app_test() {
  let violations =
    files_under("shared/")
    |> imports_matching(fn(_, imported) {
      string.starts_with(imported, "modules/")
      || string.starts_with(imported, "app/")
    })
  assert violations == []
}

pub fn modules_never_import_the_app_root_test() {
  let violations =
    files_under("modules/")
    |> imports_matching(fn(_, imported) { string.starts_with(imported, "app/") })
  assert violations == []
}

pub fn modules_talk_to_each_other_only_through_contracts_test() {
  let violations =
    files_under("modules/")
    |> imports_matching(fn(file, imported) {
      case module_parts(file.module), module_parts(imported) {
        #(own, layer), #(other, other_layer) if own != other && other != "" ->
          case other_layer, layer {
            "contract", _ -> False
            "container", "container" -> False
            _, _ -> True
          }
        _, _ -> False
      }
    })
  assert violations == []
}

pub fn inner_layers_stay_pure_test() {
  let violations =
    files_under("modules/")
    |> imports_matching(fn(file, imported) {
      let #(own, layer) = module_parts(file.module)
      let allowed = case layer {
        "domain" -> ["modules/" <> own <> "/domain/", "shared/domain/"]
        "contract" -> [
          "modules/" <> own <> "/domain/",
          "modules/" <> own <> "/contract/",
          "shared/domain/",
        ]
        "application" -> [
          "modules/" <> own <> "/domain/",
          "modules/" <> own <> "/contract/",
          "modules/" <> own <> "/application/",
          "shared/domain/",
        ]
        _ -> [""]
      }
      let is_other_contract = module_parts(imported).1 == "contract"

      !list.contains(pure_stdlib, imported)
      && !list.any(allowed, string.starts_with(imported, _))
      && !{ layer == "application" && is_other_contract }
    })
  assert violations == []
}

pub fn every_file_belongs_to_a_layer_test() {
  let misplaced =
    files_under("")
    |> list.filter_map(fn(file) {
      let known = case string.split(file.module, "/") {
        ["modules", _, "container"] -> True
        ["modules", _, layer, _, ..] ->
          list.contains(["contract", "domain", "application", "infra"], layer)
        ["shared", layer, _, ..] -> list.contains(["domain", "infra"], layer)
        ["app", _] | ["main"] -> True
        _ -> False
      }
      case known {
        True -> Error(Nil)
        False -> Ok(file.module)
      }
    })
  assert misplaced == []
}

fn files_under(prefix: String) -> List(SourceFile) {
  let assert Ok(paths) = simplifile.get_files("src")
  paths
  |> list.filter(string.ends_with(_, ".gleam"))
  |> list.map(fn(path) {
    let assert Ok(content) = simplifile.read(path)
    SourceFile(
      module: path |> string.drop_start(4) |> string.drop_end(6),
      imports: imports_of(content),
    )
  })
  |> list.filter(fn(file) { string.starts_with(file.module, prefix) })
}

fn imports_of(content: String) -> List(String) {
  content
  |> string.split("\n")
  |> list.filter_map(fn(line) {
    case line {
      "import " <> rest -> {
        let assert [name, ..] = string.split(rest, " ")
        let assert [name, ..] = string.split(name, ".")
        Ok(name)
      }
      _ -> Error(Nil)
    }
  })
}

fn module_parts(module: String) -> #(String, String) {
  case string.split(module, "/") {
    ["modules", name, layer, ..] -> #(name, layer)
    _ -> #("", "")
  }
}

fn imports_matching(
  files: List(SourceFile),
  breaks_rule: fn(SourceFile, String) -> Bool,
) -> List(String) {
  list.flat_map(files, fn(file) {
    file.imports
    |> list.filter(breaks_rule(file, _))
    |> list.map(fn(imported) { file.module <> " -> " <> imported })
  })
}
