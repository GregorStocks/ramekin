# AI eval: Text extraction

Written by `make ai-eval`. A recipe read from pasted text (`extract_recipe_from_text`), for 30 pipeline snapshots rendered as the plain text a user would paste (a third wrapped in blog chatter, a third with no description or servings) and 3 texts that aren't recipes. Ingredient lines are compared whole after lowercasing, writing fractions as 1/2, and dropping bullets and extra spaces; section headings are colon-terminated lines and count too. Found is the expected lines answered, extra the answered lines not expected (prose, a neighbouring recipe). Instructions are compared as words: recall is the expected words kept in the instructions (or notes, for a moved tip, once the instructions hold at least half), precision the answered instruction words that are expected or allowed (a variation or headnote the source contains). Other text kept is the share of the page's other text (a description, headnote or variation) found in the answer's description, notes or instructions. Invented fields counts difficulty, source, categories (the draft's tags) and rating with words the source never uses, rating unless the source rates it, and servings, times and nutrition with such words or a number the source doesn't state as that kind of quantity (a total summed from the steps, or the 4 of "serves 4" given as minutes), judged by the word each number phrase measures ("5 to 6 minutes", "serves 4"; not "130 degrees"). A time counts as stated only where the source labels one ("Prep time:", "Total time", "Ready in"), so a step's "chill 30 minutes" given as the total time is invented. Each stated quantity backs one answered value. Counted over all cases. Servings, times and nutrition kept is the share of the servings, times and nutrition the source states that the answer gives with the same numbers (a time in any time field; nutrition in the nutrition field, not the notes). Unsourced note words is the share of the description and notes words that appear nowhere in the source. Columns are over the recipes a model answered validly. "Recipes with warnings" counts valid recipes answered with any warning: text import shows them to the user, so a warning on a sound recipe is noise. "Not a recipe: left empty" counts the non-recipes answered with a warning and every field a user would see (title, ingredients, instructions, description, servings, times, nutrition, notes, difficulty, source, categories, rating) empty.

Golden set: `data/ai-evals/golden/text-extraction.json` (33 cases), one call per case, as in production. Rejected calls got an answer that failed validation or ran out of the production max_tokens (counted again as truncated), or a provider error that outlasted its retries, and are invalid: production doesn't retry them. Cost is what the accepted calls cost: what OpenRouter reported (prompt-cache discounts included) or, for answers cached before it reported costs, their tokens at its current prices; rejected calls were billed too but carry no usage, so the cost understates models with many of them. A cached rerun spends nothing.

| Model | Title right | Ingredient lines found | Extra ingredient lines | Instructions recall | Instructions precision | Other text kept | Servings, times and nutrition kept | Invented fields | Unsourced note words | Invalid | Not a recipe: left empty | Recipes with warnings | Rejected calls | Truncated calls | Cost of accepted calls |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| anthropic/claude-sonnet-5.5 | 100% | 100% | 0% | 100% | 100% | 99% | 100% | 0 | 0% | 0% | 100% | 0% | 0 | 0 | $0.4024 |
| anthropic/claude-sonnet-5.6 | 100% | 100% | 0% | 100% | 100% | 99% | 100% | 1 | 0% | 0% | 100% | 0% | 0 | 0 | $0.4307 |
| anthropic/claude-haiku-5.5 | 100% | 100% | 0% | 100% | 100% | 99% | 100% | 1 | 0% | 0% | 100% | 0% | 0 | 0 | $0.0266 |

## Rejected answers

The first few items each model answered invalidly even alone.

## Worst misses

### anthropic/claude-sonnet-5.5

- Son-in-Law Eggs: Thai Fried Hard-Boiled Eggs in Tamarind Sauce Recipe: instructions recall 100%, precision 100%; kept 93% of the other text
- Chicken, Leek, and Rice Soup: instructions recall 99%, precision 100%
- Focaccia Onion Board: instructions recall 100%, precision 100%

### anthropic/claude-sonnet-5.6

- Simmered Potato and Chicken: instructions recall 100%, precision 100%; invented total_time
- Son-in-Law Eggs: Thai Fried Hard-Boiled Eggs in Tamarind Sauce Recipe: instructions recall 100%, precision 100%; kept 93% of the other text
- Chicken, Leek, and Rice Soup: instructions recall 99%, precision 100%

### anthropic/claude-haiku-5.5

- Simmered Potato and Chicken: instructions recall 100%, precision 100%; invented total_time
- Nolita-Style Avocado Toast: extra ["ingredients:"]; instructions recall 100%, precision 100%
- Son-in-Law Eggs: Thai Fried Hard-Boiled Eggs in Tamarind Sauce Recipe: instructions recall 100%, precision 100%; kept 93% of the other text
- Baked Feta with Tomatoes and Chickpeas: instructions recall 100%, precision 100%; 2 of 33 note/description words not in the source
- Chicken, Leek, and Rice Soup: instructions recall 99%, precision 100%
