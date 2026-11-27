(** The project's PostgreSQL access: {!Orest_qb.Database}, running the statements
    [qb-pg-parse] generates into {!Queries} from [db/queries/*.sql]. *)

include module type of struct
  include Orest_qb.Database
end
