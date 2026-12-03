-module(auth_smtp_ffi).
-export([send/11]).

%% Sends one HTML email. Whatever the caller validated, nothing that could
%% break out of a header or of an SMTP command gets through here: the
%% addresses must be plain `local@domain` ones and no header value may carry
%% CR, LF or NUL.
send(Host, Port, User, Password, FromAddress, FromName, To, Subject, Html,
     RequireTls, TimeoutMs) ->
    case safe_address(To) andalso safe_address(FromAddress)
         andalso safe_header(FromName) andalso safe_header(Subject) of
        false ->
            {error, <<"refused: unsafe address or header value">>};
        true ->
            deliver(Host, Port, User, Password, FromAddress, FromName, To,
                    Subject, Html, RequireTls, TimeoutMs)
    end.

deliver(Host, Port, User, Password, FromAddress, FromName, To, Subject, Html,
        RequireTls, TimeoutMs) ->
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
        {timeout, TimeoutMs},
        {retries, 0}
        | tls(Host, Port, RequireTls) ++ Auth
    ],
    try gen_smtp_client:send_blocking({FromAddress, [To], Mail}, Options) of
        Receipt when is_binary(Receipt) -> {ok, nil};
        Other -> {error, format(Other)}
    catch
        Class:Reason -> {error, format({Class, Reason})}
    end.

%% With TLS required the session is encrypted before anything else is sent
%% (implicit TLS on 465, STARTTLS otherwise) and the certificate of the relay
%% is verified against the system CA store. Without it TLS is opportunistic,
%% for local relays that do not offer it.
tls(Host, Port, true) ->
    Verified = [{tls_options, verified(Host)}],
    case Port of
        465 -> [{ssl, true}, {tls, never} | Verified];
        _ -> [{tls, always} | Verified]
    end;
tls(_Host, _Port, false) ->
    [{tls, if_available}].

verified(Host) ->
    [
        {verify, verify_peer},
        {cacerts, public_key:cacerts_get()},
        {depth, 10},
        {server_name_indication, binary_to_list(Host)},
        {customize_hostname_check,
            [{match_fun, public_key:pkix_verify_hostname_match_fun(https)}]},
        {versions, ['tlsv1.2', 'tlsv1.3']}
    ].

safe_address(Address) ->
    byte_size(Address) =< 254 andalso
        re:run(Address,
               <<"\\A[A-Za-z0-9.!#$%&'*+/=?^_`{|}~-]+@[A-Za-z0-9-]+(\\.[A-Za-z0-9-]+)+\\z">>,
               [{capture, none}]) =:= match.

safe_header(Value) ->
    binary:match(Value, [<<"\r">>, <<"\n">>, <<0>>]) =:= nomatch.

option({some, Value}) -> Value;
option(none) -> <<>>.

format(Term) ->
    unicode:characters_to_binary(io_lib:format("~0p", [Term])).
