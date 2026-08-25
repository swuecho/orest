let non_blank value =
  if String.trim value = "" then
    Error (Validate.BaseError { code = "blank"; params = [] })
  else Ok ()

type request = {
  title : string [@custom non_blank];
  subtitle : (string[@custom non_blank]) option;
}
[@@deriving validate]

let () =
  assert (Result.is_ok (validate_request { title = "title"; subtitle = None }));
  assert (Result.is_error (validate_request { title = " "; subtitle = None }));
  assert
    (Result.is_error
       (validate_request { title = "title"; subtitle = Some " " }))
