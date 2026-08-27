# Laziness, sequences, and streaming

OCaml offers several ways to defer or incrementally produce computation. They
have different memoization and resource-lifetime behavior.

## Lazy values

```ocaml
let configuration = lazy (load_configuration ())
let value = Lazy.force configuration
```

A lazy value computes at most once and memoizes either its result or raised
exception. Laziness is not asynchronous: forcing blocking work still blocks
the current domain and, in this repository, the Lwt scheduler.

## Sequences

`Seq.t` is conceptually a function producing either `Nil` or `Cons` of one
element and the rest of the sequence. It is pull-based and may be finite or
infinite:

```ocaml
let naturals = Seq.ints 0
let first_ten = naturals |> Seq.take 10 |> List.of_seq
```

Unlike `Lazy.t`, a sequence is not automatically memoized. Traversing it twice
may recompute effects.

## Lists versus sequences

Lists eagerly hold every element and are ideal for small finite query results.
Sequences can avoid intermediate collections but add closure calls and make
effect timing less obvious. Measure before replacing clear list code.

## Streaming resources

A sequence backed by a database cursor or file has a lifecycle problem: who
closes the resource if iteration stops early? Package streaming with an
explicit scope or fold:

```ocaml
val fold_rows : connection -> init:'a -> f:('a -> row -> 'a) -> 'a
```

The generated query modules expose folds for many-row queries. A scoped fold
keeps acquisition and cleanup under the provider's control and is often safer
than returning a lazy sequence that outlives its connection.

## Lwt streams

Asynchronous streams must additionally define backpressure, cancellation,
producer failure, and cleanup. Do not treat `Seq.t` as an asynchronous stream;
its next step executes synchronously.

