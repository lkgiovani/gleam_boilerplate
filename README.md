# app_gleam

O [`typeScript_boilerplate`](../../../typeScript_boilerplate) reescrito em **Gleam**, com os módulos **users**, **auth** e **security**: mesma arquitetura (monolito modular + Clean Architecture por módulo), mesmas regras de dependência e mesmo contrato HTTP (paths, JSON em snake_case, status, mensagens de erro, cookies e claims do JWT).

Ainda não portados: `plans`, `payments`, OpenTelemetry e Swagger.

## Stack

| Camada | TypeScript | Gleam |
|---|---|---|
| Runtime | Bun | BEAM (Erlang/OTP 29) |
| HTTP | Fastify | `wisp` + `mist` |
| Validação | Zod | `gleam/dynamic/decode` |
| DI | tsyringe | funções que montam records (`container.gleam`) |
| Banco | TypeORM + `pg` | SQL escrito à mão com `pog`; migrations com Flyway (as mesmas) |
| Cache | Redis (`Bun.redis`) | Redis com `valkyrie` |
| Email | nodemailer | `gen_smtp` (Erlang) via FFI; MailHog em dev |
| Auth | JWT HS256 (`fast-jwt`) + refresh rotativo | JWT HS256 com `gleam/crypto`, tokens compatíveis com o TS |
| Senha | bcrypt | PBKDF2-SHA256 (`crypto` do OTP, sem compilar C) |
| Testes | `bun test` + PGlite | `gleam test` com fakes em memória (actors OTP) |

## Do TypeScript para o Gleam

Gleam não tem classes, interfaces, exceções, decorators, `null` nem contexto implícito. Cada padrão do boilerplate vira isto:

| No TypeScript | No Gleam | Onde ver |
|---|---|---|
| Agregado com estado privado (`class User`) | `opaque type`: só o módulo dele cria e altera o valor. Cada "mutação" devolve um valor novo | `modules/users/domain/user.gleam`, `modules/auth/domain/refresh_token.gleam` |
| Enum em string validado em runtime (`isSeverity(value)`) | Tipo fechado (`Severity { Low Medium High Critical }`): valor inválido não compila | `modules/security/domain/suspicious_activity.gleam` |
| Exceção subclasse para um caso esperado (`AlreadyBlockedException`) | Resultado com variantes (`BlockOutcome { Blocked AlreadyBlocked }`): perder a corrida não é erro | `modules/security/domain/security_repository.gleam` |
| Porta (`interface UserRepository`) | Record de funções. O adapter monta um, o teste monta outro | `domain/*_repository.gleam` |
| `throw AuthErrors.tokenExpired()` | `Error(errors.token_expired())`. Todo caso de uso devolve `Result(saída, AppError)` | `shared/domain/error.gleam` |
| `try/await` em sequência | `use x <- result.try(...)`: para no primeiro `Error` | `application/usecases/*.gleam` |
| Classe de caso de uso com construtor | Função `execute(deps, input)`. O container aplica as dependências | `modules/auth/container.gleam` |
| Decorator `instrument()` | Função que recebe o caso de uso e devolve outro que loga | `shared/infra/observability/instrument.gleam` |
| `TxManager.withinTx` + `AsyncLocalStorage` | Transação explícita: o caso de uso recebe `in_tx`, que entrega os repositórios presos à conexão da transação. `Ok` faz commit, `Error` faz rollback | `modules/auth/application/unit_of_work.gleam` |
| Hooks `onRequest: [auth.required, requireAdmin]` | `use principal <- auth.require_principal(req, authenticator)` e `use <- auth.require_admin(principal)` | `infra/http/*_routes.gleam` |
| Schema Zod | Decoder (`decode.optional_field("email", "", decode.string)`) | `infra/http/*_schemas.gleam` |
| `string \| null` | `Option(String)` | todo o domínio |

Um detalhe do Gleam que muda o desenho das transações: um record não pode guardar uma função genérica. Por isso cada caso de uso que precisa de transação recebe a sua própria (`Transactions` no `auth/container.gleam`).

## Arquitetura

```
src/
├── main.gleam               # entrypoint: config; pools do Postgres e do Redis e o HTTP sob um supervisor OTP
├── app/
│   ├── config.gleam         # variáveis de ambiente validadas (todas as falhas de uma vez)
│   ├── container.gleam      # composition root: monta os módulos e liga auth → users, security
│   └── router.gleam         # rotas de cada módulo
├── shared/                  # só o que mais de um módulo usa; nunca importa modules/
│   ├── domain/error.gleam   # AppError + ErrorCode
│   └── infra/
│       ├── http/            # response, request, auth (Principal/Authenticator), raw_json
│       ├── observability/   # instrument
│       └── persistence/     # erro do pog → AppError, transaction
└── modules/
    ├── health/              # /health e /ready (Postgres + Redis)
    ├── users/               # perfis e credenciais; contract/accounts.gleam é a API pública
    ├── auth/
    │   ├── domain/          # refresh_token (rotação), tokens de uso único, portas
    │   ├── application/     # unit_of_work, services/, usecases/ (9 casos de uso)
    │   ├── infra/
    │   │   ├── http/        # routes, controller, middleware (o Authenticator), cookies
    │   │   ├── persistence/ # refresh tokens, tokens de verificação (SELECT ... FOR UPDATE)
    │   │   └── providers/   # jwt, blacklist no Redis, SMTP (+ auth_smtp_ffi.erl)
    │   └── container.gleam
    └── security/
        ├── contract/        # BlockChecker, ActivityReporter (o que auth usa)
        ├── domain/          # policy (3 CRITICAL em 1h → 24h), suspicious_activity, user_security_block
        ├── application/     # record_activity, check_block, unblock_user + adaptador do contrato
        ├── infra/           # rota de desbloqueio (admin), repositório Postgres
        └── container.gleam
test/                        # domínio, serviços, rotas HTTP, JWT, hasher e arquitetura
```

