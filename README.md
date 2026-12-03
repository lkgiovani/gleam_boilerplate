# app_gleam

O [`typeScript_boilerplate`](../../../typeScript_boilerplate) reescrito em **Gleam**, com todos os módulos (**health**, **users**, **auth**, **security**, **plans**, **payments**) e a infraestrutura transversal (OpenTelemetry, Swagger, CORS, rate limit). Mesma arquitetura (monolito modular + Clean Architecture por módulo), mesmas regras de dependência e mesmo contrato HTTP (paths, JSON em snake_case, status, mensagens de erro, cookies e claims do JWT).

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
| Pagamentos | SDK `stripe` | API REST do Stripe com `gleam_httpc`; assinatura do webhook com `gleam/crypto` |
| Observabilidade | OpenTelemetry JS + pino | OpenTelemetry Erlang (`opentelemetry`, `opentelemetry_experimental`) via FFI |
| Docs | `@fastify/swagger` (gerado do Zod) | documento OpenAPI 3.1 escrito por módulo (`*_docs.gleam`) + Swagger UI |
| Testes | `bun test` + PGlite | `gleam test` com fakes em memória (actors OTP); integração opcional com Postgres |

## Do TypeScript para o Gleam

Gleam não tem classes, interfaces, exceções, decorators, `null` nem contexto implícito. Cada padrão do boilerplate vira isto:

| No TypeScript | No Gleam | Onde ver |
|---|---|---|
| Agregado com estado privado (`class User`) | `opaque type`: só o módulo dele cria e altera o valor. Cada "mutação" devolve um valor novo | `modules/users/domain/user.gleam`, `modules/plans/domain/subscription.gleam` |
| Enum em string validado em runtime (`isSeverity(value)`) | Tipo fechado (`Severity { Low Medium High Critical }`): valor inválido não compila | `modules/security/domain/suspicious_activity.gleam` |
| Evento com campos opcionais e um `type` (`GatewayEvent`) | Tipo soma: cada variante carrega só os campos dela (`CheckoutCompleted(session_ref, customer_ref, ...)`) | `modules/plans/contract/payment_gateway.gleam` |
| `Record<string, unknown>` (features do plano) | `FeatureValue`: uma árvore JSON tipada no domínio | `modules/plans/domain/plan.gleam` |
| Exceção subclasse para um caso esperado (`AlreadyBlockedException`) | Resultado com variantes (`BlockOutcome { Blocked AlreadyBlocked }`): perder a corrida não é erro | `modules/security/domain/security_repository.gleam` |
| Porta (`interface UserRepository`) | Record de funções. O adapter monta um, o teste monta outro | `domain/*_repository.gleam` |
| `throw AuthErrors.tokenExpired()` | `Error(errors.token_expired())`. Todo caso de uso devolve `Result(saída, AppError)` | `shared/domain/error.gleam` |
| `try/await` em sequência | `use x <- result.try(...)`: para no primeiro `Error` | `application/usecases/*.gleam` |
| Classe de caso de uso com construtor | Função `execute(deps, input)`. O container aplica as dependências | `modules/plans/container.gleam` |
| Decorators `instrument()` / `@trace()` | Função que recebe o caso de uso e devolve outro, dentro de um span, que loga | `shared/infra/observability/instrument.gleam` |
| `TxManager.withinTx` + `AsyncLocalStorage` | Transação explícita: o caso de uso recebe `in_tx`, que entrega os repositórios presos à conexão da transação. `Ok` faz commit, `Error` faz rollback | `modules/plans/application/usecases/handle_webhook.gleam` |
| `AsyncLocalStorage` (request id, span atual) | Dicionário do processo: cada request roda no seu processo, então o span atual e o metadata do logger ficam nele | `app/http_telemetry.gleam` |
| Hooks `onRequest: [auth.required, requireAdmin]` | `use principal <- auth.require_principal(req, authenticator)` e `use <- auth.require_admin(principal)` | `infra/http/*_routes.gleam` |
| Plugins do Fastify (cors, rate-limit, hooks) | Funções `use <- ...` no topo do router | `app/router.gleam` |
| Schema Zod | Decoder (`decode.optional_field("email", "", decode.string)`) | `infra/http/*_schemas.gleam` |
| `MockPaymentGateway` com estado mutável | Actor OTP que guarda as chamadas e os resultados programados | `modules/payments/infra/mock/mock_payment_gateway.gleam` |
| `string \| null` | `Option(String)` | todo o domínio |

