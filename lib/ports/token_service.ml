type t = { issue : User_id.t -> string; verify : string -> User_id.t option }

let create ~issue ~verify = { issue; verify }
