(** Server-Sent Events: a response that keeps sending events to the client.

    A handler returns an ['a t]: a producer that is given [send] and calls it for each
    event, for as long as it likes. The endpoint's response is {!Response.events}, which
    encodes each event's data with a codec, writes it in the [text/event-stream] format,
    and keeps the connection alive with a comment while the producer is quiet. The
    stream ends when the producer's promise resolves, or when the client leaves: [send]
    then fails, which ends the producer too.

    {[
    let progress job () () =
      App_effect.return
        (Sse.make (fun send ->
             let rec loop percent =
               let* () = send (Sse.event ~id:(string_of_int percent) percent) in
               if percent = 100 then Lwt.return_unit
               else
                 let* () = Lwt_unix.sleep 0.5 in
                 loop (percent + 10)
             in
             loop 0))
    ]}

    A browser reconnects on its own after a dropped connection and sends the last [id]
    it saw as [Last-Event-ID]; declare that header as a route input to resume from it.
*)

type 'a event = {
  data : 'a;
  name : string option;  (** The [event:] field; [None] is a ["message"]. *)
  id : string option;  (** The [id:] field, echoed back as [Last-Event-ID]. *)
  retry : int option;  (** The [retry:] field: the client's reconnection delay, in ms. *)
}

val event : ?name:string -> ?id:string -> ?retry:int -> 'a -> 'a event

type !'a t
(** A stream of events, produced when the response is sent. *)

val make : (('a event -> unit Lwt.t) -> unit Lwt.t) -> 'a t
(** [make produce]: [produce send] sends events with [send], which resolves once the
    event has gone out. *)

val of_list : 'a event list -> 'a t
(** A stream that sends the events and ends. *)

(** {1 The wire format} *)

val format : ('a -> string) -> 'a event -> string
(** One event as the bytes sent for it: its fields, one [data:] line per line of the
    encoded data, and a blank line. *)

val keep_alive : string
(** A comment line, which a client ignores, sent to keep the connection open. *)

val parse : string -> string event list
(** The events in a [text/event-stream] body, their data as text: what a client reads.
    Comments are skipped, several [data:] lines join with newlines, and a block with no
    data is no event. *)

module Internal : sig
  val run : 'a t -> ('a event -> unit Lwt.t) -> unit Lwt.t
end
