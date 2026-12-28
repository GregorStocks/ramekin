import {
  createSignal,
  createEffect,
  createMemo,
  on,
  Show,
  For,
  onMount,
  onCleanup,
} from "solid-js";
import { useParams, A, useNavigate, useSearchParams } from "@solidjs/router";
import { useReturnScroll } from "../hooks/useReturnScroll";
import { useAuth } from "../context/AuthContext";
import { syncShoppingList } from "../utils/shoppingListSyncCache";
import CookingView from "../components/CookingView";
import StarRating from "../components/StarRating";
import CalorieEstimate from "../components/CalorieEstimate";
import Modal from "../components/Modal";
import ProposalJobModal from "../components/ProposalJobModal";
import AddToShoppingListModal from "../components/AddToShoppingListModal";
import AddToMealPlanModal from "../components/AddToMealPlanModal";
import RecipeVersioningSection from "../components/RecipeVersioningSection";
import { useRecipeAiActions } from "../hooks/useRecipeAiActions";
import {
  extractApiError,
  parseApiError,
  groupIngredientsBySection,
} from "../utils/recipeFormHelpers";
import { parseTag } from "../utils/tagHierarchy";
import { usePageTitle } from "../utils/pageTitle";
import {
  scaleAmount,
  isValidRecipeScale,
  MAX_RECIPE_SCALE,
} from "../utils/scaleAmount";
import {
  derivedMeasurementAt,
  formatIngredientParts,
} from "../utils/ingredientFormatting";
import { AI_OPERATIONS } from "../utils/aiOperations";
import {
  PollScrapeJobAbortedError,
  pollScrapeJob,
} from "../utils/pollScrapeJob";
import { createRequestTracker } from "../utils/requestTracker";
import type { RecipeResponse, VersionSummary } from "ramekin-client";
import { ErrorCode } from "ramekin-client";

function PhotoImage(props: { photoId: string; token: string; alt: string }) {
  const { authedFetch } = useAuth();
  const [src, setSrc] = createSignal<string | null>(null);

  onMount(async () => {
    const response = await authedFetch(`/api/photos/${props.photoId}`, {
      headers: { Authorization: `Bearer ${props.token}` },
    });
    if (response.ok) {
      const blob = await response.blob();
      setSrc(URL.createObjectURL(blob));
    }
  });

  onCleanup(() => {
    const url = src();
    if (url) URL.revokeObjectURL(url);
  });

  return (
    <Show when={src()}>
      <img src={src()!} alt={props.alt} class="recipe-photo" />
    </Show>
  );
}

