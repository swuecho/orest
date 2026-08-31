type ('auth, 'params, 'body) t = {
  auth : 'auth;
  params : 'params;
  body : 'body;
  request : Dream.request;
}

let create ~auth ~params ~body ~request = { auth; params; body; request }
let auth context = context.auth
let params context = context.params
let body context = context.body
let request context = context.request
