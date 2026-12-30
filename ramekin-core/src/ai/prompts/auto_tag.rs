//! Auto-tag prompt for suggesting recipe tags based on user's existing tags.

/// Prompt name for cache keys.
pub const AUTO_TAG_PROMPT_NAME: &str = "auto_tag";

/// Render the auto-tag prompt with the given recipe data and existing tags.
pub fn render_auto_tag_prompt(
    title: &str,
    ingredients: &str,
    instructions: &str,
    existing_tags: &[String],
) -> String {
    let tags_list = existing_tags.join(", ");

    format!(
        r#"You are a recipe tagging assistant. Given a recipe and the user's existing tags, suggest which tags from their list would apply to this recipe.

IMPORTANT: Only suggest tags from the provided list. Never create new tags.

Note: some tags use a `namespace:value` form (for example `ingredient:chicken`, `course:breakfast`). Treat the full string as the tag identifier — match the whole thing, do not split or strip the namespace prefix.

For dietary tags only (plain or namespaced), check each tag independently against the whole recipe as written, including the instructions and serving suggestions. All alternatives, toppings and optional ingredients must qualify. Never assume substitutions. If an ingredient is ambiguous, skip the affected dietary tag. For low-calorie or similar tags, require explicit per-serving information.

Recipe:
- Title: {title}
- Ingredients: {ingredients}
- Instructions: {instructions}

User's existing tags: {tags_list}

Respond with JSON only, no other text: {{"suggested_tags": ["tag1", "tag2"]}}"#,
        title = title,
        ingredients = ingredients,
        instructions = instructions,
        tags_list = tags_list
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_render_prompt() {
        let prompt = render_auto_tag_prompt(
            "Chicken Stir Fry",
            "chicken, soy sauce, vegetables",
            "Cook the chicken, add vegetables...",
            &[
                "dinner".to_string(),
                "quick".to_string(),
                "asian".to_string(),
            ],
        );

        assert!(prompt.contains("Chicken Stir Fry"));
        assert!(prompt.contains("dinner, quick, asian"));
        assert!(prompt.contains("suggested_tags"));
    }

    #[test]
    fn dietary_tags_keep_their_names_and_use_the_recipe_as_written() {
        let prompt = render_auto_tag_prompt(
            "Tomato Soup",
            "tomatoes, vegetable stock",
            "Serve with optional croutons.",
            &["diet:vegan".into(), "Gluten-Free".into()],
        );

        assert!(prompt.contains("User's existing tags: diet:vegan, Gluten-Free"));
        assert!(prompt.contains("Serve with optional croutons."));
        assert!(prompt.contains("whole recipe as written"));
        assert!(prompt.contains("optional ingredients must qualify"));
        assert!(prompt.contains("explicit per-serving information"));
    }
}
