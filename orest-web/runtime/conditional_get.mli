(** Entity tags and conditional [GET] (RFC 9110 §8.8.3, §13.1.2).

    A successful [GET] or [HEAD] response with a body gets a strong [ETag]: a digest of
    the body, unless the handler set its own. A request whose [If-None-Match] names that
    tag (or is [*]) is answered [304 Not Modified] with no body, so a client that
    already holds the representation revalidates it without downloading it again.

    Tags are compared weakly, as [If-None-Match] requires, and a [-gzip] suffix
    {!Compression} added is ignored, so a tag a client received compressed still
    matches. A streamed response ({!Orest_web.Http.is_streamed}) is never read or
    tagged. *)

val middleware : Http.middleware

val etag_of_body : string -> string
(** The quoted strong tag for a body. *)

val matches : if_none_match:string -> string -> bool
(** Whether an [If-None-Match] value names the tag. *)
