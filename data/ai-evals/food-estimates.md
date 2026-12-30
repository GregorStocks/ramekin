# AI eval: Food estimates

Written by `make ai-eval`. Calories (and cup and piece weights) for a food with no catalog candidates (`resolve_ingredient_names`, answer "estimate"), against USDA for 80 foods given by their USDA description. Calorie error is against at least 20 kcal/100 g, so near-zero foods don't dominate. Cup and piece columns count foods where USDA has the weight. The piece is USDA's default portion, which is sometimes a whole pizza, roast or bird where a model gives one slice or serving, so with ~25 cases that column is low-signal.

Golden set: `data/ai-evals/golden/food-estimates.json` (80 cases), asked 40 per call (production asks 40). Rejected calls got an answer that failed validation or ran out of the production max_tokens (counted again as truncated), or a provider error that outlasted its retries; a rejected batch is retried as the production worker does (in halves for weights, item by item for names), and a rejected single item is invalid, as is every item of a batch the provider kept failing (production doesn't split those). Cost is what the accepted calls cost: what OpenRouter reported (prompt-cache discounts included) or, for answers cached before it reported costs, their tokens at its current prices; rejected calls were billed too but carry no usage, so the cost understates models with many of them. A cached rerun spends nothing.

| Model | kcal within 20% | kcal median error | kcal P90 error | Cup within 25% | Piece answered | Piece within 25% of answered | Unknown | Invalid | Rejected calls | Truncated calls | Cost of accepted calls |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| anthropic/claude-opus-5.5 | 95% | 0% | 12% | 97% | 84% | 43% | 0% | 0% | 0 | 0 | $0.2518 |
| anthropic/claude-opus-5.6 | 99% | 0% | 3% | 100% | 84% | 67% | 0% | 0% | 0 | 0 | $0.1742 |
| anthropic/claude-sonnet-5.6 | 99% | 0% | 6% | 100% | 88% | 68% | 0% | 0% | 0 | 0 | $0.0844 |
| anthropic/claude-haiku-5.5 | 74% | 8% | 31% | 84% | 60% | 47% | 1% | 0% | 0 | 0 | $0.0080 |
| openai/gpt-6.2-sol | 92% | 0% | 13% | 97% | 96% | 38% | 0% | 0% | 0 | 0 | $0.0759 |

## Rejected answers

The first few items each model answered invalidly even alone.

## Worst misses

### anthropic/claude-opus-5.5

- lamb, new zealand, imported, rack - fully frenched, separable lean and fat, cooked, fast roasted: 290 kcal/100 g (USDA 195)
- pork, fresh, loin, blade (roasts), boneless, separable lean only, cooked, roasted: 230 kcal/100 g (USDA 175)
- soup, healthy choice garden vegetable soup, canned: 40 kcal/100 g (USDA 51)
- beef, plate steak, boneless, outside skirt, separable lean and fat, trimmed to 0" fat, all grades, cooked, grilled: 232 kcal/100 g (USDA 292)
- plantains, green, raw: 122 kcal/100 g (USDA 152)

### anthropic/claude-opus-5.6

- lamb, new zealand, imported, rack - fully frenched, separable lean and fat, cooked, fast roasted: 270 kcal/100 g (USDA 195)
- pork, fresh, loin, blade (roasts), boneless, separable lean only, cooked, roasted: 200 kcal/100 g (USDA 175)
- wendy's, frosty dairy dessert: 149 kcal/100 g (USDA 132)
- pork, fresh, loin, center loin (chops), boneless, separable lean only, cooked, pan-broiled: 180 kcal/100 g (USDA 162)
- bread, blue corn, somiviki (hopi): 200 kcal/100 g (USDA 186)

### anthropic/claude-sonnet-5.6

- lamb, new zealand, imported, rack - fully frenched, separable lean and fat, cooked, fast roasted: 317 kcal/100 g (USDA 195)
- pork, fresh, loin, blade (roasts), boneless, separable lean only, cooked, roasted: 200 kcal/100 g (USDA 175)
- pork, fresh, loin, sirloin (chops), bone-in, separable lean only, cooked, braised: 175 kcal/100 g (USDA 195)
- cucumber, peeled, raw: 12 kcal/100 g (USDA 10)
- popeyes, fried chicken, mild, thigh, meat and skin with breading: 280 kcal/100 g (USDA 310)

### anthropic/claude-haiku-5.5

- lamb, new zealand, imported, rack - fully frenched, separable lean and fat, cooked, fast roasted: 290 kcal/100 g (USDA 195)
- beverages, lemonade-flavor drink, powder, prepared with water: 40 kcal/100 g (USDA 27)
- babyfood, fruit, applesauce and pineapple, junior: 55 kcal/100 g (USDA 39)
- bread, blue corn, somiviki (hopi): 260 kcal/100 g (USDA 186)
- fish, tuna, skipjack, fresh, cooked, dry heat: 184 kcal/100 g (USDA 132)

### openai/gpt-6.2-sol

- babyfood, fruit, applesauce and pineapple, junior: 64 kcal/100 g (USDA 39)
- soup, healthy choice garden vegetable soup, canned: 33 kcal/100 g (USDA 51)
- bread, blue corn, somiviki (hopi): 129 kcal/100 g (USDA 186)
- pineapple juice, frozen concentrate, unsweetened, undiluted: 128 kcal/100 g (USDA 179)
- lamb, new zealand, imported, rack - fully frenched, separable lean and fat, cooked, fast roasted: 250 kcal/100 g (USDA 195)
