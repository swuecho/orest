(** The effect every handler returns, re-exported so [open Orest_web] is enough.

    An Lwt promise of a result whose error is {!App_error.t}. It is defined in the
    wrapped [orest-web.app_kernel] library, which layers that must not depend on the
    framework open directly. *)

include module type of struct
  include App_kernel.App_effect
end
