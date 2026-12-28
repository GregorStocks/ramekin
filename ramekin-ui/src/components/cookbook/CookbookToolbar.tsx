import { For, Show, onCleanup, onMount } from "solid-js";
import type { Accessor, Setter } from "solid-js";

import type { SortOption } from "../../pages/cookbook/query";
import type { Density } from "../../pages/cookbook/presentation";

interface CookbookToolbarProps {
  searchInput: Accessor<string>;
  updateSearchQuery: (value: string) => void;
  handleSearch: (event?: Event) => void;
  clearSearch: () => void;
  activeFilterCount: Accessor<number>;
  openFilters: () => void;
  hasTextQuery: Accessor<boolean>;
  sortOption: Accessor<SortOption>;
  setSortOption: (sort: SortOption) => void;
  goToRandomRecipe: () => void;
  total: Accessor<number>;
  bulkMode: Accessor<boolean>;
  toggleBulkMode: () => void;
  density: Accessor<Density>;
  setDensity: Setter<Density>;
}

export default function CookbookToolbar(props: CookbookToolbarProps) {
  let menu!: HTMLDetailsElement;
  const dismissOutside = (event: Event) => {
    if (!menu.contains(event.target as Node)) menu.open = false;
  };
  onMount(() => {
    document.addEventListener("pointerdown", dismissOutside);
    document.addEventListener("focusin", dismissOutside);
  });
  onCleanup(() => {
    document.removeEventListener("pointerdown", dismissOutside);
    document.removeEventListener("focusin", dismissOutside);
  });
  const closeMenu = () => {
    menu.open = false;
    menu.querySelector("summary")?.focus();
  };
  return (
    <div class="cookbook-utility-bar">
      <form class="search-bar" onSubmit={props.handleSearch}>
        <input
          type="text"
          class="search-input"
          placeholder="Search recipes..."
          aria-label="Search recipes"
          value={props.searchInput()}
          onInput={(event) =>
            props.updateSearchQuery(event.currentTarget.value)
          }
        />
        <Show when={props.searchInput()}>
          <button
            type="button"
            class="search-clear"
            aria-label="Clear search"
            onClick={props.clearSearch}
          >
            &times;
          </button>
        </Show>
      </form>
      <button
        type="button"
        class="filter-button cookbook-mobile-filters-toggle"
        onClick={props.openFilters}
        classList={{ active: props.activeFilterCount() > 0 }}
        aria-label="Open filters"
      >
        Filters
        <Show when={props.activeFilterCount() > 0}>
          <span class="filter-badge">{props.activeFilterCount()}</span>
        </Show>
      </button>
      <select
        class="sort-select"
        aria-label="Sort recipes"
        value={props.hasTextQuery() ? "best" : props.sortOption()}
        disabled={props.hasTextQuery()}
        title={
          props.hasTextQuery()
            ? "Search results are ranked by relevance"
            : undefined
        }
        onChange={(event) =>
          props.setSortOption(event.currentTarget.value as SortOption)
        }
      >
        <Show when={props.hasTextQuery()}>
          <option value="best">Best match</option>
        </Show>
        <option value="newest">Newest first</option>
        <option value="oldest">Oldest first</option>
        <option value="rating">Highest rated</option>
        <option value="title">Title A–Z</option>
        <option value="created">Date added</option>
        <option value="calories_low">Fewest calories</option>
        <option value="calories_high">Most calories</option>
        <option value="random">Random order</option>
      </select>
      <details
        ref={menu}
        class="cookbook-options"
        onKeyDown={(e) => {
          if (e.key === "Escape") closeMenu();
        }}
      >
        <summary class="filter-button">
          {props.bulkMode() ? "Selecting" : "View"}
        </summary>
        <div
          class="cookbook-options-panel"
          onClick={(e) => {
            if (e.target instanceof Element && e.target.closest("button"))
              closeMenu();
          }}
        >
          <button
            type="button"
            class="filter-button"
            onClick={props.goToRandomRecipe}
            disabled={props.total() === 0}
          >
            Random
          </button>
          <button
            type="button"
            class="filter-button"
            onClick={props.toggleBulkMode}
            classList={{ active: props.bulkMode() }}
          >
            {props.bulkMode() ? "Done" : "Select"}
          </button>
          <div class="density-toggle" role="group" aria-label="Recipe density">
            <For each={["card", "compact", "list"] as const}>
              {(mode) => (
                <button
                  type="button"
                  class="density-toggle-button"
                  classList={{ active: props.density() === mode }}
                  aria-pressed={props.density() === mode}
                  onClick={() => props.setDensity(mode)}
                >
                  {mode === "card"
                    ? "Cards"
                    : mode === "compact"
                      ? "Compact"
                      : "List"}
                </button>
              )}
            </For>
          </div>
        </div>
      </details>
    </div>
  );
}
