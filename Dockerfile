FROM ghcr.io/gleam-lang/gleam:v1.19.2-erlang-alpine AS build

WORKDIR /build

COPY gleam.toml manifest.toml ./
RUN gleam deps download

COPY src ./src
RUN gleam export erlang-shipment

FROM erlang:29-alpine AS runtime

WORKDIR /app

COPY --from=build /build/build/erlang-shipment ./

RUN addgroup -S app && adduser -S app -G app
USER app

EXPOSE 3333

ENTRYPOINT ["/app/entrypoint.sh"]
CMD ["run"]
