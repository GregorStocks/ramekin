# AI eval: Dietary tags

Written by `make ai-eval`. Short recipes with `diet:` tags, scored with the production `suggest_tags` prompt against `data/ai-evals/judgments/diet-tags.json`. Every listed option, topping and instruction must qualify without substitutions. Ambiguous cases omit the affected tag. Exact counts recipes with exactly the expected tags. Extra tags are unsupported dietary claims. Missed tags are qualifying labels left out.

Golden set: `data/ai-evals/golden/diet-tags.json` (20 cases), one call per case, as in production. Rejected calls got an answer that failed validation or ran out of the production max_tokens (counted again as truncated), or a provider error that outlasted its retries, and are invalid: production doesn't retry them. Cost is what the accepted calls cost: what OpenRouter reported (prompt-cache discounts included) or, for answers cached before it reported costs, their tokens at its current prices; rejected calls were billed too but carry no usage, so the cost understates models with many of them. A cached rerun spends nothing.

| Model | Exact | Precision | Recall | Extra | Missed | Unjudged | Invalid | Rejected calls | Truncated calls | Cost of accepted calls |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| google/gemini-3.8-flash | 100% | 100% | 100% | 0 | 0 | 0 | 0% | 0 | 0 | $0.0277 |
| mistralai/mistral-5-flash | 100% | 100% | 100% | 0 | 0 | 0 | 0% | 0 | 0 | $0.0016 |
| anthropic/claude-sonnet-5.6 | 100% | 100% | 100% | 0 | 0 | 0 | 0% | 0 | 0 | $0.0423 |
| openai/gpt-6-luna | 95% | 100% | 98% | 0 | 1 | 0 | 0% | 0 | 0 | $0.0014 |
| anthropic/claude-haiku-5.5 | 85% | 100% | 86% | 0 | 7 | 0 | 0% | 0 | 0 | $0.0038 |

## Rejected answers

The first few items each model answered invalidly even alone.

## Worst misses

### google/gemini-3.8-flash

None.

### mistralai/mistral-5-flash

None.

### anthropic/claude-sonnet-5.6

None.

### openai/gpt-6-luna

- gluten-option: missed ["diet:vegan"], extra []

### anthropic/claude-haiku-5.5

- light-title: missed ["diet:dairy-free", "diet:gluten-free", "diet:vegan", "diet:vegetarian"], extra []
- gluten-option: missed ["diet:vegan", "diet:vegetarian"], extra []
- animal-option: missed ["diet:vegetarian"], extra []
