(** The PostgreSQL adapter for {!Transaction_port}: the scoped-database transaction
    lifecycle, with every repository rebuilt on the scoped handle. *)

val create : Database.t -> Transaction_port.t
(** [create database] runs a callback's writes on one connection and commits only when
    it succeeds. Construct this once in the composition root and pass it to services;
    repositories built from the pool still execute one query per connection. *)
