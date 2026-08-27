type t = {
  article : Realworld_article.t;
  author : Realworld_profile_view.t;
  favorited : bool;
}
(** Query projection for an article. The author relationship and favorite flag are
    viewer-specific read data, not intrinsic article state. *)
