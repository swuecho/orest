let json (profile : Realworld.profile) =
  `Assoc
    [ ("username", `String (Username.to_string profile.username));
      ("bio", Option.fold ~none:`Null ~some:(fun value -> `String value) profile.bio);
      ("image", Option.fold ~none:`Null ~some:(fun value -> `String value) profile.image);
      ("following", `Bool profile.following) ]

let response profile = `Assoc [ ("profile", json profile) ]
