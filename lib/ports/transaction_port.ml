type t = {
  run :
    'a.
    operation:string ->
    Repository_set.t ->
    (Repository_set.t -> 'a App_effect.t) ->
    'a App_effect.t;
}
