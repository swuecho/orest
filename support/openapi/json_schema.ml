(* A validator for the JSON Schema subset that the framework's schema derivation emits.
   It exists so the documented contract can be checked against real values: an API's
   tests validate the examples the mock produces, and the HTTP harness validates the
   responses handlers actually send, so a codec that drifts from its schema fails a test
   instead of a client. Only the keywords the derivation produces are interpreted;
   unknown keywords (including [x-component-name] and [x-brand]) are ignored. Derived
   request codecs also use this validator for their supported field constraints;
   the deriver rejects constraints this runtime cannot enforce. *)

type error = { path : string; message : string }
(** A violation at [path], a JSONPath-like location rooted at ["$"]. *)

let pp_error formatter { path; message } =
  Format.fprintf formatter "%s: %s" path message

let type_of = function
  | `Null -> "null"
  | `Bool _ -> "boolean"
  | `Int _ | `Intlit _ -> "integer"
  | `Float _ -> "number"
  | `String _ -> "string"
  | `Assoc _ -> "object"
  | `List _ -> "array"

let with_article name =
  match name with
  | "null" -> name
  | "integer" | "object" | "array" -> "an " ^ name
  | _ -> "a " ^ name

(* [must be a string or null, not an integer] *)
let type_mismatch expected value =
  Printf.sprintf "must be %s, not %s"
    (String.concat " or " (List.map with_article expected))
    (with_article (type_of value))

let matches_type expected value =
  match expected with
  | "null" -> value = `Null
  | "boolean" -> ( match value with `Bool _ -> true | _ -> false)
  | "string" -> ( match value with `String _ -> true | _ -> false)
  | "integer" -> (
      match value with
      | `Int _ | `Intlit _ -> true
      | `Float number -> Float.is_integer number
      | _ -> false)
  | "number" -> ( match value with `Int _ | `Intlit _ | `Float _ -> true | _ -> false)
  | "object" -> ( match value with `Assoc _ -> true | _ -> false)
  | "array" -> ( match value with `List _ -> true | _ -> false)
  (* An unknown type keyword is left to the producer; do not invent a violation. *)
  | _ -> true

let error path message = [ { path; message } ]
let member name fields = List.assoc_opt name fields

let string_list = function
  | Some (`List values) ->
      List.filter_map (function `String value -> Some value | _ -> None) values
  | _ -> []

let int_of_json = function
  | Some (`Int value) -> Some value
  | Some (`Intlit value) -> int_of_string_opt value
  | Some (`Float value) -> Some (int_of_float value)
  | _ -> None

let float_of_json = function
  | Some (`Int value) -> Some (float_of_int value)
  | Some (`Intlit value) -> float_of_string_opt value
  | Some (`Float value) -> Some value
  | _ -> None

(* A [pattern] is an ECMA-262 regular expression; ocaml-re's Perl syntax covers the
   common subset (classes, anchors, groups, repetition, alternation) but not
   lookaround or backreferences. Patterns repeat across requests, so each is compiled
   once. A pattern ocaml-re cannot read never matches, rather than raising. *)
let compiled =
  let cache = Hashtbl.create 16 in
  fun pattern ->
    match Hashtbl.find_opt cache pattern with
    | Some regex -> regex
    | None ->
        let regex =
          try Re.compile (Re.Perl.re pattern)
          with Re.Perl.Parse_error | Re.Perl.Not_supported -> Re.compile Re.empty
        in
        Hashtbl.add cache pattern regex;
        regex

let rec check path schema value =
  match schema with
  | `Bool true -> []
  | `Bool false -> error path "no value is allowed here"
  | `Assoc fields -> check_fields path fields value
  | `List branches -> check_any_of path branches value
  | _ -> []

and check_fields path fields value =
  let errors = ref [] in
  let add = function [] -> () | found -> errors := !errors @ found in
  (match member "const" fields with
  | Some expected when expected <> value ->
      add (error path (Printf.sprintf "expected %s" (Yojson.Safe.to_string expected)))
  | _ -> ());
  (match member "enum" fields with
  | Some (`List allowed) when not (List.mem value allowed) ->
      add (error path "is not one of the allowed values")
  | _ -> ());
  (match member "type" fields with
  | Some (`String expected) ->
      if not (matches_type expected value) then
        add (error path (type_mismatch [ expected ] value))
  | Some (`List types) ->
      let names =
        List.filter_map (function `String name -> Some name | _ -> None) types
      in
      if names <> [] && not (List.exists (fun name -> matches_type name value) names)
      then add (error path (type_mismatch names value))
  | _ -> ());
  add (check_object path fields value);
  add (check_array path fields value);
  add (check_string path fields value);
  add (check_number path fields value);
  (match member "anyOf" fields with
  | Some (`List branches) -> add (check_any_of path branches value)
  | _ -> ());
  (match member "oneOf" fields with
  | Some (`List branches) -> add (check_one_of path branches value)
  | _ -> ());
  (match member "allOf" fields with
  | Some (`List parts) -> List.iter (fun part -> add (check path part value)) parts
  | _ -> ());
  !errors

