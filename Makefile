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
	TEST_DATABASE_URL=postgres://postgres:postgres@localhost:5433/boilerplate_test gleam test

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

promote-admin:
	docker compose exec postgres psql -U postgres -d boilerplate -c \
	  "UPDATE users SET admin = true WHERE email = '$(EMAIL)' RETURNING id, email, admin"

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