Um detalhe do Gleam que muda o desenho das transações: um record não pode guardar uma função genérica. Por isso cada caso de uso que precisa de transação recebe a sua própria (`Transactions` no `auth/container.gleam`, `WebhookTransaction` no `plans/container.gleam`).

## Arquitetura

```
src/
├── main.gleam               # entrypoint: config; telemetria; pools do Postgres e do Redis e o HTTP sob um supervisor OTP
├── app/
│   ├── config.gleam         # variáveis de ambiente validadas (todas as falhas de uma vez)
│   ├── container.gleam      # composition root: monta os módulos e liga auth → users, security; plans → users, payments
│   ├── router.gleam         # middlewares (telemetria, CORS, rate limit) + rotas de cada módulo
│   ├── docs.gleam           # documento OpenAPI (rotas de todos os módulos) + Swagger UI
│   ├── http_telemetry.gleam # x-request-id, span de servidor e métricas HTTP
│   ├── telemetry.gleam      # setup do SDK OpenTelemetry (+ telemetry_ffi.erl)
│   ├── cors.gleam
│   └── rate_limit.gleam     # 100 req/min por IP em ETS (+ rate_limit_ffi.erl)
├── shared/                  # só o que mais de um módulo usa; nunca importa modules/
│   ├── domain/error.gleam   # AppError + ErrorCode
│   └── infra/
│       ├── http/            # response, request, auth (Principal/Authenticator), raw_json, openapi
│       ├── observability/   # instrument, tracing (+ tracing_ffi.erl)
│       └── persistence/     # erro do pog → AppError, transaction
└── modules/
    ├── health/              # /health e /ready (Postgres + Redis)
    ├── users/               # perfis e credenciais; contract/accounts.gleam é a API pública
    ├── auth/                # sessões, refresh rotativo, tokens de uso único, emails
    ├── security/            # atividades suspeitas e bloqueio automático
    ├── plans/
    │   ├── contract/        # payment_gateway: as portas que payments implementa (PaymentGateway, WebhookParser)
    │   ├── domain/          # plan (features), subscription (ciclo de vida), payment_event (idempotência), billing_customer
    │   ├── application/     # 14 casos de uso; handle_webhook com lock + transação
    │   ├── infra/
    │   │   ├── http/        # routes, controllers (planos, assinaturas, webhook), feature_gate, docs
    │   │   └── persistence/ # planos, assinaturas, log de eventos (SELECT ... FOR UPDATE), customers
    │   └── container.gleam
    └── payments/            # sem domínio: adapters das portas de plans, escolhidos por PAYMENT_GATEWAY
        ├── infra/stripe/    # API REST, assinatura do webhook, mapeamento dos eventos
        ├── infra/mock/      # gateway programável (dev e testes)
        └── container.gleam  # o registry: select (valida o nome) + new
test/                        # domínio, casos de uso, rotas HTTP, gateways, middlewares, arquitetura, e2e
└── integration/             # repositórios contra Postgres real (só com TEST_DATABASE_URL)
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

Grafo de módulos: `auth → users, security`, `plans → users`, `payments → plans` (sempre pelos contratos).

No TS, a porta do gateway fica em `plans/domain/providers` e o teste de arquitetura abre uma exceção para `payments` importá-la. Aqui ela fica em `plans/contract/payment_gateway.gleam`, então a regra geral basta. O contrato tem a sua própria cópia dos status (`GatewayStatus`), traduzida para o domínio em `plans/application/mappers.gleam`, como o `security` faz com `Severity`.

## Endpoints

| Método | Path | Descrição |
|---|---|---|
| `POST` | `/auth/register` | Cria a conta e envia o email de confirmação. Com `REQUIRE_EMAIL_VERIFICATION=true` (padrão) não abre sessão e responde igual para email livre ou já usado; com `false`, abre a primeira sessão e um email usado dá 409 |
| `POST` | `/auth/login` | Retorna access + refresh token (403 `email not verified` antes da confirmação) |
| `POST` | `/auth/refresh` | Troca o refresh token por um par novo (rotação com detecção de roubo) |
| `POST` | `/auth/confirm-email` | Confirma o email com o token recebido |
| `GET` | `/auth/confirm-email`, `/auth/reset-password` | Páginas HTML que os links do email abrem; não mudam nada, enviam o token (do fragmento `#token=`) por POST |
| `POST` | `/auth/resend-verification` | Reenvia o link de confirmação (emails desconhecidos respondem igual) |
| `POST` | `/auth/forgot-password` | Envia o link de reset (emails desconhecidos respondem igual) |
| `POST` | `/auth/reset-password` | Define a senha nova com o token de reset e encerra todas as sessões |
| `POST` | `/auth/logout` | Encerra todas as sessões do usuário (access e refresh tokens) |
| `PUT` | `/auth/change-password` | Troca a senha do usuário autenticado e encerra todas as sessões |
| `GET` / `PUT` | `/api/users/me` | Perfil do usuário autenticado |
| `POST` | `/api/users` | Cria usuário sem senha (admin) |
| `GET` | `/api/users/:id` | Busca usuário por id (admin) |
| `POST` | `/api/security/users/:id/unblock` | Remove o bloqueio de uma conta (admin) |
| `GET` | `/api/plans`, `/api/plans/:slug` | Catálogo público (planos ativos, em `sort_order`) |
| `POST` / `PUT` / `DELETE` | `/api/plans`, `/api/plans/:id` | Cria, altera e desativa planos (admin; o delete é soft) |
| `POST` | `/api/subscriptions/checkout` | Abre um checkout no gateway e grava a assinatura pendente |
| `GET` | `/api/subscriptions/me` | Assinatura ativa do usuário, com o plano |
| `GET` | `/api/subscriptions/me/status` | Estado ao vivo da assinatura no gateway |
| `POST` | `/api/subscriptions/cancel` | Cancela no gateway e localmente |
| `POST` | `/api/subscriptions/me/payment-method` | Troca o método de pagamento padrão |
| `POST` | `/api/subscriptions/me/portal` | Abre uma sessão do portal de cobrança do gateway |
| `POST` | `/api/subscriptions/:id/refund` | Estorna uma cobrança (admin) |
| `POST` | `/api/webhooks/:gateway` | Webhook do gateway (autenticado pela assinatura do corpo bruto) |
| `GET` | `/health`, `/ready` | Liveness; readiness (Postgres e Redis, 200 ou 503) |
| `GET` | `/docs`, `/docs/json` | Swagger UI e o documento OpenAPI (só com `DOCS_ENABLED`; desligado em produção por padrão) |

