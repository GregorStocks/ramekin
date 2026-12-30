# AI eval: Tags

Written by `make ai-eval`. Tags picked by `suggest_tags` for 20 pipeline snapshots from a fixed vocabulary of 33 tags (`TAG_VOCABULARY`), compared with the existing judgments in `data/ai-evals/judgments/tags.json`. Exact counts recipes with exactly the expected tags. Precision, recall, extra tags and missed tags count individual tags across judged answers.

Golden set: `data/ai-evals/golden/tags.json` (20 cases), one call per case, as in production. Rejected calls got an answer that failed validation or ran out of the production max_tokens (counted again as truncated), or a provider error that outlasted its retries, and are invalid: production doesn't retry them. Cost is what the accepted calls cost: what OpenRouter reported (prompt-cache discounts included) or, for answers cached before it reported costs, their tokens at its current prices; rejected calls were billed too but carry no usage, so the cost understates models with many of them. A cached rerun spends nothing.

| Model | Exact | Precision | Recall | Extra | Missed | Unjudged | Invalid | Rejected calls | Truncated calls | Cost of accepted calls |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| google/gemini-3.8-flash | 10% | 76% | 83% | 26 | 17 | 0 | 0% | 0 | 0 | $0.0773 |
| mistralai/mistral-5-flash | 5% | 75% | 81% | 28 | 19 | 0 | 0% | 0 | 0 | $0.0086 |
| anthropic/claude-sonnet-5.6 | 25% | 86% | 82% | 14 | 18 | 0 | 0% | 0 | 0 | $0.1088 |
| openai/gpt-6-luna | 10% | 77% | 73% | 22 | 27 | 0 | 0% | 0 | 0 | $0.0042 |
| anthropic/claude-haiku-5.5 | 5% | 90% | 64% | 7 | 36 | 0 | 0% | 0 | 0 | $0.0086 |

## Rejected answers

The first few items each model answered invalidly even alone.

## Worst misses

### google/gemini-3.8-flash

- smittenkitchen-com_2015-10-salted-peanut-butter-cookies: missed [], extra ["comfort food", "eggs", "make-ahead", "snack"]
- smittenkitchen-com_2025-01-potato-leek-soup: missed ["gluten-free", "vegetarian"], extra ["lunch", "make-ahead"]
- seriouseats-com_loubia-moroccan-white-bean-stew-recipe-11685571: missed ["dairy-free", "gluten-free", "make-ahead"], extra ["soup"]
- smittenkitchen-com_2018-03-sweet-potato-tacos: missed ["weeknight"], extra ["dairy-free", "lunch", "vegan"]
- smittenkitchen-com_2024-11-halloumi-and-fall-vegetable-roast: missed ["weeknight"], extra ["lunch", "side dish"]

### mistralai/mistral-5-flash

- smittenkitchen-com_2025-01-potato-leek-soup: missed ["vegetarian"], extra ["appetizer", "lunch", "make-ahead", "side dish", "weeknight"]
- virtualweberbullet-com_brisket-high-heat: missed ["dairy-free", "gluten-free"], extra ["comfort food", "make-ahead"]
- seriouseats-com_loubia-moroccan-white-bean-stew-recipe-11685571: missed ["dairy-free", "gluten-free", "make-ahead"], extra ["lunch"]
- smittenkitchen-com_2015-10-salted-peanut-butter-cookies: missed [], extra ["eggs", "make-ahead", "snack"]
- smittenkitchen-com_2021-07-deviled-eggs: missed ["gluten-free", "vegetarian"], extra ["side dish"]

### anthropic/claude-sonnet-5.6

- smittenkitchen-com_2025-01-potato-leek-soup: missed ["gluten-free", "vegetarian"], extra ["lunch", "make-ahead", "weeknight"]
- smittenkitchen-com_2021-07-deviled-eggs: missed ["gluten-free", "make-ahead", "vegetarian"], extra ["side dish"]
- seriouseats-com_loubia-moroccan-white-bean-stew-recipe-11685571: missed ["dairy-free", "gluten-free", "make-ahead"], extra []
- smittenkitchen-com_2015-04-salted-chocolate-chunk-cookies: missed [], extra ["comfort food", "make-ahead", "snack"]
- smittenkitchen-com_2015-10-salted-peanut-butter-cookies: missed [], extra ["make-ahead", "snack"]

### openai/gpt-6-luna

- virtualweberbullet-com_brisket-high-heat: missed ["dairy-free", "gluten-free"], extra ["comfort food", "lunch", "make-ahead"]
- smittenkitchen-com_2021-07-deviled-eggs: missed ["gluten-free", "holiday", "make-ahead", "vegetarian"], extra ["side dish"]
- smittenkitchen-com_2015-10-salted-peanut-butter-cookies: missed ["dairy-free"], extra ["eggs", "make-ahead", "snack"]
- smittenkitchen-com_2020-10-skillet-turkey-chili: missed ["gluten-free"], extra ["lunch", "soup"]
- cooking-nytimes-com_recipes-1022024-crispy-gnocchi-with-burst-tomatoes-and-mozzarella: missed ["vegetarian"], extra ["comfort food", "lunch"]

### anthropic/claude-haiku-5.5

- smittenkitchen-com_2021-07-deviled-eggs: missed ["dairy-free", "gluten-free", "holiday", "make-ahead", "snack", "vegetarian"], extra []
- smittenkitchen-com_2025-01-potato-leek-soup: missed ["dinner", "gluten-free", "vegetarian"], extra ["make-ahead"]
- smittenkitchen-com_2024-11-halloumi-and-fall-vegetable-roast: missed ["vegetarian", "weeknight"], extra ["side dish"]
- seriouseats-com_loubia-moroccan-white-bean-stew-recipe-11685571: missed ["dairy-free", "gluten-free", "make-ahead"], extra []
- cooking-nytimes-com_recipes-1022068-skillet-chicken-with-mushrooms-and-caramelized-onions: missed ["dairy-free", "gluten-free", "weeknight"], extra []
