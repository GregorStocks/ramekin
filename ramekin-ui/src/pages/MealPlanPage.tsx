import { createSignal, createEffect, onCleanup, For, Show } from "solid-js";
import { A } from "@solidjs/router";
import { useAuth } from "../context/AuthContext";
import Modal from "../components/Modal";
import PhotoThumbnail from "../components/PhotoThumbnail";
import { extractApiError } from "../utils/recipeFormHelpers";
import { usePageTitle } from "../utils/pageTitle";
import { reuseUnchanged } from "../utils/stableList";
import { createRequestTracker } from "../utils/requestTracker";
import {
  createMealPlanOp,
  mealPlanOpError,
  writeMealPlan,
} from "../utils/mealPlanWrites";
import {
  MEAL_TYPES,
  MEAL_TYPE_LABELS,
  parseLocalDate,
  toApiDate,
  formatDateLocal,
  getMonday,
} from "../utils/mealPlanHelpers";
import type { MealPlanItem, MealType, RecipeSummary } from "ramekin-client";

function formatDateUtc(d: Date): string {
  const year = d.getUTCFullYear();
  const month = String(d.getUTCMonth() + 1).padStart(2, "0");
  const day = String(d.getUTCDate()).padStart(2, "0");
  return `${year}-${month}-${day}`;
}

const WEEKDAYS = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"];
const MONTHS = [
  "Jan",
  "Feb",
  "Mar",
  "Apr",
  "May",
  "Jun",
  "Jul",
  "Aug",
  "Sep",
  "Oct",
  "Nov",
  "Dec",
];

function formatDayHeader(d: Date): string {
  return `${WEEKDAYS[d.getDay()]} ${MONTHS[d.getMonth()]} ${d.getDate()}`;
}

function formatWeekRange(start: Date, end: Date): string {
  const from = `${MONTHS[start.getMonth()]} ${start.getDate()}`;
  const to =
    start.getMonth() === end.getMonth()
      ? `${end.getDate()}`
      : `${MONTHS[end.getMonth()]} ${end.getDate()}`;
  return `${from} – ${to}, ${end.getFullYear()}`;
}

// Below this width the week is a vertical list of days (see MealPlanPage.css).
const NARROW_QUERY = "(max-width: 960px)";

