-module(telemetry_ffi).

-export([setup/4, request_started/2, request_finished/4, request_body_size/3,
         set_request_id/1, correlate/2]).

-define(DURATION, 'http.server.request.duration').
-define(ACTIVE, 'http.server.active_requests').
-define(BODY_SIZE, 'http.server.request.body.size').

%% The OTP applications of the SDK start before `main` with the default
%% configuration. They are restarted here with the resource of this service,
%% then the HTTP instruments and the OTLP log handler are added. The exporters
%% read OTEL_EXPORTER_OTLP_ENDPOINT themselves (default http://localhost:4318).
setup(ServiceName, Version, Environment, MetricIntervalMs) ->
    _ = application:stop(opentelemetry_experimental),
    _ = application:stop(opentelemetry),
    ok = application:set_env(opentelemetry, resource,
                             #{service => #{name => ServiceName, version => Version},
                               deployment => #{environment => #{name => Environment}}}),
    ok = application:set_env(opentelemetry_experimental, readers,
                             [#{module => otel_metric_reader,
                                config => #{exporter => {otel_exporter_metrics_otlp, #{}},
                                            export_interval_ms => MetricIntervalMs}}]),
    {ok, _} = application:ensure_all_started(opentelemetry_experimental),
    create_instruments(),
    ok = logger:add_handler(otel, otel_log_handler,
                            #{exporter => {otel_exporter_logs_otlp, #{}},
                              filters => [{correlation, {fun ?MODULE:correlate/2, []}}]}),
    nil.

create_instruments() ->
    Meter = opentelemetry_experimental:get_meter(),
    otel_histogram:create(Meter, ?DURATION,
                          #{description => <<"Duration of HTTP server requests">>,
                            unit => s,
                            advisory_params => #{explicit_bucket_boundaries =>
                                [0.005, 0.01, 0.025, 0.05, 0.075, 0.1, 0.25, 0.5,
                                 0.75, 1.0, 2.5, 5.0, 7.5, 10.0]}}),
    otel_updown_counter:create(Meter, ?ACTIVE,
                               #{description => <<"Number of active HTTP server requests">>,
                                 unit => '{request}'}),
    otel_histogram:create(Meter, ?BODY_SIZE,
                          #{description => <<"Size of HTTP server request bodies">>,
                            unit => 'By',
                            advisory_params => #{explicit_bucket_boundaries =>
                                [100.0, 1000.0, 10000.0, 100000.0, 1000000.0, 10000000.0]}}),
    ok.

request_started(Method, Route) ->
    record(otel_updown_counter, ?ACTIVE, 1, route(Method, Route)).

request_finished(Method, Route, Status, Seconds) ->
    record(otel_histogram, ?DURATION, Seconds,
           (route(Method, Route))#{<<"http.response.status_code">> => Status}),
    record(otel_updown_counter, ?ACTIVE, -1, route(Method, Route)).

request_body_size(Method, Route, Bytes) ->
    record(otel_histogram, ?BODY_SIZE, Bytes, route(Method, Route)).

route(Method, Route) ->
    #{<<"http.request.method">> => Method, <<"http.route">> => Route}.

record(otel_histogram, Name, Value, Attributes) ->
    _ = otel_histogram:record(otel_ctx:get_current(), opentelemetry_experimental:get_meter(),
                              Name, Value, Attributes),
    nil;
record(otel_updown_counter, Name, Value, Attributes) ->
    _ = otel_updown_counter:add(otel_ctx:get_current(), opentelemetry_experimental:get_meter(),
                                Name, Value, Attributes),
    nil.

%% Every log line of the request process carries its id.
set_request_id(RequestId) ->
    logger:update_process_metadata(#{request_id => RequestId}),
    nil.

%% Logger filter of the OTLP handler: keeps only the metadata worth exporting
%% and names the correlation ids as Loki/Grafana expect them (traceId, spanId,
%% requestId; see monitoring/loki-config.yaml).
correlate(Event = #{meta := Meta}, _) ->
    Kept = maps:with([time, otel_trace_id, otel_span_id, otel_trace_flags], Meta),
    Ids = maps:fold(fun(otel_trace_id, Id, Acc) -> Acc#{traceId => Id};
                       (otel_span_id, Id, Acc) -> Acc#{spanId => Id};
                       (request_id, Id, Acc) -> Acc#{requestId => Id};
                       (_, _, Acc) -> Acc
                    end, #{}, Meta),
    Event#{meta := maps:merge(Kept, Ids)}.
