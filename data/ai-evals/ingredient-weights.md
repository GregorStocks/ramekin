# AI eval: Ingredient weights

Written by `make ai-eval`. Grams in one unit of a catalog food (`estimate_ingredient_weights`), against USDA: 60 densities (cup) and 60 piece weights in estimable units. Error is |estimate − USDA| / USDA; null means the model said there's no typical weight.

Golden set: `data/ai-evals/golden/ingredient-weights.json` (120 cases), asked 40 per call (production asks 40). Rejected calls got an answer that failed validation or ran out of the production max_tokens (counted again as truncated), or a provider error that outlasted its retries; a rejected batch is retried as the production worker does (in halves for weights, item by item for names), and a rejected single item is invalid, as is every item of a batch the provider kept failing (production doesn't split those). Cost is what the accepted calls cost: what OpenRouter reported (prompt-cache discounts included) or, for answers cached before it reported costs, their tokens at its current prices; rejected calls were billed too but carry no usage, so the cost understates models with many of them. A cached rerun spends nothing.

| Model | Within 20% | Within 50% | Median error | P90 error | Null | Invalid | Rejected calls | Truncated calls | Cost of accepted calls |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| anthropic/claude-opus-5.5 | 82% | 93% | 3% | 34% | 0% | 0% | 0 | 0 | $0.2136 |
| anthropic/claude-opus-5.6 | 82% | 98% | 0% | 30% | 0% | 0% | 0 | 0 | $0.1412 |
| anthropic/claude-sonnet-5.6 | 82% | 98% | 0% | 33% | 0% | 0% | 0 | 0 | $0.0799 |
| anthropic/claude-haiku-5.5 | 64% | 88% | 8% | 52% | 0% | 0% | 0 | 0 | $0.0058 |
| openai/gpt-6.2-sol | 72% | 90% | 4% | 47% | 2% | 0% | 0 | 0 | $0.0667 |

## Rejected answers

The first few items each model answered invalidly even alone.

## Worst misses

### anthropic/claude-opus-5.5

- pork, oriental style, dehydrated | cup: 80 g (USDA 22 g)
- pork, fresh, loin, center rib (chops), boneless, separable lean only, cooked, broiled | chop: 130 g (USDA 71 g)
- coriander (cilantro) leaves, raw | sprig: 0.4 g (USDA 2.2222222222222223 g)
- restaurant, latino, arroz con grandules (rice and pigeonpeas) | cup: 200 g (USDA 115 g)
- duck, young duckling, domesticated, white pekin, leg, meat and skin, bone in, cooked, roasted | leg: 160 g (USDA 92 g)

### anthropic/claude-opus-5.6

- pork, fresh, loin, center rib (chops), boneless, separable lean only, cooked, broiled | chop: 120 g (USDA 71 g)
- coriander (cilantro) leaves, raw | sprig: 1 g (USDA 2.2222222222222223 g)
- beef, chuck, under blade center steak, boneless, denver cut, separable lean and fat, trimmed to 0" fat, all grades, cooked, grilled | steak: 170 g (USDA 353 g)
- beef, chuck eye country-style ribs, boneless, separable lean and fat, trimmed to 0" fat, choice, cooked, braised | piece: 120 g (USDA 224 g)
- beef, chuck eye steak, boneless, separable lean only, trimmed to 0" fat, select, cooked, grilled | steak: 170 g (USDA 309 g)

### anthropic/claude-sonnet-5.6

- candies, hershey's, almond joy bites | piece: 4 g (USDA 2.2222222222222223 g)
- pork, fresh, loin, center rib (chops), boneless, separable lean only, cooked, broiled | chop: 115 g (USDA 71 g)
- beef, round, knuckle, tip side, steak, separable lean and fat, trimmed to 0" fat, choice, cooked, grilled | steak: 220 g (USDA 141 g)
- game meat, elk, loin, separable lean only, cooked, broiled | steak: 170 g (USDA 114 g)
- mollusks, clam, mixed species, cooked, moist heat | small: 5 g (USDA 9.5 g)

### anthropic/claude-haiku-5.5

- pork, oriental style, dehydrated | cup: 100 g (USDA 22 g)
- candies, hershey's, almond joy bites | piece: 9 g (USDA 2.2222222222222223 g)
- mustard spinach, (tendergreen), raw | cup: 36 g (USDA 150 g)
- restaurant, latino, arroz con grandules (rice and pigeonpeas) | cup: 200 g (USDA 115 g)
- ice cream, light, soft serve, chocolate | medium: 100 g (USDA 298 g)

### openai/gpt-6.2-sol

- pork, oriental style, dehydrated | cup: 100 g (USDA 22 g)
- candies, hershey's, almond joy bites | piece: 5 g (USDA 2.2222222222222223 g)
- coriander (cilantro) leaves, raw | sprig: 0.5 g (USDA 2.2222222222222223 g)
- restaurant, latino, arroz con grandules (rice and pigeonpeas) | cup: 200 g (USDA 115 g)
- fish, cusk, cooked, dry heat | fillet: 160 g (USDA 95 g)
