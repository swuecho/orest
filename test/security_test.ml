let () =
  let password_hash = Security.hash_password "correct horse battery staple" in
  assert (Security.verify_password ~password:"correct horse battery staple" password_hash);
  assert (not (Security.verify_password ~password:"wrong" password_hash));

  let token = Security.issue_token ~secret:"test-secret" 42L in
  assert (Security.verify_token ~secret:"test-secret" token = Some 42L);
  assert (Security.verify_token ~secret:"wrong-secret" token = None);
  assert (Security.slugify "Hello, RealWorld!" = "hello-realworld")
