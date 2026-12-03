-include .env
export

PORT ?= 3334

.PHONY: dev test test-db check format infra infra-stop migrate migrate-info promote-admin start stop logs health ready docs

dev:
	gleam run

test:
	gleam test

# Also runs test/integration against PostgreSQL, in a separate database
# (boilerplate_test) that the tests truncate. Needs `make infra`.
test-db:
	docker compose exec -T postgres sh -c "psql -U postgres -tAc \"SELECT 1 FROM pg_database WHERE datname = 'boilerplate_test'\" | grep -q 1 || createdb -U postgres boilerplate_test"
	docker compose run --rm -e FLYWAY_URL=jdbc:postgresql://postgres:5432/boilerplate_test flyway migrate
	TEST_DATABASE_URL=postgres://postgres:$${POSTGRES_PASSWORD}@localhost:5433/boilerplate_test gleam test

check:
	gleam format --check src test
	gleam test

format:
	gleam format src test

infra:
	docker compose up -d postgres flyway redis mailhog otel-collector tempo loki prometheus grafana

infra-stop:
	docker compose stop postgres redis mailhog otel-collector tempo loki prometheus grafana

migrate:
	docker compose run --rm flyway migrate

migrate-info:
	docker compose run --rm flyway info

# The email reaches psql as a variable (:'email' quotes it as a literal); it is
# never pasted into the SQL text. Usage: make promote-admin EMAIL=ana@example.com
promote-admin:
	@test -n "$$EMAIL" || { echo "usage: make promote-admin EMAIL=user@example.com" >&2; exit 1; }
	printf '%s\n' "UPDATE users SET admin = true WHERE email = lower(btrim(:'email')) RETURNING id, email, admin;" \
	  | docker compose exec -T postgres psql -v ON_ERROR_STOP=1 -U postgres -d boilerplate -v email="$$EMAIL"

start:
	docker compose up -d --build

stop:
	docker compose down

logs:
	docker compose logs -f api

health:
	@curl -s http://localhost:$(PORT)/health; echo

ready:
	@curl -s http://localhost:$(PORT)/ready; echo

docs:
	@echo "Swagger UI: http://localhost:$(PORT)/docs  (OpenAPI: /docs/json)"
