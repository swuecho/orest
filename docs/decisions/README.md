# Decisions

Short, dated records of a choice that a reader would otherwise have to reconstruct from
the code: why this mechanism, why not the obvious alternative, and what would make it
change. One file per decision, named `NNNN-short-title.md`. The record is for the
reviewer, not the author: keep it to the context, the decision, and the consequences.

The existing product documents (`docs/product/`) are the durable reference; add a
decision record when a change picks one direction and rejects another.

## Template

```markdown
# NNNN — Title

## Context

What forced a choice. The constraints, and what is already in place.

## Decision

What was chosen, in the present tense.

## Alternatives

What was rejected, and the reason. This is the part a reader cannot recover later.

## Consequences

What becomes easier, what becomes harder, and what would make this wrong.
```
