(** gzip response compression.

    A response is compressed when the request's [Accept-Encoding] accepts [gzip], its
    body is at least [min_bytes] (default 1024) and of a textual media type (JSON, any
    [text/*], JavaScript, XML, SVG), it has no [Content-Encoding] yet, and the
    compressed body is smaller. It then gets [Content-Encoding: gzip], and every
    compressible response gets [Vary: Accept-Encoding], so a cache keeps the encodings
    apart.

    A strong [ETag] becomes [<tag>-gzip] inside its quotes: a compressed body is a
    different representation, so it needs a different validator (RFC 9110 §8.8.3).
    {!Conditional_get} ignores the suffix when it compares. A streamed response is never
    buffered or compressed, so Server-Sent Events still arrive one at a time. *)

val middleware : ?min_bytes:int -> Dream.middleware

val accepts_gzip : string -> bool
(** Whether an [Accept-Encoding] value accepts [gzip] ([gzip] or [*] with a non-zero
    [q]). *)

val gzip : string -> string
(** The gzip encoding of a string. *)
