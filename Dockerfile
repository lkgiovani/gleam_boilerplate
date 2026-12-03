# Base images pinned by digest: a rebuild uses exactly these bytes. To
# upgrade, change the tag and resolve the new digest
# (`docker buildx imagetools inspect <image>:<tag>`).
FROM ghcr.io/gleam-lang/gleam:v1.19.2-erlang-alpine@sha256:64b1df35a9611332d51f77c97f16f50ec97863162ba8824400ed4c8dff6378ac AS build

WORKDIR /build

COPY gleam.toml manifest.toml ./
RUN gleam deps download

COPY src ./src
RUN gleam export erlang-shipment

FROM erlang:29.1.3.0-alpine@sha256:3dafa493351d5cb1dba578c0b49219902a665c56e0b4a86ea6b08779902b1a5d AS runtime

WORKDIR /app

COPY --from=build /build/build/erlang-shipment ./

RUN addgroup -S app && adduser -S app -G app
USER app

EXPOSE 3333

ENTRYPOINT ["/app/entrypoint.sh"]
CMD ["run"]
