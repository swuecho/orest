(** A per-request deadline.

    When a deadline is configured, {!Server.handler} installs {!middleware} inside the
    CORS and correlation middleware and outside exception rendering. The handler runs
    with {!App_kernel.App_effect.run_with_deadline}, so a database call or an outbound
    HTTP call can read the remaining budget through {!App_kernel.App_effect.remaining}
    and bound itself with {!App_kernel.App_effect.within_deadline}. A request that
    outlives the deadline is cancelled and answered as a [Timeout] infrastructure
    failure. *)

val middleware :
  respond:(Dream.request -> App_error.t -> Dream.response Lwt.t) ->
  request_timeout_seconds:float option ->
  Dream.middleware
(** [middleware ~respond ~request_timeout_seconds] is the deadline watchdog. With [None]
    it is the identity. *)