- **Refresh tokens** no Postgres: só o hash SHA-256 é salvo, cada token pertence a uma família e só pode ser trocado uma vez. Reapresentar um token já usado revoga a família inteira e reporta uma atividade `CRITICAL` ao `security`.
- **Bloqueio automático** (security): 3 atividades `CRITICAL` em 1h bloqueiam a conta por 24h; administradores nunca são bloqueados automaticamente.
- **Dois modos de entrega**: `Authorization: Bearer <token>` (mobile/API) ou, com o header `X-Auth-Mode: cookie`, cookies httpOnly `access_token` e `refresh_token` (web).
- **Webhook idempotente** (plans): cada evento é gravado em `payment_events` antes de ser aplicado; a mudança na assinatura e a marca de "processado" vão na mesma transação, com o evento travado (`FOR UPDATE`). Uma entrega duplicada não muda nada; uma falha deixa o evento não processado (com o motivo) para o retry do gateway.
- **Feature gate**: `feature_gate.require_feature(ctx.feature_gate, principal, "export")` deixa passar só quem tem uma assinatura ativa cujo plano inclui a feature. Nenhuma rota do boilerplate usa; é para as rotas do app.
- **Gateways**: `PAYMENT_GATEWAY=stripe` usa a API do Stripe e exige `STRIPE_SECRET_KEY` e `STRIPE_WEBHOOK_SECRET` no boot. `PAYMENT_GATEWAY=mock` não precisa de chave, rejeita todo webhook e é recusado com `APP_ENV=production`. Um nome desconhecido impede o boot.

