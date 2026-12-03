-module(client_ip_ffi).
-export([parse_network/1, contains/2, is_address/1]).

%% A network is {{Bits, Integer}, PrefixLength}. "10.0.0.0/8", "fd00::/8" or a
%% single address ("127.0.0.1", "::1").
parse_network(Raw) ->
    case binary:split(Raw, <<"/">>) of
        [Address] ->
            case address(Address) of
                {ok, {Bits, _} = Parsed} -> {ok, {Parsed, Bits}};
                error -> {error, nil}
            end;
        [Address, Prefix] ->
            case {address(Address), prefix(Prefix)} of
                {{ok, {Bits, _} = Parsed}, {ok, Length}} when Length =< Bits ->
                    {ok, {Parsed, Length}};
                _ ->
                    {error, nil}
            end
    end.

contains({{Bits, Network}, Length}, Raw) ->
    case address(Raw) of
        {ok, {Bits, Value}} ->
            Shift = Bits - Length,
            (Value bsr Shift) =:= (Network bsr Shift);
        _ ->
            false
    end.

is_address(Raw) ->
    address(Raw) =/= error.

%% An IPv4-mapped IPv6 address (::ffff:a.b.c.d) counts as the IPv4 one.
address(Raw) ->
    case inet:parse_strict_address(binary_to_list(Raw)) of
        {ok, {A, B, C, D}} ->
            {ok, {32, (A bsl 24) bor (B bsl 16) bor (C bsl 8) bor D}};
        {ok, {0, 0, 0, 0, 0, 16#ffff, G, H}} ->
            {ok, {32, (G bsl 16) bor H}};
        {ok, {A, B, C, D, E, F, G, H}} ->
            Value = lists:foldl(
                fun(Group, Acc) -> (Acc bsl 16) bor Group end,
                0,
                [A, B, C, D, E, F, G, H]
            ),
            {ok, {128, Value}};
        {error, _} ->
            error
    end.

prefix(Raw) ->
    try binary_to_integer(Raw) of
        Length when Length >= 0 -> {ok, Length};
        _ -> error
    catch
        _:_ -> error
    end.
