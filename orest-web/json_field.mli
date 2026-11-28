(** The tri-state PATCH field, re-exported so [open Orest_web] is enough.

    A field that is absent, explicitly [null], or set. It is defined in the wrapped
    [orest-web.dto_support] library, and the schema deriver recognizes it by the path
    [Json_field.t]. *)

include module type of struct
  include Dto_support.Json_field
end