### Segurança

- **Segredos**: o boot falha se `JWT_ACCESS_SECRET` / `JWT_REFRESH_SECRET` faltarem, tiverem menos de 32 bytes, forem iguais ou parecerem placeholder. Gere com `openssl rand -hex 32`.
- **Sessões**: o access token carrega a geração de sessões do usuário (`ver`). A cada request a conta é lida do banco: conta inativa, geração antiga ou `admin` revogado valem na hora, sem esperar o token expirar. Troca e reset de senha e logout encerram todas as sessões.
- **Tokens por email** (confirmação e reset): só o SHA-256 fica no banco; o link leva o token no fragmento (`#token=`), que não vai para logs nem `Referer`.
- **Rate limit**: global por IP (`RATE_LIMIT_MAX`) e, nas rotas públicas do auth, por IP e por conta (`AUTH_RATE_LIMIT_*`). O IP vem do socket; `X-Forwarded-For` só vale vindo de `TRUSTED_PROXIES`.
- **CORS**: só as origens de `CORS_ALLOWED_ORIGINS` recebem os headers (com credenciais). Toda resposta leva `nosniff`, `X-Frame-Options: DENY`, `Referrer-Policy: no-referrer`, CSP e, em produção, HSTS.
- **Pagamentos**: `checkout.session.completed` só ativa com pagamento confirmado; eventos fora de ordem e eventos de assinatura cancelada são ignorados; troca de plano no portal sincroniza o plano local; URLs de retorno precisam ser de `ALLOWED_RETURN_ORIGINS`; o estorno exige que a cobrança seja do cliente da assinatura; chamadas que criam algo no Stripe levam `Idempotency-Key`.
- **Limpeza**: um worker supervisionado apaga tokens expirados e expira checkouts abandonados (48h) a cada hora.
- **Redis**: o `valkyrie` não fala TLS. Em produção `REDIS_PASSWORD` é obrigatório; mantenha o Redis numa rede privada.

## Observabilidade

