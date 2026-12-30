//! AI client module for LLM integration via OpenRouter.
//!
//! This module provides:
//! - `AiClient` trait for abstracting AI providers
//! - `CachingAiClient` implementation with disk-based caching
//! - Configuration via environment variables
//! - Prompt templates for various AI tasks
//!
//! # Configuration
//!
//! Set these environment variables:
//!
//! - `OPENROUTER_API_KEY` (required): Your OpenRouter API key
//! - `RAMEKIN_AI_MODEL` (optional): Model for titles and descriptions
//! - `RAMEKIN_AI_TAG_MODEL` (optional): Model for Auto-tag
//! - `RAMEKIN_AI_INGREDIENT_MODEL` (optional): Model for ingredient names and weights
//! - `RAMEKIN_AI_BASE_URL` (optional): API base URL. Non-default endpoints
//!   (e.g. a mock server) cache under an `endpoints/<base-url>/` subdirectory
//!   so they never share entries with the real provider.
//! - `RAMEKIN_AI_CACHE_DIR` (optional): Cache directory path
//! - `RAMEKIN_AI_RATE_LIMIT_MS` (optional): Delay between requests in ms
//! - `RAMEKIN_AI_TIMEOUT_SECS` (optional): Request timeout in seconds
//!
//! # Example
//!
//! ```ignore
//! use ramekin_core::ai::{AiClient, CachingAiClient, ChatMessage, ChatRequest};
//!
//! let client = CachingAiClient::from_env()?;
//!
//! let request = ChatRequest {
//!     messages: vec![ChatMessage::user("Hello!")],
//!     ..Default::default()
//! };
//!
//! let response = client.complete("test", &request).await?;
//! println!("Response: {}", response.content);
//! ```

mod auto_tag;
mod cache;
mod client;
mod config;
mod edit_recipe;
mod edit_recipe_tools;
mod estimate_ingredient_weights;
mod generate_description;
mod generate_recipe_photo;
mod house_style;
mod normalize_title;
pub mod photo_extract;
pub mod prompts;
mod resolve_ingredient_names;
#[cfg(test)]
pub(crate) mod test_support;
pub mod text_extract;
mod types;

pub use auto_tag::{suggest_tags, AutoTagResult};
pub use cache::{AiCache, CacheKey, CacheStats, CachedAiResponse};
pub use client::{complete_json, AiClient, AiError, CachingAiClient, UnconfiguredAiClient};
pub use config::{AiConfig, ConfigError};
pub use edit_recipe::{edit_recipe, EditRecipeResult, MAX_EDIT_TOOL_CALLS, MAX_EDIT_TURNS};
pub use edit_recipe_tools::{render_recipe, NoUserData, RecipeEditContext};
pub use estimate_ingredient_weights::{
    estimate_ingredient_weights, EstimateIngredientWeightsResult,
};
pub use generate_description::{generate_description, GenerateDescriptionResult};
pub use generate_recipe_photo::{generate_recipe_photo, GenerateRecipePhotoResult};
pub use house_style::house_style;
pub use normalize_title::{normalize_title, NormalizeTitleResult};
pub use photo_extract::{extract_recipe_from_photos, PhotoExtractResult};
pub use prompts::resolve_ingredient_names::NameQuery;

/// Output tokens allowed for a batch of ingredient names or weights: a batch
/// of 40 JSON answers is under 2,000, but reasoning models spend tokens
/// thinking first, and running out fails the whole batch.
pub const INGREDIENT_MAX_TOKENS: u32 = 16_384;
pub use resolve_ingredient_names::{
    resolve_ingredient_names, NameResolution, ResolveIngredientNamesResult,
};
pub use types::{
    ChatMessage, ChatRequest, ChatResponse, ImageData, Role, ToolCall, ToolSpec, Usage,
    SHORT_JSON_ANSWER_MAX_TOKENS,
};
