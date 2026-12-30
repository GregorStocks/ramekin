# AI eval: Ingredient names

Written by `make ai-eval`. Picking the catalog food a name means from its candidates (`resolve_ingredient_names`), for 100 curated aliases (correct if the answer resolves to the alias's food or another entry the catalog computes identically, with the same calories, density and piece weights, since the catalog has several entries for many foods; the alias itself is not offered) and 30 curated not-food names. Some curated aliases are judgment calls (delicata squash counts as acorn squash), so a sensible answer can score as wrong: compare models with each other rather than reading this as absolute accuracy.

Golden set: `data/ai-evals/golden/ingredient-names.json` (130 cases), asked 40 per call (production asks 40). Rejected calls got an answer that failed validation or ran out of the production max_tokens (counted again as truncated), or a provider error that outlasted its retries; a rejected batch is retried as the production worker does (in halves for weights, item by item for names), and a rejected single item is invalid, as is every item of a batch the provider kept failing (production doesn't split those). Cost is what the accepted calls cost: what OpenRouter reported (prompt-cache discounts included) or, for answers cached before it reported costs, their tokens at its current prices; rejected calls were billed too but carry no usage, so the cost understates models with many of them. A cached rerun spends nothing.

| Model | Correct food | Wrong food | Unknown | Not food right | Invalid | Rejected calls | Truncated calls | Cost of accepted calls |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| anthropic/claude-opus-5.5 | 89% | 11% | 0% | 97% | 0% | 0 | 0 | $0.2856 |
| anthropic/claude-opus-5.6 | 88% | 12% | 0% | 97% | 0% | 0 | 0 | $0.2210 |
| anthropic/claude-sonnet-5.6 | 89% | 11% | 0% | 97% | 0% | 0 | 0 | $0.1404 |
| anthropic/claude-haiku-5.5 | 84% | 13% | 3% | 97% | 0% | 1 | 0 | $0.0161 |
| openai/gpt-6.2-sol | 89% | 11% | 0% | 100% | 0% | 0 | 0 | $0.0904 |

## Rejected answers

The first few items each model answered invalidly even alone.

## Worst misses

### anthropic/claude-opus-5.5

- flour tortillas: Entry("tortillas, ready-to-bake or -fry, flour, shelf stable") (expected tortillas, ready-to-bake or -fry, flour, refrigerated)
- fresh or frozen green peas: Entry("frozen or fresh green peas") (expected peas, green, raw)
- delicata squash: Entry("winter squash") (expected squash, winter, acorn, raw)
- angostura bitters: Entry("angostura aromatic bitters") (expected bitters)
- sheets shumai or wonton wrappers: Entry("wonton wrappers") (expected wonton wrappers (includes egg roll wrappers))

### anthropic/claude-opus-5.6

- fresh or frozen green peas: Entry("frozen or fresh green peas") (expected peas, green, raw)
- delicata squash: Estimate(EstimatedFood { kcal_per_100g: 40.0, grams_per_cup: Some(120.0), grams_per_piece: Some(450.0), category: Some("Produce") }) (expected squash, winter, acorn, raw)
- angostura bitters: Entry("angostura aromatic bitters") (expected bitters)
- sheets shumai or wonton wrappers: Entry("wonton wrappers") (expected wonton wrappers (includes egg roll wrappers))
- aluminum-free baking powder: Entry("baking powder") (expected leavening agents, baking powder, double-acting, straight phosphate)

### anthropic/claude-sonnet-5.6

- fresh or frozen green peas: Entry("frozen or fresh green peas") (expected peas, green, raw)
- delicata squash: Estimate(EstimatedFood { kcal_per_100g: 40.0, grams_per_cup: Some(130.0), grams_per_piece: Some(500.0), category: Some("Produce") }) (expected squash, winter, acorn, raw)
- angostura bitters: Entry("angostura aromatic bitters") (expected bitters)
- sheets shumai or wonton wrappers: Entry("wonton wrappers") (expected wonton wrappers (includes egg roll wrappers))
- aluminum-free baking powder: Entry("baking powder") (expected leavening agents, baking powder, double-acting, straight phosphate)

### anthropic/claude-haiku-5.5

- top sirloin steak: Entry("beef, top sirloin, steak, separable lean and fat, trimmed to 1/8\" fat, choice, raw") (expected beef, top sirloin, steak, separable lean and fat, trimmed to 1/8" fat, all grades, raw)
- fresh or frozen green peas: Entry("frozen or fresh green peas") (expected peas, green, raw)
- delicata squash: Estimate(EstimatedFood { kcal_per_100g: 40.0, grams_per_cup: Some(140.0), grams_per_piece: Some(250.0), category: Some("Produce") }) (expected squash, winter, acorn, raw)
- angostura bitters: Entry("angostura aromatic bitters") (expected bitters)
- red chili powder or cayenne: Entry("chili powder or cayenne") (expected spices, pepper, red or cayenne)

### openai/gpt-6.2-sol

- stock or broth: Estimate(EstimatedFood { kcal_per_100g: 10.0, grams_per_cup: Some(240.0), grams_per_piece: None, category: Some("Canned Goods") }) (expected chicken broth)
- fresh or frozen green peas: Entry("frozen or fresh green peas") (expected peas, green, raw)
- delicata squash: Estimate(EstimatedFood { kcal_per_100g: 40.0, grams_per_cup: Some(116.0), grams_per_piece: Some(450.0), category: Some("Produce") }) (expected squash, winter, acorn, raw)
- angostura bitters: Entry("angostura aromatic bitters") (expected bitters)
- sheets shumai or wonton wrappers: Entry("wonton wrappers") (expected wonton wrappers (includes egg roll wrappers))
