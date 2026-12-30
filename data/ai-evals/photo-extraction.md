# AI eval: Photo extraction

Written by `make ai-eval`. A recipe read from photos of real pages (`extract_recipe_from_photos`), from `data/ai-evals/photos/` with hand-checked transcriptions; each case's `note` in the golden set says what makes it hard. The photos are sent as uploaded, EXIF rotation and all, as photo import does. With 5 cases, one case moves a column by 20 points. Ingredient lines are compared whole after lowercasing, writing fractions as 1/2, and dropping bullets and extra spaces; section headings are colon-terminated lines and count too. Found is the expected lines answered, extra the answered lines not expected (prose, a neighbouring recipe). Instructions are compared as words: recall is the expected words kept in the instructions (or notes, for a moved tip, once the instructions hold at least half), precision the answered instruction words that are expected or allowed (a variation or headnote the source contains). Other text kept is the share of the page's other text (a description, headnote or variation) found in the answer's description, notes or instructions. Invented fields counts difficulty, source, categories (the draft's tags) and rating with words the source never uses, rating unless the source rates it, and servings, times and nutrition with such words or a number the source doesn't state as that kind of quantity (a total summed from the steps, or the 4 of "serves 4" given as minutes), judged by the word each number phrase measures ("5 to 6 minutes", "serves 4"; not "130 degrees"). A time counts as stated only where the source labels one ("Prep time:", "Total time", "Ready in"), so a step's "chill 30 minutes" given as the total time is invented. Each stated quantity backs one answered value. Counted over all cases. Servings, times and nutrition kept is the share of the servings, times and nutrition the source states that the answer gives with the same numbers (a time in any time field; nutrition in the nutrition field, not the notes). Unsourced note words is the share of the description and notes words that appear nowhere in the source. Columns are over the recipes a model answered validly. Kalbi Burgers has no ingredient list (its ingredients are bold words in the steps), so its expected lines are those words: a judgment call.

Golden set: `data/ai-evals/golden/photo-extraction.json` (5 cases), one call per case, as in production. Rejected calls got an answer that failed validation or ran out of the production max_tokens (counted again as truncated), or a provider error that outlasted its retries, and are invalid: production doesn't retry them. Cost is what the accepted calls cost: what OpenRouter reported (prompt-cache discounts included) or, for answers cached before it reported costs, their tokens at its current prices; rejected calls were billed too but carry no usage, so the cost understates models with many of them. A cached rerun spends nothing.

| Model | Title right | Ingredient lines found | Extra ingredient lines | Instructions recall | Instructions precision | Other text kept | Servings, times and nutrition kept | Invented fields | Unsourced note words | Invalid | Rejected calls | Truncated calls | Cost of accepted calls |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| anthropic/claude-sonnet-5.5 | 100% | 100% | 0% | 100% | 100% | 90% | 100% | 1 | 2% | 0% | 0 | 0 | $0.1081 |
| anthropic/claude-sonnet-5.6 | 100% | 100% | 0% | 100% | 100% | 95% | 100% | 1 | 1% | 0% | 0 | 0 | $0.1220 |
| anthropic/claude-haiku-5.5 | 100% | 98% | 2% | 100% | 100% | 84% | 100% | 0 | 3% | 0% | 0 | 0 | $0.0079 |
| google/gemini-3.8-flash | 100% | 100% | 0% | 100% | 100% | 95% | 90% | 2 | 1% | 0% | 0 | 0 | $0.0470 |
| openai/gpt-6.1-terra | 100% | 100% | 0% | 100% | 100% | 90% | 100% | 1 | 1% | 0% | 0 | 0 | $0.1100 |

## Rejected answers

The first few items each model answered invalidly even alone.

## Worst misses

### anthropic/claude-sonnet-5.5

- Grill-Bound Shishkabobs: instructions recall 100%, precision 100%; invented cook_time; kept 50% of the other text; 5 of 5 note/description words not in the source
- Potato Doughnuts: instructions recall 100%, precision 100%; 4 of 241 note/description words not in the source

### anthropic/claude-sonnet-5.6

- Grill-Bound Shishkabobs: instructions recall 100%, precision 100%; invented cook_time; kept 75% of the other text
- Potato Doughnuts: instructions recall 100%, precision 100%; 4 of 241 note/description words not in the source

### anthropic/claude-haiku-5.5

- Grill-Bound Shishkabobs: instructions recall 100%, precision 100%; kept 25% of the other text
- Potato Doughnuts: missing ["3 3/4 cups (18 3/4 ounces/532 grams) all-purpose flour"]; extra ["3 3/4 cups (18 1/4 ounces/532 grams) all-purpose flour"]; instructions recall 100%, precision 100%; kept 94% of the other text; 6 of 79 note/description words not in the source

### google/gemini-3.8-flash

- Tacos Chilorio: instructions recall 100%, precision 100%; invented nutritional_info; kept 2 of 3 stated servings, times and nutrition
- Grill-Bound Shishkabobs: instructions recall 100%, precision 100%; invented cook_time; kept 75% of the other text
- Potato Doughnuts: instructions recall 100%, precision 100%; 4 of 241 note/description words not in the source

### openai/gpt-6.1-terra

- Grill-Bound Shishkabobs: instructions recall 100%, precision 100%; invented cook_time; kept 50% of the other text
- Potato Doughnuts: instructions recall 100%, precision 100%; 3 of 240 note/description words not in the source
