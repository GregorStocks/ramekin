# AI evals

Every AI use case should have a suite here: a fixed, committed input set and a
scorer, so a model change ships with its numbers.

- `golden/<suite>.json`: the inputs and expected answers. The ingredient suites
  are generated from the committed catalog and `text-extraction` from the
  pipeline snapshots (`make ai-eval-golden`); regenerate only on purpose, since
  it changes what earlier results measured. `photo-extraction` is transcribed by
  hand from the photos in `photos/` and isn't regenerated: to add a case, add
  the photo and its case (with a `note` on what makes it hard). Most judged
  suites sample the pipeline snapshots. The `diet-tags` fixtures are written
  by hand. The `edit-recipe` recipes and instructions are paired by hand in
  `cli/src/ai_eval/judged.rs`. `house-style` samples recipes with prep in
  their ingredient lines (with and without sections) and a couple without.
- `judgments/<suite>.json` holds the expected tag sets or the verdicts on
  individual answers. See below for who judged each suite.
- `<suite>.md`: the latest results, one row per model, at production's batch
  size; `<suite>-batch-<n>.md` at other sizes (`BATCH=n`).
- `logs/ai-evals/<suite>/<model>.json` (not committed): every case's answer,
  for checking whether a miss is the model's or the measurement's.

Run `make ai-eval MODELS=a,b,c [SUITE=…] [BATCH=n]` with `OPENROUTER_API_KEY`
set (it reads `cli.env`). Each call goes through the production prompt and
validation, and responses are cached by model and prompt, so a rerun is free
and a new model only pays for its own calls. Rejected answers aren't cached, so
a model that answers invalidly is asked (and billed) again on every run. Models come from OpenRouter's live
model list, which also supplies the prices in the cost column. A call that
fails at the provider (a request timeout, an upstream refusal or rate limit) is
retried a couple of times, then counts as the model's rejected answer for
every case in that call (its message is listed under Rejected answers) and the
run goes on. A photo that outlasts photo generation's 45 s timeout counts the
same way at once, since production fails that photo too. Five calls
(or more than half of them) failing at the provider, or a configuration error, stops the run before any report is written; rerun
without that model, or after fixing the cause, which is nearly free since
everything answered is cached.

| Suite | Use case | Scored against |
| --- | --- | --- |
| `ingredient-weights` | `estimate_ingredient_weights` | USDA densities and piece weights |
| `food-estimates` | `resolve_ingredient_names` (estimate) | USDA calories, densities, default pieces |
| `ingredient-names` | `resolve_ingredient_names` (entry, not food) | Curated aliases and not-food names |
| `text-extraction` | `extract_recipe_from_text` | Pipeline snapshots rendered as pasted text, plus non-recipes |
| `photo-extraction` | `extract_recipe_from_photos` | Hand-checked transcriptions of real recipe photos |
| `tags` | `suggest_tags` | Existing judgments for 20 full recipes across 33 tags |
| `diet-tags` | `suggest_tags` | Short cases with five `diet:` tags, including substitutions and ingredients mentioned only in the steps |
| `titles` | `normalize_title` | Judged answers |
| `descriptions` | `generate_description` | Judged answers |
| `edit-recipe` | `edit_recipe` | Judged answers |
| `house-style` | `house_style` | Judged answers |
| `recipe-photos` | `generate_recipe_photo` (image models) | Judged photos |

`SUITE=all` runs every suite but `recipe-photos`, which takes image models.

## Checking dietary tags

Auto-tag uses Sonnet 5.6 by default. Set `RAMEKIN_AI_TAG_MODEL` to change
it independently of titles and descriptions (`RAMEKIN_AI_MODEL`) and
ingredient lookups (`RAMEKIN_AI_INGREDIENT_MODEL`).

Run both [tags](tags.md) and [diet-tags](diet-tags.md) when changing
Auto-tag. The full recipes use plain tag names and have only one positive
vegan example. Some older judgments allow substitutions or ignore serving
suggestions. For example, they label the skillet chicken gluten-free and
dairy-free despite the bread or pasta for serving and optional Parmesan.

The 20 short `diet-tags` cases use five namespaced tags. Every listed
option must qualify, including toppings and ingredients mentioned only in
the steps. An ambiguous ingredient rules out the affected tag. Auto-tag
receives the title, ingredients and steps. Only the soup explicitly gives
calories per serving. Use a search such as `tag:diet:vegan calories:..500`
for a numerical limit on the app's estimates.

With the original prompt, Gemini 3.8 Flash found all 51 expected dietary
labels on the short cases and added six extras. It guessed low-calorie
three times, overlooked two non-vegan options and missed a dairy option.
With the revised prompt, Gemini 3.8 Flash and Sonnet 5.6 both found all 51
without extras. On the full recipes, counting only non-dietary tags, both
found 67 of 71. Gemini added 24 extras and Sonnet added 14. The original
prompt with Gemini found 71 and added 30. These are single runs on small
sets. Review suggestions before relying on them for a restriction.

## Judged suites

No rule can score a tag set, a title, prose or a photo, so a person judges
them. Each run writes a blind page per suite,
`logs/ai-evals/<suite>/judge.html`. It shows each case's source and the answers
nobody has judged yet, shuffled, with model names hidden and identical answers
merged. `make ai-eval-judge` serves the pages, on the address you sshed in to
when run over SSH, so its links open from that machine (`HOST=` to pick
another); mark each answer best, good or bad (for tags, tick the tags
that apply to each recipe), then click Save, which writes
`judgments/<suite>.json` (opened as a file instead, the page copies the JSON
for you to paste there). Rerun: the report then scores every
model, and the page holds only what's still unjudged. Your clicks survive a
reload of the page. Beside it, `results.html` shows every model's answers
named and with their judgments, one model at a time or side by side.

The maintainer judged titles, descriptions, recipe photos and 13 of the 96
edit-recipe answers. At the maintainer's request, Claude judged the original
tag sets, the other 83 edit-recipe answers and the house-style answers.
Codex wrote the `diet-tags` cases and expected tags before running the models.

Pick image candidates from the public blind-vote leaderboards (the LMArena
and Artificial Analysis text-to-image arenas), not from OpenRouter's catalog
alone: its default model list leaves out image-only models.

Answers are keyed by a hash of the answer (the photo's bytes for photos), so a
new model only adds its own new answers to the page. Tags are judged once per
recipe, so every later model is scored against that set with nothing more to
judge. Generated photos are cached under the AI cache directory by model and
prompt, since OpenRouter doesn't cache them.
