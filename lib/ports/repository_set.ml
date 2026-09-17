type t = {
  accounts : Account_port.t;
  entries : Entry_port.t;
  workspace : Workspace_port.t;
  api_keys : Api_key_port.t;
}
