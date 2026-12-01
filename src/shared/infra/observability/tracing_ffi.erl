-module(tracing_ffi).

-export([with_span/4, set_attributes/1, set_error/2, update_name/1,
         continue_trace/1]).

with_span(Name, Kind, Attributes, Body) ->
    Options = #{kind => Kind, attributes => with_request_id(attributes(Attributes))},
    otel_tracer:with_span(opentelemetry:get_tracer(), Name, Options,
                          fun(_SpanCtx) -> Body() end).

set_attributes(Attributes) ->
    _ = otel_span:set_attributes(otel_tracer:current_span_ctx(), attributes(Attributes)),
    nil.

set_error(Type, Message) ->
    SpanCtx = otel_tracer:current_span_ctx(),
    _ = otel_span:set_attribute(SpanCtx, <<"error.type">>, Type),
    _ = otel_span:set_status(SpanCtx, opentelemetry:status(error, Message)),
    nil.

update_name(Name) ->
    _ = otel_span:update_name(otel_tracer:current_span_ctx(), Name),
    nil.

continue_trace(Headers) ->
    _ = otel_propagator_text_map:extract(Headers),
    nil.

attributes(List) ->
    maps:from_list([{Key, Value} || {_, Key, Value} <- List]).

%% The request id set by the HTTP layer (logger metadata of the process).
with_request_id(Attributes) ->
    case logger:get_process_metadata() of
        #{request_id := RequestId} ->
            Attributes#{<<"http.request.header.x_request_id">> => RequestId};
        _ ->
            Attributes
    end.
