(** Cursor (keyset) pagination.

    A page is the items and the cursor of the next page. A cursor is an opaque token
    holding the sort key of the last item sent; the next page is "the rows after that
    key", which stays correct while rows are inserted or deleted and does not slow down
    as [OFFSET] does on a deep page.

    {[
    let entry_cursor =
      Page.cursor
        ~encode:(fun (name, id) -> `List [ `String name; `Int id ])
        ~decode:(function
          | `List [ `String name; `Int id ] -> Ok (name, id)
          | _ -> Error "expected [name, id]")

    let list_entries =
      Spec.get ~operation_id:"listEntries" ~security
        ~response:(Response.json (Page.response entry_codec))
        Route.(root / "entries" /? Page.query entry_cursor)

    (* The handler reads limit + 1 rows after [after], in key order. *)
    let handler (page : _ Page.request) () () =
      let+ rows = fetch ~after:page.after ~limit:(page.limit + 1) in
      Page.of_rows entry_cursor ~limit:page.limit ~key:(fun e -> (e.name, e.id)) rows
    ]} *)

type 'a t = 'a Api_codec.Response.page = {
  items : 'a list;
  next_cursor : string option;
}

val response :
  ?component:string ->
  ('a, 'wire) Api_codec.Response.t ->
  ('a t, 'wire t) Api_codec.Response.t
(** The response codec of a page: [{"items": [...], "next_cursor": "..." | null}]. *)

(** {1 Cursors} *)

type 'key cursor
(** How a sort key becomes a cursor and back. *)

val cursor :
  encode:('key -> Yojson.Safe.t) ->
  decode:(Yojson.Safe.t -> ('key, string) result) ->
  'key cursor
(** A cursor whose token is the key as JSON, base64url-encoded so it is safe in a URL. A
    cursor is opaque to clients but not secret: put nothing in a key that the client may
    not see. A forged cursor only moves where the page starts. *)

val int_cursor : int cursor
val string_cursor : string cursor
val token : 'key cursor -> 'key -> string
val read : 'key cursor -> string -> ('key, string) result

(** {1 Requests} *)

type 'key request = {
  after : 'key option;  (** The key of the last item already sent; [None] on page 1. *)
  limit : int;  (** How many items the page may hold. *)
}

val query :
  ?default_limit:int ->
  ?max_limit:int ->
  'key cursor ->
  ('key request, 'key request) Request_decoder.t
(** The [cursor] and [limit] query inputs, for {!Route.( /? )}. [limit] defaults to
    [default_limit] (20) and must be between 1 and [max_limit] (100); a [cursor] that
    isn't one of this cursor's tokens is a [422] naming [cursor]. *)

(** {1 Responses} *)

val of_rows : 'key cursor -> limit:int -> key:('a -> 'key) -> 'a list -> 'a t
(** [of_rows cursor ~limit ~key rows] is the page for [rows] fetched in key order with
    [LIMIT limit + 1]: the first [limit] rows, and when there was one more, the cursor
    of the last row kept. Fetching one extra row is how a page knows there is a next one
    without a count. *)
