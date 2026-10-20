(* The types a client and a transport share; see the interface. *)

type request = {
  method_ : string;
  url : string;
  headers : (string * string) list;
  body : string option;
}

type response = { status : int; headers : (string * string) list; body : string }
type transport = request -> (response, string) result Lwt.t
