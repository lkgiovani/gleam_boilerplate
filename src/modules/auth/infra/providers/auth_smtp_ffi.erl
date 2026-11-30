-module(auth_smtp_ffi).
-export([send/9]).

send(Host, Port, User, Password, FromAddress, FromName, To, Subject, Html) ->
    Mail = mimemail:encode({
        <<"text">>, <<"html">>,
        [
            {<<"From">>, <<FromName/binary, " <", FromAddress/binary, ">">>},
            {<<"To">>, To},
            {<<"Subject">>, Subject}
        ],
        #{content_type_params => [{<<"charset">>, <<"utf-8">>}]},
        Html
    }),
    Auth = case User of
        {some, Name} ->
            [{auth, always}, {username, Name}, {password, option(Password)}];
        none ->
            [{auth, never}]
    end,
    Options = [
        {relay, Host},
        {port, Port},
        {no_mx_lookups, true},
        {tls, if_available},
        {retries, 0}
        | Auth
    ],
    try gen_smtp_client:send_blocking({FromAddress, [To], Mail}, Options) of
        Receipt when is_binary(Receipt) -> {ok, nil};
        Other -> {error, format(Other)}
    catch
        Class:Reason -> {error, format({Class, Reason})}
    end.

option({some, Value}) -> Value;
option(none) -> <<>>.

format(Term) ->
    unicode:characters_to_binary(io_lib:format("~0p", [Term])).
