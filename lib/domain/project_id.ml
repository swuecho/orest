type t = int64

let of_int64 value = value
let to_int64 value = value
let equal = Int64.equal

include Wire.Int_id (struct
  type nonrec t = t

  let component = "ProjectId"
  let to_int64 = to_int64
  let of_int64 = of_int64
end)
