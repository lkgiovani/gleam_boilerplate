-include .env
export

PORT ?= 3334

.PHONY: dev test check format infra infra-stop migrate migrate-info promote-admin start stop logs health ready

dev:
	gleam run

test:
	gleam test

check:
	gleam format --check src test
	gleam test

format:
	gleam format src test

infra:
	docker compose up -d postgres flyway redis mailhog

infra-stop:
	docker compose stop postgres redis mailhog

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
