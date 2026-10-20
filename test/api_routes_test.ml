(* Every route of every spec prints its inputs canonically: a request built from a
   canonical sample of each path parameter and query input reformats to exactly those
   samples. With the codec law [parse (print v) = Ok v] this pins each application
   codec at its call site, without a value of any argument type. A parameter with no
   sample fails the test, so a new one cannot go unchecked. *)

open OUnit2

let first values =
  match values with value :: _ -> value | [] -> assert_failure "empty"

let path_samples =
  [
    ("project", "7");
    ("team", "6");
    ("id", "3");
    ("number", "2");
    ("tag", "prod");
    ("comment", "5");
    ("user", "4");
  ]

let query_samples =
  [
    ("kind", Entry_kind.to_string (first Entry_kind.all));
    ("tag", "prod");
    ("status", Entry_status.to_string (first Entry_status.all));
    ("starred", "true");
    ("q", "checkout");
    ("limit", "20");
    ("offset", "40");
  ]

let sample operation_id samples name =
  match List.assoc_opt name samples with
  | Some value -> value
  | None -> assert_failure (operation_id ^ ": no sample for parameter " ^ name)

let substitute pattern path_params =
  String.split_on_char '/' pattern
  |> List.map (fun segment ->
      if String.starts_with ~prefix:":" segment then
        List.assoc (String.sub segment 1 (String.length segment - 1)) path_params
      else segment)
  |> String.concat "/"

let check (Spec.Any spec as any) =
  let contract = Spec.contract spec in
  let at location =
    List.filter_map
      (fun (parameter : Api_contract.parameter) ->
        if parameter.location = location then
          Some
            ( parameter.name,
              sample contract.operation_id
                (if location = `Path then path_samples else query_samples)
                parameter.name )
        else None)
      contract.parameters
  in
  let path_params = at `Path and query = at `Query in
  if at `Header <> [] then assert_failure (contract.operation_id ^ ": header samples");
  match Spec.reformat any (Http.request ~path_params ~query ()) with
  | Error _ -> assert_failure (contract.operation_id ^ ": a sample does not parse")
  | Ok target ->
      assert_equal ~msg:contract.operation_id ~printer:Fun.id
        (substitute contract.path path_params)
        target.path;
      assert_equal ~msg:contract.operation_id query target.query

let test_every_route_prints_canonically _ =
  let specs = Orest_web_runtime.Health.specs () @ Api_specs.all () in
  assert_equal ~printer:string_of_int 57 (List.length specs);
  List.iter check specs

let () =
  run_test_tt_main
    ("api routes"
    >::: [ "every route prints canonically" >:: test_every_route_prints_canonically ])
