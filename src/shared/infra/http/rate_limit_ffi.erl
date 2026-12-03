-module(rate_limit_ffi).

-export([new/0, hit/3]).

%% One row per key: {Key, Count, ResetAtMs}. The window of a key starts at its
%% first request. The table belongs to the process that creates it; a sweeper
%% drops expired rows and stops with the table.
new() ->
    Table = ets:new(rate_limit, [set, public, {write_concurrency, true}]),
    spawn(fun() -> sweep(Table) end),
    Table.

%% Counts a request of Key and returns {Count, MillisecondsUntilReset}.
hit(Table, Key, WindowMs) ->
    Now = erlang:system_time(millisecond),
    case ets:lookup(Table, Key) of
        [{Key, _, ResetAt}] when ResetAt > Now ->
            {ets:update_counter(Table, Key, {2, 1}), ResetAt - Now};
        _ ->
            true = ets:insert(Table, {Key, 1, Now + WindowMs}),
            {1, WindowMs}
    end.

sweep(Table) ->
    receive after 60000 -> ok end,
    Now = erlang:system_time(millisecond),
    try ets:select_delete(Table, [{{'_', '_', '$1'}, [{'<', '$1', Now}], [true]}]) of
        _ -> sweep(Table)
    catch
        error:badarg -> ok
    end.
