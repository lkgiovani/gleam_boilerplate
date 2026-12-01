-module(telemetry_test_ffi).

-export([silence/0]).

%% The SDK starts before the tests with its default exporter. Restarted
%% without exporters, the spans the tests create go nowhere.
silence() ->
    _ = application:stop(opentelemetry),
    ok = application:set_env(opentelemetry, traces_exporter, none),
    {ok, _} = application:ensure_all_started(opentelemetry),
    nil.
