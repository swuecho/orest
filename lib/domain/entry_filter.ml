type t = {
  kind : Entry_kind.t option;
  tag : Tag_name.t option;
  query : string option;
  pagination : Pagination.t;
}