Igual ao TS: traces, métricas e logs saem por OTLP (http/protobuf) para `OTEL_EXPORTER_OTLP_ENDPOINT`. O collector do `docker-compose.yaml` repassa para Tempo, Prometheus e Loki, e o Grafana (http://localhost:3002) já vem com os três datasources ligados. As configs de `monitoring/` são as mesmas do TS.

- **Traces**: um span de servidor por request (`GET /api/plans/:slug`, continuando o `traceparent` recebido), um por caso de uso (`plans.subscribe`, com `error.type` quando falha), um por query (o `pgo` instrumenta sozinho, `db.system=postgresql`) e um por chamada ao Stripe. Todo span leva o `x-request-id` da request.
- **Métricas**: `http.server.request.duration`, `http.server.active_requests` e `http.server.request.body.size`, com os mesmos nomes, buckets e atributos do TS. O `http.route` é o template documentado (`/api/plans/:slug`), nunca o path cru; requests sem rota caem em `UNMATCHED`.
- **Logs**: o logger do Erlang ganha um handler OTLP. Cada linha leva `traceId`, `spanId` e `requestId`, os nomes que o Loki do `monitoring/` promove a label para ligar log ↔ trace no Grafana.
- **Request id**: o `x-request-id` recebido (ou um gerado) volta na resposta.

O SDK do Erlang é uma aplicação OTP que sobe antes do `main` com a configuração padrão; o `telemetry.setup` a reinicia com o resource deste serviço (`SERVICE_NAME`, `VERSION`, `APP_ENV`).

## Rodando

```bash
cp .env.example .env
# preencha os segredos do .env (POSTGRES_PASSWORD, REDIS_PASSWORD, GRAFANA_ADMIN_PASSWORD, JWT_*) com `openssl rand -hex 32`
make infra        # postgres (5433), redis (6380), mailhog (8026), flyway (V1–V13) e a stack de observabilidade
make dev          # API em http://localhost:3334, docs em http://localhost:3334/docs
```

```bash
curl -H 'content-type: application/json' \
     -d '{"name":"Ana","email":"ana@example.com","password":"s3cret-password"}' \
     localhost:3334/auth/register
```

O link de confirmação aparece no MailHog: http://localhost:8026; o login só funciona depois de confirmar. Não existe endpoint que torne alguém admin; depois de registrar, use `make promote-admin EMAIL=ana@example.com`. O papel vale na próxima request (é lido do banco).

Stack completa em containers: `make start`. As portas são diferentes das do TS para as duas stacks rodarem ao mesmo tempo (collector em 4327/4328, Grafana em 3002, login `admin` com `GRAFANA_ADMIN_PASSWORD`). Todas escutam só em `127.0.0.1`.

## Comandos

```bash
make dev           # gleam run
make test          # gleam test (não precisa de Docker)
make test-db       # + test/integration contra o Postgres do compose (banco boilerplate_test)
make check         # format --check + testes (o que o CI roda)
make migrate       # aplica ./migrations com Flyway
make migrate-info  # status das migrations
make docs          # onde fica o Swagger UI
```

## Diferenças em relação ao TypeScript

- **Migrations**: V1–V10 são cópias das do TS.
- **`details` das atividades suspeitas**: o contrato do TS aceita um JSON livre (`details?: unknown`) que nenhum módulo usa; aqui ele não existe e a coluna fica `NULL`.
- **Senha com PBKDF2 em vez de bcrypt**: bcrypt/argon2 na BEAM precisam de NIF em C. Por isso os hashes não são compatíveis com o banco do TS: um usuário criado pela API TS não consegue logar aqui com a mesma senha.
- **Testes**: os testes HTTP usam fakes em memória (as "transações" deles fazem rollback de verdade, com snapshot das tabelas). Os repositórios do plans também têm testes contra Postgres real em `test/integration`, que rodam com `make test-db` e no CI.
- **`TIMESTAMPTZ`**: o driver (`pg_types`) devolve essas colunas como tupla de data, e não como o inteiro que o `pog` espera. Os repositórios de tokens de verificação e do security leem essas colunas com `AT TIME ZONE 'UTC'`; o `created_at` de `billing_customers` nunca é lido.
- **IP do cliente**: o wisp não expõe o endereço do socket, então o `main.gleam` o coloca no header `x-client-ip`, sobrescrevendo o que o cliente mandar. O rate limit conta por esse IP.
- **Status desconhecido no webhook**: o TS rejeita com `invalidSubscriptionStatus` um status de gateway que "vazou" do adapter. Aqui o contrato só aceita os seis status locais, então esse caso não compila e o erro não existe.
- **Stripe sem SDK**: as chamadas usam a API REST (form-encoded) e a assinatura do webhook é verificada à mão (HMAC-SHA256 de `t.corpo`, tolerância de 5 min, como os SDKs). O período da assinatura é lido dos items (API "basil") com fallback para o topo (APIs antigas), em vez de fixar uma versão da API.
- **OpenAPI escrito à mão**: não há Zod para gerar o documento, então cada módulo descreve as suas rotas em `infra/http/*_docs.gleam`. Um teste garante que toda rota documentada existe no router. O Swagger UI vem de CDN (`unpkg`), numa versão fixa com hashes SRI.
- **`APP_ENV` em vez de `NODE_ENV`** para o `deployment.environment.name`.
- **`db.statement`**: o TS apaga o SQL dos spans do Postgres; o `pgo` manda o SQL (sem os parâmetros).
- **Mock em produção**: com `PAYMENT_GATEWAY=mock` o gateway é um actor iniciado pelo container; os testes usam o mesmo mock, programado por funções (`set_next_event`, `fail`, `calls`).
