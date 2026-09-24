(** Accumulating validation, re-exported so [open Orest_web] is enough.

    Request codecs use it to turn a decoded body into the value a handler receives,
    collecting every field error. It is defined in the wrapped
    [orest-web.validation_support] library. *)

include module type of struct
  include Validation_support.Validation
end
