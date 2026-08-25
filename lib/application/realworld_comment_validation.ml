type create = Create of string

let create value =
  Validation.map
    (fun body -> Create body)
    (Validation.string ~field:"body"
       [ ((fun body -> body <> ""), "can't be blank") ]
       value)
