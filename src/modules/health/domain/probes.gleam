pub type Probes {
  Probes(database: fn() -> Bool, cache: fn() -> Bool)
}
