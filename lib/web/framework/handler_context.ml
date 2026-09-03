type ('auth, 'params, 'body) t = { auth : 'auth; params : 'params; body : 'body }

let create ~auth ~params ~body = { auth; params; body }
let auth context = context.auth
let params context = context.params
let body context = context.body