export default function ViewRecipePage() {
  const params = useParams<{ id: string }>();
  const navigate = useNavigate();
  const [searchParams, setSearchParams] = useSearchParams();
  const {
    getRecipesApi,
    getEditRecipeApi,
    getNormalizeApi,
    getScrapeApi,
    getSyncApi,
    token,
  } = useAuth();

  // Check if we're in "random browsing" mode
  const randomQuery = () =>
    typeof searchParams.randomQ === "string" ? searchParams.randomQ : null;
  const isRandomMode = () => randomQuery() !== null;

  // Get version_id from URL params
  const versionId = () =>
    typeof searchParams.version_id === "string"
      ? searchParams.version_id
      : null;

  const SCALE_PRESETS = [
    { value: 0.25, label: "¼×" },
    { value: 0.5, label: "½×" },
    { value: 1, label: "1×" },
    { value: 2, label: "2×" },
    { value: 3, label: "3×" },
  ];

  const scale = () => {
    const raw = searchParams.scale;
    const v = typeof raw === "string" ? Number(raw) : NaN;
    return isValidRecipeScale(v) ? v : 1;
  };

  const setScale = (v: number) => {
    if (!isValidRecipeScale(v)) return;
    setSearchParams(
      { scale: v === 1 ? undefined : String(v) },
      { replace: true, scroll: false },
    );
  };

  const [customScaleInput, setCustomScaleInput] = createSignal("");
  // Say why a custom scale wasn't applied instead of silently ignoring it.
  const customScaleInvalid = () =>
    customScaleInput().trim() !== "" &&
    !isValidRecipeScale(Number(customScaleInput()));
  const applyCustomScale = () => {
    const v = Number(customScaleInput());
    if (isValidRecipeScale(v)) {
      setScale(v);
    }
  };

  const formatScaleLabel = (v: number): string => {
    const pretty: Record<string, string> = {
      "0.25": "¼",
      "0.5": "½",
      "0.3333333333333333": "⅓",
      "0.6666666666666666": "⅔",
    };
    const key = String(v);
    if (key in pretty) return `${pretty[key]}×`;
    const trimmed = v.toFixed(2).replace(/\.?0+$/, "");
    return `${trimmed}×`;
  };

  /** Identifies what the URL asks for: a recipe, optionally at a version. */
  const requestedKey = () => `${params.id}@${versionId() ?? "current"}`;
  const [loaded, setLoaded] = createSignal<{
    key: string;
    recipe: RecipeResponse;
  } | null>(null);
  // Navigating to another recipe or version (e.g. "Next Random", version
  // history) reuses this page. Until the requested one arrives, hide the
  // previous one so its content and actions can't be confused with what the
  // URL now points at. Reloads of the same recipe and version keep it on
  // screen and update in place.
  const recipe = () => {
    const l = loaded();
    return l && l.key === requestedKey() ? l.recipe : null;
  };
  usePageTitle(() => recipe()?.title);
  const [currentVersionId, setCurrentVersionId] = createSignal<string | null>(
    null,
  );
  const [loading, setLoading] = createSignal(true);
  /** Why the latest load failed; reloads clear it. */
  const [loadError, setLoadError] = createSignal<string | null>(null);
  /**
   * Why the last action (delete, revert, next random, AI photo) failed. Shown
   * above the recipe rather than in place of it, and kept across reloads
   * until the next action or dismissal.
   */
  const [actionError, setActionError] = createSignal<string | null>(null);
  const [deleting, setDeleting] = createSignal(false);
  const [showDeleteModal, setShowDeleteModal] = createSignal(false);
  // Revert state
  const [revertVersion, setRevertVersion] = createSignal<VersionSummary | null>(
    null,
  );
  const [reverting, setReverting] = createSignal(false);

  const [showReNormalize, setShowReNormalize] = createSignal(false);
  const [showEditWithAi, setShowEditWithAi] = createSignal(false);

  // A scrape job whose recipe is saved but whose normalize ops (title,
  // description, tags) are still running. The scrape status page links here
  // with ?scrapeJob= so the recipe shows right away; reload when it lands.
  // Follows the URL, so navigating to another recipe drops the old job.
  const [normalizingJobId, setNormalizingJobId] = createSignal<string | null>(
    null,
  );
  const [normalizeFailedJobId, setNormalizeFailedJobId] = createSignal<
    string | null
  >(null);

  // Shopping list modal state
  const [cooking, setCooking] = createSignal(false);
  const [bulkUndo, setBulkUndo] = createSignal<string[]>([]);
  const [undoError, setUndoError] = createSignal(false);
  const [undoing, setUndoing] = createSignal(false);
  let undoTimer: ReturnType<typeof setTimeout>;
  onCleanup(() => clearTimeout(undoTimer));
  const offerUndo = (ids: string[]) => {
    clearTimeout(undoTimer);
    setUndoError(false);
    setBulkUndo(ids);
    undoTimer = setTimeout(() => setBulkUndo([]), 8000);
  };
  const undoBatch = async () => {
    if (undoing()) return;
    clearTimeout(undoTimer);
    setUndoing(true);
    try {
      await syncShoppingList(
        getSyncApi(),
        localStorage,
        token(),
        bulkUndo().map((id) => ({ op: "delete", id })),
      );
      setBulkUndo([]);
    } catch {
      setUndoError(true);
    } finally {
      setUndoing(false);
    }
  };
  const [showShoppingListModal, setShowShoppingListModal] = createSignal(false);

  // Meal plan modal state
  const [showMealPlanModal, setShowMealPlanModal] = createSignal(false);

  // Navigations can overlap (e.g. A -> B -> back to A); only the latest load
  // may write recipe, error, or loading state.
  const recipeRequests = createRequestTracker();
  // Likewise for the current-version lookup a historical load starts.
  const currentVersionRequests = createRequestTracker();

  const loadRecipe = async () => {
    const requestId = recipeRequests.start();
    const key = requestedKey();
    setLoading(true);
    setLoadError(null);
    try {
      const vid = versionId();
      const response = await getRecipesApi().getRecipe({
        id: params.id,
        versionId: vid ?? undefined,
      });
      if (!recipeRequests.isCurrent(requestId)) return;
      setLoaded({ key, recipe: response });
      if (!vid) {
        setCurrentVersionId(response.versionId);
      } else if (!currentVersionId()) {
        // Initial load with a version param — also fetch the latest version ID
        // so we can show the "viewing historical version" banner.
        loadCurrentVersionId();
      }
    } catch (err) {
      const parsed = await parseApiError(err, "Failed to load recipe");
      if (!recipeRequests.isCurrent(requestId)) return;
      setLoadError(
        parsed.code === ErrorCode.NotFound
          ? "Recipe not found"
          : "Failed to load recipe",
      );
    } finally {
      if (recipeRequests.isCurrent(requestId)) setLoading(false);
    }
  };

  // Load current version ID on mount (before potentially loading a specific version)
  const loadCurrentVersionId = async () => {
    const requestId = currentVersionRequests.start();
    try {
      const response = await getRecipesApi().getRecipe({ id: params.id });
      if (!currentVersionRequests.isCurrent(requestId)) return;
      setCurrentVersionId(response.versionId);
    } catch {
      // Ignore - will be handled by main loadRecipe
    }
  };

  const handleDelete = () => {
    setShowDeleteModal(true);
  };

  const goBackToCookbook = () => {
    if (window.history.length > 1) {
      navigate(-1);
    } else {
      navigate("/");
    }
  };

  const handleDeleteConfirm = async () => {
    setDeleting(true);
    setActionError(null);
    try {
      await getRecipesApi().deleteRecipe({ id: params.id });
      goBackToCookbook();
    } catch (err) {
      const message = await extractApiError(err, "Failed to delete recipe");
      setActionError(message);
      setShowDeleteModal(false);
      setDeleting(false);
    }
  };

  // The request decides the dialog's outcome, so it can't be dismissed
  // while one is in flight.
  const closeDeleteModal = () => {
    if (!deleting()) setShowDeleteModal(false);
  };

  const goToNextRandom = async () => {
    const q = randomQuery();
    if (q === null) return;
    setActionError(null);
    try {
      const response = await getRecipesApi().listRecipes({
        q: q || undefined,
        limit: 1,
        sortBy: "random",
      });
      if (response.recipes.length > 0) {
        navigate(
          `/recipes/${response.recipes[0].id}?randomQ=${encodeURIComponent(q)}`,
        );
      }
    } catch (err) {
      const message = await extractApiError(
        err,
        "Failed to load next random recipe",
      );
      setActionError(message);
    }
  };

  // Version viewing handlers
  const handleViewVersion = (vid: string) => {
    setSearchParams({ version_id: vid });
  };

  const handleViewCurrent = () => {
    setSearchParams({ version_id: undefined });
  };

  // Check if viewing a historical version
  const isViewingHistoricalVersion = () => {
    const vid = versionId();
    const currentVid = currentVersionId();
    return vid !== null && currentVid !== null && vid !== currentVid;
  };

  // Revert handlers
  const handleRevertClick = (version: VersionSummary) => {
    setRevertVersion(version);
  };

  const handleRevertConfirm = async () => {
    const version = revertVersion();
    if (!version) return;

    setReverting(true);
    setActionError(null);
    try {
      const expectedVersionId = currentVersionId();
      if (!expectedVersionId) {
        throw new Error(
          "Cannot revert before loading the current recipe version",
        );
      }
      // Fetch the full recipe content at that version
      const oldRecipe = await getRecipesApi().getRecipe({
        id: params.id,
        versionId: version.id,
      });

      // Update the recipe with that content (creates new version)
      await getRecipesApi().updateRecipe({
        id: params.id,
        updateRecipeRequest: {
          expectedVersionId,
          title: oldRecipe.title,
          description: oldRecipe.description,
          instructions: oldRecipe.instructions,
          ingredients: oldRecipe.ingredients,
          tags: oldRecipe.tags,
          prepTime: oldRecipe.prepTime,
          cookTime: oldRecipe.cookTime,
          totalTime: oldRecipe.totalTime,
          servings: oldRecipe.servings,
          difficulty: oldRecipe.difficulty,
          rating: oldRecipe.rating,
          notes: oldRecipe.notes,
          nutritionalInfo: oldRecipe.nutritionalInfo,
          sourceName: oldRecipe.sourceName,
          sourceUrl: oldRecipe.sourceUrl,
        },
      });

      // Back to the current version. Clearing the version param reloads it
      // through the effect tracking versionId(); when there is no param to
      // clear (reverting from the history panel), nothing would, so reload.
      if (versionId()) {
        setSearchParams({ version_id: undefined });
      } else {
        void loadRecipe();
      }
      setRevertVersion(null);
    } catch (err) {
      const message = await extractApiError(
        err,
        "Failed to revert to this version",
      );
      setActionError(message);
      setRevertVersion(null);
    } finally {
      setReverting(false);
    }
  };

  const handleRevertCancel = () => {
    if (!reverting()) setRevertVersion(null);
  };

  const recipeAiActions = useRecipeAiActions({
    recipeId: () => params.id,
    recipe,
    getRecipesApi,
    loadRecipe,
    setError: setActionError,
  });

  useReturnScroll(() => !!recipe());

  const jumpToSection = (id: string) => {
    const section = document.getElementById(id);
    section?.focus({ preventScroll: true });
    section?.scrollIntoView({ block: "start" });
  };

  // Seed the normalizing job from the URL, and drop it when the page moves
  // on to another recipe.
  createEffect(
    on([() => params.id, () => searchParams.scrapeJob], ([, scrapeJob]) => {
      setNormalizingJobId(typeof scrapeJob === "string" ? scrapeJob : null);
    }),
  );

  createEffect(() => {
    const jobId = normalizingJobId();
    if (!jobId) return;
    const controller = new AbortController();
    onCleanup(() => controller.abort());
    setNormalizeFailedJobId(null);
    void pollScrapeJob(getScrapeApi(), jobId, {
      signal: controller.signal,
      // Track the job until it ends; leaving the page aborts the poll.
      timeoutMs: null,
    })
      .then(async (result) => {
        if (result.status === "failed") setNormalizeFailedJobId(jobId);
        await loadRecipe();
      })
      .catch((err: unknown) => {
        if (err instanceof PollScrapeJobAbortedError) return;
        // The recipe is already shown; a lost poll only means it won't
        // refresh on its own.
      })
      .finally(() => {
        if (controller.signal.aborted) return;
        setNormalizingJobId(null);
        if (searchParams.scrapeJob) {
          setSearchParams({ scrapeJob: undefined }, { replace: true });
        }
      });
  });

  const formatDate = (date: Date) => {
    return new Intl.DateTimeFormat("en-US", {
      month: "short",
      day: "numeric",
      year: "numeric",
      hour: "numeric",
      minute: "2-digit",
    }).format(date);
  };

  const openMealPlanModal = () => {
    setShowMealPlanModal(true);
  };

  const closeMealPlanModal = () => {
    setShowMealPlanModal(false);
  };

  // Reload when the recipe or version_id changes. Another recipe's current
  // version and action errors don't apply to this one.
  createEffect(
    on([() => params.id, versionId], ([id], previous) => {
      if (previous && previous[0] !== id) {
        currentVersionRequests.invalidate();
        setCurrentVersionId(null);
        setActionError(null);
      }
      void loadRecipe();
    }),
  );

  return (
    <div class="view-recipe-page">
      <Show when={loading() && !recipe()}>
        <p class="loading">Loading recipe...</p>
      </Show>

      <Show when={!recipe() && loadError()}>
        <div class="error-state">
          <p class="error">{loadError()}</p>
          <div class="error-state-actions">
            <Show when={loadError() !== "Recipe not found"}>
              <button
                type="button"
                class="btn btn-primary"
                onClick={() => void loadRecipe()}
              >
                Retry
              </button>
            </Show>
            <button type="button" class="btn" onClick={goBackToCookbook}>
              Back to Cookbook
            </button>
          </div>
        </div>
      </Show>

      <Show when={recipe()}>
        {(r) => (
          <>
            <Show when={cooking()}>
              <CookingView
                recipe={r()}
                scale={scale()}
                onClose={() => setCooking(false)}
              />
            </Show>
            <div class="recipe-top-bar">
              <div class="recipe-nav-links">
                <button
                  type="button"
                  class="back-link"
                  onClick={goBackToCookbook}
                >
                  &larr; Back
                </button>
                <Show when={isRandomMode()}>
                  <button
                    type="button"
                    class="btn btn-small"
                    onClick={goToNextRandom}
                  >
                    Next Random &rarr;
                  </button>
                </Show>
              </div>
              <div class="recipe-actions">
                <button
                  type="button"
                  class="btn btn-primary"
                  onClick={() => setCooking(true)}
                >
                  Cook
                </button>
                <button
                  type="button"
                  class="btn"
                  aria-label="Add to Meal Plan"
                  onClick={openMealPlanModal}
                  disabled={isViewingHistoricalVersion()}
                >
                  Plan
                </button>
                <Show when={r().ingredients?.length}>
                  <button
                    type="button"
                    class="btn"
                    aria-label="Add to Shopping List"
                    onClick={() => setShowShoppingListModal(true)}
                    disabled={isViewingHistoricalVersion()}
                  >
                    Add to List
                  </button>
                </Show>
                <details
                  class="recipe-more-actions"
                  onKeyDown={(event) => {
                    if (event.key === "Escape") {
                      event.currentTarget.open = false;
                      event.currentTarget.querySelector("summary")?.focus();
                    }
                  }}
                >
                  <summary class="btn" aria-label="More actions">
                    More
                  </summary>
                  <div
                    class="recipe-more-actions-panel"
                    ref={(panel) => {
                      // Close before the action opens a dialog so native focus
                      // restoration remembers the visible summary button.
                      panel.addEventListener(
                        "click",
                        (event) => {
                          if (
                            event.target instanceof Element &&
                            event.target.closest("button[data-close-actions]")
                          ) {
                            const disclosure = panel.closest("details");
                            if (disclosure) {
                              disclosure.open = false;
                              disclosure.querySelector("summary")?.focus();
                            }
                          }
                        },
                        { capture: true },
                      );
                    }}
                  >
                    <div class="recipe-action-group">
                      <A
                        href={`/recipes/${params.id}/edit`}
                        state={{ fromRecipe: params.id }}
                        class="btn"
                      >
                        Edit
                      </A>
                      <p class="recipe-action-label">Update recipe</p>
                      <button
                        type="button"
                        class="btn"
                        data-close-actions="true"
                        onClick={() => setShowReNormalize(true)}
                        disabled={
                          !!normalizingJobId() ||
                          isViewingHistoricalVersion() ||
                          loading()
                        }
                      >
                        {AI_OPERATIONS.reNormalize.individualLabel}
                      </button>
                      <button
                        type="button"
                        class="btn"
                        data-close-actions="true"
                        onClick={() => setShowEditWithAi(true)}
                        disabled={
                          !!normalizingJobId() ||
                          isViewingHistoricalVersion() ||
                          loading()
                        }
                      >
                        {AI_OPERATIONS.editRecipe.individualLabel}
                      </button>
                      <button
                        type="button"
                        class="btn"
                        onClick={recipeAiActions.handleGeneratePhoto}
                        disabled={
                          recipeAiActions.generatingPhoto() ||
                          isViewingHistoricalVersion()
                        }
                      >
                        {recipeAiActions.generatingPhoto()
                          ? "Generating Photo..."
                          : AI_OPERATIONS.generatePhoto.individualLabel}
                      </button>
                    </div>
                    <div class="recipe-action-group">
                      <button
                        class="btn btn-danger-outline"
                        onClick={handleDelete}
                        data-close-actions="true"
                        disabled={deleting()}
                      >
                        {deleting() ? "Deleting..." : "Delete"}
                      </button>
                    </div>
                  </div>
                </details>
              </div>
            </div>

            <Show when={actionError() ?? loadError()}>
              {(message) => (
                <div class="recipe-action-error error" role="alert">
                  <span>{message()}</span>
                  <Show when={actionError()}>
                    <button
                      type="button"
                      class="btn btn-small"
                      onClick={() => setActionError(null)}
                    >
                      Dismiss
                    </button>
                  </Show>
                </div>
              )}
            </Show>

            <Show when={normalizingJobId()}>
              <div class="normalize-notice" role="status">
                Adding an AI title, description, and tags…
              </div>
            </Show>
            <Show when={normalizeFailedJobId()}>
              {(jobId) => (
                <div class="normalize-notice normalize-notice-failed">
                  Normalizing didn't finish.{" "}
                  <A href={`/scrape/${jobId()}`}>See what happened</A>
                </div>
              )}
            </Show>

            {/* Historical version banner */}
            <Show when={isViewingHistoricalVersion()}>
              <div class="version-banner">
                <span>
                  You are viewing a version from {formatDate(r().updatedAt)}
                </span>
                <div class="version-banner-actions">
                  <button
                    type="button"
                    class="btn btn-small"
                    onClick={handleViewCurrent}
                  >
                    View Current
                  </button>
                  <button
                    type="button"
                    class="btn btn-small btn-primary"
                    onClick={() =>
                      handleRevertClick({
                        id: r().versionId,
                        title: r().title,
                        createdAt: r().updatedAt,
                        isCurrent: false,
                        versionSource: r().versionSource,
                        normalizeOps: r().normalizeOps,
                      })
                    }
                  >
                    Revert to This Version
                  </button>
                </div>
              </div>
            </Show>

            <div class="recipe-header-compact">
              <h2>{r().title}</h2>
              <Show when={r().tags && r().tags.length > 0}>
                <div class="recipe-tags">
                  <For each={r().tags}>
                    {(tag) => {
                      const parsed = parseTag(tag);
                      return (
                        <span class="tag">
                          <Show when={parsed.namespace}>
                            <span class="tag-chip-ns">{parsed.namespace}:</span>
                          </Show>
                          {parsed.value}
                        </span>
                      );
                    }}
                  </For>
                </div>
              </Show>
              <Show when={r().description}>
                <p class="recipe-description">{r().description}</p>
              </Show>
              <Show when={r().sourceUrl || r().sourceName}>
                <div class="recipe-source-inline">
                  <Show
                    when={r().sourceUrl}
                    fallback={<span>{r().sourceName}</span>}
                  >
                    <a
                      href={r().sourceUrl!}
                      target="_blank"
                      rel="noopener noreferrer"
                    >
                      {r().sourceName || "Source"}
                    </a>
                  </Show>
                </div>
              </Show>
              <Show
                when={
                  r().servings ||
                  r().prepTime ||
                  r().cookTime ||
                  r().totalTime ||
                  r().rating ||
                  r().difficulty
                }
              >
                <div class="recipe-metadata">
                  <Show when={r().servings}>
                    <div class="recipe-metadata-item">
                      <span class="label">Serves:</span>
                      <span class="value">
                        {scaleAmount(r().servings, scale())}
                      </span>
                      <Show when={scale() !== 1}>
                        <span class="scale-badge">
                          scaled {formatScaleLabel(scale())}
                        </span>
                      </Show>
                    </div>
                  </Show>
                  <Show when={r().prepTime}>
                    <div class="recipe-metadata-item">
                      <span class="label">Prep:</span>
                      <span class="value">{r().prepTime}</span>
                    </div>
                  </Show>
                  <Show when={r().cookTime}>
                    <div class="recipe-metadata-item">
                      <span class="label">Cook:</span>
                      <span class="value">{r().cookTime}</span>
                    </div>
                  </Show>
                  <Show when={r().totalTime}>
                    <div class="recipe-metadata-item">
                      <span class="label">Total:</span>
                      <span class="value">{r().totalTime}</span>
                    </div>
                  </Show>
                  <Show when={r().rating}>
                    <div class="recipe-metadata-item">
                      <StarRating rating={r().rating ?? null} readonly />
                    </div>
                  </Show>
                  <Show when={r().difficulty}>
                    <div class="recipe-metadata-item">
                      <span class="difficulty-badge">{r().difficulty}</span>
                    </div>
                  </Show>
                </div>
              </Show>
            </div>

            <div class="recipe-layout">
              <Show when={r().ingredients && r().ingredients.length > 0}>
                <div class="recipe-left">
                  <section
                    class="recipe-section"
                    id="recipe-ingredients"
                    tabIndex={-1}
                  >
                    <button
                      class="btn recipe-jump"
                      type="button"
                      onClick={() => jumpToSection("recipe-steps")}
                    >
                      Steps ↓
                    </button>
                    <h3>
                      Ingredients
                      <Show when={scale() !== 1}>
                        {" "}
                        <span class="scale-badge">
                          scaled {formatScaleLabel(scale())}
                        </span>
                      </Show>
                    </h3>
                    <div class="scale-controls">
                      <span class="scale-label">Scale:</span>
                      <For each={SCALE_PRESETS}>
                        {(preset) => (
                          <button
                            type="button"
                            class={
                              scale() === preset.value
                                ? "scale-preset active"
                                : "scale-preset"
                            }
                            onClick={() => {
                              setCustomScaleInput("");
                              setScale(preset.value);
                            }}
                          >
                            {preset.label}
                          </button>
                        )}
                      </For>
                      <input
                        type="number"
                        step="0.25"
                        min="0"
                        max={MAX_RECIPE_SCALE}
                        class="scale-custom-input"
                        placeholder="Custom"
                        aria-label="Custom recipe scale"
                        aria-invalid={customScaleInvalid()}
                        aria-describedby={
                          customScaleInvalid()
                            ? "scale-custom-error"
                            : undefined
                        }
                        value={customScaleInput()}
                        onInput={(e) =>
                          setCustomScaleInput(e.currentTarget.value)
                        }
                        onKeyDown={(e) => {
                          if (e.key === "Enter") applyCustomScale();
                        }}
                        onBlur={applyCustomScale}
                      />
                    </div>
                    <Show when={customScaleInvalid()}>
                      <p
                        id="scale-custom-error"
                        class="scale-custom-error"
                        role="alert"
                      >
                        Enter a number greater than 0 and at most{" "}
                        {MAX_RECIPE_SCALE.toLocaleString()}.
                      </p>
                    </Show>
                    <For
                      each={groupIngredientsBySection(r().ingredients ?? [])}
                    >
                      {(group) => (
                        <>
                          <Show when={group.section}>
                            <h4 class="ingredient-section-header">
                              {group.section}
                            </h4>
                          </Show>
                          <ul class="ingredients-list">
                            <For each={group.ingredients}>
                              {(ing, i) => {
                                const parts = createMemo(() =>
                                  formatIngredientParts(ing, {
                                    scale: scale(),
                                    includeAlternatives: true,
                                    includeNote: true,
                                    derived: derivedMeasurementAt(
                                      r().derivedMeasurements,
                                      group.startIndex + i(),
                                    ),
                                  }),
                                );
                                return (
                                  <li>
                                    <Show when={parts().amount}>
                                      <span class="amount">
                                        {parts().amount}
                                      </span>{" "}
                                    </Show>
                                    <Show when={parts().unit}>
                                      <span class="unit">
                                        {parts().unit}
                                      </span>{" "}
                                    </Show>
                                    <Show when={parts().alternatives}>
                                      <span class="alt-measurement">
                                        ({parts().alternatives}){" "}
                                      </span>
                                    </Show>
                                    <span class="item">{parts().item}</span>
                                    <Show when={parts().note}>
                                      <span class="note">
                                        {" "}
                                        ({parts().note})
                                      </span>
                                    </Show>
                                  </li>
                                );
                              }}
                            </For>
                          </ul>
                        </>
                      )}
                    </For>
                  </section>
                </div>
              </Show>

              <div class="recipe-right">
                <Show when={r().photoIds && r().photoIds.length > 0}>
                  <div class="recipe-photos">
                    <For each={r().photoIds}>
                      {(photoId) => (
                        <PhotoImage
                          photoId={photoId}
                          token={token() ?? ""}
                          alt="Recipe photo"
                        />
                      )}
                    </For>
                  </div>
                </Show>
                <section class="recipe-section" id="recipe-steps" tabIndex={-1}>
                  <Show when={r().ingredients?.length}>
                    <button
                      class="btn recipe-jump"
                      type="button"
                      onClick={() => jumpToSection("recipe-ingredients")}
                    >
                      Ingredients ↑
                    </button>
                  </Show>
                  <h3>Instructions</h3>
                  <div class="instructions">{r().instructions}</div>
                </section>
                <Show when={r().notes}>
                  <section class="recipe-section">
                    <h3>Notes</h3>
                    <div class="recipe-notes">{r().notes}</div>
                  </section>
                </Show>
                <CalorieEstimate
                  ingredients={r().ingredients}
                  servings={r().servings}
                  scale={scale()}
                />

                <Show when={r().nutritionalInfo}>
                  <section class="recipe-section">
                    <h3>Nutritional Info</h3>
                    <div class="recipe-notes">{r().nutritionalInfo}</div>
                  </section>
                </Show>
              </div>
            </div>

            <RecipeVersioningSection
              recipeId={params.id}
              currentVersionId={currentVersionId}
              onViewVersion={handleViewVersion}
              onRevertVersion={handleRevertClick}
            />

            {/* Revert Confirmation Modal */}
            <Modal
              isOpen={() => revertVersion() !== null}
              onClose={handleRevertCancel}
              title="Revert to this version?"
              actions={
                <>
                  <button
                    type="button"
                    class="btn"
                    onClick={handleRevertCancel}
                    disabled={reverting()}
                  >
                    Cancel
                  </button>
                  <button
                    type="button"
                    class="btn btn-primary"
                    onClick={handleRevertConfirm}
                    disabled={reverting()}
                  >
                    {reverting() ? "Reverting..." : "Revert"}
                  </button>
                </>
              }
            >
              <p>
                This will create a new version with the content from{" "}
                <strong>
                  {revertVersion() && formatDate(revertVersion()!.createdAt)}
                </strong>
                .
              </p>
              <p>The current version will be preserved in history.</p>
            </Modal>

            <ProposalJobModal
              isOpen={showReNormalize}
              onClose={() => setShowReNormalize(false)}
              recipeId={params.id}
              mode={{ kind: "normalize" }}
              getNormalizeApi={getNormalizeApi}
              getScrapeApi={getScrapeApi}
              onAccepted={async () => {
                setSearchParams({ version_id: undefined });
                await loadRecipe();
              }}
            />

            <ProposalJobModal
              isOpen={showEditWithAi}
              onClose={() => setShowEditWithAi(false)}
              recipeId={params.id}
              mode={{
                kind: "edit",
                getEditRecipeApi,
                photoIds: r().photoIds,
              }}
              getNormalizeApi={getNormalizeApi}
              getScrapeApi={getScrapeApi}
              onAccepted={async () => {
                setSearchParams({ version_id: undefined });
                await loadRecipe();
              }}
            />

            {/* Add to Shopping List Modal */}
            <Show when={bulkUndo().length}>
              <div class="shopping-undo-toast" role="status">
                <span>
                  {undoError()
                    ? "Couldn’t undo. Try again."
                    : `Added ${bulkUndo().length} to shopping list`}
                </span>
                <button
                  class="shopping-undo-button"
                  disabled={undoing()}
                  onClick={undoBatch}
                >
                  Undo
                </button>
                <Show when={undoError()}>
                  <button
                    class="shopping-undo-button"
                    onClick={() => setBulkUndo([])}
                  >
                    Dismiss
                  </button>
                </Show>
              </div>
            </Show>
            <AddToShoppingListModal
              onAdded={offerUndo}
              isOpen={showShoppingListModal}
              onClose={() => setShowShoppingListModal(false)}
              recipe={r()}
              scale={scale}
            />

            {/* Delete Confirmation Modal */}
            <Modal
              isOpen={showDeleteModal}
              onClose={closeDeleteModal}
              title="Delete Recipe"
              actions={
                <>
                  <button
                    type="button"
                    class="btn"
                    onClick={closeDeleteModal}
                    disabled={deleting()}
                  >
                    Cancel
                  </button>
                  <button
                    type="button"
                    class="btn btn-danger"
                    onClick={handleDeleteConfirm}
                    disabled={deleting()}
                  >
                    {deleting() ? "Deleting..." : "Delete"}
                  </button>
                </>
              }
            >
              <p>
                Are you sure you want to delete this recipe? This cannot be
                undone.
              </p>
            </Modal>

            <AddToMealPlanModal
              isOpen={showMealPlanModal}
              onClose={closeMealPlanModal}
              recipeId={params.id}
            />
          </>
        )}
      </Show>
    </div>
  );
}
