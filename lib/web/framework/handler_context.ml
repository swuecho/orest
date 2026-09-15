type ('auth, 'params, 'body) t = { auth : 'auth; params : 'params Lazy.t; body : 'body }

let create ~auth ~params ~body = { auth; params = lazy params; body }
let create_lazy ~auth ~params ~body = { auth; params; body }
let auth context = context.auth
let params context = Lazy.force context.params
let body context = context.body
