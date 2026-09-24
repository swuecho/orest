(** The application error model, re-exported so [open Orest_web] is enough.

    Error policies render these errors as HTTP responses. It is defined in the wrapped
    [orest-web.app_kernel] library, which layers that must not depend on the framework
    open directly. *)

include module type of struct
  include App_kernel.App_error
end