export default function MealPlanPage() {
  usePageTitle(() => "Meal Plan");
  const { getMealPlansApi, getRecipesApi, getSyncApi, token } = useAuth();

  const narrow = window.matchMedia(NARROW_QUERY);
  const currentStart = () =>
    narrow.matches ? new Date() : getMonday(new Date());
  const [weekStart, setWeekStart] = createSignal(currentStart());
  const resize = () => setWeekStart(currentStart());
  narrow.addEventListener("change", resize);
  onCleanup(() => narrow.removeEventListener("change", resize));
  const [mealPlans, setMealPlans] = createSignal<MealPlanItem[]>([]);
  // The week whose meal plans are loaded. Reloading the same week after an
  // edit updates the grid in place; switching weeks shows the placeholder
  // until the new week arrives.
  const [loadedWeek, setLoadedWeek] = createSignal<string | null>(null);
  const loading = () => loadedWeek() !== formatDateLocal(weekStart());
  // Only the latest week request may write meal plans or the loaded week.
  const mealPlanRequests = createRequestTracker();
  // Why the week couldn't load. While set and no week is loaded, the grid
  // stays hidden.
  const [loadError, setLoadError] = createSignal<string | null>(null);
  // What became of the last add, edit or delete. Kept apart from loadError
  // so the reload that follows an action doesn't wipe it; the next action
  // replaces it.
  const [actionError, setActionError] = createSignal<string | null>(null);
  const [pickerError, setPickerError] = createSignal<string | null>(null);

  // Recipe picker modal state: the slot it adds to, or null when closed.
  const [picker, setPicker] = createSignal<{
    date: Date;
    mealType: MealType;
  } | null>(null);
  const [recipes, setRecipes] = createSignal<RecipeSummary[]>([]);
  const [recipesLoading, setRecipesLoading] = createSignal(false);
  // Only the latest picker search may write the results.
  const recipeRequests = createRequestTracker();
  const [searchQuery, setSearchQuery] = createSignal("");
  const [adding, setAdding] = createSignal(false);

  // Delete confirmation
  const [deletingMealPlan, setDeletingMealPlan] =
    createSignal<MealPlanItem | null>(null);
  const [deleteLoading, setDeleteLoading] = createSignal(false);

  // Edit modal state
  const [editingMealPlan, setEditingMealPlan] =
    createSignal<MealPlanItem | null>(null);
  const [editDate, setEditDate] = createSignal("");
  const [editMealType, setEditMealType] = createSignal<MealType>("dinner");
  const [editNotes, setEditNotes] = createSignal("");
  const [editLoading, setEditLoading] = createSignal(false);
  const [editError, setEditError] = createSignal<string | null>(null);

  const weekDays = () => {
    const days: Date[] = [];
    const start = weekStart();
    for (let i = 0; i < 7; i++) {
      const d = new Date(start);
      d.setDate(start.getDate() + i);
      days.push(d);
    }
    return days;
  };

  const loadMealPlans = async () => {
    const requestId = mealPlanRequests.start();
    const week = formatDateLocal(weekStart());
    setLoadError(null);
    try {
      const days = weekDays();
      const response = await getMealPlansApi().listMealPlans({
        startDate: toApiDate(days[0]),
        endDate: toApiDate(days[6]),
      });
      if (!mealPlanRequests.isCurrent(requestId)) return;
      setMealPlans((prev) =>
        reuseUnchanged(prev, response.mealPlans, (mp) => mp.id),
      );
      setLoadedWeek(week);
    } catch (err) {
      const message = await extractApiError(err, "Failed to load meal plans");
      if (!mealPlanRequests.isCurrent(requestId)) return;
      setLoadError(message);
    }
  };

  createEffect(() => {
    // Reload when week changes
    weekStart();
    loadMealPlans();
  });

  const getMealsForSlot = (date: Date, mealType: MealType) => {
    const dateStr = formatDateLocal(date);
    return mealPlans().filter(
      (mp) =>
        formatDateUtc(mp.mealDate) === dateStr && mp.mealType === mealType,
    );
  };

  const prevWeek = () => {
    const newStart = new Date(weekStart());
    newStart.setDate(newStart.getDate() - 7);
    setWeekStart(newStart);
    window.scrollTo(0, 0);
  };

  const nextWeek = () => {
    const newStart = new Date(weekStart());
    newStart.setDate(newStart.getDate() + 7);
    setWeekStart(newStart);
    window.scrollTo(0, 0);
  };

  const goToToday = () => {
    setWeekStart(currentStart());
    window.scrollTo(0, 0);
  };

  let searchTimer: ReturnType<typeof setTimeout>;
  const [retryRecipe, setRetryRecipe] = createSignal<RecipeSummary>();
  onCleanup(() => clearTimeout(searchTimer));

  const openPicker = (date: Date, mealType: MealType) => {
    setPicker({ date, mealType });
    setRetryRecipe(undefined);
    setSearchQuery("");
    setPickerError(null);
    loadRecipes();
  };

  const closePicker = () => {
    clearTimeout(searchTimer);
    recipeRequests.invalidate();
    setRecipesLoading(false);
    setPicker(null);
  };

  const loadRecipes = async () => {
    clearTimeout(searchTimer);
    setRecipes([]);
    const requestId = recipeRequests.start();
    setPickerError(null);
    setRecipesLoading(true);
    try {
      const response = await getRecipesApi().listRecipes({
        limit: 50,
        q: searchQuery() || undefined,
      });
      if (!recipeRequests.isCurrent(requestId)) return;
      setRecipes(response.recipes);
    } catch (err) {
      const message = await extractApiError(err, "Failed to load recipes");
      if (!recipeRequests.isCurrent(requestId)) return;
      setPickerError(message);
    } finally {
      if (recipeRequests.isCurrent(requestId)) setRecipesLoading(false);
    }
  };

  const handleSearch = (e: Event) => {
    e.preventDefault();
    setRetryRecipe(undefined);
    loadRecipes();
  };

  const addMealPlan = async (recipe: RecipeSummary) => {
    const slot = picker();
    if (!slot || adding()) return;

    setAdding(true);
    setRetryRecipe(undefined);
    setPickerError(null);
    setActionError(null);
    try {
      const result = await writeMealPlan(
        getSyncApi(),
        token(),
        createMealPlanOp({
          recipeId: recipe.id,
          mealDate: toApiDate(slot.date),
          mealType: slot.mealType,
        }),
      );
      const refusal = mealPlanOpError(result, slot.mealType);
      if (refusal) setPickerError(refusal);
      else closePicker();
      await loadMealPlans();
    } catch (err) {
      const message = await extractApiError(err, "Failed to add meal");
      setPickerError(message);
      setRetryRecipe(recipe);
    } finally {
      setAdding(false);
    }
  };

  const confirmDelete = (mp: MealPlanItem) => {
    setDeletingMealPlan(mp);
  };

  const openEdit = (mp: MealPlanItem) => {
    setEditingMealPlan(mp);
    setEditDate(formatDateUtc(mp.mealDate));
    setEditMealType(mp.mealType);
    setEditNotes(mp.notes ?? "");
    setEditError(null);
  };

  const closeEdit = () => {
    if (editLoading()) return;
    setEditingMealPlan(null);
    setEditError(null);
  };

  const handleEdit = async () => {
    const mp = editingMealPlan();
    if (!mp) return;

    setEditLoading(true);
    setEditError(null);
    setActionError(null);
    try {
      const result = await writeMealPlan(getSyncApi(), token(), {
        op: "update",
        id: mp.id,
        fields: {
          mealDate: toApiDate(parseLocalDate(editDate())),
          mealType: editMealType(),
          notes: editNotes(),
        },
      });
      const message = mealPlanOpError(result, editMealType());
      if (result === "duplicate") {
        setEditError(message);
        return;
      }
      setEditingMealPlan(null);
      setActionError(message);
      await loadMealPlans();
    } catch (err) {
      const message = await extractApiError(err, "Failed to update meal");
      setEditError(message);
    } finally {
      setEditLoading(false);
    }
  };

  const handleDelete = async () => {
    const mp = deletingMealPlan();
    if (!mp) return;

    setDeleteLoading(true);
    setActionError(null);
    try {
      const result = await writeMealPlan(getSyncApi(), token(), {
        op: "delete",
        id: mp.id,
      });
      setDeletingMealPlan(null);
      setActionError(mealPlanOpError(result, mp.mealType));
      await loadMealPlans();
    } catch (err) {
      const message = await extractApiError(err, "Failed to delete meal");
      setActionError(message);
      setDeletingMealPlan(null);
    } finally {
      setDeleteLoading(false);
    }
  };

  const isToday = (d: Date) => {
    const today = new Date();
    return (
      d.getDate() === today.getDate() &&
      d.getMonth() === today.getMonth() &&
      d.getFullYear() === today.getFullYear()
    );
  };

  return (
    <div class="meal-plan-page">
      <div class="page-header">
        <div class="meal-plan-title">
          <h2>Meal Plan</h2>
          <span class="meal-plan-range">
            {formatWeekRange(weekDays()[0], weekDays()[6])}
          </span>
        </div>
        <div class="week-nav">
          <button class="btn btn-small" onClick={prevWeek}>
            &larr; Prev
          </button>
          <button class="btn btn-small" onClick={goToToday}>
            Today
          </button>
          <button class="btn btn-small" onClick={nextWeek}>
            Next &rarr;
          </button>
        </div>
      </div>

      <Show when={loadError()}>
        <div class="error-message">{loadError()}</div>
      </Show>

      <Show when={actionError()}>
        <div class="error-message" role="alert">
          {actionError()}
        </div>
      </Show>

      <Show when={loading() && !loadError()}>
        <p class="loading-text">Loading meal plans...</p>
      </Show>

      <Show when={!loading()}>
        <div class="meal-plan-grid">
          {/* Row labels for the wide layout; each slot also carries its own
              label, shown when the week stacks into a list of days. */}
          <For each={MEAL_TYPES}>
            {(mealType, i) => (
              <div
                class="meal-row-label"
                style={{ "grid-row": `${i() + 2}` }}
                aria-hidden="true"
              >
                {MEAL_TYPE_LABELS[mealType]}
              </div>
            )}
          </For>
          <For each={weekDays()}>
            {(day) => (
              <section
                class="meal-day"
                classList={{ "day-today": isToday(day) }}
                aria-label={formatDayHeader(day)}
              >
                <h3 class="day-header">
                  <span class="day-header-weekday">
                    {WEEKDAYS[day.getDay()]}
                  </span>
                  <span class="day-header-date">{day.getDate()}</span>
                  <Show when={isToday(day)}>
                    <span class="day-header-today">Today</span>
                  </Show>
                </h3>
                <For each={MEAL_TYPES}>
                  {(mealType) => {
                    const meals = () => getMealsForSlot(day, mealType);
                    return (
                      <div
                        class="meal-slot"
                        classList={{
                          "day-today": isToday(day),
                          "meal-slot-empty": meals().length === 0,
                        }}
                      >
                        <div class="meal-slot-head">
                          <span class="meal-slot-label">
                            {MEAL_TYPE_LABELS[mealType]}
                          </span>
                          <button
                            class="add-meal-btn"
                            onClick={() => openPicker(day, mealType)}
                            title="Add recipe"
                            aria-label={`Add ${MEAL_TYPE_LABELS[mealType]} on ${formatDayHeader(day)}`}
                          >
                            <span aria-hidden="true">+</span>
                            <span class="add-meal-text" aria-hidden="true">
                              Add
                            </span>
                          </button>
                        </div>
                        <For each={meals()}>
                          {(mp) => (
                            <div class="meal-card">
                              <Show when={mp.thumbnailPhotoId}>
                                <PhotoThumbnail
                                  photoId={mp.thumbnailPhotoId!}
                                  token={token()!}
                                  alt={mp.recipeTitle}
                                  class="meal-thumbnail"
                                />
                              </Show>
                              <A
                                href={`/recipes/${mp.recipeId}`}
                                class="meal-title"
                              >
                                <span class="meal-title-text">
                                  {mp.recipeTitle}
                                </span>
                                <Show when={mp.notes}>
                                  <span class="meal-notes">{mp.notes}</span>
                                </Show>
                              </A>
                              <div class="meal-card-actions">
                                <button
                                  class="meal-edit"
                                  onClick={() => openEdit(mp)}
                                  title={`Edit ${mp.recipeTitle}`}
                                  aria-label={`Edit ${mp.recipeTitle}`}
                                >
                                  ✎
                                </button>
                                <button
                                  class="meal-remove"
                                  onClick={() => confirmDelete(mp)}
                                  title={`Remove ${mp.recipeTitle}`}
                                  aria-label={`Remove ${mp.recipeTitle}`}
                                >
                                  &times;
                                </button>
                              </div>
                            </div>
                          )}
                        </For>
                      </div>
                    );
                  }}
                </For>
              </section>
            )}
          </For>
        </div>
      </Show>

      {/* Recipe picker modal */}
      <Modal
        isOpen={() => picker() !== null}
        onClose={() => {
          if (!adding()) closePicker();
        }}
        actions={
          <>
            <Show when={pickerError()}>
              <span class="picker-failure" role="alert">
                {pickerError()}
              </span>
              <Show when={retryRecipe() || !recipes().length}>
                <button
                  class="btn"
                  onClick={() =>
                    retryRecipe() ? addMealPlan(retryRecipe()!) : loadRecipes()
                  }
                >
                  Retry
                </button>
              </Show>
            </Show>
            <button class="btn" disabled={adding()} onClick={closePicker}>
              Cancel
            </button>
          </>
        }
        title={(() => {
          const slot = picker();
          return slot
            ? `Add ${MEAL_TYPE_LABELS[slot.mealType]} - ${formatDayHeader(slot.date)}`
            : "";
        })()}
      >
        <form onSubmit={handleSearch} class="recipe-search-form">
          <input
            type="text"
            placeholder="Search recipes..."
            value={searchQuery()}
            disabled={adding()}
            onInput={(e) => {
              setSearchQuery(e.currentTarget.value);
              clearTimeout(searchTimer);
              recipeRequests.invalidate();
              setRetryRecipe(undefined);
              setPickerError(null);
              setRecipes([]);
              setRecipesLoading(true);
              searchTimer = setTimeout(loadRecipes, 180);
            }}
            class="recipe-search-input"
          />
          <button type="submit" disabled={adding()} class="btn btn-small">
            Search
          </button>
        </form>

        <Show when={recipesLoading()}>
          <p class="loading-text">Loading recipes...</p>
        </Show>

        <Show
          when={!recipesLoading() && !pickerError() && recipes().length === 0}
        >
          <p class="empty-state">No recipes found.</p>
        </Show>

        <div class="recipe-picker-list">
          <For each={recipes()}>
            {(recipe) => (
              <button
                type="button"
                class="recipe-picker-item"
                aria-label={recipe.title}
                disabled={adding()}
                onClick={() => addMealPlan(recipe)}
              >
                <Show when={recipe.thumbnailPhotoId}>
                  <PhotoThumbnail
                    photoId={recipe.thumbnailPhotoId!}
                    token={token()!}
                    alt={recipe.title}
                    class="recipe-picker-thumbnail"
                  />
                </Show>
                <span class="recipe-picker-title">{recipe.title}</span>
              </button>
            )}
          </For>
        </div>
      </Modal>

      {/* Edit meal modal */}
      <Modal
        isOpen={() => editingMealPlan() !== null}
        onClose={closeEdit}
        title="Edit Meal"
        actions={
          <>
            <button class="btn" onClick={closeEdit} disabled={editLoading()}>
              Cancel
            </button>
            <button
              class="btn btn-primary"
              onClick={handleEdit}
              disabled={editLoading() || !editDate()}
            >
              {editLoading() ? "Saving..." : "Save"}
            </button>
          </>
        }
      >
        <div class="meal-plan-form">
          <div class="form-group">
            <label>Recipe</label>
            <div class="meal-edit-title">{editingMealPlan()?.recipeTitle}</div>
          </div>

          <div class="form-group">
            <label for="edit-meal-date">Date</label>
            <input
              id="edit-meal-date"
              type="date"
              value={editDate()}
              onInput={(e) => setEditDate(e.currentTarget.value)}
            />
          </div>

          <div class="form-group">
            <label for="edit-meal-type">Meal</label>
            <select
              id="edit-meal-type"
              value={editMealType()}
              onChange={(e) =>
                setEditMealType(e.currentTarget.value as MealType)
              }
            >
              <For each={MEAL_TYPES}>
                {(mealType) => (
                  <option value={mealType}>{MEAL_TYPE_LABELS[mealType]}</option>
                )}
              </For>
            </select>
          </div>

          <div class="form-group">
            <label for="edit-meal-notes">Notes</label>
            <textarea
              id="edit-meal-notes"
              rows="3"
              value={editNotes()}
              onInput={(e) => setEditNotes(e.currentTarget.value)}
              placeholder="Optional notes"
            />
          </div>

          <Show when={editError()}>
            <p class="error">{editError()}</p>
          </Show>
        </div>
      </Modal>

      {/* Delete confirmation modal */}
      <Modal
        isOpen={() => deletingMealPlan() !== null}
        onClose={() => setDeletingMealPlan(null)}
        title="Remove Meal"
        actions={
          <>
            <button
              class="btn"
              onClick={() => setDeletingMealPlan(null)}
              disabled={deleteLoading()}
            >
              Cancel
            </button>
            <button
              class="btn btn-danger"
              onClick={handleDelete}
              disabled={deleteLoading()}
            >
              {deleteLoading() ? "Removing..." : "Remove"}
            </button>
          </>
        }
      >
        <p>Remove "{deletingMealPlan()?.recipeTitle}" from your meal plan?</p>
      </Modal>
    </div>
  );
}
