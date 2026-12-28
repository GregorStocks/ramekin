import {
  createSignal,
  createEffect,
  onMount,
  onCleanup,
  For,
  Show,
} from "solid-js";
import type { RecipeResponse } from "ramekin-client";
import {
  formatIngredient,
  derivedMeasurementAt,
} from "../utils/ingredientFormatting";
import { cookingSteps } from "../utils/cookingSteps";
import Modal from "./Modal";
import "./CookingView.css";

type Progress = { checked: number[]; step: number; showSteps: boolean };

export default function CookingView(props: {
  recipe: RecipeResponse;
  scale: number;
  onClose: () => void;
}) {
  const recipe = props.recipe;
  const steps = cookingSteps(recipe.instructions);
  const key = "cooking:" + recipe.versionId;
  const start: Progress = {
    checked: [],
    step: 0,
    showSteps: !recipe.ingredients?.length,
  };
  const restore = (): Progress => {
    try {
      const saved = JSON.parse(sessionStorage.getItem(key) ?? "null");
      if (
        Array.isArray(saved?.checked) &&
        Number.isInteger(saved.step) &&
        saved.step >= 0 &&
        // Step zero is also the initial position for ingredient-only recipes.
        saved.step < Math.max(1, steps.length)
      )
        return saved;
    } catch {
      /* Private browsing can disable storage. */
    }
    return start;
  };
  const [progress, setProgress] = createSignal(restore());
  const [awake, setAwake] = createSignal(false);
  let list!: HTMLDivElement;
  const select = (step: number) => setProgress((p) => ({ ...p, step }));
  createEffect(() => {
    const current = progress();
    try {
      sessionStorage.setItem(key, JSON.stringify(current));
    } catch {
      /* Session-only fallback. */
    }
  });
  createEffect(() => {
    const showSteps = progress().showSteps;
    const step = progress().step;
    if (!showSteps) return;
    const frame = requestAnimationFrame(() =>
      list.querySelectorAll("button")[step]?.scrollIntoView({ block: "start" }),
    );
    onCleanup(() => cancelAnimationFrame(frame));
  });
  onMount(() => {
    let lock: WakeLockSentinel | undefined;
    let closed = false;
    const request = async () => {
      if (
        closed ||
        document.hidden ||
        !navigator.wakeLock ||
        (lock && !lock.released)
      )
        return;
      try {
        const next = await navigator.wakeLock.request("screen");
        if (closed || document.hidden) {
          await next.release();
          return;
        }
        lock = next;
        setAwake(true);
        next.addEventListener("release", () => {
          if (lock === next) setAwake(false);
        });
      } catch {
        setAwake(false);
      }
    };
    void request();
    document.addEventListener("visibilitychange", request);
    onCleanup(() => {
      closed = true;
      document.removeEventListener("visibilitychange", request);
      void lock?.release();
    });
  });
  return (
    <Modal
      isOpen={() => true}
      onClose={props.onClose}
      title={recipe.title}
      actions={
        <>
          <button
            class="btn"
            onClick={() => {
              setProgress(start);
              list.scrollTop = 0;
            }}
          >
            Reset
          </button>
          <button class="btn btn-primary" onClick={props.onClose}>
            Close
          </button>
        </>
      }
    >
      <div class="cook-tabs">
        <Show when={recipe.ingredients?.length}>
          <button
            class="btn"
            aria-pressed={!progress().showSteps}
            onClick={() => setProgress((p) => ({ ...p, showSteps: false }))}
          >
            Ingredients
          </button>
        </Show>
        <button
          class="btn"
          aria-pressed={progress().showSteps}
          onClick={() => setProgress((p) => ({ ...p, showSteps: true }))}
        >
          Steps
        </button>
      </div>
      <div class="cook-status">
        {props.scale}× · {awake() ? "Screen stays on" : "Screen may dim"}
      </div>
      <div ref={list} class="cook-lines">
        <Show
          when={progress().showSteps}
          fallback={
            <For each={recipe.ingredients}>
              {(ingredient, index) => (
                <>
                  <Show
                    when={
                      ingredient.section &&
                      recipe.ingredients?.[index() - 1]?.section !==
                        ingredient.section
                    }
                  >
                    <h4>{ingredient.section}</h4>
                  </Show>
                  <label>
                    <input
                      type="checkbox"
                      checked={progress().checked.includes(index())}
                      onChange={(event) => {
                        const checked = event.currentTarget.checked;
                        setProgress((p) => ({
                          ...p,
                          checked: checked
                            ? [...p.checked, index()]
                            : p.checked.filter((i) => i !== index()),
                        }));
                      }}
                    />
                    <span>
                      {formatIngredient(ingredient, {
                        scale: props.scale,
                        includeAlternatives: true,
                        includeNote: true,
                        derived: derivedMeasurementAt(
                          recipe.derivedMeasurements,
                          index(),
                        ),
                      })}
                    </span>
                  </label>
                </>
              )}
            </For>
          }
        >
          <For each={steps} fallback={<p>No instructions saved.</p>}>
            {(step, index) => (
              <button
                aria-current={progress().step === index() ? "step" : undefined}
                onClick={() => select(index())}
              >
                <strong>{index() + 1}</strong>
                <span>{step}</span>
              </button>
            )}
          </For>
        </Show>
      </div>
      <Show when={progress().showSteps && steps.length > 1}>
        <div class="cook-tabs">
          <button
            class="btn"
            disabled={!progress().step}
            onClick={() => select(progress().step - 1)}
          >
            Previous
          </button>
          <button
            class="btn btn-primary"
            disabled={progress().step === steps.length - 1}
            onClick={() => select(progress().step + 1)}
          >
            Next step
          </button>
        </div>
      </Show>
    </Modal>
  );
}
