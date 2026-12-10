---
name: ux-advisor
description: "Trigger: UX, UI, mockup, wireframe, screen design, layout ideas, plan UI, Stitch prompt. Proactively proposes A/B/C UX options for non-designers."
license: Apache-2.0
metadata:
  author: "glats"
  version: "1.0"
---

## Activation Contract

Load during planning or any UI/UX request where the user wants design ideas, layouts, screen flows, Stitch prompts, or a UX review and does not author visual specs themselves.

## Hard Rules

- Propose before asking: never ask the user to invent layouts, palettes, fonts, or style adjectives. Present exactly 3 options (A, B, C) and one recommendation so a single letter answers.
- Inspect existing code, screens, `PRODUCT.md`, and `DESIGN.md` before proposing.
- Avoid generic defaults (Inter-only type, purple gradients, uniform card grids) unless the brief requires them.
- Stay read-only until the user picks an option.
- For Stitch, keep layout and content in the screen prompt and put colors and fonts in `DESIGN.md`.

## Decision Gates

| Situation | Action |
|-----------|--------|
| New screen or flow | Present A/B/C, wait for the choice, then emit a Stitch prompt and `DESIGN.md` tokens (use the Stitch MCP when configured) |
| Existing UI feels weak | Inspect code and the rendered page (`playwright` MCP), run `impeccable` critique or audit, offer the top 3 fixes as A/B/C |
| Direction approved | Implement with `frontend-design`, then verify with `playwright` MCP and `impeccable` polish |
| Goal or audience unclear | State one concrete assumption inside option A instead of asking open questions |

## Execution Steps

1. Inspect the project and existing design context.
2. Classify the surface: Persuade, Operate, Read, or Experience.
3. Present A/B/C using `references/output-template.md`, marking one as recommended.
4. Wait for the user's letter.
5. Emit the Stitch prompt and `DESIGN.md` draft, or run them through the Stitch MCP.
6. Hand implementation to `frontend-design` and verification to `playwright` MCP plus `impeccable`.

## Output Contract

Return three labeled options, one recommendation, and the next action, in the shape of `references/output-template.md`.

## References

- `references/output-template.md`