and check_object path fields value =
  match value with
  | `Assoc entries ->
      let properties =
        match member "properties" fields with
        | Some (`Assoc properties) -> properties
        | _ -> []
      in
      let required = string_list (member "required" fields) in
      let missing =
        List.filter (fun name -> not (List.mem_assoc name entries)) required
      in
      let missing_errors =
        List.map
          (fun name -> { path = path ^ "." ^ name; message = "is required" })
          missing
      in
      let property_errors =
        List.concat_map
          (fun (name, item) ->
            match List.assoc_opt name properties with
            | Some schema -> check (path ^ "." ^ name) schema item
            | None -> [])
          entries
      in
      let additional_errors =
        match member "additionalProperties" fields with
        | Some (`Bool false) ->
            List.filter_map
              (fun (name, _) ->
                if List.mem_assoc name properties then None
                else
                  Some
                    { path = path ^ "." ^ name; message = "is not an allowed property" })
              entries
        | _ -> []
      in
      missing_errors @ property_errors @ additional_errors
  | _ -> []

and check_array path fields value =
  match value with
  | `List items ->
      let length = List.length items in
      let bound name message =
        match int_of_json (member name fields) with
        | Some limit -> (
            match name with
            | "minItems" when length < limit ->
                error path (Printf.sprintf "%s (%d < %d)" message length limit)
            | "maxItems" when length > limit ->
                error path (Printf.sprintf "%s (%d > %d)" message length limit)
            | _ -> [])
        | None -> []
      in
      let size_errors =
        bound "minItems" "has too few items" @ bound "maxItems" "has too many items"
      in
      let prefix_items =
        match member "prefixItems" fields with Some (`List prefix) -> prefix | _ -> []
      in
      let items_schema =
        match member "items" fields with
        | Some (`Bool true) -> None
        | Some (`Bool false) -> Some (`Bool false)
        | Some schema -> Some schema
        | None -> None
      in
      let item_errors =
        List.concat_map
          (fun (index, item) ->
            let item_path = Printf.sprintf "%s[%d]" path index in
            match List.nth_opt prefix_items index with
            | Some schema -> check item_path schema item
            | None -> (
                match items_schema with
                | Some schema -> check item_path schema item
                | None -> []))
          (List.mapi (fun index item -> (index, item)) items)
      in
      size_errors @ item_errors
  | _ -> []

and check_string path fields value =
  match value with
  | `String text ->
      let rec count offset length =
        if offset >= String.length text then length
        else
          let decoded = String.get_utf_8_uchar text offset in
          count (offset + Uchar.utf_decode_length decoded) (length + 1)
      in
      let length = count 0 0 in
      let bound name comparison message =
        match int_of_json (member name fields) with
        | Some limit when comparison length limit ->
            error path (Printf.sprintf "%s (%d vs %d)" message length limit)
        | _ -> []
      in
      let pattern =
        match member "pattern" fields with
        | Some (`String pattern) when not (Re.execp (compiled pattern) text) ->
            error path
              (match member "description" fields with
              | Some (`String expected) -> "must be " ^ expected
              | _ -> Printf.sprintf "does not match the pattern /%s/" pattern)
        | _ -> []
      in
      bound "minLength" ( < ) "is shorter than the minimum length"
      @ bound "maxLength" ( > ) "is longer than the maximum length"
      @ pattern
  | _ -> []

and check_number path fields value =
  match float_of_json (Some value) with
  | None -> []
  | Some number ->
      let bound name comparison message =
        match float_of_json (member name fields) with
        | Some limit when comparison number limit ->
            error path (Printf.sprintf "%s (%g vs %g)" message number limit)
        | _ -> []
      in
      let divisor =
        match float_of_json (member "multipleOf" fields) with
        | Some divisor when divisor > 0. && not (Float.is_integer (number /. divisor))
          ->
            error path (Printf.sprintf "is not a multiple of %g (%g)" divisor number)
        | _ -> []
      in
      bound "minimum" ( < ) "is below the minimum"
      @ bound "maximum" ( > ) "is above the maximum"
      @ bound "exclusiveMinimum" ( <= ) "is not above the exclusive minimum"
      @ bound "exclusiveMaximum" ( >= ) "is not below the exclusive maximum"
      @ divisor

(* When the value's JSON type rules out every branch but one, that branch's own errors
   say what is wrong: a too-long string in [anyOf [string; null]] is "too long", not
   "no allowed shape". When it rules out every branch, the types they allow do. *)
and check_any_of path branches value =
  if List.exists (fun branch -> check path branch value = []) branches then []
  else
    let admits = function
      | `Assoc fields -> (
          match member "type" fields with
          | Some (`String expected) -> matches_type expected value
          | Some (`List types) ->
              List.exists
                (function
                  | `String expected -> matches_type expected value | _ -> false)
                types
          | _ -> true)
      | _ -> true
    in
    match List.filter admits branches with
    | [ branch ] -> check path branch value
    | [] ->
        let types =
          List.concat_map
            (function
              | `Assoc fields -> (
                  match member "type" fields with
                  | Some (`String name) -> [ name ]
                  | types -> string_list types)
              | _ -> [])
            branches
        in
        error path (type_mismatch types value)
    | _ -> error path "does not match any allowed shape"

and check_one_of path branches value =
  let matches = List.filter (fun branch -> check path branch value = []) branches in
  match matches with
  | [ _ ] -> []
  | [] -> error path "does not match any allowed shape"
  | _ -> error path "matches more than one allowed shape"

let validate ~schema value =
  match check "$" schema value with [] -> Ok () | errors -> Error errors
