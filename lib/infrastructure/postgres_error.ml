let starts_with ~prefix value =
  String.length value >= String.length prefix
  && String.sub value 0 (String.length prefix) = prefix

let find_substring ~substring value =
  let substring_length = String.length substring in
  let value_length = String.length value in
  let rec search offset =
    if offset + substring_length > value_length then None
    else if String.sub value offset substring_length = substring then Some offset
    else search (offset + 1)
  in
  search 0

let constraint_name message =
  let marker = "constraint \"" in
  match find_substring ~substring:marker message with
  | None -> None
  | Some marker_offset ->
      let start = marker_offset + String.length marker in
      String.index_from_opt message start '\"'
      |> Option.map (fun finish -> String.sub message start (finish - start))

let postgres_metadata (error : Caqti_error.t) =
  match error with
  | `Request_failed
      ({ msg = Caqti_driver_postgresql.Connection_error_msg _; _ } :
        Caqti_error.query_error)
  | `Response_failed
      ({ msg = Caqti_driver_postgresql.Connection_error_msg _; _ } :
        Caqti_error.query_error) ->
      Some `Connection_failure
  | `Request_failed
      ({ msg = Caqti_driver_postgresql.Result_error_msg metadata; _ } :
        Caqti_error.query_error)
  | `Response_failed
      ({ msg = Caqti_driver_postgresql.Result_error_msg metadata; _ } :
        Caqti_error.query_error) ->
      Some (`Result (metadata.sqlstate, metadata.error_message))
  | _ -> None

let query_cause (error : Caqti_error.t) =
  match error with
  | (`Request_failed _ | `Response_failed _) as error ->
      Some (Caqti_error.cause error)
  | _ -> None

let rec classify (error : Caqti_error.t) =
  match postgres_metadata error with
  | Some `Connection_failure -> App_error.Unavailable
  | Some (`Result ("57014", _)) -> App_error.Timeout
  | Some (`Result (sqlstate, _)) when starts_with ~prefix:"08" sqlstate ->
      App_error.Unavailable
  | Some (`Result (("57P01" | "57P02" | "57P03"), _)) ->
      App_error.Unavailable
  | Some (`Result (_, message)) -> (
      match query_cause error with
      | Some (#Caqti_error.integrity_constraint_violation) ->
          App_error.Constraint_violation (constraint_name message)
      | Some (#Caqti_error.insufficient_resources) -> App_error.Unavailable
      | Some `Unspecified__don't_match | None -> App_error.Unexpected)
  | None -> (
      match error with
      | `Connect_failed _ -> App_error.Unavailable
      | `Post_connect nested -> classify (nested :> Caqti_error.t)
      | (`Request_failed _ | `Response_failed _) as query_error -> (
          match Caqti_error.cause query_error with
          | #Caqti_error.integrity_constraint_violation ->
              App_error.Constraint_violation None
          | #Caqti_error.insufficient_resources -> App_error.Unavailable
          | `Unspecified__don't_match -> App_error.Unexpected)
      | `Load_rejected _
      | `Load_failed _
      | `Connect_rejected _
      | `Encode_rejected _
      | `Encode_failed _
      | `Decode_rejected _
      | `Response_rejected _ ->
          App_error.Unexpected)

let to_app_error ~operation (error : Caqti_error.t) =
  App_error.infrastructure_failure ~component:"postgresql" ~operation
    ~kind:(classify error) ~diagnostic:(Caqti_error.show error)

let known_conflict ~constraints = function
  | App_error.Infrastructure_failure
      { kind = Constraint_violation (Some constraint_name); _ } as error -> (
      match List.assoc_opt constraint_name constraints with
      | Some resource -> App_error.Conflict resource
      | None -> error)
  | error -> error
