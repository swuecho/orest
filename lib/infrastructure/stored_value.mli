(** Safe conversion of values read from persistent storage into domain types. *)

val parse :
  operation:string ->
  field:string ->
  (string -> ('a, string) result) ->
  string ->
  ('a, App_error.t) result

val parse_list :
  operation:string ->
  field:string ->
  (string -> ('a, string) result) ->
  string list ->
  ('a list, App_error.t) result

val parse_option :
  operation:string ->
  field:string ->
  (string -> ('a, string) result) ->
  string option ->
  ('a option, App_error.t) result

val map_list :
  ('a -> ('b, App_error.t) result) -> 'a list -> ('b list, App_error.t) result

val map_first :
  ('a -> ('b, App_error.t) result) -> 'a list -> ('b option, App_error.t) result
