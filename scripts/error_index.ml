(* Render the error codes as a human-readable table.

   The status and code for every error live in one exhaustive match in the framework, so
   this table is derived from the same values the server answers with: it enumerates a
   representative of each [App_error.t] and [Request_error.t] constructor and reads the
   code, status, and scope back. The enumerated code set is compared with
   [Error_policy.framework_error_codes], so a constructor that introduces a new code
   fails this script until the table is regenerated. *)

let read_file path =
  let channel = open_in_bin path in
  Fun.protect
    ~finally:(fun () -> close_in channel)
    (fun () -> really_input_string channel (in_channel_length channel))

let write_file path contents =
  let channel = open_out path in
  Fun.protect
    ~finally:(fun () -> close_out channel)
    (fun () -> output_string channel contents)

let infrastructure_failure kind =
  App_error.infrastructure_failure ~component:"" ~operation:"" ~kind ~diagnostic:""

(* One representative per constructor, labelled with the constructor. A constructor that
   maps to an existing code is grouped with it. *)
let application_cases : (string * App_error.t) list =
  [
    ("App_error.Invalid_input", App_error.Invalid_input []);
    ("App_error.Missing_token", App_error.Missing_token);
    ("App_error.Unauthorized", App_error.Unauthorized);
    ("App_error.Invalid_credentials", App_error.Invalid_credentials);
    ("App_error.Forbidden", App_error.Forbidden "");
    ("App_error.Conflict", App_error.Conflict "");
    ("App_error.Not_found", App_error.Not_found "");
    ("App_error.Method_not_allowed", App_error.Method_not_allowed []);
    ("App_error.Too_many_requests", App_error.Too_many_requests);
    ( "App_error.Infrastructure_failure (Unavailable)",
      infrastructure_failure App_error.Unavailable );
    ( "App_error.Infrastructure_failure (Timeout)",
      infrastructure_failure App_error.Timeout );
    ( "App_error.Infrastructure_failure (Constraint_violation)",
      infrastructure_failure (App_error.Constraint_violation None) );
    ( "App_error.Infrastructure_failure (Unexpected)",
      infrastructure_failure App_error.Unexpected );
    ( "App_error.Application_error (unregistered)",
      App_error.application ~name:"__unregistered__" ~message:"" );
  ]

let request_cases : (string * Request_error.t) list =
  [
    ("Request_error.Malformed_body", Request_error.Malformed_body "");
    ("Request_error.Payload_too_large", Request_error.Payload_too_large);
    ("Request_error.Unsupported_media_type", Request_error.Unsupported_media_type);
  ]

type row = { code : string; status : int; scope : string; origins : string list }

let group cases ~code_of ~status_of ~scope =
  let table = Hashtbl.create 16 in
  List.iter
    (fun (origin, error) ->
      let code = code_of error in
      let status = Dream.status_to_int (status_of error) in
      match Hashtbl.find_opt table code with
      | Some (_, origins) -> Hashtbl.replace table code (status, origins @ [ origin ])
      | None -> Hashtbl.add table code (status, [ origin ]))
    cases;
  Hashtbl.to_seq table |> List.of_seq
  |> List.map (fun (code, (status, origins)) ->
      { code; status; scope = scope status; origins })

let check_codes what expected actual =
  let expected = List.sort_uniq String.compare expected in
  let actual = List.sort_uniq String.compare actual in
  if expected <> actual then begin
    Printf.eprintf
      "%s codes differ: framework lists [%s] but the constructors produce [%s]\n" what
      (String.concat ", " expected) (String.concat ", " actual);
    exit 1
  end

let () =
  let check = ref None in
  let update = ref None in
  let output = ref None in
  let options =
    [
      ( "--check",
        Arg.String (fun path -> check := Some path),
        "Exit non-zero if FILE is not the current table" );
      ( "--update",
        Arg.String (fun path -> update := Some path),
        "Write the table to FILE" );
      ( "--output",
        Arg.String (fun path -> output := Some path),
        "Write the table to FILE" );
    ]
  in
  Arg.parse options
    (fun _ -> raise (Arg.Bad "unexpected positional argument"))
    "error_index [--output FILE | --check FILE | --update FILE]";
  let application_rows =
    group application_cases ~code_of:Error_policy.error_code
      ~status_of:Error_policy.status_of_error ~scope:(fun status ->
        let documented =
          Error_policy.error_catalogue ()
          |> List.map (fun (status, _) -> Dream.status_to_int status)
        in
        if List.mem status documented then "operation" else "router")
  in
  let request_rows =
    group request_cases ~code_of:Error_policy.request_error_code
      ~status_of:Error_policy.status_of_request_error ~scope:(fun _ -> "request")
  in
  check_codes "application" Error_policy.framework_error_codes
    (List.map (fun (_, error) -> Error_policy.error_code error) application_cases);
  check_codes "request" Error_policy.request_error_codes
    (List.map (fun (_, error) -> Error_policy.request_error_code error) request_cases);
  let rows =
    List.sort
      (fun left right -> String.compare left.code right.code)
      (application_rows @ request_rows)
  in
  let line cells = "| " ^ String.concat " | " cells ^ " |" in
  let table =
    line [ "Code"; "Status"; "Scope"; "Produced by" ]
    :: line [ "---"; "---"; "---"; "---" ]
    :: List.map
         (fun row ->
           line
             [
               row.code;
               string_of_int row.status;
               row.scope;
               String.concat ", " row.origins;
             ])
         rows
  in
  let content =
    String.concat "\n"
      ([
         "# Error index";
         "";
         "Generated by `make errors`; verified by `make contract-check`. Do not edit by";
         "hand. Every [code] the default error body can carry, with its HTTP status and";
         "the constructors that produce it. [operation] errors are documented on every";
         "operation; [router] errors are answered by the server's routing fallback;";
         "[request] errors share the body schema and are produced by request decoding.";
         "";
       ]
      @ table)
    ^ "\n"
  in
  match (!check, !update, !output) with
  | Some path, _, _ ->
      if Sys.file_exists path && read_file path = content then
        Printf.printf "error index matches %s (%d codes)\n" path (List.length rows)
      else begin
        Printf.eprintf
          "error index %s is stale; run `make errors-baseline` to regenerate it\n" path;
        exit 1
      end
  | _, Some path, _ | _, _, Some path -> write_file path content
  | None, None, None -> print_string content
