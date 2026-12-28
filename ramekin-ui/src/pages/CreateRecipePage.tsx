import { createSignal, createMemo, Show, For, onCleanup } from "solid-js";
import bookmarkletSource from "../bookmarklet.js?raw";
import { useNavigate } from "@solidjs/router";
import { useAuth } from "../context/AuthContext";
import { usePageTitle } from "../utils/pageTitle";
import { useUnsavedChangesGuard } from "../utils/unsavedChangesGuard";
import { createStartFlow } from "../utils/startFlow";

declare const __EXTERNAL_URL__: string;

export default function CreateRecipePage() {
  usePageTitle(() => "New Recipe");
  const navigate = useNavigate();
  const { getImportApi, getScrapeApi, getUsersApi, getPhotosApi } = useAuth();
  const [recipeText, setRecipeText] = createSignal("");
  const textImport = createStartFlow(
    () =>
      getImportApi().importFromText({
        importFromTextRequest: { text: recipeText() },
      }),
    (response) => navigate(`/scrape/${response.jobId}`),
    "Could not start the import. Your text is unchanged; try again.",
  );

  let photoInput: HTMLInputElement | undefined;
  let cameraInput: HTMLInputElement | undefined;
  const [source, setSource] = createSignal<"text" | "url" | "photos">();
  const addPages = (input: HTMLInputElement) => {
    const pages = Array.from(input.files ?? []);
    if (pages.length) {
      setSource("photos");
      setPhotos((previous) => [...previous, ...pages]);
    }
    input.value = "";
  };
  const [photos, setPhotos] = createSignal<File[]>([]);
  // Keep successful uploads when a later upload fails, so retry only sends
  // the remaining files. No import job exists until all photos are uploaded.
  const uploadedPhotos = new Map<File, string>();
  const photoImport = createStartFlow(
    async () => {
      const photoIds: string[] = [];
      for (const file of photos()) {
        let id = uploadedPhotos.get(file);
        if (!id) {
          id = (await getPhotosApi().upload({ file })).id;
          uploadedPhotos.set(file, id);
        }
        photoIds.push(id);
      }
      return getImportApi().importFromPhotos({
        importFromPhotosRequest: { photoIds },
      });
    },
    (response) => navigate(`/scrape/${response.jobId}`),
    "Could not import the photos. Your selection is unchanged; try again.",
  );

  // URL import state
  const [importUrl, setImportUrl] = createSignal("");
  const scrape = createStartFlow(
    () =>
      getScrapeApi().createScrape({
        createScrapeRequest: { url: importUrl().trim() },
      }),
    (response) => navigate(`/scrape/${response.id}`),
    "Failed to start import",
  );

  const busy = () => scrape.busy() || textImport.busy() || photoImport.busy();
  const dirty = () =>
    !!(recipeText().trim() || importUrl().trim() || photos().length);
  useUnsavedChangesGuard(
    () =>
      dirty() &&
      ![scrape.state(), textImport.state(), photoImport.state()].some(
        (state) => state.kind === "started",
      ),
  );
  const changeSource = () => {
    if (
      dirty() &&
      !window.confirm("Discard this input and change how you add the recipe?")
    )
      return;
    setPhotos([]);
    uploadedPhotos.clear();
    setRecipeText("");
    setImportUrl("");
    setSource(undefined);
  };
  const [showBookmarklet, setShowBookmarklet] = createSignal(false);
  // A long-lived, capture-scoped token minted just for the bookmarklet. Unlike
  // the login session token it doesn't expire, so a saved bookmarklet keeps
  // working. Minting a fresh one never invalidates previously-saved ones.
  const [bookmarkletToken, setBookmarkletToken] = createSignal<string | null>(
    null,
  );
  const mintBookmarklet = createStartFlow(
    () => getUsersApi().mintBookmarkletToken(),
    (response) => setBookmarkletToken(response.token),
    "Failed to create bookmarklet",
  );

  const toggleBookmarklet = () => {
    const next = !showBookmarklet();
    setShowBookmarklet(next);
    // Mint the token lazily, the first time the section is opened. The flow
    // ignores a toggle while a mint is in flight or already done.
    if (next) void mintBookmarklet.run();
  };

  const bookmarkletCode = createMemo(() => {
    const origin = window.location.origin;
    // Use UI origin for API calls - Vite proxy forwards /api/* to the API server
    const apiOrigin = origin;
    const bmToken = bookmarkletToken();
    if (!bmToken) return "";
    const code = bookmarkletSource
      .replace("__ORIGIN__", origin)
      .replace("__TOKEN__", bmToken)
      .replace("__API__", encodeURIComponent(apiOrigin))
      .replace(
        "__EXTERNAL__",
        encodeURIComponent(__EXTERNAL_URL__.replace(/\/+$/, "")),
      );
    // Minify: remove newlines, collapse whitespace
    const minified = code
      .replace(/\n\s*/g, "")
      .replace(/\s+/g, " ")
      .replace(/\s*([{}();,:])\s*/g, "$1")
      .trim();
    return `javascript:${minified}`;
  });

  const startScrape = () => {
    if (!importUrl().trim()) return;
    void scrape.run();
  };

  return (
    <div class="create-recipe-page">
      <h2>New Recipe</h2>
      <Show when={source()}>
        <button
          class="btn btn-small change-source"
          disabled={busy()}
          onClick={changeSource}
        >
          ‹ Change source
        </button>
      </Show>
      <Show when={!source() || source() === "photos"}>
        <div class="recipe-sources">
          <button
            class="btn"
            disabled={busy()}
            onClick={() => cameraInput?.click()}
          >
            Scan cookbook
          </button>
          <button
            class="btn"
            disabled={busy()}
            onClick={() => photoInput?.click()}
          >
            {photos().length ? "Add pages" : "Choose photos"}
          </button>
          <Show when={!source()}>
            <button class="btn" onClick={() => setSource("text")}>
              Paste or type text
            </button>
            <button class="btn" onClick={() => setSource("url")}>
              Paste link
            </button>
          </Show>
        </div>
        <input
          ref={photoInput}
          class="photo-upload-input"
          aria-label="Import from photos"
          type="file"
          accept="image/*"
          multiple
          onChange={(e) => addPages(e.currentTarget)}
        />
        <input
          ref={cameraInput}
          class="photo-upload-input"
          aria-label="Capture cookbook page"
          type="file"
          accept="image/*"
          capture="environment"
          onChange={(e) => addPages(e.currentTarget)}
        />
        <Show when={photos().length}>
          <p class="import-hint">Add pages in reading order.</p>
        </Show>
        <Show when={photos().length}>
          <ol class="photo-import-pages">
            <For each={photos()}>
              {(photo, index) => {
                const preview = URL.createObjectURL(photo);
                onCleanup(() => URL.revokeObjectURL(preview));
                return (
                  <li>
                    <img src={preview} alt={photo.name} />
                    <button
                      class="btn btn-small"
                      type="button"
                      aria-label={`Remove page ${index() + 1}`}
                      disabled={photoImport.busy()}
                      onClick={() => {
                        uploadedPhotos.delete(photo);
                        setPhotos((pages) =>
                          pages.filter((page) => page !== photo),
                        );
                        if (!photos().length) setSource(undefined);
                      }}
                    >
                      Remove
                    </button>
                  </li>
                );
              }}
            </For>
          </ol>
        </Show>
        <Show when={photos().length}>
          <button
            class="btn btn-primary"
            disabled={busy()}
            onClick={() => void photoImport.run()}
          >
            {photoImport.busy() ? "Importing photos…" : "Import photos"}
          </button>
        </Show>
        <Show when={photoImport.error()}>
          <p role="alert" class="import-error">
            {photoImport.error()}
          </p>
        </Show>
      </Show>
      <Show when={source() === "text"}>
        <div class="form-group">
          <label for="recipe-text">Recipe text</label>
          <textarea
            id="recipe-text"
            rows={14}
            value={recipeText()}
            onInput={(e) => setRecipeText(e.currentTarget.value)}
            disabled={
              textImport.busy() || photoImport.busy() || photos().length > 0
            }
            placeholder="Type or paste a whole recipe: title, ingredients, instructions, and any details."
          />
        </div>
        <button
          class="btn btn-primary"
          onClick={() => void textImport.run()}
          disabled={
            textImport.busy() || photoImport.busy() || !recipeText().trim()
          }
        >
          {textImport.busy() ? "Starting…" : "Import recipe"}
        </button>
        <Show when={textImport.error()}>
          <p role="alert">{textImport.error()}</p>
        </Show>
      </Show>
      <Show when={source() === "url"}>
        <div class="import-section">
          <div class="import-header">
            <label for="import-url">Import from URL</label>
          </div>
          <div class="import-row">
            <input
              id="import-url"
              type="url"
              onKeyDown={(e) => {
                if (e.key === "Enter") startScrape();
              }}
              placeholder="Paste recipe URL..."
              value={importUrl()}
              onInput={(e) => setImportUrl(e.currentTarget.value)}
              disabled={scrape.busy()}
              class="import-input"
            />
            <button
              type="button"
              class="btn btn-primary"
              onClick={startScrape}
              disabled={
                scrape.busy() ||
                !importUrl().trim() ||
                photos().length > 0 ||
                textImport.busy()
              }
            >
              {scrape.busy() ? "Starting..." : "Import"}
            </button>
          </div>
          <Show when={scrape.error()}>
            <div class="import-error">
              <span>{scrape.error()}</span>
            </div>
          </Show>
          <p class="import-hint">
            Import a recipe from a website. Works with sites that use structured
            recipe data.
          </p>
        </div>
      </Show>
      <Show when={!source() || source() === "url"}>
        <div class="bookmarklet-section">
          <button
            type="button"
            class="bookmarklet-toggle"
            onClick={toggleBookmarklet}
          >
            {showBookmarklet() ? "Hide" : "Show"} Bookmarklet
          </button>
          <Show when={showBookmarklet()}>
            <div class="bookmarklet-content">
              <p>
                Drag this link to your bookmarks bar to capture recipes from any
                page:
              </p>
              <Show
                when={bookmarkletToken()}
                fallback={
                  <p class="bookmarklet-hint">
                    {mintBookmarklet.error() ?? "Generating bookmarklet…"}
                  </p>
                }
              >
                <a href={bookmarkletCode()} class="bookmarklet-link">
                  Save to Ramekin
                </a>
                <p class="bookmarklet-hint">
                  This works even on paywalled sites when you're logged in. The
                  link keeps working indefinitely — no need to regenerate it.
                </p>
              </Show>
            </div>
          </Show>
        </div>
      </Show>
    </div>
  );
}
