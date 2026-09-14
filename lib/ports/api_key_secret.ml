type generated = { secret : string; prefix : string; token_hash : string }

type t = {
  generate : unit -> generated;
  hash : string -> string;
  is_key : string -> bool;
}
