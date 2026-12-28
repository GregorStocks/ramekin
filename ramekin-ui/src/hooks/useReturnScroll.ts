import { createEffect, onCleanup } from "solid-js";
import { useBeforeLeave, useLocation } from "@solidjs/router";

// The router settles before our API results render, when the document is
// still too short to restore the browser's back/forward scroll position.
export function useReturnScroll(
  ready: () => boolean,
  loadMore?: () => boolean,
) {
  const location = useLocation<{ returnScroll?: number }>();
  const initialURL = location.pathname + location.search;
  let pending = location.state?.returnScroll;

  useBeforeLeave(({ to, options }) => {
    // On popstate the browser is already at the destination entry.
    if (typeof to !== "string" || options?.replace) return;
    history.replaceState(
      { ...history.state, returnScroll: window.scrollY },
      "",
    );
  });

  createEffect(() => {
    if (location.pathname + location.search !== initialURL) pending = undefined;
    if (!pending || !ready()) return;
    const frame = requestAnimationFrame(() => {
      if (!pending) return;
      // A deep cookbook entry may require multiple pages of results.
      if (
        loadMore &&
        document.documentElement.scrollHeight < pending + window.innerHeight &&
        loadMore()
      ) {
        return;
      }
      window.scrollTo(0, pending);
      pending = undefined;
    });
    onCleanup(() => cancelAnimationFrame(frame));
  });
}
