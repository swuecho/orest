# Vendored validate 1.1.0

This directory contains the MIT-licensed `validate` 1.1.0 library from
https://github.com/Axot017/validate.

The PPX contains one compatibility change for OCaml 5.4 and `ppxlib` 0.38:
function expressions are recognized through `Pexp_function`, which replaced
the former `Pexp_fun` AST constructor. The compatibility test exercises the
patched PPX with built-in and custom field annotations.