### Regras de dependência

Verificadas por `test/architecture_test.gleam`, que lê os `import` de `src/`. Quebrar uma regra faz o `gleam test` falhar.

| Camada | Pode importar |
|---|---|
| `domain` | `domain` do próprio módulo, `shared/domain` e stdlib pura (inclui `gleam/crypto`, como o `node:crypto` do TS) |
| `contract` | `domain` e `contract` do próprio módulo, `shared/domain` |
| `application` | `domain`, `contract`, `application` do próprio módulo, `contract` de outros módulos, `shared/domain` |
| `infra` | tudo, menos o interior de outros módulos e `app/` |
| `container.gleam` | tudo, menos `app/` |

Grafo de módulos: `auth → users, security` (só pelos contratos).

## Endpoints

| Método | Path | Descrição |
|---|---|---|
| `POST` | `/auth/register` | Cria a conta, abre a primeira sessão e envia o email de confirmação |
| `POST` | `/auth/login` | Retorna access + refresh token |
| `POST` | `/auth/refresh` | Troca o refresh token por um par novo (rotação com detecção de roubo) |
| `POST` / `GET` | `/auth/confirm-email` | Confirma o email com o token recebido |
| `POST` | `/auth/forgot-password` | Envia o link de reset (emails desconhecidos respondem igual) |
| `POST` | `/auth/reset-password` | Define a senha nova com o token de reset |
| `POST` | `/auth/logout` | Revoga o access token (blacklist no Redis) e todos os refresh tokens |
| `PUT` | `/auth/change-password` | Troca a senha do usuário autenticado |
| `POST` | `/api/security/users/:id/unblock` | Remove o bloqueio de uma conta (admin) |
| `GET` / `PUT` | `/api/users/me` | Perfil do usuário autenticado |
| `POST` | `/api/users` | Cria usuário sem senha (admin) |
| `GET` | `/api/users/:id` | Busca usuário por id (admin) |
| `GET` | `/health`, `/ready` | Liveness; readiness (Postgres e Redis, 200 ou 503) |

- **Refresh tokens** no Postgres: só o hash SHA-256 é salvo, cada token pertence a uma família e só pode ser trocado uma vez. Reapresentar um token já usado revoga a família inteira e reporta uma atividade `CRITICAL` ao `security`.
- **Bloqueio automático** (security): 3 atividades `CRITICAL` em 1h bloqueiam a conta por 24h; administradores nunca são bloqueados automaticamente. Um bloqueio vencido é levantado na próxima checagem. Enquanto bloqueado, login, refresh e o access token respondem 403.
- **Dois modos de entrega**: `Authorization: Bearer <token>` (mobile/API) ou, com o header `X-Auth-Mode: cookie`, cookies httpOnly `access_token` e `refresh_token` (web).

## Rodando

```bash
cp .env.example .env
make infra        # postgres (5433), redis (6380), mailhog (8026) + flyway aplica migrations/ (V1–V7)
make dev          # API em http://localhost:3334
```

```bash
curl -H 'content-type: application/json' \
     -d '{"name":"Ana","email":"ana@example.com","password":"s3cret-password"}' \
     localhost:3334/auth/register
```

O link de confirmação aparece no MailHog: http://localhost:8026. Não existe endpoint que torne alguém admin; depois de registrar, use `make promote-admin EMAIL=ana@example.com` e faça login de novo.

Stack completa em containers: `make start`. As portas são diferentes das do TS para as duas stacks rodarem ao mesmo tempo.

## Comandos

```bash
make dev           # gleam run
make test          # gleam test (não precisa de Docker)
make check         # format --check + testes (o que o CI roda)
make migrate       # aplica ./migrations com Flyway
make migrate-info  # status das migrations
```

## Diferenças em relação ao TypeScript

- **Migrations**: V1–V7 são cópias das do TS. A V6 cria as tabelas de `plans`, ainda sem uso; está aqui para o histórico do Flyway seguir a mesma ordem quando `plans` for portado.
- **`details` das atividades suspeitas**: o contrato do TS aceita um JSON livre (`details?: unknown`) que nenhum módulo portado usa; aqui ele não existe e a coluna fica `NULL`.
- **Senha com PBKDF2 em vez de bcrypt**: bcrypt/argon2 na BEAM precisam de NIF em C. Por isso os hashes não são compatíveis com o banco do TS: um usuário criado pela API TS não consegue logar aqui com a mesma senha.
- **Testes sem Postgres real**: o TS roda os testes HTTP contra PGlite. Aqui os repositórios são fakes em memória; as "transações" deles fazem rollback de verdade (snapshot das tabelas), mas SQL e locks só são exercitados rodando a API contra o Postgres.
- **`TIMESTAMPTZ`**: o driver (`pg_types`) devolve essas colunas como tupla de data, e não como o inteiro que o `pog` espera. Os repositórios de tokens de verificação e do security leem essas colunas com `AT TIME ZONE 'UTC'`.
- **IP do cliente**: o wisp não expõe o endereço do socket, então o `main.gleam` o coloca no header `x-client-ip`, sobrescrevendo o que o cliente mandar.
