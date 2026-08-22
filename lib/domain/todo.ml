type t =
  { id : int64;
    title : string;
    completed : bool;
    order : int32 }

type create =
  { title : string;
    completed : bool;
    order : int32 }

type patch =
  { title : string option;
    completed : bool option;
    order : int32 option }
