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

  // Keep unsent text and cookbook pages safe when leaving the form.
  useUnsavedChangesGuard(
    () =>
      (textImport.state().kind !== "started" && recipeText().trim() !== "") ||
      (photoImport.state().kind !== "started" && photos().length > 0),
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
      <h2>Create New Recipe</h2>

      <div class="import-section">
        <div class="import-header">
          <label for="recipe-photos">Import from photos</label>
        </div>
        <div class="import-row photo-import-row">
          <button
            class="btn"
            type="button"
            onClick={() => photoInput?.click()}
            disabled={
              photoImport.busy() || textImport.busy() || !!recipeText().trim()
            }
          >
            {photos().length ? "Add pages" : "Choose photos"}
          </button>
          <input
            ref={photoInput}
            class="photo-upload-input"
            id="recipe-photos"
            type="file"
            accept="image/*"
            multiple
            disabled={
              photoImport.busy() || textImport.busy() || !!recipeText().trim()
            }
            onChange={(e) => {
              const pages = Array.from(e.currentTarget.files ?? []);
              setPhotos((previous) => [...previous, ...pages]);
              e.currentTarget.value = "";
            }}
          />
          <button
            type="button"
            class="btn btn-primary"
            disabled={
              photoImport.busy() || textImport.busy() || !photos().length
            }
            onClick={() => void photoImport.run()}
          >
            {photoImport.busy() ? "Importing photos…" : "Import photos"}
          </button>
        </div>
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
        <p class="import-hint">
          {recipeText().trim()
            ? "Clear the recipe text to import photos."
            : "Add photos of a cookbook or recipe card in reading order."}
        </p>
        <Show when={photoImport.error()}>
          <p role="alert" class="import-error">
            {photoImport.error()}
          </p>
        </Show>
      </div>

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

      {/* URL Import Section */}
      <div class="import-section">
        <div class="import-header">
          <label>Import from URL</label>
        </div>
        <div class="import-row">
          <input
            type="url"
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

      {/* Bookmarklet Section */}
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
    </div>
  );
}
