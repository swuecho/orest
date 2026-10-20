(** The API's documented authentication: one bearer token scheme.

    A spec documents its security with these values; the composition root implements the
    specs with policies from [Authentication.bearer], which document exactly the same
    scheme, and [Endpoint.implement] rejects a pair that disagree. *)

val bearer : Authentication.Security.pair
